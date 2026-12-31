//! Runs the installed `spur3` for integration tests.

use super::TempDir;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

/// The repository's `stdlib/` root directory.
pub fn stdlib_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../stdlib")
}

/// Runs `spur3` with `--stdlib=<repo>/stdlib` and optional piped `stdin`.
///
/// The VM has no hosted library, so `run FILE FUNCTION` runs native code that prints
/// `FUNCTION([]) = value`.
pub fn run_spur(bin: &Path, args: &[&str], stdin: Option<&[u8]>) -> (Output, String) {
    match *args {
        ["run", app, function] => run_hosted(bin, Path::new(app), function, stdin),
        ["test", ref rest @ ..] => finish(spur3(bin, &["test", "--native"]).args(rest), stdin),
        _ => finish(&mut spur3(bin, args), stdin),
    }
}

/// Runs `function` as a native test. Such a test has no stdin and cannot choose the exit status,
/// so a case that needs either becomes a program.
fn run_hosted(bin: &Path, app: &Path, function: &str, stdin: Option<&[u8]>) -> (Output, String) {
    let source = std::fs::read_to_string(app).expect("read the program");
    let hosted = app.with_file_name("hosted.spur");
    let print = format!("printText(\"{function}([]) = \" + stdlib::text::formatInt64({function}()))");
    let is_program = stdin.is_some() || source.contains("stdlib::os::exit(");
    let added = if is_program {
        format!("function hostedMain() returns Int effects [alloc, io]\ndo\n  {print}\n  return 0\nend\n")
    } else {
        format!("test \"hosted case\" effects [alloc, io]\ndo\n  {print}\nend\n")
    };
    std::fs::write(&hosted, format!("{source}\n{added}")).expect("write the hosted case");
    if !is_program {
        return finish(spur3(bin, &["test", "--native", "--filter", "hosted case"]).arg(hosted), None);
    }
    let program = app.with_extension("bin");
    let mut build = spur3(bin, &["build", "--entry", "hostedMain"]);
    build.arg("--cache-dir").arg(app.with_extension("cache")).arg("-o").arg(&program).arg(hosted);
    let (out, text) = finish(&mut build, None);
    if out.status.success() { finish(&mut Command::new(program), stdin) } else { (out, text) }
}

/// `spur3` with this tree's standard library and C runtime.
fn spur3(bin: &Path, args: &[&str]) -> Command {
    let mut command = Command::new(bin);
    command
        .args(args)
        .arg(format!("--stdlib={}", stdlib_root().display()))
        .env("SPUR_RUNTIME", Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap_or_else(|| Path::new("..")));
    command
}

fn finish(command: &mut Command, stdin: Option<&[u8]>) -> (Output, String) {
    command.stdout(Stdio::piped()).stderr(Stdio::piped());
    if stdin.is_some() {
        command.stdin(Stdio::piped());
    }
    let mut child = command.spawn().expect("spawn spur3");
    if let Some(bytes) = stdin
        && let Some(mut pipe) = child.stdin.take()
    {
        pipe.write_all(bytes).expect("write stdin");
    }
    let out = child.wait_with_output().expect("wait for spur3");
    let text = format!(
        "{}{}",
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr),
    );
    (out, text)
}

/// Locates `$SPUR3_BIN`, else `spur3` on `PATH` or in `~/.local/bin`. Skips if there is none, or if
/// the installed one cannot link the hosted library that `build_archive.sh` builds.
pub fn spur_bin(label: &str, probe: Option<(&str, &str)>) -> Option<PathBuf> {
    if let Some(bin) = std::env::var_os("SPUR3_BIN").filter(|bin| !bin.is_empty()) {
        return Some(PathBuf::from(bin));
    }
    let path = std::env::var_os("PATH").unwrap_or_default();
    let installed = std::env::home_dir().map(|home| home.join(".local/bin"));
    let Some(bin) = std::env::split_paths(&path)
        .chain(installed)
        .map(|folder| folder.join("spur3"))
        .find(|file| file.is_file())
    else {
        eprintln!("{label}: no `spur3` on PATH or in ~/.local/bin (set SPUR3_BIN); skipping");
        return None;
    };
    if let Some((function, source)) = probe {
        let (_dir, app) = TempDir::with_app("probe", source);
        let (_, text) = run_spur(&bin, &["run", &app.to_string_lossy(), function], None);
        if text.contains("hosted modules need") {
            eprintln!("{label}: run build_archive.sh first; skipping");
            return None;
        }
    }
    Some(bin)
}
