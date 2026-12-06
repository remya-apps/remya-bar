mod provider;

use crate::api::{WeatherLocation, WeatherResult, WeatherSnapshot, WeatherStatus};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::fs::{DirBuilder, File};
use std::io::{Read, Write};
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
use tokio::sync::Mutex;

const FRESH_SECONDS: i64 = 15 * 60;
const STALE_SECONDS: i64 = 24 * 60 * 60;
const RETRY_DELAY: Duration = Duration::from_secs(30);
const CACHE_ENTRIES: usize = 8;
const CACHE_LIMIT: u64 = 1024 * 1024;

#[derive(Clone, Copy, PartialEq, Serialize, Deserialize)]
struct Point {
    latitude: i32,
    longitude: i32,
}

impl Point {
    fn new(latitude: f64, longitude: f64) -> Self {
        // Integer millionths survive a cache round trip without float drift.
        Self {
            latitude: (latitude * 1_000_000.0).round() as i32,
            longitude: (longitude * 1_000_000.0).round() as i32,
        }
    }
}

#[derive(Clone, Serialize, Deserialize)]
struct CacheEntry {
    point: Point,
    snapshot: WeatherSnapshot,
}

#[derive(Default, Serialize, Deserialize)]
struct CacheFile {
    entries: Vec<CacheEntry>,
}

#[derive(Default)]
struct WeatherCache {
    loaded: bool,
    entries: Vec<CacheEntry>,
    attempts: Vec<(Point, Instant, Option<String>)>,
}

impl WeatherCache {
    fn result(&self, point: Point, now: i64, error: Option<String>) -> WeatherResult {
        let snapshot = self
            .entries
            .iter()
            .find(|entry| entry.point == point)
            .and_then(|entry| {
                let age = now.saturating_sub(entry.snapshot.fetched_at);
                (0..STALE_SECONDS)
                    .contains(&age)
                    .then_some((age, &entry.snapshot))
            });
        let status = match snapshot {
            Some((age, _)) if age < FRESH_SECONDS && error.is_none() => WeatherStatus::Fresh,
            Some(_) => WeatherStatus::Stale,
            None => WeatherStatus::Unavailable,
        };
        WeatherResult {
            status,
            snapshot: snapshot.map(|(_, snapshot)| snapshot.clone()),
            error,
        }
    }

    fn store(&mut self, entry: CacheEntry) {
        let point = entry.point;
        if let Some(previous) = self.entries.iter_mut().find(|entry| entry.point == point) {
            *previous = entry;
        } else {
            self.entries.push(entry);
        }
        while self.entries.len() > CACHE_ENTRIES {
            let (oldest, _) = self
                .entries
                .iter()
                .enumerate()
                .filter(|(_, entry)| entry.point != point)
                .min_by_key(|(_, entry)| entry.snapshot.fetched_at)
                .expect("the weather cache contains another location when full");
            self.entries.swap_remove(oldest);
        }
    }
}

static CACHE: Mutex<WeatherCache> = Mutex::const_new(WeatherCache {
    loaded: false,
    entries: Vec::new(),
    attempts: Vec::new(),
});

pub(crate) async fn search(
    query: &str,
    language: &str,
    country_code: Option<&str>,
) -> Result<Vec<WeatherLocation>, String> {
    let query = query.trim();
    if query.len() > 256 || query.chars().any(char::is_control) {
        return Err("Invalid weather location search".into());
    }
    let language = if language.is_empty() { "en" } else { language };
    if !(language.len() == 2 && language.bytes().all(|byte| byte.is_ascii_lowercase())) {
        return Err("Expected a two-letter weather search language".into());
    }
    if query.chars().take(2).count() < 2 {
        return Ok(Vec::new());
    }
    if country_code
        .is_some_and(|code| code.len() != 2 || !code.bytes().all(|b| b.is_ascii_uppercase()))
    {
        return Err("Expected a two-letter weather search country code".into());
    }
    provider::search(query, language, country_code).await
}

