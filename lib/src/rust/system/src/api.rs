use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use std::{fs, path::Path};

#[derive(Clone, Debug)]
pub struct BatterySnapshot {
    pub name: String,
    pub percent: Option<f64>,
    pub state: String,
    pub remaining_seconds: Option<f64>,
    pub power_watts: Option<f64>,
    pub health_percent: Option<f64>,
    pub cycle_count: Option<i32>,
}

pub(crate) fn batteries() -> Vec<BatterySnapshot> {
    let Ok(entries) = fs::read_dir("/sys/class/power_supply") else {
        return vec![];
    };
    let mut result = vec![];
    for entry in entries.flatten() {
        let path = entry.path();
        if fs::read_to_string(path.join("type"))
            .unwrap_or_default()
            .trim()
            != "Battery"
            || read_number(path.join("present")) == Some(0.0)
        {
            continue;
        }
        // Peripheral batteries do not represent the workstation's remaining power.
        if fs::read_to_string(path.join("scope"))
            .unwrap_or_default()
            .trim()
            == "Device"
        {
            continue;
        }
        let state = fs::read_to_string(path.join("status"))
            .unwrap_or_else(|_| "Unknown".into())
            .trim()
            .to_owned();
        let energy = read_number(path.join("energy_now"));
        let full = read_number(path.join("energy_full"));
        let charge = read_number(path.join("charge_now"));
        let charge_full = read_number(path.join("charge_full"));
        let power = read_number(path.join("power_now"));
        let current = read_number(path.join("current_now"));
        let voltage = read_number(path.join("voltage_now"));
        let percent = read_number(path.join("capacity"))
            .or_else(|| percentage(energy, full))
            .or_else(|| percentage(charge, charge_full))
            .filter(|v| *v <= 100.0);
        result.push(BatterySnapshot {
            name: entry.file_name().to_string_lossy().into_owned(),
            percent,
            remaining_seconds: remaining_seconds(&state, energy, full, power)
                .or_else(|| remaining_seconds(&state, charge, charge_full, current)),
            power_watts: power
                .map(|v| v / 1e6)
                .or_else(|| current.zip(voltage).map(|(a, v)| a * v / 1e12)),
            health_percent: percentage(full, read_number(path.join("energy_full_design")))
                .or_else(|| percentage(charge_full, read_number(path.join("charge_full_design")))),
            cycle_count: fs::read_to_string(path.join("cycle_count"))
                .ok()
                .and_then(|value| value.trim().parse::<i32>().ok())
                .filter(|count| *count >= 0),
            state,
        });
    }
    result.sort_by(|a, b| a.name.cmp(&b.name));
    result
}

fn remaining_seconds(
    state: &str,
    now: Option<f64>,
    full: Option<f64>,
    rate: Option<f64>,
) -> Option<f64> {
    let rate = rate.filter(|v| *v > 0.0)?;
    let value = match state {
        "Charging" => (full? - now?).max(0.0),
        "Discharging" => now?,
        _ => return None,
    };
    Some(value / rate * 3600.0)
}

fn read_number(path: impl AsRef<Path>) -> Option<f64> {
    let number: f64 = fs::read_to_string(path).ok()?.trim().parse().ok()?;
    (number.is_finite() && number >= 0.0).then_some(number)
}

fn percentage(value: Option<f64>, total: Option<f64>) -> Option<f64> {
    let total = total.filter(|v| *v > 0.0)?;
    Some(value? / total * 100.0)
}

#[derive(Clone, Debug, PartialEq)]
pub struct MediaPlayerSnapshot {
    pub bus_name: String,
    pub identity: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub art_url: String,
    pub artwork_owner: String,
    pub playback_status: String,
    pub can_control: bool,
    pub can_go_next: bool,
    pub can_go_previous: bool,
    pub can_play: bool,
    pub can_pause: bool,
    pub seek_token: Option<String>,
    pub position_seconds: Option<f64>,
    pub length_seconds: Option<f64>,
}

pub async fn media_players() -> Result<Vec<MediaPlayerSnapshot>, String> {
    crate::media::players().await
}

pub async fn media_artwork(url: String) -> Option<Vec<u8>> {
    crate::media_artwork::fetch(&url).await
}

pub async fn subscribe_media(sink: crate::frb_generated::StreamSink<Vec<MediaPlayerSnapshot>>) {
    crate::media::subscribe(sink).await;
}

pub async fn media_action(bus_name: String, action: String) -> Result<(), String> {
    crate::media::action(&bus_name, &action, None).await
}

