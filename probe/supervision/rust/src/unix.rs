//! A tree in a process group of its own, whose root is waited for through wait4 with WUNTRACED, as the engine waits.

use crate::{Ending, Tree};
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::Command;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, channel};
use std::time::{Duration, Instant};

pub struct Group {
    process_group: libc::pid_t,
    reaped: Receiver<Result<(libc::c_int, libc::rusage), String>>,
}

pub fn start(this: &Path) -> Result<Group, String> {
    let root = Command::new(this)
        .arg("tree")
        .stdout(std::io::stderr())
        .process_group(0)
        .spawn()
        .map_err(|error| format!("starting the tree: {error}"))?;
    let process_group = root.id() as libc::pid_t;
    // The child's handle is left unwaited: the reaper below waits for its root through wait4 alone.
    std::mem::forget(root);
    let (sender, reaped) = channel();
    std::thread::spawn(move || {
        loop {
            let mut status: libc::c_int = 0;
            let mut usage: libc::rusage = unsafe { std::mem::zeroed() };
            let waited = unsafe { libc::wait4(process_group, &mut status, libc::WUNTRACED, &mut usage) };
            if waited < 0 {
                let error = std::io::Error::last_os_error();
                if error.raw_os_error() == Some(libc::EINTR) {
                    continue;
                }
                let _ = sender.send(Err(format!("wait4({process_group}): {error}")));
                return;
            }
            if libc::WIFSTOPPED(status) {
                unsafe { libc::killpg(process_group, libc::SIGKILL) };
                continue;
            }
            let _ = sender.send(Ok((status, usage)));
            return;
        }
    });
    Ok(Group { process_group, reaped })
}

fn duration_of(time: libc::timeval) -> Duration {
    Duration::from_secs(time.tv_sec as u64) + Duration::from_micros(time.tv_usec as u64)
}

impl Tree for Group {
    fn usage(&self) -> Result<(Duration, u64), String> {
        read_group(self.process_group).map(|(processor, memory, _)| (processor, memory))
    }

    fn stop(&self) -> Result<bool, String> {
        if unsafe { libc::killpg(self.process_group, libc::SIGTERM) } != 0 {
            return Err(format!("signalling group {}: {}", self.process_group, std::io::Error::last_os_error()));
        }
        Ok(true)
    }

    fn end(&mut self) -> Result<Ending, String> {
        if unsafe { libc::killpg(self.process_group, libc::SIGKILL) } != 0 {
            let error = std::io::Error::last_os_error();
            if error.raw_os_error() != Some(libc::ESRCH) {
                return Err(format!("killing group {}: {error}", self.process_group));
            }
        }
        let (status, usage) = match self.reaped.recv_timeout(Duration::from_secs(5)) {
            Ok(reaped) => reaped.map_err(|error| format!("waiting for the tree's root: {error}"))?,
            Err(RecvTimeoutError::Timeout) => return Err("the tree's root wasn't reaped within 5 s of its group's kill".into()),
            Err(RecvTimeoutError::Disconnected) => return Err("the reaper ended without the tree's root".into()),
        };
        let exit_code =
            if libc::WIFSIGNALED(status) { 128 + libc::WTERMSIG(status) } else { libc::WEXITSTATUS(status) };
        // ru_maxrss is in KiB on Linux and in bytes on macOS.
        let max_rss = if cfg!(target_os = "macos") { usage.ru_maxrss as u64 } else { usage.ru_maxrss as u64 * 1024 };
        Ok(Ending {
            exit_code,
            processor: duration_of(usage.ru_utime) + duration_of(usage.ru_stime),
            peak_memory: 0,
            reaped_max_rss: Some(max_rss),
        })
    }

    fn remaining(&self) -> Result<usize, String> {
        read_group(self.process_group).map(|(_, _, members)| members)
    }

    fn accounting(&self) -> &'static str {
        "process group, wait4"
    }
}

pub fn ignore_stop_signal() {
    unsafe { libc::signal(libc::SIGTERM, libc::SIG_IGN) };
}

pub fn own_processor_time() -> Duration {
    let mut usage: libc::rusage = unsafe { std::mem::zeroed() };
    unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut usage) };
    duration_of(usage.ru_utime) + duration_of(usage.ru_stime)
}

static INTERRUPTED: AtomicBool = AtomicBool::new(false);

extern "C" fn on_interrupt(_signal: libc::c_int) {
    INTERRUPTED.store(true, Ordering::SeqCst);
}

/// The engine's own interrupt: the probe sends itself SIGINT, and its handler's flag forwards a stop to the tree's group.
pub fn stop_by_own_signal(run: &Group) -> Result<(bool, bool), String> {
    unsafe {
        let mut action: libc::sigaction = std::mem::zeroed();
        action.sa_sigaction = on_interrupt as extern "C" fn(libc::c_int) as libc::sighandler_t;
        libc::sigemptyset(&mut action.sa_mask);
        if libc::sigaction(libc::SIGINT, &action, std::ptr::null_mut()) != 0 {
            return Err(format!("installing the interrupt's handler: {}", std::io::Error::last_os_error()));
        }
        if libc::kill(libc::getpid(), libc::SIGINT) != 0 {
            return Err(format!("interrupting the probe: {}", std::io::Error::last_os_error()));
        }
    }
    let deadline = Instant::now() + Duration::from_secs(2);
    while !INTERRUPTED.load(Ordering::SeqCst) {
        if Instant::now() > deadline {
            return Err("the probe's own interrupt didn't arrive within 2 s".into());
        }
        std::thread::sleep(Duration::from_millis(1));
    }
    let asked = run.stop()?;
    Ok((true, asked))
}

