//! D-Bus methods and owner-directed notification signals.

use super::delivery::play_sound;
use super::payload::{
    hint_bool, hint_byte, hint_int, hint_string, image_data, parse_actions, parse_body,
    validate_inputs, validate_wire_size,
};
use super::{
    CLOSED, EXPIRED, HISTORY_LIMIT, NotificationSnapshot, PATH, Recipient, daemon, publish, send,
};
use chrono::Local;
use std::collections::HashMap;
use std::time::{SystemTime, UNIX_EPOCH};
use tokio::sync::watch;
use zbus::message::{Header, Message};
use zbus::names::{BusName, InterfaceName, MemberName, UniqueName};
use zbus::object_server::{DispatchResult2, Interface, SignalEmitter};
use zbus::zvariant::{OwnedValue, Value};
use zbus::{Connection, ObjectServer, fdo};

pub(super) fn notification_emitter(
    connection: Option<&zbus::Connection>,
    recipient: &Recipient,
) -> Option<SignalEmitter<'static>> {
    let owner = recipient.owner.as_deref()?.to_owned();
    Some(
        SignalEmitter::new(connection?, PATH)
            .expect("notification object path")
            .set_destination(BusName::Unique(owner)),
    )
}

pub(super) async fn closed(
    connection: Option<zbus::Connection>,
    recipients: Vec<Recipient>,
    reason: u32,
) {
    for recipient in recipients {
        if let Some(emitter) = notification_emitter(connection.as_ref(), &recipient)
            && let Err(error) = Server::notification_closed(&emitter, recipient.id, reason).await
        {
            eprintln!("Notification signal NotificationClosed: {error}");
        }
    }
}

fn sender<'a>(header: &'a Header<'_>) -> zbus::fdo::Result<&'a UniqueName<'a>> {
    header.sender().ok_or_else(|| {
        zbus::fdo::Error::AccessDenied("Notification requires a D-Bus sender".into())
    })
}

pub(super) struct Server {
    pub(super) ready: watch::Receiver<bool>,
}

impl Server {
    pub(super) async fn wait_until_ready(&self) -> zbus::fdo::Result<()> {
        self.ready
            .clone()
            .wait_for(|ready| *ready)
            .await
            .map(|_| ())
            .map_err(|_| zbus::fdo::Error::Failed("Notification service startup failed".into()))
    }
}

#[zbus::interface(name = "org.freedesktop.Notifications", spawn = false)]
impl Server {
    #[allow(clippy::too_many_arguments)]
    async fn notify(
        &self,
        app_name: String,
        replaces_id: u32,
        app_icon: String,
        summary: String,
        body: String,
        actions: Vec<String>,
        hints: HashMap<String, OwnedValue>,
        expire_timeout: i32,
        #[zbus(header)] header: Header<'_>,
        #[zbus(connection)] connection: &Connection,
    ) -> zbus::fdo::Result<u32> {
        validate_inputs(&app_name, &app_icon, &summary, &body, &actions, &hints)?;
        let sender = sender(&header)?;
        self.wait_until_ready().await?;
        let urgency = hint_byte(&hints, "urgency")
            .filter(|value| *value <= 2)
            .unwrap_or(1);
        let fullscreen_alarm = urgency == 2
            && hint_bool(&hints, send::ALARM_HINT)
            && send::is_sender(connection.server_guid(), sender).await;
        let (image_argb, image_width, image_height) = ["image-data", "image_data", "icon_data"]
            .iter()
            .find_map(|key| hints.get(*key).and_then(image_data))
            .unwrap_or_default();
        let (actions, default_action) = parse_actions(actions);
        let snapshot = NotificationSnapshot {
            id: 0,
            app_name,
            app_icon,
            desktop_entry: hint_string(&hints, "desktop-entry").unwrap_or_default(),
            summary,
            body: parse_body(&body),
            actions,
            default_action,
            urgency,
            received_unix_ms: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map_or(0, |time| time.as_millis() as i64),
            image_argb,
            image_width,
            image_height,
            image_path: ["image-path", "image_path"]
                .iter()
                .find_map(|key| hint_string(&hints, key))
                .unwrap_or_default(),
            progress: hint_int(&hints, "value").map(|value| value.clamp(0, 100)),
            popup: false,
            breakthrough: false,
            fullscreen_alarm,
            popup_sequence: 0,
            transient: hint_bool(&hints, "transient"),
            resident: hint_bool(&hints, "resident"),
            category: hint_string(&hints, "category").unwrap_or_default(),
        };
        let suppress_sound = hint_bool(&hints, "suppress-sound");
        let sound_file = hint_string(&hints, "sound-file");
        let sound_name = hint_string(&hints, "sound-name");
        drop(hints);

        let mut daemon = daemon().lock().await;
        let mut dropped = daemon.refresh_quiet(Local::now().naive_local());
        let timeout = daemon.timeout(expire_timeout);
        let (index, is_new) = daemon.receive(snapshot, replaces_id, sender, timeout);
        let item = &daemon.entries[index].snapshot;
        let id = item.id;
        // Updates such as progress stay silent.
        if is_new && item.popup && daemon.preferences.sounds && !suppress_sound {
            play_sound(sound_file, sound_name);
        }
        // A restored countdown can arrive before settings load. Keep it until
        // it can be shown. Other transients have no place in history.
        if item.transient && !item.popup && !item.fullscreen_alarm {
            dropped.push(daemon.entries.remove(index).recipient());
        }
        while daemon.entries.len() > HISTORY_LIMIT {
            dropped.push(daemon.entries.pop().unwrap().recipient());
        }
        let removed = dropped.iter().map(|item| item.id).collect::<Vec<_>>();
        daemon.save_history(Some(id), &removed);
        publish(&mut daemon);
        let connection = daemon.connection.clone();
        drop(daemon);
        if !dropped.is_empty() {
            tokio::spawn(closed(connection, dropped, EXPIRED));
        }
        Ok(id)
    }