pub async fn media_seek(bus_name: String, track: String, seconds: f64) -> Result<(), String> {
    crate::media::action(&bus_name, "seek", Some((&track, seconds))).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn background_gpu_interval_honors_slow_refresh() {
        assert_eq!(background_gpu_interval(5_000, 60), Duration::from_secs(5));
        assert_eq!(background_gpu_interval(1_000, 60), Duration::from_secs(2));
    }

    #[test]
    fn battery_estimates_require_known_state_and_positive_rate() {
        assert_eq!(
            remaining_seconds("Charging", Some(20.0), Some(50.0), Some(10.0)),
            Some(10800.0)
        );
        assert_eq!(
            remaining_seconds("Discharging", Some(20.0), None, Some(10.0)),
            Some(7200.0)
        );
        assert_eq!(
            remaining_seconds("Full", Some(50.0), Some(50.0), Some(10.0)),
            None
        );
        assert_eq!(
            remaining_seconds("Discharging", Some(20.0), None, Some(0.0)),
            None
        );
        assert_eq!(
            remaining_seconds("Charging", Some(51.0), Some(50.0), Some(10.0)),
            Some(0.0)
        );
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrayItem {
    pub id: String,
    pub app_id: String,
    pub icon_theme_path: String,
    pub title: String,
    pub icon_name: String,
    pub icon_argb: Vec<u8>,
    pub icon_width: u32,
    pub icon_height: u32,
    pub item_is_menu: bool,
    pub has_menu: bool,
    pub attention: bool,
}
#[derive(Clone, Debug)]
pub struct TrayMenuEntry {
    pub id: i32,
    pub label: String,
    pub enabled: bool,
    pub separator: bool,
    pub submenu: bool,
    pub icon_name: String,
    pub icon_data: Vec<u8>,
    pub toggle_type: String,
    pub toggle_state: i32,
}
pub async fn tray_items() -> Result<Vec<TrayItem>, String> {
    crate::tray::items().await
}
pub async fn subscribe_tray(sink: crate::frb_generated::StreamSink<Vec<TrayItem>>) {
    crate::tray::subscribe(sink).await;
}
pub async fn tray_action(id: String, action: String, delta: i32) -> Result<(), String> {
    crate::tray::action(&id, &action, delta).await
}
pub async fn tray_menu(id: String, parent: i32) -> Result<Vec<TrayMenuEntry>, String> {
    crate::tray::menu(&id, parent).await
}
pub async fn tray_menu_action(id: String, parent: i32, entry: i32) -> Result<(), String> {
    crate::tray::menu_action(&id, parent, entry).await
}

#[derive(Clone, Debug)]
pub struct SystemSnapshot {
    pub batteries: Vec<BatterySnapshot>,
    pub cpu_percent: Option<f64>,
    pub memory_used_bytes: Option<f64>,
    pub memory_total_bytes: Option<f64>,
    pub swap_used_bytes: Option<f64>,
    pub swap_total_bytes: Option<f64>,
    pub gpus: Vec<GpuSnapshot>,
    pub network_overview: Option<NetworkOverview>,
    pub resources: Option<ResourceDetails>,
    pub disks: Vec<DiskSnapshot>,
}

/// A watched mount point; sizes are None while it is not mounted or unreadable.
#[derive(Clone, Debug)]
pub struct DiskSnapshot {
    pub path: String,
    pub used_bytes: Option<f64>,
    pub available_bytes: Option<f64>,
    pub total_bytes: Option<f64>,
}

#[derive(Clone, Debug)]
pub struct MountedVolume {
    pub path: String,
    pub device: String,
    pub fs_type: String,
    pub total_bytes: Option<f64>,
}

pub fn mounted_volumes() -> Vec<MountedVolume> {
    crate::disks::mounted_volumes()
}

#[derive(Clone, Debug)]
pub struct GpuSnapshot {
    pub id: String,
    pub name: String,
    pub utilization_percent: Option<f64>,
    pub memory_used_bytes: Option<f64>,
    pub memory_total_bytes: Option<f64>,
    pub temperature_celsius: Option<f64>,
}

#[derive(Clone, Debug, Default)]
pub struct ResourceDetails {
    pub cpu_cores: Option<u32>,
    pub cpu_frequency_ghz: Option<f64>,
    pub cpu_temperature_celsius: Option<f64>,
    pub gpu_id: Option<String>,
    pub memory_cached_bytes: Option<f64>,
    pub memory_free_bytes: Option<f64>,
    pub network_label: String,
    pub network_today_download_bytes: Option<f64>,
    pub network_today_upload_bytes: Option<f64>,
    pub network_today_partial: bool,
    pub cpu_history: Vec<Option<f64>>,
    pub gpu_history: Vec<Option<f64>>,
    pub download_history: Vec<Option<f64>>,
    pub upload_history: Vec<Option<f64>>,
}

#[derive(Clone, Debug)]
pub struct NetworkOverview {
    pub download_bytes_per_second: Option<f64>,
    pub upload_bytes_per_second: Option<f64>,
}

static INCLUDE_GPU: AtomicBool = AtomicBool::new(true);
static INCLUDE_FULL_SENSORS: AtomicBool = AtomicBool::new(false);
static INCLUDE_BATTERIES: AtomicBool = AtomicBool::new(true);
static FULL_BATTERY_REFRESH: AtomicBool = AtomicBool::new(false);

pub fn configure_hardware_sampling(
    include_gpu: bool,
    include_full_sensors: bool,
    include_batteries: bool,
    full_battery_refresh: bool,
) {
    INCLUDE_GPU.store(include_gpu, Ordering::Relaxed);
    INCLUDE_FULL_SENSORS.store(include_full_sensors, Ordering::Relaxed);
    INCLUDE_BATTERIES.store(include_batteries, Ordering::Relaxed);
    FULL_BATTERY_REFRESH.store(full_battery_refresh, Ordering::Relaxed);
}

fn background_gpu_interval(interval_ms: u64, window_secs: u64) -> Duration {
    Duration::from_millis((window_secs * 1000 / 20).min(2_000).max(interval_ms))
}

/// All views share one sample and one set of CPU/network baselines.
pub async fn hardware_snapshot(
    refresh_interval_ms: u32,
    time_range_seconds: u32,
    disk_paths: Vec<String>,
) -> Result<SystemSnapshot, String> {
    #[derive(Default)]
    struct Cache {
        updated: Option<(Instant, u64, u64, bool, bool)>,
        snapshot: Option<SystemSnapshot>,
        resources: crate::resources::History,
        sensors: crate::metrics::SensorWorker,
        disks: crate::disks::DiskCache,
    }
    static CACHE: OnceLock<tokio::sync::Mutex<Cache>> = OnceLock::new();
    static SAMPLER: OnceLock<std::sync::Mutex<crate::metrics::Sampler>> = OnceLock::new();
    let interval_ms = u64::from(refresh_interval_ms.clamp(500, 60_000));
    let window_secs = u64::from(time_range_seconds.clamp(10, 600));
    let refresh_interval = Duration::from_millis(interval_ms);
    let window = Duration::from_secs(window_secs);
    let ttl = Duration::from_millis((interval_ms * 9 / 10).min(900));
    let stale_after =
        Duration::from_secs(3).max(refresh_interval.saturating_mul(2) + Duration::from_secs(1));
    let include_gpu = INCLUDE_GPU.load(Ordering::Relaxed);
    let full_sensors = INCLUDE_FULL_SENSORS.load(Ordering::Relaxed);
    let sample_sensors = include_gpu || full_sensors;
    let include_batteries = INCLUDE_BATTERIES.load(Ordering::Relaxed);
    let full_battery_refresh = FULL_BATTERY_REFRESH.load(Ordering::Relaxed);
    let bg_gpu_interval = background_gpu_interval(interval_ms, window_secs);

    let mut cache = CACHE.get_or_init(Default::default).lock().await;
    if cache.updated.is_some_and(
        |(time, cached_interval, cached_window, cached_gpu, cached_full)| {
            cached_interval == interval_ms
                && cached_window == window_secs
                && (!sample_sensors || cached_gpu)
                && (!full_sensors || cached_full)
                && time.elapsed() < ttl
        },
    ) {
        let mut snapshot = cache.snapshot.clone().unwrap();
        snapshot.disks = cache.disks.sample(&disk_paths).await;
        return Ok(snapshot);
    }
    if sample_sensors {
        cache.sensors.poll().await;
        cache.sensors.request(
            full_sensors,
            if full_sensors {
                Duration::ZERO
            } else {
                bg_gpu_interval
            },
        );
    }
    let (sampled_at, mut snapshot) = tokio::task::spawn_blocking(move || {
        SAMPLER
            .get_or_init(Default::default)
            .lock()
            .map_err(|error| error.to_string())?
            .sample_with(include_batteries, full_battery_refresh)
    })
    .await
    .map_err(|error| error.to_string())??;
    let gpu_measured = if sample_sensors {
        cache.sensors.poll().await;
        cache.sensors.apply(&mut snapshot, stale_after)
    } else {
        false
    };
    cache.resources.record(
        sampled_at,
        window,
        refresh_interval,
        &mut snapshot,
        gpu_measured,
    );
    snapshot.disks = cache.disks.sample(&disk_paths).await;
    cache.updated = Some((
        sampled_at,
        interval_ms,
        window_secs,
        sample_sensors,
        full_sensors,
    ));
    cache.snapshot = Some(snapshot.clone());
    Ok(snapshot)
}

pub async fn sidebar_session_action(action: String) -> Result<(), String> {
    crate::session::action(&action).await
}

pub fn sidebar_uptime() -> Option<f64> {
    let uptime = std::fs::read_to_string("/proc/uptime").ok()?;
    uptime
        .split_whitespace()
        .next()?
        .parse::<f64>()
        .ok()
        .filter(|value| value.is_finite() && *value >= 0.0)
}

/// A run of notification body text with the supported markup applied.
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct NotificationText {
    pub text: String,
    pub bold: bool,
    pub italic: bool,
    pub underline: bool,
    /// An http(s) or mailto link; empty when the run is not a link.
    pub href: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct NotificationAction {
    pub key: String,
    pub label: String,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct NotificationSnapshot {
    pub id: u32,
    pub app_name: String,
    pub app_icon: String,
    pub desktop_entry: String,
    pub summary: String,
    pub body: Vec<NotificationText>,
    /// Button actions; the `default` action is reported separately.
    #[serde(skip)]
    pub actions: Vec<NotificationAction>,
    #[serde(skip)]
    pub default_action: bool,
    /// 0 Low, 1 Normal, 2 Critical.
    pub urgency: u8,
    pub received_unix_ms: i64,
    /// `image-data` as tray-compatible ARGB; empty when absent.
    #[serde(skip)]
    pub image_argb: Vec<u8>,
    pub image_width: u32,
    pub image_height: u32,
    pub image_path: String,
    pub progress: Option<i32>,
    /// Whether the notification is currently shown as a popup.
    #[serde(skip)]
    pub popup: bool,
    /// Whether the popup breaks through Do Not Disturb and shows over fullscreen.
    #[serde(skip)]
    pub breakthrough: bool,
    /// Whether this authenticated Bar countdown waits for interaction over fullscreen.
    #[serde(skip)]
    pub fullscreen_alarm: bool,
    /// Sequence of the most recent heads-up alert, independent of history order.
    #[serde(skip)]
    pub popup_sequence: u32,
    #[serde(skip)]
    pub transient: bool,
    #[serde(default)]
    pub resident: bool,
    /// The freedesktop `category` hint, such as `call.incoming`.
    pub category: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct NotificationCenter {
    /// Newest first.
    pub notifications: Vec<NotificationSnapshot>,
    /// The manual switch, once preferences have been applied.
    pub do_not_disturb: Option<bool>,
    /// Why Do Not Disturb is in effect: empty, `manual`, `schedule` or
    /// `fullscreen`.
    pub quiet_reason: String,
    /// Local time in minutes after midnight when scheduled Do Not Disturb ends.
    pub quiet_until_minutes: Option<u32>,
    pub clear_critical: bool,
    /// The output that shows the popup stack, if any.
    pub popup_host: Option<String>,
    /// Set while the bar does not own the notification service name.
    pub error: Option<String>,
}

/// Starts the shared notification server and streams its state.
pub async fn subscribe_notifications(sink: crate::frb_generated::StreamSink<NotificationCenter>) {
    crate::cli::start();
    crate::notifications::subscribe(sink).await;
}

#[derive(Clone, Debug, PartialEq)]
pub struct NotificationPriorityApp {
    pub id: String,
    pub name: String,
}

/// Settings notification preferences; times are minutes after midnight and
/// days are ISO weekdays (1 Monday) on which the schedule starts.
#[derive(Clone, Debug, PartialEq)]
pub struct NotificationPreferences {
    pub do_not_disturb: bool,
    pub clear_critical: bool,
    pub timeout_seconds: u32,
    pub sounds: bool,
    pub schedule: bool,
    pub schedule_start_minutes: u32,
    pub schedule_end_minutes: u32,
    pub schedule_days: Vec<u32>,
    pub fullscreen: bool,
    pub priority_calls: bool,
    pub priority_apps: Vec<NotificationPriorityApp>,
}

pub async fn notifications_configure(preferences: NotificationPreferences) {
    crate::notifications::configure(preferences).await;
}

/// Retries taking the notification service name without replacing its owner.
pub async fn notifications_retry() {
    crate::notifications::retry();
}

/// Reports whether an output shows a full screen window.
pub async fn notifications_fullscreen(output: String, fullscreen: bool) {
    crate::notifications::fullscreen(output, fullscreen).await;
}

/// Claims the popup stack for an output; false when another output hosts it.
pub async fn notifications_claim_popups(output: String) -> bool {
    crate::notifications::claim_popups(output).await
}

/// Pauses popup expiry while the pointer is over the popups.
pub async fn notifications_hover(hovered: bool) {
    crate::notifications::hover(hovered).await;
}

/// Dismisses one notification, or runs the global clear when `id` is null.
pub async fn notification_dismiss(id: Option<u32>) -> Result<(), String> {
    crate::notifications::dismiss(id).await
}

/// Clears history by urgency and sender, or runs the global clear without filters.
pub async fn notifications_clear(urgency: Option<u8>, group: Option<String>) -> Result<(), String> {
    crate::notifications::clear(urgency, group.as_deref()).await
}

pub async fn notification_invoke(id: u32, action: String) -> Result<(), String> {
    crate::notifications::invoke(id, &action).await
}

pub async fn codexbar_server_port(token: String) -> Option<i32> {
    crate::codexbar::server_port(&token).await
}

pub async fn codexbar_json(kind: String, refresh: bool) -> Result<Option<String>, String> {
    crate::codexbar::json(&kind, refresh).await
}

pub async fn codexbar_notify(provider: String, window: String, remaining: i32) {
    crate::codexbar::notify(&provider, &window, remaining).await
}

#[derive(Clone, Debug)]
pub struct WeatherLocation {
    pub id: Option<i32>,
    pub name: String,
    pub region: Option<String>,
    pub country: Option<String>,
    pub timezone: Option<String>,
    pub latitude: f64,
    pub longitude: f64,
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct WeatherSnapshot {
    pub fetched_at: i64,
    pub timezone: String,
    pub current: Option<WeatherCurrent>,
    pub hourly: Vec<WeatherHour>,
    pub daily: Vec<WeatherDay>,
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct WeatherCurrent {
    pub valid_at: i64,
    pub temperature_c: Option<f64>,
    pub feels_like_c: Option<f64>,
    pub condition: Option<WeatherCondition>,
    pub weather_code: Option<u8>,
    pub humidity_percent: Option<f64>,
    pub wind_kmh: Option<f64>,
    pub wind_direction: Option<f64>,
    pub precipitation_probability: Option<f64>,
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct WeatherHour {
    pub valid_at: i64,
    pub temperature_c: Option<f64>,
    pub condition: Option<WeatherCondition>,
    pub weather_code: Option<u8>,
    pub precipitation_probability: Option<f64>,
    pub precipitation_mm: Option<f64>,
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct WeatherDay {
    pub date: String,
    pub low_c: Option<f64>,
    pub high_c: Option<f64>,
    pub sunrise: Option<i64>,
    pub sunset: Option<i64>,
    pub condition: Option<WeatherCondition>,
    pub weather_code: Option<u8>,
    pub precipitation_probability: Option<f64>,
    pub precipitation_mm: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub enum WeatherCondition {
    Clear,
    PartlyCloudy,
    Cloudy,
    Fog,
    Rain,
    Storm,
    Snow,
    ClearNight,
    PartlyCloudyNight,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum WeatherStatus {
    Fresh,
    Stale,
    Unavailable,
}

#[derive(Clone, Debug)]
pub struct WeatherResult {
    pub status: WeatherStatus,
    pub snapshot: Option<WeatherSnapshot>,
    pub error: Option<String>,
}

pub async fn weather_search(
    query: String,
    language: String,
    country_code: Option<String>,
) -> Result<Vec<WeatherLocation>, String> {
    crate::weather::search(&query, &language, country_code.as_deref()).await
}

pub async fn weather_refresh(
    latitude: f64,
    longitude: f64,
    force: bool,
) -> Result<WeatherResult, String> {
    crate::weather::refresh(latitude, longitude, force).await
}

pub async fn weather_cached(latitude: f64, longitude: f64) -> Result<WeatherResult, String> {
    crate::weather::cached(latitude, longitude).await
}

#[derive(Clone, Debug, PartialEq)]
pub struct CountdownItem {
    pub id: u32,
    pub label: String,
    pub alarm: bool,
    pub ring: bool,
    pub status: String,
    pub due_ms: i64,
    pub left_ms: i64,
    pub total_ms: i64,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct StopwatchState {
    pub accumulated_ms: i64,
    pub started_ms: Option<i64>,
    pub laps_ms: Vec<i64>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct TimeSnapshot {
    pub items: Vec<CountdownItem>,
    pub stopwatch: StopwatchState,
    pub primary: Option<u32>,
    pub pinned: Option<u32>,
    pub show_requests: u32,
    pub can_undo: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct TimePreview {
    pub alarm: bool,
    pub due_ms: i64,
    pub label: String,
}

pub async fn subscribe_time(sink: crate::frb_generated::StreamSink<TimeSnapshot>) {
    crate::time::start();
    let mut updates = crate::time::subscribe().await;
    loop {
        let snapshot = updates.borrow_and_update().clone();
        if sink.add(snapshot).is_err() || updates.changed().await.is_err() {
            break;
        }
    }
}

pub fn time_preview(text: String) -> Result<TimePreview, String> {
    crate::time::preview(&text)
}

pub async fn time_add(text: String, ring: Option<bool>) -> Result<u32, String> {
    crate::time::add(text, ring).await
}

pub async fn time_action(id: u32, action: String) -> Result<(), String> {
    crate::time::action(id, &action).await
}

pub async fn time_undo() -> Result<(), String> {
    crate::time::undo().await
}

pub async fn stopwatch_action(action: String) -> Result<(), String> {
    crate::time::stopwatch_action(&action).await
}

pub async fn time_pin(target: Option<u32>) -> Result<(), String> {
    crate::time::pin(target).await
}

#[derive(Clone, Debug)]
pub struct ShelfItem {
    pub id: u32,
    pub kind: String,
    pub title: String,
    pub path: String,
    pub size: i64,
    pub lines: i32,
    pub added_ms: i64,
    pub auto_staged: bool,
    pub kept: bool,
    pub is_new: bool,
    pub used: bool,
}

#[derive(Clone, Debug, Default)]
pub struct ShelfSnapshot {
    pub items: Vec<ShelfItem>,
    pub can_undo: bool,
    pub show_requests: u32,
    pub error: String,
}

pub async fn subscribe_shelf(sink: crate::frb_generated::StreamSink<ShelfSnapshot>) {
    crate::cli::start();
    crate::shelf::subscribe(sink).await;
}

pub async fn shelf_auto_stage(enabled: bool) {
    crate::shelf::set_auto_stage(enabled).await;
}

pub async fn shelf_add_files(paths: Vec<String>) -> Result<u32, String> {
    let paths = paths.into_iter().map(std::path::PathBuf::from).collect();
    crate::shelf::add_files(paths)
        .await
        .map(|ids| ids.len() as u32)
}

pub async fn shelf_add_text(text: String) -> Result<(), String> {
    crate::shelf::add_text(text).await.map(|_| ())
}

pub async fn shelf_paste() -> Result<u32, String> {
    crate::shelf::paste().await
}

pub async fn shelf_copy(ids: Vec<u32>) -> Result<(), String> {
    crate::shelf::copy(ids).await
}

pub async fn shelf_open(id: u32) -> Result<(), String> {
    crate::shelf::open(id).await
}

/// Opens the file manager with the item selected.
pub async fn shelf_open_location(id: u32) -> Result<(), String> {
    crate::shelf::open_location(id).await
}

pub async fn shelf_edit_text(id: u32, text: String) -> Result<(), String> {
    crate::shelf::edit_text(id, text).await
}

pub async fn shelf_remove(ids: Vec<u32>) -> Result<(), String> {
    crate::shelf::remove(ids).await
}

pub async fn shelf_undo() -> Result<(), String> {
    crate::shelf::undo().await
}

pub async fn shelf_keep(id: u32, keep: bool) -> Result<(), String> {
    crate::shelf::keep(id, keep).await
}

pub async fn shelf_used(ids: Vec<u32>) {
    crate::shelf::used(ids).await;
}

pub async fn shelf_seen() {
    crate::shelf::seen().await;
}

pub async fn shelf_closed() {
    crate::shelf::closed().await;
}

pub async fn shelf_preview(id: u32) -> Result<String, String> {
    crate::shelf::preview(id).await
}

/// The full text of the text items among `ids`, one per line.
pub async fn shelf_text(ids: Vec<u32>) -> Result<String, String> {
    crate::shelf::text(ids).await
}
