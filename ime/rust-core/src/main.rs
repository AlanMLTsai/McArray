//! Standalone lookup and measurement worker. No macOS input-method integration.
#![forbid(unsafe_code)]
use array30_core::{Mode, OwnedCandidates, Table};
use std::{
    env,
    io::{self, BufRead, Write},
    time::Instant,
};

fn mode(s: &str) -> Result<Mode, String> {
    match s {
        "exact" => Ok(Mode::Exact),
        "wildcard" => Ok(Mode::Wildcard),
        _ => Err("expected exact or wildcard".into()),
    }
}
fn number(s: &str) -> Result<usize, String> {
    s.parse().map_err(|_| "invalid integer".into())
}
fn load(paths: &[String]) -> Result<Vec<Table>, String> {
    paths
        .iter()
        .map(|p| Table::load(p).map_err(|e| format!("{p}: {e}")))
        .collect()
}
fn hex(s: &str, out: &mut impl Write) -> io::Result<()> {
    const DIGITS: &[u8] = b"0123456789abcdef";
    for b in s.bytes() {
        out.write_all(&[DIGITS[(b >> 4) as usize], DIGITS[(b & 15) as usize]])?;
    }
    Ok(())
}
fn pairs(values: &OwnedCandidates, out: &mut impl Write) -> io::Result<()> {
    write!(out, "{}", values.len())?;
    for (k, v) in values.iter() {
        out.write_all(b"\t")?;
        hex(k, out)?;
        out.write_all(b":")?;
        hex(v, out)?;
    }
    writeln!(out)
}
fn consume(values: &OwnedCandidates) -> u64 {
    std::hint::black_box(values);
    values.iter().fold(values.len() as u64, |sum, (k, v)| {
        sum.wrapping_add((k.len() * 3 + v.len() * 7) as u64)
            .wrapping_add(u64::from(v.as_bytes().first().copied().unwrap_or(0)))
    })
}
fn execute(
    fields: &[&str],
    paths: &[String],
    tables: &mut Vec<Table>,
    out: &mut impl Write,
) -> Result<(), String> {
    let write_error = |e: io::Error| e.to_string();
    match fields {
        ["load"] => {
            let start = Instant::now();
            *tables = load(paths)?;
            let ns = start.elapsed().as_nanos();
            writeln!(
                out,
                "{{\"load_ns\":{ns},\"rows\":{:?}}}",
                tables.iter().map(Table::len).collect::<Vec<_>>()
            )
            .map_err(write_error)?;
        }
        ["query", index, kind, key] => {
            let table = tables
                .get(number(index)?)
                .ok_or("table index out of range")?;
            let result = table
                .query_owned(key, mode(kind)?)
                .map_err(|e| e.to_string())?;
            pairs(&result, out).map_err(write_error)?;
        }
        ["bench", index, kind, key, samples, warmup]
        | ["batch", index, kind, key, samples, warmup] => {
            let table = tables
                .get(number(index)?)
                .ok_or("table index out of range")?;
            let (kind, count, warmup) = (mode(kind)?, number(samples)?, number(warmup)?);
            if count == 0 || count > 20_000_000 || warmup > 100_000 {
                return Err("iteration count out of range".into());
            }
            let mut checksum = 0u64;
            for _ in 0..warmup {
                checksum = checksum.wrapping_add(consume(
                    &table.query_owned(key, kind).map_err(|e| e.to_string())?,
                ));
            }
            let mut times = if fields[0] == "bench" {
                Vec::with_capacity(count)
            } else {
                Vec::new()
            };
            let start = Instant::now();
            for _ in 0..count {
                if fields[0] == "bench" {
                    let query_start = Instant::now();
                    let values = table.query_owned(key, kind).map_err(|e| e.to_string())?;
                    times.push(query_start.elapsed().as_nanos());
                    checksum = checksum.wrapping_add(consume(&values));
                } else {
                    checksum = checksum.wrapping_add(consume(
                        &table.query_owned(key, kind).map_err(|e| e.to_string())?,
                    ));
                }
            }
            let ns = start.elapsed().as_nanos();
            writeln!(out, "{{\"wall_ns\":{ns},\"checksum\":{checksum},\"iterations\":{count},\"times_ns\":{times:?}}}").map_err(write_error)?;
        }
        ["cycle", count] => {
            let count = number(count)?;
            if count == 0 || count > 10_000 {
                return Err("cycle count out of range".into());
            }
            tables.clear();
            let start = Instant::now();
            let mut checksum = 0usize;
            for _ in 0..count {
                let current = load(paths)?;
                checksum += current.iter().map(Table::len).sum::<usize>();
            }
            writeln!(
                out,
                "{{\"wall_ns\":{},\"cycles\":{count},\"checksum\":{checksum}}}",
                start.elapsed().as_nanos()
            )
            .map_err(write_error)?;
        }
        _ => return Err("invalid command".into()),
    }
    Ok(())
}
fn run() -> Result<(), String> {
    let args: Vec<String> = env::args().skip(1).collect();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());
    if let [command, path, kind, key] = args.as_slice()
        && command == "lookup"
    {
        let table = Table::load(path).map_err(|e| e.to_string())?;
        pairs(
            &table
                .query_owned(key, mode(kind)?)
                .map_err(|e| e.to_string())?,
            &mut out,
        )
        .map_err(|e| e.to_string())?;
        return out.flush().map_err(|e| e.to_string());
    }
    if args.first().map(String::as_str) != Some("serve") || args.len() < 2 {
        return Err(
            "usage: array30-query lookup TABLE exact|wildcard KEY; or serve TABLE...".into(),
        );
    }
    writeln!(out, "{{\"ready\":true}}").map_err(|e| e.to_string())?;
    out.flush().map_err(|e| e.to_string())?;
    let mut tables = Vec::new();
    for line in io::stdin().lock().lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line == "quit" {
            break;
        }
        if let Err(error) = execute(
            &line.split('\t').collect::<Vec<_>>(),
            &args[1..],
            &mut tables,
            &mut out,
        ) {
            writeln!(out, "ERR\t{error}").map_err(|e| e.to_string())?;
        }
        out.flush().map_err(|e| e.to_string())?;
    }
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(2);
    }
}
