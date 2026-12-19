use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

pub fn is_valid_wow_exe(path: &Path) -> bool {
    path.is_file()
        && path.file_name().map(|n| n.to_string_lossy().eq_ignore_ascii_case("wow.exe")).unwrap_or(false)
}

/// Writes `WTF/realmlist.wtf` and a copy in each `Data/<locale>/` folder.
pub fn write_realmlist(wow_folder: &Path, address: &str) -> std::io::Result<()> {
    let line = format!("set realmlist {address}\n");
    let wtf = wow_folder.join("WTF");
    fs::create_dir_all(&wtf)?;
    fs::write(wtf.join("realmlist.wtf"), &line)?;
    if let Ok(entries) = fs::read_dir(wow_folder.join("Data")) {
        for entry in entries.flatten() {
            if entry.path().is_dir() {
                let _ = fs::write(entry.path().join("realmlist.wtf"), &line);
            }
        }
    }
    Ok(())
}

/// A Wine build the launcher can run the client with.
#[cfg(not(windows))]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Engine {
    pub name: &'static str,
    pub bin: PathBuf,
}

#[cfg(not(windows))]
pub const NO_WINE_MESSAGE: &str = "Crosswire was not found. Get it at casitasoftware.com/crosswire, open it once, then click Play again.";

/// Known Wine locations, best first. CrossOver is left out: its `wine` script wants a
/// CrossOver bottle and ignores the launcher's own prefix.
#[cfg(not(windows))]
fn engine_candidates(home: &Path) -> Vec<Engine> {
    let app = |name: &'static str, rel: &str| Engine { name, bin: PathBuf::from(rel) };
    // Crosswire first: an engine it downloaded or updated wins over the bundled one.
    let mut v = vec![Engine { name: "Crosswire", bin: home.join("Library/Application Support/app.Crosswire.Crosswire/Engine/bin/Crosswire64") }];
    for dir in ["/Applications", &home.join("Applications").display().to_string()] {
        v.push(Engine { name: "Crosswire", bin: PathBuf::from(format!("{dir}/Crosswire.app/Contents/Resources/Engine/bin/Crosswire64")) });
    }
    v.extend([
        app("Wine (Homebrew)", "/opt/homebrew/bin/wine"),
        app("Wine (Homebrew)", "/opt/homebrew/bin/wine64"),
        app("Wine (Homebrew)", "/usr/local/bin/wine"),
        app("Wine (Homebrew)", "/usr/local/bin/wine64"),
    ]);
    for dir in ["/Applications", &home.join("Applications").display().to_string()] {
        for bundle in ["Wine Stable", "Wine Staging", "Wine Devel"] {
            v.push(Engine { name: "Wine (app)", bin: PathBuf::from(format!("{dir}/{bundle}.app/Contents/Resources/wine/bin/wine")) });
        }
    }
    // Whisky keeps its Wine build in the user's library.
    v.push(Engine { name: "Whisky", bin: home.join("Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine/bin/wine64") });
    v
}

#[cfg(not(windows))]
fn pick_engine(candidates: Vec<Engine>, exists: impl Fn(&Path) -> bool) -> Option<Engine> {
    candidates.into_iter().find(|e| exists(&e.bin))
}

/// Looks for an installed Wine or a wrapper that carries its own Wine. CrossOver is never picked.
#[cfg(not(windows))]
pub fn find_wine() -> Option<Engine> {
    let home = dirs::home_dir().unwrap_or_default();
    let mut found = pick_engine(engine_candidates(&home), |p| p.is_file());
    if found.is_none() {
        // Sikarugir wrappers each carry an engine inside the wrapper app.
        for dir in [PathBuf::from("/Applications/Sikarugir"), home.join("Applications/Sikarugir")] {
            let Ok(entries) = fs::read_dir(dir) else { continue };
            for entry in entries.flatten() {
                let bin = entry.path().join("Contents/SharedSupport/wine/bin/wine64");
                if bin.is_file() {
                    return Some(Engine { name: "Sikarugir", bin });
                }
            }
        }
    }
    found.take()
}

/// The launcher's own prefix, so it never touches `~/.wine` or another app's bottle.
#[cfg(not(windows))]
pub fn prefix_dir() -> PathBuf {
    dirs::config_dir().unwrap_or_else(|| PathBuf::from(".")).join("AzerothCore").join("prefix")
}

#[cfg(not(windows))]
pub fn prefix_ready() -> bool {
    let dir = prefix_dir();
    dir.join("system.reg").is_file() && dir.join("user.reg").is_file()
}

/// Windows needs no prefix.
#[cfg(windows)]
pub fn prefix_ready() -> bool {
    true
}

/// Wine environment shared by prefix setup and the game. Wine Mono and Gecko are
/// off because the client needs neither and their download prompt blocks setup.
#[cfg(not(windows))]
fn wine_command(engine: &Engine) -> Command {
    let mut c = Command::new(&engine.bin);
    c.env("WINEPREFIX", prefix_dir())
        .env("WINEDLLOVERRIDES", "mscoree,mshtml=")
        .env("WINEDEBUG", "-all");
    c
}

/// Quotes a path for a POSIX shell, so a command shown to the user can be pasted as is.
#[cfg(not(windows))]
fn shell_quote(path: &Path) -> String {
    format!("'{}'", path.display().to_string().replace('\'', r"'\''"))
}

