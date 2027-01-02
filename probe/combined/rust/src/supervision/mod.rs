//! The supervision probe: runs a process tree the way the engine's admission does, reads its processor time and memory
//! while it runs, stops it, and checks that no process of it outlives the run.
//!
//!     supervise          runs the probe and prints its result as one JSON object
//!     tree               the tree's root: starts two burners and waits for them
//!     burn <s> <MiB> <t> takes that memory and burns that processor time, then waits to be ended; t=1 ignores a stop

use std::process::{Command, ExitCode};
use std::time::{Duration, Instant};

#[cfg(unix)]
mod unix;
#[cfg(unix)]
use unix as platform;

#[cfg(windows)]
mod windows;
#[cfg(windows)]
use windows as platform;

/// What the tree gave once it ended.
#[derive(Default)]
pub struct Ending {
    pub exit_code: i32,
    pub processor: Duration,
    pub peak_memory: u64,
    pub reaped_max_rss: Option<u64>,
}

/// A run's process tree, as each platform holds it.
pub trait Tree {
    /// The tree's processor time and the memory it holds now.
    fn usage(&self) -> Result<(Duration, u64), String>;
    /// Asks the tree to end, where the platform has a way to ask.
    fn stop(&self) -> Result<bool, String>;
    /// Ends every process of the tree and waits for its root.
    fn end(&mut self) -> Result<Ending, String>;
    /// Counts the tree's processes still alive.
    fn remaining(&self) -> Result<usize, String>;
    fn accounting(&self) -> &'static str;
}

pub fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().collect();
    match arguments.get(1).map(String::as_str).unwrap_or("supervise") {
        "burn" => {
            let seconds: f64 = arguments[2].parse().expect("seconds");
            let mib: usize = arguments[3].parse().expect("MiB");
            burn(seconds, mib, arguments[4] == "1");
            ExitCode::SUCCESS
        }
        "tree" => {
            let this = std::env::current_exe().expect("the probe's own path");
            let mut burners = Vec::new();
            for burner in [["burn", "1.5", "64", "1"], ["burn", "1.0", "32", "0"]] {
                match Command::new(&this).args(burner).stdout(std::io::stderr()).spawn() {
                    Ok(child) => burners.push(child),
                    Err(error) => {
                        eprintln!("tree: {error}");
                        return ExitCode::from(125);
                    }
                }
            }
            for mut burner in burners {
                let _ = burner.wait();
            }
            ExitCode::SUCCESS
        }
        "supervise" => ExitCode::from(supervise()),
        other => {
            eprintln!("unknown mode {other}");
            ExitCode::from(2)
        }
    }
}

fn burn(seconds: f64, mib: usize, ignore_stop: bool) {
    if ignore_stop {
        platform::ignore_stop_signal();
    }
    let mut memory = vec![0u8; mib << 20];
    for page in (0..memory.len()).step_by(4096) {
        memory[page] = 1;
    }
    let target = Duration::from_secs_f64(seconds);
    let mut spin = 0u64;
    while platform::own_processor_time() < target {
        for _ in 0..100_000 {
            spin = std::hint::black_box(spin + 1);
        }
    }
    std::thread::sleep(Duration::from_secs(3600));
    println!("{spin} {}", std::hint::black_box(&memory).len());
}

