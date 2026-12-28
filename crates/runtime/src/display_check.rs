//! Whether a build of the game has a display to draw on, looked at before
//! Godot does.
//!
//! Godot's build for Linux loads the libraries of X11 and of Wayland as it
//! starts, by name, from wherever the system keeps them. Where it finds
//! neither a Wayland compositor nor an X server it can talk to, it prints
//! a few errors of its own and then crashes (4.7.2: a segmentation fault
//! after "Unable to create DisplayServer"). And where one driver was asked
//! for and cannot be had, it takes the other after errors that do not say
//! what to do. That happens on NixOS, whose way of running other systems'
//! programs (nix-ld) comes with some of X11's libraries and not others.
//!
//! [`look`] reads the same things Godot will (the command line, the
//! environment, which libraries load) and says in one line what is missing
//! and what to do; [`check_or_end`] prints it, and ends the program where
//! Godot would have crashed. It looks only at a build (a program whose
//! name begins with POLOT): a Godot that was installed finds its libraries
//! by a path of its own, which nothing here could follow, and the
//! library's own test program draws nothing. `POLOT_DISPLAY_CHECK=off`
//! leaves it out.

use std::path::Path;

/// The libraries Godot's X11 driver cannot do without.
pub const X11_LIBRARIES: [&str; 7] = [
    "libX11.so.6",
    "libXcursor.so.1",
    "libXext.so.6",
    "libXinerama.so.1",
    "libXrandr.so.2",
    "libXrender.so.1",
    "libXi.so.6",
];
/// Those its Wayland driver cannot do without.
pub const WAYLAND_LIBRARIES: [&str; 3] = ["libwayland-client.so.0", "libwayland-cursor.so.0", "libxkbcommon.so.0"];

/// What [`look`] found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Verdict {
    /// Godot will have the display it was asked for, or was asked for
    /// none, or this is no build.
    Fine,
    /// The driver asked for cannot be had and Godot will take the other:
    /// the line to say so with.
    Other(String),
    /// No display at all: the line to end with.
    Nothing(String),
}

/// What the program can see of the system it runs on.
pub struct Seen<'a> {
    /// The command line, the program first.
    pub args: &'a [String],
    /// A variable of the environment, if it is set and not empty.
    pub env: &'a dyn Fn(&str) -> Option<String>,
    /// Whether there is a file (or a socket) at a path.
    pub exists: &'a dyn Fn(&Path) -> bool,
    /// Whether a library of that name loads.
    pub loads: &'a dyn Fn(&str) -> bool,
}

/// Why a driver cannot be had; empty if it can.
fn missing(what: &[String]) -> String {
    what.join(", ")
}

pub fn look(seen: &Seen) -> Verdict {
    let program = seen.args.first().map(String::as_str).unwrap_or("");
    let name = Path::new(program).file_name().and_then(|n| n.to_str()).unwrap_or("").to_lowercase();
    // (POLOT_DISPLAY_CHECK=off: should this ever be wrong about a system,
    // Godot is left to find out for itself.)
    if !name.starts_with("polot.") || (seen.env)("POLOT_DISPLAY_CHECK").as_deref() == Some("off") {
        return Verdict::Fine;
    }
    // (Godot reads its own options up to "--"; what follows is the game's.)
    let own: Vec<&str> = seen.args.iter().skip(1).map(String::as_str).take_while(|a| *a != "--" && *a != "++").collect();
    let mut asked = "";
    for (i, arg) in own.iter().enumerate() {
        match *arg {
            // Nothing is drawn, or Godot says its piece and ends.
            "--headless" | "--help" | "-h" | "/?" | "--version" => return Verdict::Fine,
            "--display-driver" => asked = own.get(i + 1).copied().unwrap_or(""),
            _ => {}
        }
    }
    if !matches!(asked, "" | "x11" | "wayland") {
        // ("headless", or a name Godot will itself refuse.)
        return Verdict::Fine;
    }

    let not_found = |libraries: &[&str]| -> Vec<String> {
        libraries.iter().filter(|l| !(seen.loads)(l)).map(|l| l.to_string()).collect()
    };
    // Wayland: a compositor's socket (as libwayland looks for it) and the
    // libraries.
    let mut wayland = Vec::new();
    if (seen.env)("WAYLAND_SOCKET").is_none() {
        let socket = (seen.env)("WAYLAND_DISPLAY").unwrap_or_else(|| "wayland-0".to_string());
        let at = if socket.starts_with('/') {
            Some(socket.clone())
        } else {
            (seen.env)("XDG_RUNTIME_DIR").map(|dir| format!("{dir}/{socket}"))
        };
        if !at.as_deref().is_some_and(|at| (seen.exists)(Path::new(at))) {
            wayland.push("no Wayland desktop is running".to_string());
        }
    }
    let lost = not_found(&WAYLAND_LIBRARIES);
    if !lost.is_empty() {
        wayland.push(format!("{} not found", missing(&lost)));
    }
    // X11: a server named in DISPLAY and the libraries.
    let mut x11 = Vec::new();
    if (seen.env)("DISPLAY").is_none() {
        x11.push("DISPLAY is not set".to_string());
    }
    let lost_x11 = not_found(&X11_LIBRARIES);
    if !lost_x11.is_empty() {
        x11.push(format!("{} not found", missing(&lost_x11)));
    }

    let nixos = (seen.exists)(Path::new("/etc/NIXOS"));
    // What to do about libraries that are not there.
    let libraries = |lost: &[String]| -> String {
        if lost.is_empty() {
            String::new()
        } else if nixos {
            " On NixOS run it as  nix run github:koziserek/POLOT  or  steam-run ./POLOT.sh , or start ./POLOT.sh where nix is at hand (it fetches them), or add them to programs.nix-ld.libraries.".to_string()
        } else {
            " Install them with your system's packages.".to_string()
        }
    };
    match (wayland.is_empty(), x11.is_empty()) {
        (false, false) => {
            let mut all = lost.clone();
            all.extend(lost_x11.iter().cloned());
            let desktop = if all.is_empty() { " Start it from a desktop; for no picture at all, --headless." } else { "" };
            Verdict::Nothing(format!(
                "POLOT: no display to draw on. Wayland: {}. X11: {}.{}{}",
                wayland.join(", "),
                x11.join(", "),
                libraries(&all),
                desktop
            ))
        }
        (true, false) if asked == "x11" => Verdict::Other(format!(
            "POLOT: X11 was asked for and cannot be had ({}): running on Wayland instead.{}",
            x11.join(", "),
            libraries(&lost_x11)
        )),
        (false, true) if asked == "wayland" => Verdict::Other(format!(
            "POLOT: Wayland was asked for and cannot be had ({}): running on X11 instead.{}",
            wayland.join(", "),
            libraries(&lost)
        )),
        _ => Verdict::Fine,
    }
}

