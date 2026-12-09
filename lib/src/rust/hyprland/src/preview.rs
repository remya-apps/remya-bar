//! Small single-window screenshots for the workspace preview card.
use std::process::Stdio;
use std::time::Duration;
use tokio::process::Command;

const TIMEOUT: Duration = Duration::from_secs(5);
const PNG_SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";

fn arguments(stable_id: &str, scale: f64) -> Result<Vec<String>, String> {
    if stable_id.is_empty() || !stable_id.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err("Invalid window identifier".into());
    }
    if !(0.01..=1.0).contains(&scale) {
        return Err("Invalid preview scale".into());
    }
    // Fast PNG compression: the image is decoded once and then discarded.
    Ok([
        "-t",
        "png",
        "-l",
        "1",
        "-s",
        &format!("{scale:.3}"),
        "-T",
        stable_id,
        "-",
    ]
    .map(str::to_owned)
    .to_vec())
}

pub async fn capture(stable_id: &str, scale: f64) -> Result<Vec<u8>, String> {
    let mut command = Command::new("grim");
    command
        .args(arguments(stable_id, scale)?)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);
    let output = tokio::time::timeout(TIMEOUT, command.output())
        .await
        .map_err(|_| "Window preview timed out".to_string())?
        .map_err(|error| {
            if error.kind() == std::io::ErrorKind::NotFound {
                "grim is not installed".to_string()
            } else {
                error.to_string()
            }
        })?;
    if !output.status.success() {
        return Err(format!(
            "grim failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }
    if !output.stdout.starts_with(PNG_SIGNATURE) {
        return Err("grim returned no PNG".into());
    }
    Ok(output.stdout)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn arguments_reject_unsafe_identifiers_and_scales() {
        assert!(arguments("", 0.1).is_err());
        assert!(arguments("12 -o DP-1", 0.1).is_err());
        assert!(arguments("1800001", 0.0).is_err());
        assert!(arguments("1800001", 1.5).is_err());
        assert!(arguments("1800001", f64::NAN).is_err());
        assert_eq!(
            arguments("1800001a", 0.125).unwrap(),
            ["-t", "png", "-l", "1", "-s", "0.125", "-T", "1800001a", "-"]
        );
    }
}