fn supervise() -> u8 {
    let this = std::env::current_exe().expect("the probe's own path");
    let mut failures: Vec<String> = Vec::new();

    let began = Instant::now();
    let mut run = match platform::start(&this) {
        Ok(run) => run,
        Err(error) => {
            eprintln!("start: {error}");
            return 125;
        }
    };
    let started = began.elapsed();

    let mut readings = 0;
    let mut peak_processor = Duration::ZERO;
    let mut peak_memory = 0u64;
    let mut read_micros = Vec::new();
    let deadline = Instant::now() + Duration::from_secs(10);
    while Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(200));
        let read_began = Instant::now();
        let reading = run.usage();
        read_micros.push(read_began.elapsed().as_secs_f64() * 1e6);
        match reading {
            Ok((processor, memory)) => {
                readings += 1;
                peak_processor = peak_processor.max(processor);
                peak_memory = peak_memory.max(memory);
                if processor >= Duration::from_millis(2200) && memory >= 90 << 20 {
                    break;
                }
            }
            Err(error) => {
                failures.push(format!("usage: {error}"));
                break;
            }
        }
    }

    // A reading's cost, over many readings, since one reading can take less than the clock's step.
    const BATCH: u32 = 1000;
    let batch_began = Instant::now();
    for _ in 0..BATCH {
        if let Err(error) = run.usage() {
            failures.push(format!("usage: {error}"));
            break;
        }
    }
    let read_mean_micros = batch_began.elapsed().as_secs_f64() * 1e6 / f64::from(BATCH);

    let (stop_by_signal, stop_asked) = match platform::stop_by_own_signal(&run) {
        Ok(stopped) => stopped,
        Err(error) => {
            failures.push(format!("stop: {error}"));
            (false, false)
        }
    };
    if stop_asked {
        std::thread::sleep(Duration::from_secs(1));
    }
    let ending = run.end().unwrap_or_else(|error| {
        failures.push(format!("end: {error}"));
        Ending::default()
    });
    let mut remaining = 0;
    for _ in 0..50 {
        match run.remaining() {
            Ok(count) => {
                remaining = count;
                if count == 0 {
                    break;
                }
            }
            Err(error) => {
                failures.push(format!("remaining: {error}"));
                break;
            }
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    let elapsed = began.elapsed();

    let peak_processor_s = peak_processor.as_secs_f64();
    let peak_memory_mib = peak_memory as f64 / f64::from(1 << 20);
    if peak_processor_s < 2.0 {
        failures.push(format!("the tree's processor time read {peak_processor_s:.2} s, below the 2.5 s it burns"));
    }
    if peak_memory_mib < 90.0 {
        failures.push(format!("the tree's memory read {peak_memory_mib:.1} MiB, below the 96 MiB it holds"));
    }
    if remaining != 0 {
        failures.push(format!("{remaining} processes of the tree outlived it"));
    }

    let executable_bytes = std::fs::metadata(&this).map(|metadata| metadata.len()).unwrap_or(0);
    let reaped = ending
        .reaped_max_rss
        .map(|bytes| format!(",\"reaped_max_rss_mib\":{}", bytes as f64 / f64::from(1 << 20)))
        .unwrap_or_default();
    println!(
        "{{\"language\":\"rust {}\",\"os\":\"{}\",\"arch\":\"{}\",\"accounting\":\"{}\",\"readings\":{readings},\
         \"peak_processor_s\":{peak_processor_s},\"peak_memory_mib\":{peak_memory_mib},\"read_micros\":[{}],\
         \"read_mean_micros\":{read_mean_micros},\"stop_asked\":{stop_asked},\"stop_by_own_signal\":{stop_by_signal},\
         \"final\":{{\"exit_code\":{},\"processor_s\":{},\"peak_memory_mib\":{}{reaped}}},\"remaining\":{remaining},\
         \"failures\":[{}],\"elapsed_s\":{},\"start_micros\":{},\"executable_bytes\":{executable_bytes}}}",
        env!("PROBE_RUSTC_VERSION"),
        std::env::consts::OS,
        std::env::consts::ARCH,
        run.accounting(),
        read_micros.iter().map(|micros| format!("{micros:.1}")).collect::<Vec<_>>().join(","),
        ending.exit_code,
        ending.processor.as_secs_f64(),
        ending.peak_memory as f64 / f64::from(1 << 20),
        failures.iter().map(|failure| format!("{failure:?}")).collect::<Vec<_>>().join(","),
        elapsed.as_secs_f64(),
        started.as_secs_f64() * 1e6,
    );
    if failures.is_empty() { 0 } else { 1 }
}