/// Reads the group's processes from /proc, as the engine's C# reader does: each one's own and waited-for children's
/// times from stat, and its resident pages less those shared with files from statm.
#[cfg(target_os = "linux")]
fn read_group(process_group: libc::pid_t) -> Result<(Duration, u64, usize), String> {
    let ticks_per_second = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
    let page_size = unsafe { libc::sysconf(libc::_SC_PAGESIZE) } as u64;
    if ticks_per_second <= 0 {
        return Err("sysconf gives no clock ticks a second".into());
    }
    let mut ticks = 0u64;
    let mut pages = 0u64;
    let mut members = 0;
    for entry in std::fs::read_dir("/proc").map_err(|error| format!("/proc: {error}"))? {
        let entry = entry.map_err(|error| format!("/proc: {error}"))?;
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if !name.starts_with(|first: char| first.is_ascii_digit()) {
            continue;
        }
        let status = match std::fs::read_to_string(format!("/proc/{name}/stat")) {
            Ok(status) => status,
            Err(error) if matches!(error.kind(), std::io::ErrorKind::NotFound | std::io::ErrorKind::PermissionDenied) => continue,
            Err(error) => return Err(format!("/proc/{name}/stat: {error}")),
        };
        let after_name = status.rfind(')').map(|end| &status[end + 2..]).unwrap_or("");
        let fields: Vec<&str> = after_name.split_whitespace().collect();
        let group: libc::pid_t = fields
            .get(2)
            .and_then(|field| field.parse().ok())
            .ok_or_else(|| format!("/proc/{name}/stat gives no process group: {status}"))?;
        if group != process_group || fields.len() < 15 {
            continue;
        }
        members += 1;
        for field in &fields[11..=14] {
            ticks += field.parse::<u64>().map_err(|error| format!("/proc/{name}/stat: {error}"))?;
        }
        if let Ok(memory) = std::fs::read_to_string(format!("/proc/{name}/statm")) {
            let counts: Vec<u64> = memory.split_whitespace().filter_map(|count| count.parse().ok()).collect();
            if counts.len() >= 3 {
                pages += counts[1].saturating_sub(counts[2]);
            }
        }
    }
    let processor = Duration::from_secs_f64(ticks as f64 / ticks_per_second as f64);
    Ok((processor, pages * page_size, members))
}

// Mach's time base, from <mach/mach_time.h>, which libc declares only as deprecated, in favor of the mach2 crate.
#[cfg(target_os = "macos")]
#[repr(C)]
struct MachTimebaseInfo {
    numer: u32,
    denom: u32,
}

#[cfg(target_os = "macos")]
unsafe extern "C" {
    fn mach_timebase_info(info: *mut MachTimebaseInfo) -> libc::c_int;
}

/// Reads the group's processes through libproc: each one's own and waited-for children's times, and its physical
/// footprint, scaled from Mach's time base.
#[cfg(target_os = "macos")]
fn read_group(process_group: libc::pid_t) -> Result<(Duration, u64, usize), String> {
    let mut timebase = MachTimebaseInfo { numer: 0, denom: 0 };
    if unsafe { mach_timebase_info(&mut timebase) } != 0 || timebase.denom == 0 {
        return Err("mach_timebase_info failed".into());
    }
    let mut capacity = 256usize;
    let ids = loop {
        let mut buffer = vec![0 as libc::pid_t; capacity];
        let listed = unsafe {
            libc::proc_listpgrppids(
                process_group,
                buffer.as_mut_ptr().cast(),
                (capacity * std::mem::size_of::<libc::pid_t>()) as libc::c_int,
            )
        };
        if listed < 0 {
            return Err(format!("proc_listpgrppids({process_group}): {}", std::io::Error::last_os_error()));
        }
        if listed as usize >= capacity {
            capacity *= 2;
            continue;
        }
        // The count may be of IDs or of their bytes, so the IDs are those the zeroed buffer holds as far as it reaches.
        buffer.truncate(listed as usize);
        buffer.retain(|id| *id != 0);
        break buffer;
    };
    let mut ticks = 0u64;
    let mut memory = 0u64;
    let mut members = 0;
    for id in ids {
        let mut usage: libc::rusage_info_v1 = unsafe { std::mem::zeroed() };
        let result = unsafe {
            libc::proc_pid_rusage(id, libc::RUSAGE_INFO_V1, (&mut usage as *mut libc::rusage_info_v1).cast())
        };
        if result != 0 {
            let error = std::io::Error::last_os_error();
            if error.raw_os_error() == Some(libc::ESRCH) {
                continue;
            }
            return Err(format!("proc_pid_rusage({id}): {error}"));
        }
        members += 1;
        ticks += usage.ri_user_time + usage.ri_system_time + usage.ri_child_user_time + usage.ri_child_system_time;
        memory += usage.ri_phys_footprint;
    }
    let nanoseconds = ticks as f64 * f64::from(timebase.numer) / f64::from(timebase.denom);
    Ok((Duration::from_nanos(nanoseconds as u64), memory, members))
}
