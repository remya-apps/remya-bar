use crate::api::{DiskSnapshot, MountedVolume};
use std::ffi::CString;
use std::time::{Duration, Instant};

/// Disk usage moves slowly; sampling it with every CPU tick would waste wakeups.
const DISK_TTL: Duration = Duration::from_secs(10);
/// A stale network mount can block statvfs indefinitely.
const DISK_TIMEOUT: Duration = Duration::from_secs(2);

/// Filesystems backed by a block device or a remote share.
const NETWORK_TYPES: &[&str] = &["nfs", "nfs4", "cifs", "smb3", "fuse.sshfs", "fuse.rclone"];
const SKIPPED_TYPES: &[&str] = &["squashfs", "iso9660", "udf"];

#[derive(Default)]
pub(crate) struct DiskCache {
    sampled: Option<(Instant, Vec<String>)>,
    disks: Vec<DiskSnapshot>,
}

impl DiskCache {
    pub(crate) async fn sample(&mut self, paths: &[String]) -> Vec<DiskSnapshot> {
        if paths.is_empty() {
            self.sampled = None;
            self.disks.clear();
            return vec![];
        }
        let fresh = self
            .sampled
            .as_ref()
            .is_some_and(|(time, cached)| cached == paths && time.elapsed() < DISK_TTL);
        if !fresh {
            let owned = paths.to_vec();
            let task = tokio::task::spawn_blocking(move || measure(&owned));
            // shortcut: a hung mount leaks one blocking thread per TTL; move to a
            // dedicated worker if remote mounts with hard hangs become common.
            match tokio::time::timeout(DISK_TIMEOUT, task).await {
                Ok(Ok(disks)) => self.disks = disks,
                _ => self.disks = paths.iter().map(|path| unavailable(path)).collect(),
            }
            self.sampled = Some((Instant::now(), paths.to_vec()));
        }
        self.disks.clone()
    }
}

fn unavailable(path: &str) -> DiskSnapshot {
    DiskSnapshot {
        path: path.to_owned(),
        used_bytes: None,
        available_bytes: None,
        total_bytes: None,
    }
}

fn measure(paths: &[String]) -> Vec<DiskSnapshot> {
    let mounts = std::fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    let mounted: Vec<_> = parse_mounts(&mounts).map(|mount| mount.path).collect();
    paths
        .iter()
        .map(|path| {
            // An unmounted path would report its parent filesystem instead.
            if !mounted.iter().any(|mount| mount == path) {
                return unavailable(path);
            }
            statvfs(path).map_or_else(
                || unavailable(path),
                |(used, available, total)| DiskSnapshot {
                    path: path.clone(),
                    used_bytes: Some(used),
                    available_bytes: Some(available),
                    total_bytes: Some(total),
                },
            )
        })
        .collect()
}

/// Used, available-to-user and total bytes, as `df` reports them.
fn statvfs(path: &str) -> Option<(f64, f64, f64)> {
    let path = CString::new(path).ok()?;
    let mut stat = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    // SAFETY: path is NUL-terminated and stat is a valid out pointer.
    if unsafe { libc::statvfs(path.as_ptr(), stat.as_mut_ptr()) } != 0 {
        return None;
    }
    // SAFETY: statvfs succeeded and initialized the struct.
    let stat = unsafe { stat.assume_init() };
    let block = stat.f_frsize as f64;
    let total = stat.f_blocks as f64 * block;
    let used = stat.f_blocks.saturating_sub(stat.f_bfree) as f64 * block;
    let available = stat.f_bavail as f64 * block;
    (total > 0.0).then_some((used, available, total))
}

/// Real volumes the user may want to watch, in mount order.
pub(crate) fn mounted_volumes() -> Vec<MountedVolume> {
    let mounts = std::fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    let mut volumes: Vec<MountedVolume> = Vec::new();
    for mount in parse_mounts(&mounts) {
        let real = mount.device.starts_with('/') || NETWORK_TYPES.contains(&mount.fs_type.as_str());
        if !real
            || SKIPPED_TYPES.contains(&mount.fs_type.as_str())
            || volumes.iter().any(|volume| volume.path == mount.path)
        {
            continue;
        }
        volumes.push(MountedVolume {
            total_bytes: statvfs_quick(&mount),
            path: mount.path,
            device: mount.device,
            fs_type: mount.fs_type,
        });
    }
    volumes
}

/// Remote shares are listed without a size so a hung server cannot stall the picker.
fn statvfs_quick(mount: &Mount) -> Option<f64> {
    if NETWORK_TYPES.contains(&mount.fs_type.as_str()) {
        return None;
    }
    statvfs(&mount.path).map(|(_, _, total)| total)
}

struct Mount {
    device: String,
    path: String,
    fs_type: String,
}

fn parse_mounts(text: &str) -> impl Iterator<Item = Mount> + '_ {
    text.lines().filter_map(|line| {
        let mut fields = line.split(' ');
        let device = unescape(fields.next()?);
        let path = unescape(fields.next()?);
        let fs_type = fields.next()?.to_owned();
        Some(Mount {
            device,
            path,
            fs_type,
        })
    })
}

/// The kernel writes spaces, tabs, newlines and backslashes as octal escapes.
fn unescape(field: &str) -> String {
    let bytes = field.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'\\'
            && let Some(digits) = bytes.get(i + 1..i + 4)
            && let Some(value) = std::str::from_utf8(digits)
                .ok()
                .and_then(|digits| u8::from_str_radix(digits, 8).ok())
        {
            out.push(value);
            i += 4;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_escaped_mount_points() {
        let mounts: Vec<_> = parse_mounts(
            "/dev/nvme0n1p2 / btrfs rw 0 0\n\
             proc /proc proc rw 0 0\n\
             /dev/sda1 /run/media/me/My\\040Disk ext4 rw 0 0\n",
        )
        .collect();
        assert_eq!(mounts.len(), 3);
        assert_eq!(mounts[2].path, "/run/media/me/My Disk");
        assert_eq!(mounts[2].fs_type, "ext4");
    }

    #[test]
    fn unescape_keeps_a_trailing_backslash() {
        assert_eq!(unescape("a\\"), "a\\");
        assert_eq!(unescape("a\\134b"), "a\\b");
    }

    #[test]
    fn root_is_measured_and_a_plain_directory_is_not_mounted() {
        let disks = measure(&["/".into(), "/proc/self".into()]);
        assert!(disks[0].total_bytes.is_some_and(|total| total > 0.0));
        assert!(disks[1].total_bytes.is_none());
    }
}