pub(crate) async fn refresh(
    latitude: f64,
    longitude: f64,
    force: bool,
) -> Result<WeatherResult, String> {
    let point = checked_point(latitude, longitude)?;
    let mut cache = loaded_cache().await;
    let now = Utc::now().timestamp();
    let attempt = cache
        .attempts
        .iter()
        .find(|(previous, _, _)| *previous == point);
    if let Some((_, time, error)) = attempt
        && time.elapsed() < RETRY_DELAY
    {
        return Ok(cache.result(point, now, error.clone()));
    }

    let cached = cache.result(point, now, None);
    let last_failed = matches!(attempt, Some((_, _, Some(_))));
    if !force && !last_failed && cached.status == WeatherStatus::Fresh {
        return Ok(cached);
    }

    let error = match provider::forecast(latitude, longitude).await {
        Ok(snapshot) => {
            cache.store(CacheEntry { point, snapshot });
            None
        }
        Err(error) => Some(error),
    };
    let attempt = (point, Instant::now(), error.clone());
    if let Some(previous) = cache.attempts.iter_mut().find(|(p, ..)| *p == point) {
        *previous = attempt;
    } else {
        cache.attempts.push(attempt);
    }
    cache
        .attempts
        .retain(|(p, time, _)| *p == point || time.elapsed() < RETRY_DELAY);

    if error.is_none()
        && let Some(path) = cache_path()
        && let Ok(encoded) = serde_json::to_vec(&CacheFile {
            entries: cache.entries.clone(),
        })
    {
        // A cache write failure cannot invalidate a live result.
        let _ = tokio::task::spawn_blocking(move || write_cache(&path, &encoded)).await;
    }
    Ok(cache.result(point, Utc::now().timestamp(), error))
}

pub(crate) async fn cached(latitude: f64, longitude: f64) -> Result<WeatherResult, String> {
    let point = checked_point(latitude, longitude)?;
    Ok(loaded_cache()
        .await
        .result(point, Utc::now().timestamp(), None))
}

fn checked_point(latitude: f64, longitude: f64) -> Result<Point, String> {
    if !(-90.0..=90.0).contains(&latitude) || !(-180.0..=180.0).contains(&longitude) {
        return Err("Invalid weather coordinates".into());
    }
    Ok(Point::new(latitude, longitude))
}

async fn loaded_cache() -> tokio::sync::MutexGuard<'static, WeatherCache> {
    let mut cache = CACHE.lock().await;
    if !cache.loaded {
        cache.entries = tokio::task::spawn_blocking(|| {
            cache_path().as_deref().map(read_cache).unwrap_or_default()
        })
        .await
        .unwrap_or_default();
        cache.loaded = true;
    }
    cache
}

fn cache_path() -> Option<PathBuf> {
    let absolute = |name| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
    };
    Some(
        absolute("XDG_CACHE_HOME")
            .or_else(|| absolute("HOME").map(|home| home.join(".cache")))?
            .join("remya/bar/weather.json"),
    )
}

fn read_cache(path: &Path) -> Vec<CacheEntry> {
    let Ok(file) = File::open(path) else {
        return Vec::new();
    };
    let mut encoded = Vec::new();
    if file
        .take(CACHE_LIMIT + 1)
        .read_to_end(&mut encoded)
        .is_err()
        || encoded.len() as u64 > CACHE_LIMIT
    {
        return Vec::new();
    }
    let CacheFile { mut entries } = serde_json::from_slice(&encoded).unwrap_or_default();
    entries.sort_unstable_by_key(|entry| std::cmp::Reverse(entry.snapshot.fetched_at));
    entries.truncate(CACHE_ENTRIES);
    entries
}

