//! montaflow-probe is the Rust part of the language comparison's combined executable: one program carrying every
//! infrastructure workload, so the comparison measures what the selected libraries cost together.
//!
//!     --version           the repository's VERSION, built in by build.rs
//!     store <database>    the machine store's transaction, through rusqlite and its bundled SQLite
//!     mcp                 an MCP server on standard input and output, through the official Rust SDK, rmcp
//!     yaml <file>...      each configuration file, through serde-saphyr's granit-parser
//!     lua                 one host call into a Lua function, through mlua and its vendored Lua 5.5
//!     supervise           the supervision probe, which starts itself again in its tree and burn modes

mod lua;
mod mcp;
mod store;
mod supervision;
mod yaml;
mod yaml_shared;

use std::process::ExitCode;

const USAGE: &str = "usage: montaflow-probe --version | store <database> | mcp | yaml <file>... | lua | supervise";

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let Some((mode, rest)) = arguments.split_first() else {
        eprintln!("{USAGE}");
        return ExitCode::from(2);
    };
    match mode.as_str() {
        "--version" => {
            println!("{}", env!("MONTAFLOW_VERSION"));
            ExitCode::SUCCESS
        }
        "store" => match rest {
            [database] => report("store", store::run(database)),
            _ => usage_error("store takes one database path"),
        },
        "mcp" => report("mcp", mcp::run()),
        "yaml" => ExitCode::from(yaml_shared::run(rest, yaml::load) as u8),
        "lua" => report("lua", lua::run()),
        "supervise" | "tree" | "burn" => supervision::main(),
        other => usage_error(&format!("unknown mode {other:?}")),
    }
}

/// Ends a mode: 0 where it succeeded, or its error on standard error and 1.
fn report(mode: &str, outcome: Result<(), String>) -> ExitCode {
    match outcome {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("{mode}: {error}");
            ExitCode::FAILURE
        }
    }
}

fn usage_error(message: &str) -> ExitCode {
    eprintln!("{message}");
    eprintln!("{USAGE}");
    ExitCode::from(2)
}
