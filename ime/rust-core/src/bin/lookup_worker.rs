//! Project-local verification interface. Never packaged in the input method.
use array30_core::lookup::Lookup;
use std::io::{self, BufRead, Write};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args()
        .nth(1)
        .ok_or("expected resource directory")?;
    let lookup = Lookup::load(path, true)?;
    let mut output = io::BufWriter::new(io::stdout().lock());
    for line in io::stdin().lock().lines() {
        let line = line?;
        let (mode, text) = line.split_once('\t').ok_or("expected mode and query")?;
        let result = match mode {
            "0" => lookup.detail(text),
            "1" => Ok(lookup.hint(text)),
            "2" => lookup.phonetic(text, false),
            "3" => lookup.phonetic(text, true),
            "4" => lookup.readings(text),
            _ => return Err("invalid mode".into()),
        };
        match result {
            Ok(value) => {
                for byte in value.bytes() {
                    write!(output, "{byte:02x}")?;
                }
                writeln!(output)?;
            }
            Err(_) => writeln!(output, "ERROR")?,
        }
    }
    Ok(())
}