/// Look at this program and this system; say what [`look`] has to say,
/// and end the program (with 1) if there is no display at all. For the
/// moment the library is loaded, before Godot looks for a display itself.
#[cfg(target_os = "linux")]
pub fn check_or_end(args: &[String]) {
    let loads = |name: &str| -> bool {
        let Ok(name) = std::ffi::CString::new(name) else { return false };
        // (Left loaded: Godot loads the same a moment later.)
        !unsafe { libc::dlopen(name.as_ptr(), libc::RTLD_LAZY | libc::RTLD_GLOBAL) }.is_null()
    };
    let seen = Seen {
        args,
        env: &|name| std::env::var(name).ok().filter(|v| !v.is_empty()),
        exists: &|path| path.exists(),
        loads: &loads,
    };
    match look(&seen) {
        Verdict::Fine => {}
        Verdict::Other(said) => eprintln!("{said}"),
        Verdict::Nothing(said) => {
            eprintln!("{said}");
            // Not `exit`: the engine is half made, and its tidying up is
            // what crashes.
            unsafe { libc::_exit(1) }
        }
    }
}

#[cfg(not(target_os = "linux"))]
pub fn check_or_end(_args: &[String]) {}

#[cfg(test)]
mod tests {
    use super::*;

    /// A system with what `env` and `files` name, where every library
    /// loads but those in `lost`.
    fn verdict(args: &[&str], env: &[(&str, &str)], files: &[&str], lost: &[&str]) -> Verdict {
        let args: Vec<String> = args.iter().map(|a| a.to_string()).collect();
        look(&Seen {
            args: &args,
            env: &|name| env.iter().find(|(n, _)| *n == name).map(|(_, v)| v.to_string()),
            exists: &|path| files.iter().any(|f| Path::new(f) == path),
            loads: &|name| !lost.contains(&name),
        })
    }

    const WAYLAND: [(&str, &str); 2] = [("WAYLAND_DISPLAY", "wayland-1"), ("XDG_RUNTIME_DIR", "/run/user/1000")];
    const SOCKET: &str = "/run/user/1000/wayland-1";

    #[test]
    fn a_desktop_with_everything_is_fine() {
        let mut env = WAYLAND.to_vec();
        env.push(("DISPLAY", ":0"));
        assert_eq!(verdict(&["./POLOT.x86_64"], &env, &[SOCKET], &[]), Verdict::Fine);
        assert_eq!(verdict(&["./POLOT.x86_64", "--display-driver", "x11"], &env, &[SOCKET], &[]), Verdict::Fine);
        // An X11 desktop: the build asks for Wayland first by itself, and
        // nobody is told off for that.
        assert_eq!(verdict(&["./POLOT.x86_64"], &[("DISPLAY", ":0")], &[], &[]), Verdict::Fine);
    }

