//! Sends Bar's own notifications through the session notification server.

use super::{NAME, PATH};
use flutter_rust_bridge::for_generated::futures::StreamExt;
use std::collections::HashMap;
use std::sync::OnceLock;
use std::time::Duration;
use tokio::sync::{Mutex, OnceCell, broadcast};
use tokio::time::{sleep, timeout};
use zbus::names::UniqueName;
use zbus::zvariant::Value;
use zbus::{Connection, OwnedGuid, Proxy};

const TIMEOUT: Duration = Duration::from_secs(5);
const DESKTOP_ENTRY: &str = "top.remya.bar";
pub(super) const ALARM_HINT: &str = "x-remya-fullscreen-alarm";
static CONNECTION: Mutex<OnceCell<Connection>> = Mutex::const_new(OnceCell::const_new());

#[derive(Clone, Debug, Default)]
pub(crate) struct Message {
    pub summary: String,
    pub body: String,
    pub urgency: u8,
    pub actions: Vec<(String, String)>,
    pub sound_name: Option<String>,
    pub suppress_sound: bool,
    pub transient: bool,
    pub fullscreen_alarm: bool,
    pub replaces: u32,
    pub timeout_ms: i32,
}

#[derive(Clone, Debug)]
pub(crate) enum Event {
    Action { id: u32, key: String },
    Closed { id: u32, reason: u32 },
}

async fn connection() -> zbus::Result<Connection> {
    let mut cached = CONNECTION.lock().await;
    if cached.get().is_some_and(Connection::is_closed) {
        cached.take();
    }
    cached.get_or_try_init(Connection::session).await.cloned()
}

pub(super) async fn is_sender(server_guid: &OwnedGuid, sender: &UniqueName<'_>) -> bool {
    CONNECTION
        .lock()
        .await
        .get()
        .is_some_and(|client| matches_client(client, server_guid, sender))
}

pub(super) fn matches_client(
    client: &Connection,
    server_guid: &OwnedGuid,
    sender: &UniqueName<'_>,
) -> bool {
    !client.is_closed()
        && client.server_guid() == server_guid
        && client
            .unique_name()
            .is_some_and(|name| name.inner() == sender)
}

pub(crate) async fn send(message: Message) -> Result<u32, String> {
    timeout(TIMEOUT, async {
        let mut hints = HashMap::from([
            ("urgency", Value::from(message.urgency)),
            ("desktop-entry", Value::from(DESKTOP_ENTRY)),
        ]);
        if let Some(sound) = message.sound_name.as_deref() {
            hints.insert("sound-name", Value::from(sound));
        }
        if message.suppress_sound {
            hints.insert("suppress-sound", Value::from(true));
        }
        if message.transient {
            hints.insert("transient", Value::from(true));
        }
        if message.fullscreen_alarm {
            hints.insert(ALARM_HINT, Value::from(true));
        }
        let actions: Vec<_> = message
            .actions
            .into_iter()
            .flat_map(|(key, label)| [key, label])
            .collect();
        let reply = connection()
            .await?
            .call_method(
                Some(NAME),
                PATH,
                Some(NAME),
                "Notify",
                &(
                    "Remy'a Bar",
                    message.replaces,
                    DESKTOP_ENTRY,
                    message.summary,
                    message.body,
                    actions,
                    hints,
                    message.timeout_ms,
                ),
            )
            .await?;
        reply.body().deserialize::<u32>()
    })
    .await
    .map_err(|_| "Notification request timed out".to_string())?
    .map_err(|error| error.to_string())
}

pub(crate) async fn close(id: u32) {
    let _ = timeout(TIMEOUT, async {
        connection()
            .await?
            .call_method(Some(NAME), PATH, Some(NAME), "CloseNotification", &(id,))
            .await
    })
    .await;
}

pub(crate) fn events() -> broadcast::Receiver<Event> {
    static EVENTS: OnceLock<broadcast::Sender<Event>> = OnceLock::new();
    EVENTS
        .get_or_init(|| {
            let (sender, _) = broadcast::channel(64);
            tokio::spawn(watch(sender.clone()));
            sender
        })
        .subscribe()
}

async fn watch(sender: broadcast::Sender<Event>) {
    loop {
        let stream = timeout(TIMEOUT, async {
            Proxy::new(&connection().await?, NAME, PATH, NAME)
                .await?
                .receive_all_signals()
                .await
        })
        .await;
        if let Ok(Ok(mut stream)) = stream {
            while let Some(message) = stream.next().await {
                let body = message.body();
                let event = match message.header().member().map(|member| member.as_str()) {
                    Some("ActionInvoked") => body
                        .deserialize()
                        .ok()
                        .map(|(id, key)| Event::Action { id, key }),
                    Some("NotificationClosed") => body
                        .deserialize()
                        .ok()
                        .map(|(id, reason)| Event::Closed { id, reason }),
                    _ => None,
                };
                if let Some(event) = event {
                    let _ = sender.send(event);
                }
            }
        }
        sleep(TIMEOUT).await;
    }
}
