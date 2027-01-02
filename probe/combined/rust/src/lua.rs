use mlua::{Function, Lua, LuaOptions, StdLib, Table};
use std::time::Instant;

/// The rules file's script, one line, as the comparison gives it.
const SUMMARIZE_SOURCE: &str = concat!(
    "function summarize(input) local total = 0 for _, value in ipairs(input.values) do total = total + value end ",
    "return { total = total, label = input.name .. \":\" .. #input.values } end"
);

/// Starts a Lua state with B2's restricted libraries, loads summarize, calls it with a table the host builds and reads
/// the result table back.
pub fn run() -> Result<(), String> {
    let started = Instant::now();
    let lua = restricted().map_err(|error| format!("starting the state: {error}"))?;
    lua.load(SUMMARIZE_SOURCE).set_name("=summarize").exec().map_err(|error| format!("loading summarize: {error}"))?;
    let summarize: Function = lua.globals().get("summarize").map_err(|error| format!("reading summarize: {error}"))?;

    let input = lua.create_table().map_err(|error| format!("building the input: {error}"))?;
    input.set("name", "example").map_err(|error| format!("building the input: {error}"))?;
    input.set("values", lua.create_sequence_from([1_i64, 2, 3]).map_err(|error| format!("building the input: {error}"))?)
        .map_err(|error| format!("building the input: {error}"))?;

    let result: Table = summarize.call(input).map_err(|error| format!("calling summarize: {error}"))?;
    let total: i64 = result.get("total").map_err(|error| format!("the result's total: {error}"))?;
    let label: String = result.get("label").map_err(|error| format!("the result's label: {error}"))?;
    let elapsed = started.elapsed();
    println!("lua: total {total}, label {label}");
    eprintln!("work {:.1} ms", elapsed.as_secs_f64() * 1000.0);
    Ok(())
}

/// A state with only base, string, table, math and utf8, and dofile and loadfile removed, as B2's probe makes it. The
/// package library isn't loaded, so scripts have no require.
fn restricted() -> mlua::Result<Lua> {
    let lua = Lua::new_with(StdLib::STRING | StdLib::TABLE | StdLib::MATH | StdLib::UTF8, LuaOptions::default())?;
    let globals = lua.globals();
    globals.raw_remove("dofile")?;
    globals.raw_remove("loadfile")?;
    Ok(lua)
}