/// Creates the prefix with `wineboot`. The first run takes 20 to 60 seconds.
#[cfg(not(windows))]
pub fn setup_prefix(engine: &Engine) -> Result<(), String> {
    use std::time::{Duration, Instant};
    let dir = prefix_dir();
    fs::create_dir_all(&dir).map_err(|e| format!("Could not create the Wine prefix at {}: {e}", dir.display()))?;
    let mut child = wine_command(engine)
        .args(["wineboot", "--init"])
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn()
        .map_err(|e| format!("Could not start {}: {e}", engine.name))?;
    let start = Instant::now();
    let exit = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) if start.elapsed() > Duration::from_secs(180) => {
                let _ = child.kill();
                return Err("Wine took longer than 3 minutes to set up its prefix. Quit Wine and try again.".into());
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(250)),
            Err(e) => return Err(format!("Wine setup failed: {e}")),
        }
    };
    // wineboot can exit before wineserver has written the registry, so wait for it.
    let wait = Instant::now();
    while !prefix_ready() && wait.elapsed() < Duration::from_secs(60) {
        std::thread::sleep(Duration::from_millis(250));
    }
    if prefix_ready() {
        return Ok(());
    }
    // Remove a half-written prefix so the next launch runs setup again.
    let _ = fs::remove_dir_all(&dir);
    Err(format!(
        "{} exited with {exit} and did not create a complete prefix at {}. Run `WINEPREFIX={} {} wineboot --init` in Terminal to see why.",
        engine.name,
        dir.display(),
        shell_quote(&dir),
        shell_quote(&engine.bin)
    ))
}

/// Sets wined3d to its Vulkan renderer (MoltenVK). With the default OpenGL renderer the
/// 32-bit client crashes at startup on macOS (access violation, "ERROR #132"), and its own
/// `-opengl` flag fails with "unable to start up 3D acceleration". Safe to repeat.
#[cfg(not(windows))]
fn set_renderer(engine: &Engine) -> Result<(), String> {
    let out = wine_command(engine)
        .args(["reg", "add", r"HKCU\Software\Wine\Direct3D", "/v", "renderer", "/t", "REG_SZ", "/d", "vulkan", "/f"])
        .output()
        .map_err(|e| format!("Could not start {}: {e}", engine.name))?;
    if out.status.success() {
        return Ok(());
    }
    let detail = String::from_utf8_lossy(&out.stderr);
    let detail = detail.trim();
    Err(format!(
        "{} could not set its graphics renderer in {}. {}",
        engine.name,
        prefix_dir().display(),
        if detail.is_empty() { "It gave no error message." } else { detail }
    ))
}

pub fn launch(wow_path: &str, realm_address: &str) -> Result<(), String> {
    let exe = PathBuf::from(wow_path);
    if !is_valid_wow_exe(&exe) {
        return Err("That isn't a 3.3.5a Wow.exe.".into());
    }
    let folder = exe.parent().unwrap_or(Path::new(".")).to_path_buf();
    if !realm_address.is_empty() {
        write_realmlist(&folder, realm_address).map_err(|e| format!("Could not write realmlist: {e}"))?;
    }

    #[cfg(windows)]
    let mut cmd = Command::new(&exe);
    #[cfg(not(windows))]
    let mut cmd = {
        let engine = find_wine().ok_or(NO_WINE_MESSAGE)?;
        if !prefix_ready() {
            setup_prefix(&engine)?;
        }
        set_renderer(&engine)?;
        let mut c = wine_command(&engine);
        c.arg(exe.file_name().unwrap());
        c
    };
    cmd.current_dir(&folder).spawn().map(|_| ()).map_err(|e| format!("Failed to launch WoW: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_realmlist_everywhere() {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join("Data/enUS")).unwrap();
        write_realmlist(dir.path(), "logon.example.com").unwrap();
        let main = fs::read_to_string(dir.path().join("WTF/realmlist.wtf")).unwrap();
        let locale = fs::read_to_string(dir.path().join("Data/enUS/realmlist.wtf")).unwrap();
        assert_eq!(main, "set realmlist logon.example.com\n");
        assert_eq!(locale, main);
    }

    #[test]
    fn validates_wow_exe() {
        let dir = tempfile::tempdir().unwrap();
        let good = dir.path().join("WOW.EXE");
        let bad = dir.path().join("Other.exe");
        fs::write(&good, b"").unwrap();
        fs::write(&bad, b"").unwrap();
        assert!(is_valid_wow_exe(&good));
        assert!(!is_valid_wow_exe(&bad));
        assert!(!is_valid_wow_exe(dir.path()));
        assert!(!is_valid_wow_exe(&dir.path().join("missing.exe")));
    }

    #[cfg(not(windows))]
    #[test]
    fn quotes_paths_for_the_shell() {
        // No shell is spawned here: a child process can briefly hold another test's
        // listener open and make the realm reachability test fail.
        let path = Path::new("/Apps/Wrath $Edition's.app/wine64");
        assert_eq!(shell_quote(path), r"'/Apps/Wrath $Edition'\''s.app/wine64'");
    }

    #[cfg(not(windows))]
    #[test]
    fn picks_first_existing_engine() {
        let home = Path::new("/Users/x");
        let have = |p: &Path| p == Path::new("/Applications/Wine Staging.app/Contents/Resources/wine/bin/wine") || p == Path::new("/Applications/Wine Stable.app/Contents/Resources/wine/bin/wine");
        let e = pick_engine(engine_candidates(home), have).unwrap();
        assert_eq!(e.name, "Wine (app)");
        let only_cx = |p: &Path| p.to_string_lossy().contains("CrossOver.app");
        assert!(pick_engine(engine_candidates(home), only_cx).is_none());
        assert!(pick_engine(engine_candidates(home), |_| false).is_none());
    }
}
