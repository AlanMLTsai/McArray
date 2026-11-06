//! Standalone state-machine trace/measurement worker; synthetic input only.
#![forbid(unsafe_code)]
use array30_core::engine::{Context, Data, Key, Settings};
use std::{
    env, fs,
    io::{self, BufRead, Write},
    time::{Duration, Instant},
};

fn number(s: &str) -> Result<usize, String> {
    s.parse().map_err(|_| "invalid integer".to_owned())
}
fn boolean(s: &str) -> Result<bool, String> {
    match s {
        "0" => Ok(false),
        "1" => Ok(true),
        _ => Err("invalid boolean".into()),
    }
}
fn hex(s: &str) -> String {
    const D: &[u8] = b"0123456789abcdef";
    let mut out = String::with_capacity(s.len() * 2);
    for b in s.bytes() {
        out.push(char::from(D[(b >> 4) as usize]));
        out.push(char::from(D[(b & 15) as usize]));
    }
    out
}
fn unhex(s: &str) -> Result<String, String> {
    if !s.len().is_multiple_of(2) {
        return Err("invalid hex length".into());
    }
    let bytes: Result<Vec<_>, _> = s
        .as_bytes()
        .as_chunks::<2>()
        .0
        .iter()
        .map(|b| {
            let a = (b[0] as char).to_digit(16).ok_or("invalid hex")?;
            let c = (b[1] as char).to_digit(16).ok_or("invalid hex")?;
            Ok::<u8, &str>((a * 16 + c) as u8)
        })
        .collect();
    String::from_utf8(bytes.map_err(str::to_owned)?).map_err(|e| e.to_string())
}
#[derive(Clone)]
enum Action {
    Key(Key),
    Config(Settings),
    Clear,
    Context(usize),
}
fn action(fields: &[&str]) -> Result<Action, String> {
    match fields {
        ["key", code, flags] => {
            let code = number(code)?;
            let flags = number(flags)?;
            if code > 127 || flags > 31 {
                return Err("key/flags out of range".into());
            }
            let mut key = Key::new(code as u8).map_err(|e| e.to_string())?;
            key.shift = flags & 1 != 0;
            key.caps = flags & 2 != 0;
            key.control = flags & 4 != 0;
            key.alt = flags & 8 != 0;
            key.num = flags & 16 != 0;
            Ok(Action::Key(key))
        }
        ["config", hint, force] => Ok(Action::Config(Settings {
            special_hint: boolean(hint)?,
            force_special: boolean(force)?,
        })),
        ["start"] | ["stop"] | ["clear"] => Ok(Action::Clear),
        ["context", index] => {
            let index = number(index)?;
            if index >= 8 {
                return Err("context out of range".into());
            }
            Ok(Action::Context(index))
        }
        _ => Err("invalid action".into()),
    }
}
struct Machine {
    data: Data,
    settings: Settings,
    contexts: Vec<Context>,
    current: usize,
}
impl Machine {
    fn new(data: Data) -> Self {
        Self {
            data,
            settings: Settings::default(),
            contexts: vec![Context::new()],
            current: 0,
        }
    }
    fn reset(&mut self, settings: Settings) {
        self.settings = settings;
        self.current = 0;
        for context in &mut self.contexts {
            context.reset();
        }
    }
    fn apply(&mut self, action: &Action) -> Result<i64, String> {
        match action {
            Action::Key(key) => self.contexts[self.current]
                .handle_key(&self.data, &mut self.settings, *key)
                .map(i64::from)
                .map_err(|e| e.to_string()),
            Action::Config(settings) => {
                self.settings = *settings;
                Ok(-1)
            }
            Action::Clear => {
                self.contexts[self.current].clear_state();
                Ok(-1)
            }
            Action::Context(index) => {
                while self.contexts.len() <= *index {
                    self.contexts.push(Context::new());
                }
                self.current = *index;
                Ok(-1)
            }
        }
    }
    fn numbers(&self, handled: i64) -> [i64; 8] {
        let context = &self.contexts[self.current];
        let v = &context.view;
        [
            handled,
            i64::from(context.is_composing()),
            i64::from(v.visible),
            v.beeps as i64,
            v.sends as i64,
            v.notices as i64,
            i64::from(self.settings.special_hint),
            i64::from(self.settings.force_special),
        ]
    }
    fn strings(&self) -> [&str; 4] {
        let v = &self.contexts[self.current].view;
        [&v.pending, &v.committed, &v.candidates, &v.notification]
    }
    fn trace(&self, handled: i64) -> String {
        let mut s = "S".to_owned();
        for n in self.numbers(handled) {
            s.push('\t');
            s.push_str(&n.to_string());
        }
        for v in self.strings() {
            s.push('\t');
            s.push_str(&hex(v));
        }
        s
    }
}
struct Expected {
    numbers: [i64; 8],
    strings: [String; 4],
}
impl Expected {
    fn parse(fields: &[&str]) -> Result<Self, String> {
        if fields.len() != 13 || fields[0] != "S" {
            return Err("invalid expected state".into());
        }
        let mut numbers = [0i64; 8];
        for (i, s) in fields[1..9].iter().enumerate() {
            numbers[i] = s.parse().map_err(|_| "invalid state number")?;
        }
        let mut strings: [String; 4] = std::array::from_fn(|_| String::new());
        for (i, s) in fields[9..].iter().enumerate() {
            strings[i] = unhex(s)?;
        }
        Ok(Self { numbers, strings })
    }
    fn check(&self, m: &Machine, handled: i64) -> bool {
        self.numbers == m.numbers(handled)
            && self.strings.iter().zip(m.strings()).all(|(a, b)| a == b)
    }
}
struct Case {
    id: String,
    settings: Settings,
    actions: Vec<Action>,
    expected: Vec<Expected>,
}
fn cases(path: &str) -> Result<Vec<Case>, String> {
    let mut result: Vec<Case> = Vec::new();
    let text = fs::read_to_string(path).map_err(|e| e.to_string())?;
    for line in text.lines() {
        let fields: Vec<_> = line.split('\t').collect();
        match fields.first().copied() {
            Some("case") if fields.len() == 4 => result.push(Case {
                id: fields[1].to_owned(),
                settings: Settings {
                    special_hint: boolean(fields[2])?,
                    force_special: boolean(fields[3])?,
                },
                actions: Vec::new(),
                expected: Vec::new(),
            }),
            Some("event") => result
                .last_mut()
                .ok_or("event before case")?
                .actions
                .push(action(&fields[1..])?),
            Some("S") => result
                .last_mut()
                .ok_or("state before case")?
                .expected
                .push(Expected::parse(&fields)?),
            _ => return Err("invalid suite line".into()),
        }
    }
    if result.is_empty()
        || result
            .iter()
            .any(|c| c.actions.is_empty() || c.actions.len() != c.expected.len())
    {
        return Err("empty or unmatched suite".into());
    }
    Ok(result)
}
fn replay(m: &mut Machine, c: &Case, verify_steps: bool) -> Result<u64, String> {
    m.reset(c.settings);
    let mut checksum = 0u64;
    let mut last = -1;
    for (i, a) in c.actions.iter().enumerate() {
        last = m.apply(a)?;
        checksum = checksum.wrapping_add((last + 2) as u64);
        if verify_steps && !c.expected[i].check(m, last) {
            return Err(format!("{} step {i}: {}", c.id, m.trace(last)));
        }
    }
    if !c.expected.last().expect("case has steps").check(m, last) {
        return Err(format!("{} final state mismatch", c.id));
    }
    for text in m.strings() {
        checksum = checksum.wrapping_add(text.len() as u64);
    }
    Ok(checksum)
}
fn command(
    fields: &[&str],
    path: &str,
    m: &mut Option<Machine>,
    suite: &[Case],
    out: &mut impl Write,
) -> Result<(), String> {
    let ioerr = |e: io::Error| e.to_string();
    if fields == ["load"] {
        let start = Instant::now();
        let data = Data::load(path).map_err(|e| e.to_string())?;
        let ns = start.elapsed().as_nanos();
        let rows = data.row_counts();
        *m = Some(Machine::new(data));
        writeln!(out, "{{\"load_ns\":{ns},\"rows\":{rows:?}}}").map_err(ioerr)?;
        return Ok(());
    }
    let m = m.as_mut().ok_or("load data first")?;
    match fields {
        ["reset", hint, force] => {
            m.reset(Settings {
                special_hint: boolean(hint)?,
                force_special: boolean(force)?,
            });
            writeln!(out, "{}", m.trace(-1)).map_err(ioerr)?;
        }
        ["fresh", hint, force] => {
            m.contexts = vec![Context::new()];
            m.reset(Settings {
                special_hint: boolean(hint)?,
                force_special: boolean(force)?,
            });
            writeln!(out, "{}", m.trace(-1)).map_err(ioerr)?;
        }
        ["bench", index, count] | ["batch", index, count] => {
            let case = suite.get(number(index)?).ok_or("case out of range")?;
            let count = number(count)?;
            if count == 0 || count > 20_000_000 {
                return Err("iteration count out of range".into());
            }
            for _ in 0..100 {
                replay(m, case, true)?;
            }
            let mut times = if fields[0] == "bench" {
                vec![Vec::with_capacity(count); case.actions.len()]
            } else {
                Vec::new()
            };
            let start = Instant::now();
            let mut checksum = 0u64;
            for _ in 0..count {
                if fields[0] == "batch" {
                    checksum = checksum.wrapping_add(replay(m, case, false)?);
                } else {
                    m.reset(case.settings);
                    for (i, a) in case.actions.iter().enumerate() {
                        let t = Instant::now();
                        let handled = m.apply(a)?;
                        times[i].push(t.elapsed().as_nanos());
                        if !case.expected[i].check(m, handled) {
                            return Err(format!("{} step {i} mismatch", case.id));
                        }
                        checksum = checksum.wrapping_add((handled + 2) as u64);
                    }
                }
            }
            writeln!(out,"{{\"wall_ns\":{},\"checksum\":{checksum},\"iterations\":{count},\"times_ns\":{times:?}}}",start.elapsed().as_nanos()).map_err(ioerr)?;
        }
        ["contexts", count] => {
            let count = number(count)?;
            if count == 0 || count > 10000 || suite.is_empty() {
                return Err("invalid context cycle request".into());
            }
            let mut checksum = 0;
            let start = Instant::now();
            for i in 0..count {
                m.contexts = vec![Context::new()];
                checksum += replay(m, &suite[i % suite.len()], true)?;
            }
            writeln!(
                out,
                "{{\"wall_ns\":{},\"contexts\":{count},\"checksum\":{checksum}}}",
                start.elapsed().as_nanos()
            )
            .map_err(ioerr)?;
        }
        ["data_cycles", count] => {
            let count = number(count)?;
            if count == 0 || count > 1000 {
                return Err("invalid data cycle count".into());
            }
            let start = Instant::now();
            let mut checksum = 0usize;
            for _ in 0..count {
                let data = Data::load(path).map_err(|e| e.to_string())?;
                checksum += data.row_counts().iter().sum::<usize>();
                let mut context = Context::new();
                let mut settings = Settings::default();
                for code in b"h2" {
                    context
                        .handle_key(&data, &mut settings, Key::new(*code).unwrap())
                        .map_err(|e| e.to_string())?;
                }
                if context.view.committed != "病" {
                    return Err("data cycle output mismatch".into());
                }
            }
            writeln!(
                out,
                "{{\"wall_ns\":{},\"cycles\":{count},\"checksum\":{checksum}}}",
                start.elapsed().as_nanos()
            )
            .map_err(ioerr)?;
        }
        ["soak", seconds] => {
            let seconds = number(seconds)?;
            if !(1..=3600).contains(&seconds) || suite.is_empty() {
                return Err("invalid soak request".into());
            }
            let start = Instant::now();
            let mut next = Duration::from_secs(1);
            let (mut count, mut keys, mut contexts, mut checksum) = (0usize, 0usize, 0usize, 0u64);
            while start.elapsed() < Duration::from_secs(seconds as u64) {
                let case = &suite[count % suite.len()];
                if count.is_multiple_of(100) {
                    m.contexts = vec![Context::new()];
                    contexts += 1;
                }
                checksum = checksum.wrapping_add(replay(m, case, true)?);
                count += 1;
                keys += case.actions.len();
                if start.elapsed() >= next {
                    writeln!(out,"{{\"progress\":true,\"elapsed_ns\":{},\"cases\":{count},\"keys\":{keys},\"contexts\":{contexts},\"checksum\":{checksum}}}",start.elapsed().as_nanos()).map_err(ioerr)?;
                    out.flush().map_err(ioerr)?;
                    next = start.elapsed() + Duration::from_secs(1);
                }
            }
            writeln!(out,"{{\"finished\":true,\"elapsed_ns\":{},\"cases\":{count},\"keys\":{keys},\"contexts\":{contexts},\"checksum\":{checksum}}}",start.elapsed().as_nanos()).map_err(ioerr)?;
        }
        _ => {
            let handled = m.apply(&action(fields)?)?;
            writeln!(out, "{}", m.trace(handled)).map_err(ioerr)?;
        }
    }
    Ok(())
}
fn run() -> Result<(), String> {
    let args: Vec<_> = env::args().skip(1).collect();
    if args.len() < 2 || args[0] != "serve" {
        return Err("usage: array30-engine serve TABLE_DIRECTORY [SUITE]".into());
    }
    let suite = if let Some(path) = args.get(2) {
        cases(path)?
    } else {
        Vec::new()
    };
    let mut machine = None;
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());
    writeln!(out, "{{\"ready\":true}}").map_err(|e| e.to_string())?;
    out.flush().map_err(|e| e.to_string())?;
    for line in io::stdin().lock().lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line == "quit" {
            break;
        }
        if let Err(error) = command(
            &line.split('\t').collect::<Vec<_>>(),
            &args[1],
            &mut machine,
            &suite,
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