fn write_cache(path: &Path, encoded: &[u8]) -> std::io::Result<()> {
    let directory = path.parent().expect("weather cache has a parent");
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(directory)?;
    let mut file = tempfile::NamedTempFile::new_in(directory)?;
    file.write_all(encoded)?;
    file.as_file().sync_all()?;
    file.persist(path)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_entry(point: Point, fetched_at: i64) -> CacheEntry {
        CacheEntry {
            point,
            snapshot: WeatherSnapshot {
                fetched_at,
                timezone: "Asia/Taipei".into(),
                current: None,
                hourly: vec![],
                daily: vec![crate::api::WeatherDay {
                    date: "2026-11-20".into(),
                    sunrise: None,
                    sunset: None,
                    weather_code: None,
                    precipitation_mm: None,
                    low_c: Some(16.0),
                    high_c: Some(25.0),
                    condition: None,
                    precipitation_probability: None,
                }],
            },
        }
    }

    #[test]
    fn saved_weather_is_location_scoped_and_expires() {
        let point = Point::new(25.0, 121.5);
        let other_point = Point::new(24.0, 120.5);
        let saved = CacheFile {
            entries: vec![sample_entry(point, 100), sample_entry(other_point, 100)],
        };
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("bar/weather.json");
        write_cache(&path, &serde_json::to_vec(&saved).unwrap()).unwrap();
        let cache = WeatherCache {
            entries: read_cache(&path),
            ..Default::default()
        };
        assert_eq!(cache.result(point, 100, None).status, WeatherStatus::Fresh);
        assert_eq!(
            cache.result(other_point, 100, None).status,
            WeatherStatus::Fresh
        );
        assert_eq!(
            cache.result(point, 101, Some("offline".into())).status,
            WeatherStatus::Stale
        );
        assert_eq!(
            cache.result(point, 100 + FRESH_SECONDS, None).status,
            WeatherStatus::Stale
        );
        assert!(
            cache
                .result(point, 100 + STALE_SECONDS, None)
                .snapshot
                .is_none()
        );
        assert!(cache.result(point, 99, None).snapshot.is_none());
        assert!(
            cache
                .result(Point::new(26.0, 121.5), 100, None)
                .snapshot
                .is_none()
        );
    }

    #[test]
    fn keeps_several_locations_and_evicts_the_oldest() {
        let mut cache = WeatherCache::default();
        for index in 0..CACHE_ENTRIES {
            let point = Point::new(index as f64, 0.0);
            cache.store(sample_entry(point, 100 + index as i64));
        }
        let new_point = Point::new(25.0, 121.5);
        cache.store(sample_entry(new_point, 99));
        assert_eq!(cache.entries.len(), CACHE_ENTRIES);
        assert_eq!(
            cache.result(Point::new(0.0, 0.0), 108, None).status,
            WeatherStatus::Unavailable
        );
        assert_eq!(
            cache.result(Point::new(1.0, 0.0), 108, None).status,
            WeatherStatus::Fresh
        );
        assert_eq!(
            cache.result(new_point, 108, None).status,
            WeatherStatus::Fresh
        );

        cache.store(sample_entry(new_point, 108));
        assert_eq!(cache.entries.len(), CACHE_ENTRIES);
        assert_eq!(
            cache
                .result(new_point, 108, None)
                .snapshot
                .unwrap()
                .fetched_at,
            108
        );
    }

    #[test]
    fn old_single_entry_cache_reads_as_empty() {
        let entry = sample_entry(Point::new(25.0, 121.5), 100);
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("weather.json");
        write_cache(&path, &serde_json::to_vec(&entry).unwrap()).unwrap();
        assert!(read_cache(&path).is_empty());
    }

    #[test]
    fn rejects_invalid_coordinates_without_a_request() {
        tokio::runtime::Builder::new_current_thread()
            .build()
            .unwrap()
            .block_on(async {
                assert!(refresh(f64::NAN, 0.0, false).await.is_err());
                assert!(refresh(0.0, 180.1, false).await.is_err());
                assert!(search("x", "en", None).await.unwrap().is_empty());
            });
    }
}