    async fn close_notification(
        &self,
        id: u32,
        #[zbus(header)] header: Header<'_>,
    ) -> zbus::fdo::Result<()> {
        let sender = sender(&header)?;
        self.wait_until_ready().await?;
        let mut daemon = daemon().lock().await;
        if let Some(recipient) = daemon.close_owned(id, sender) {
            daemon.save_history(None, &[id]);
            publish(&mut daemon);
            let connection = daemon.connection.clone();
            drop(daemon);
            tokio::spawn(closed(connection, vec![recipient], CLOSED));
        }
        Ok(())
    }

    fn get_capabilities(&self) -> Vec<&'static str> {
        vec![
            "actions",
            "sound",
            "body",
            "body-markup",
            "body-hyperlinks",
            "icon-static",
            "persistence",
        ]
    }

    fn get_server_information(&self) -> (&'static str, &'static str, &'static str, &'static str) {
        ("Remy'a Bar", "Remy'a", env!("CARGO_PKG_VERSION"), "1.2")
    }

    #[zbus(signal)]
    async fn notification_closed(
        emitter: &zbus::object_server::SignalEmitter<'_>,
        id: u32,
        reason: u32,
    ) -> zbus::Result<()>;

    #[zbus(signal)]
    pub(super) async fn action_invoked(
        emitter: &zbus::object_server::SignalEmitter<'_>,
        id: u32,
        action_key: &str,
    ) -> zbus::Result<()>;
}

/// Checks the wire size before the generated interface decodes Notify arguments.
pub(super) struct BoundedServer(pub(super) Server);

#[zbus::export::async_trait::async_trait]
impl Interface for BoundedServer {
    fn name() -> InterfaceName<'static> {
        Server::name()
    }

    fn spawn_tasks_for_methods(&self) -> bool {
        self.0.spawn_tasks_for_methods()
    }

    fn call<'call>(
        &'call self,
        server: &'call ObjectServer,
        connection: &'call Connection,
        message: &'call Message,
        name: MemberName<'call>,
    ) -> DispatchResult2<'call> {
        if name.as_str() == "Notify"
            && let Err(error) = validate_wire_size(message.primary_header().body_len())
        {
            return DispatchResult2::new_async(connection, message, async { Err::<(), _>(error) });
        }
        self.0.call(server, connection, message, name)
    }

    fn call_mut<'call>(
        &'call mut self,
        server: &'call ObjectServer,
        connection: &'call Connection,
        message: &'call Message,
        name: MemberName<'call>,
    ) -> DispatchResult2<'call> {
        self.0.call_mut(server, connection, message, name)
    }

    fn introspect_to_writer(&self, writer: &mut dyn std::fmt::Write, level: usize) {
        self.0.introspect_to_writer(writer, level);
    }

    async fn get(
        &self,
        name: &str,
        server: &ObjectServer,
        connection: &Connection,
        header: Option<&Header<'_>>,
        emitter: &SignalEmitter<'_>,
    ) -> Option<fdo::Result<OwnedValue>> {
        self.0.get(name, server, connection, header, emitter).await
    }

    async fn get_all(
        &self,
        server: &ObjectServer,
        connection: &Connection,
        header: Option<&Header<'_>>,
        emitter: &SignalEmitter<'_>,
    ) -> fdo::Result<HashMap<String, OwnedValue>> {
        self.0.get_all(server, connection, header, emitter).await
    }

    async fn set_mut(
        &mut self,
        name: &str,
        value: &Value<'_>,
        server: &ObjectServer,
        connection: &Connection,
        header: Option<&Header<'_>>,
        emitter: &SignalEmitter<'_>,
    ) -> Option<fdo::Result<()>> {
        self.0
            .set_mut(name, value, server, connection, header, emitter)
            .await
    }
}
