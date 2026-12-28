use std::env;
use std::ffi::OsStr;
use std::io::{self, ErrorKind};
use std::net::{Ipv4Addr, TcpListener};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, Command};
use tokio::sync::Mutex;
use tokio::time::timeout;

const FALLBACK_DIRS: &[&str] = &["/opt/brew/bin", "/home/linuxbrew/.linuxbrew/bin"];

struct Server {
    token: String,
    port: u16,
    child: Child,
}

static SERVER: Mutex<Option<Server>> = Mutex::const_new(None);

fn is_executable(path: &Path) -> bool {
    std::fs::metadata(path)
        .is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & 0o111 != 0)
}

fn resolve_executable(
    path_var: Option<&OsStr>,
    home: Option<&OsStr>,
    fallbacks: &[&str],
) -> PathBuf {
    if let Some(paths) = path_var {
        for dir in env::split_paths(paths) {
            let candidate = dir.join("codexbar");
            if is_executable(&candidate) {
                return candidate;
            }
        }
    }
    for dir in fallbacks {
        let candidate = Path::new(dir).join("codexbar");
        if is_executable(&candidate) {
            return candidate;
        }
    }
    if let Some(home) = home {
        let home_path = Path::new(home);
        if home_path.is_absolute() {
            let candidate = home_path.join(".local/bin/codexbar");
            if is_executable(&candidate) {
                return candidate;
            }
        }
    }
    PathBuf::from("codexbar")
}

fn command() -> Command {
    let program = resolve_executable(
        env::var_os("PATH").as_deref(),
        env::var_os("HOME").as_deref(),
        FALLBACK_DIRS,
    );
    let mut command = Command::new(program);
    command.stdin(Stdio::null()).kill_on_drop(true);
    let parent = std::process::id();
    // Flutter engines may disappear without disposing their Dart objects.
    // Tie the child to the bar process even when the bar is killed.
    unsafe {
        command.pre_exec(move || {
            if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) == -1 {
                return Err(io::Error::last_os_error());
            }
            if libc::getppid() as u32 != parent {
                return Err(ErrorKind::Interrupted.into());
            }
            Ok(())
        });
    }
    command
}

pub async fn server_port(token: &str) -> Option<i32> {
    let mut server = SERVER.lock().await;
    if let Some(running) = server.as_mut()
        && running.token == token
        && matches!(running.child.try_wait(), Ok(None))
    {
        return Some(i32::from(running.port));
    }
    *server = None;
    let reservation = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).ok()?;
    let port = reservation.local_addr().ok()?.port();
    drop(reservation);
    let mut child = command()
        .args([
            "serve",
            "--host",
            "127.0.0.1",
            "--port",
            &port.to_string(),
            "--refresh-interval",
            "300",
            "--request-timeout",
            "30",
            "--identity",
            "redacted",
        ])
        .env("CODEXBAR_DASHBOARD_TOKEN", token)
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .ok()?;

    // Only connect once our child confirms the bind, since another process
    // could claim the port after the temporary reservation is released.
    let mut stderr = BufReader::new(child.stderr.take()?);
    let ready = format!("CodexBar server listening on http://127.0.0.1:{port}");
    timeout(Duration::from_secs(4), async {
        let mut line = String::new();
        while stderr.read_line(&mut line).await.ok()? != 0 {
            if line.trim() == ready {
                return Some(());
            }
            line.clear();
        }
        None
    })
    .await
    .ok()??;
    tokio::spawn(async move {
        let _ = tokio::io::copy(&mut stderr, &mut tokio::io::sink()).await;
    });
    *server = Some(Server {
        token: token.to_owned(),
        port,
        child,
    });
    Some(i32::from(port))
}

pub async fn json(kind: &str, refresh: bool) -> Result<Option<String>, String> {
    let mut command = command();
    match kind {
        "providers" => command.args(["config", "providers"]),
        "usage" => command.args(["usage", "--provider", "all"]),
        "cost" => {
            command.args(["cost", "--provider", "both", "--days", "30"]);
            if refresh {
                command.arg("--refresh");
            }
            &mut command
        }
        _ => return Err("Unknown CodexBar operation".into()),
    };
    let output = timeout(
        Duration::from_secs(40),
        command.args(["--format", "json"]).output(),
    )
    .await
    .map_err(|_| "CodexBar request timed out")?;
    match output {
        // Partial provider results can accompany a nonzero exit code.
        Ok(result) if !result.stdout.is_empty() => String::from_utf8(result.stdout)
            .map(Some)
            .map_err(|_| "Invalid CodexBar response".into()),
        Ok(_) => Err("CodexBar returned no data".into()),
        Err(error) if error.kind() == ErrorKind::NotFound => Ok(None),
        Err(error) => Err(error.to_string()),
    }
}

pub async fn notify(provider: &str, window: &str, threshold: i32) {
    use crate::notifications::send::{Message, send};

    let summary = if threshold == 0 {
        "AI quota exhausted"
    } else {
        "AI quota low"
    };
    let _ = send(Message {
        summary: summary.into(),
        body: format!("{provider} · {window} · {threshold}% threshold reached"),
        urgency: 1,
        timeout_ms: -1,
        ..Default::default()
    })
    .await;
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!(
            "remya-bar-codexbar-{label}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn write_bin(dir: &Path, executable: bool) -> PathBuf {
        let path = dir.join("codexbar");
        fs::write(&path, "#!/bin/sh\n").unwrap();
        let mode = if executable { 0o755 } else { 0o644 };
        fs::set_permissions(&path, fs::Permissions::from_mode(mode)).unwrap();
        path
    }

    #[test]
    fn resolves_path_before_fallbacks() {
        let path_dir = temp_dir("path");
        let fallback_dir = temp_dir("fallback");
        let in_path = write_bin(&path_dir, true);
        let _in_fallback = write_bin(&fallback_dir, true);

        let found = resolve_executable(
            Some(path_dir.as_os_str()),
            None,
            &[fallback_dir.to_str().unwrap()],
        );
        assert_eq!(found, in_path);

        let _ = fs::remove_dir_all(path_dir);
        let _ = fs::remove_dir_all(fallback_dir);
    }

    #[test]
    fn falls_back_to_brew_and_home_bin_ignoring_non_executable() {
        let empty = temp_dir("empty");
        let non_exec = temp_dir("nonexec");
        let fallback_dir = temp_dir("brew");
        let _ignored = write_bin(&non_exec, false);
        let in_fallback = write_bin(&fallback_dir, true);

        let found = resolve_executable(
            Some(non_exec.as_os_str()),
            None,
            &[empty.to_str().unwrap(), fallback_dir.to_str().unwrap()],
        );
        assert_eq!(found, in_fallback);

        let home = temp_dir("home");
        let local_bin = home.join(".local/bin");
        fs::create_dir_all(&local_bin).unwrap();
        let in_home = write_bin(&local_bin, true);
        let found_home = resolve_executable(Some(empty.as_os_str()), Some(home.as_os_str()), &[]);
        assert_eq!(found_home, in_home);

        let missing =
            resolve_executable(Some(empty.as_os_str()), Some(OsStr::new("relative")), &[]);
        assert_eq!(missing, PathBuf::from("codexbar"));

        let _ = fs::remove_dir_all(empty);
        let _ = fs::remove_dir_all(non_exec);
        let _ = fs::remove_dir_all(fallback_dir);
        let _ = fs::remove_dir_all(home);
    }
}