    #[test]
    fn nixos_without_xext_and_x11_asked_for_says_so_and_goes_on() {
        let mut env = WAYLAND.to_vec();
        env.push(("DISPLAY", ":0"));
        let Verdict::Other(said) = verdict(
            &["./POLOT.x86_64", "--display-driver", "x11"],
            &env,
            &[SOCKET, "/etc/NIXOS"],
            &["libXext.so.6", "libXinerama.so.1", "libXrender.so.1"],
        ) else {
            panic!("X11 asked for, without its libraries, on a Wayland desktop")
        };
        assert!(said.starts_with("POLOT: X11 was asked for and cannot be had (libXext.so.6, libXinerama.so.1, libXrender.so.1 not found): running on Wayland instead."), "{said}");
        assert!(said.contains("nix run github:koziserek/POLOT") && said.contains("steam-run"), "{said}");
        assert!(!said.contains('\n'));
        // Not asked for: Wayland is what the build takes anyway.
        assert_eq!(verdict(&["./POLOT.x86_64"], &env, &[SOCKET, "/etc/NIXOS"], &["libXext.so.6"]), Verdict::Fine);
    }

    #[test]
    fn no_display_at_all_ends_with_one_line() {
        // The case that crashed: no Wayland desktop, and X11 without Xext.
        let Verdict::Nothing(said) =
            verdict(&["./POLOT.x86_64"], &[("DISPLAY", ":0")], &["/etc/NIXOS"], &["libXext.so.6"])
        else {
            panic!("no display")
        };
        assert!(said.starts_with("POLOT: no display to draw on. Wayland: no Wayland desktop is running. X11: libXext.so.6 not found."), "{said}");
        assert!(said.contains("nix run github:koziserek/POLOT"), "{said}");
        assert!(!said.contains('\n'));
        // Elsewhere the advice is the system's packages.
        let Verdict::Nothing(said) = verdict(&["./POLOT.x86_64"], &[("DISPLAY", ":0")], &[], &["libXext.so.6"]) else {
            panic!("no display")
        };
        assert!(said.ends_with("Install them with your system's packages."), "{said}");
        // Nothing missing but a desktop (a login over ssh).
        let Verdict::Nothing(said) = verdict(&["./POLOT.x86_64"], &[], &[], &[]) else { panic!("no display") };
        assert!(said.contains("DISPLAY is not set") && said.ends_with("--headless."), "{said}");
    }

    #[test]
    fn wayland_is_found_as_libwayland_finds_it() {
        // Unnamed: wayland-0 in the runtime folder.
        assert_eq!(
            verdict(&["./POLOT.x86_64"], &[("XDG_RUNTIME_DIR", "/run/user/1000")], &["/run/user/1000/wayland-0"], &[]),
            Verdict::Fine
        );
        // Named by its whole path, or handed over as an open socket.
        assert_eq!(verdict(&["./POLOT.x86_64"], &[("WAYLAND_DISPLAY", "/tmp/w")], &["/tmp/w"], &[]), Verdict::Fine);
        assert_eq!(verdict(&["./POLOT.x86_64"], &[("WAYLAND_SOCKET", "5")], &[], &[]), Verdict::Fine);
        // Named, and not there.
        assert!(matches!(verdict(&["./POLOT.x86_64"], &WAYLAND, &[], &[]), Verdict::Nothing(_)));
        // There, and asked for, without its libraries, on a desktop with X11.
        let mut env = WAYLAND.to_vec();
        env.push(("DISPLAY", ":0"));
        let Verdict::Other(said) =
            verdict(&["./POLOT.x86_64", "--display-driver", "wayland"], &env, &[SOCKET], &["libwayland-cursor.so.0"])
        else {
            panic!("Wayland asked for without its libraries")
        };
        assert!(said.starts_with("POLOT: Wayland was asked for and cannot be had (libwayland-cursor.so.0 not found): running on X11 instead."), "{said}");
    }

    #[test]
    fn what_draws_nothing_and_what_is_no_build_is_left_alone() {
        for args in [
            vec!["./POLOT.x86_64", "--headless"],
            vec!["./POLOT.x86_64", "--display-driver", "headless"],
            vec!["./POLOT.x86_64", "--version"],
            // An installed Godot (the source tree, the Nix package).
            vec!["/nix/store/x-godot-4.7.2/bin/godot", "--path", "godot"],
            vec!["/nix/store/x-godot/libexec/godot.linuxbsd.editor.x86_64"],
            // The library's own tests, and anything else that loads it.
            vec!["/hive/target/release/deps/polot_godot-9e9f69e9a39f439f", "--quiet"],
            vec!["polot_godot-9e9f69e9a39f439f"],
        ] {
            assert_eq!(verdict(&args, &[], &[], &X11_LIBRARIES), Verdict::Fine, "{args:?}");
        }
        // Told to keep out of it.
        assert_eq!(verdict(&["./POLOT.x86_64"], &[("POLOT_DISPLAY_CHECK", "off")], &[], &X11_LIBRARIES), Verdict::Fine);
        // After "--" the words are the game's, not Godot's.
        assert!(matches!(verdict(&["./POLOT.x86_64", "--", "--headless"], &[], &[], &[]), Verdict::Nothing(_)));
    }
}
