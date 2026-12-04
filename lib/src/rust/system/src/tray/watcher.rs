use flutter_rust_bridge::for_generated::futures::StreamExt;
use std::collections::BTreeMap;
use std::sync::Arc;
use tokio::sync::{Mutex, OnceCell};
use zbus::fdo::{DBusProxy, Error, NameOwnerChangedStream, Result};
use zbus::names::BusName;
use zbus::object_server::SignalEmitter;

use super::{MAX_TRAY_ITEMS, WATCHER_PATH, target};

const MAX_ITEMS_PER_OWNER: usize = 16;
const MAX_ITEM_PATH_BYTES: usize = 4096;

type OwnerCheck = Arc<OnceCell<Result<bool>>>;

enum Registration {
    Pending(OwnerCheck),
    Registered,
}

#[derive(Default)]
struct Registry(BTreeMap<String, Registration>);

impl Registry {
    fn reserve(&mut self, sender: &str, id: &str) -> Result<Option<OwnerCheck>> {
        match self.0.get(id) {
            Some(Registration::Registered) => return Ok(None),
            Some(Registration::Pending(check)) => return Ok(Some(check.clone())),
            None => {}
        }
        let prefix = format!("{sender}/");
        if self.0.len() >= MAX_TRAY_ITEMS
            || self.0.keys().filter(|id| id.starts_with(&prefix)).count() >= MAX_ITEMS_PER_OWNER
        {
            return Err(Error::LimitsExceeded(
                "Tray registration limit reached".into(),
            ));
        }
        let check = OwnerCheck::default();
        self.0
            .insert(id.into(), Registration::Pending(check.clone()));
        Ok(Some(check))
    }

    fn finish(&mut self, id: &str, check: &OwnerCheck, live: &Result<bool>) -> Result<bool> {
        if let Some(registration) = self.0.get_mut(id) {
            if matches!(registration, Registration::Registered) {
                return Ok(false);
            }
            if matches!(registration, Registration::Pending(current) if Arc::ptr_eq(current, check))
            {
                if matches!(live, Ok(true)) {
                    *registration = Registration::Registered;
                    return Ok(true);
                }
                self.0.remove(id);
            }
        }
        live.clone()?;
        Err(Error::NameHasNoOwner("Tray owner disconnected".into()))
    }

    fn registered(&self) -> Vec<String> {
        self.0
            .iter()
            .filter(|(_, registration)| matches!(registration, Registration::Registered))
            .map(|(id, _)| id.clone())
            .collect()
    }

    fn remove_owner(&mut self, sender: &str) -> Vec<String> {
        let prefix = format!("{sender}/");
        self.0
            .extract_if(.., |id, _| id.starts_with(&prefix))
            .filter(|(_, registration)| matches!(registration, Registration::Registered))
            .map(|(id, _)| id)
            .collect()
    }
}

#[derive(Clone, Default)]
pub(super) struct Watcher {
    items: Arc<Mutex<Registry>>,
}

impl Watcher {
    pub(super) async fn serve(connection: &zbus::Connection) -> zbus::Result<()> {
        let watcher = Self::default();
        let dbus = DBusProxy::new(connection).await?;
        let changes = dbus
            .receive_name_owner_changed_with_args(&[(2, "")])
            .await?;
        let emitter = SignalEmitter::new(connection, WATCHER_PATH)?.into_owned();
        connection
            .object_server()
            .at(WATCHER_PATH, watcher.clone())
            .await?;
        tokio::spawn(watcher.watch_owner_loss(changes, emitter));
        Ok(())
    }

    async fn watch_owner_loss(
        self,
        mut changes: NameOwnerChangedStream,
        emitter: SignalEmitter<'static>,
    ) {
        while let Some(change) = changes.next().await {
            if change
                .message()
                .header()
                .sender()
                .is_none_or(|sender| sender.as_str() != "org.freedesktop.DBus")
            {
                continue;
            }
            if let Ok(args) = change.args()
                && let BusName::Unique(sender) = args.name()
                && args.old_owner().as_ref() == Some(sender)
                && args.new_owner().is_none()
            {
                let mut items = self.items.lock().await;
                for id in items.remove_owner(sender.as_str()) {
                    let _ = Self::status_notifier_item_unregistered(&emitter, &id).await;
                }
            }
        }
        self.items.lock().await.0.clear();
    }
}

#[zbus::interface(name = "org.kde.StatusNotifierWatcher")]
impl Watcher {
    async fn register_status_notifier_item(
        &self,
        service: String,
        #[zbus(header)] header: zbus::message::Header<'_>,
        #[zbus(signal_emitter)] emitter: SignalEmitter<'_>,
    ) -> Result<()> {
        let sender = header
            .sender()
            .ok_or_else(|| Error::InvalidArgs("Missing sender".into()))?;
        let dbus = DBusProxy::new(emitter.connection()).await?;
        let id = if service.starts_with('/') {
            if service.len() > MAX_ITEM_PATH_BYTES {
                return Err(Error::LimitsExceeded("Tray item path is too long".into()));
            }
            format!("{sender}{service}")
        } else {
            let name = BusName::try_from(service)
                .map_err(|error| Error::InvalidArgs(error.to_string()))?;
            if dbus.get_name_owner(name).await?.as_str() != sender.as_str() {
                return Err(Error::AccessDenied(
                    "Tray service belongs to another client".into(),
                ));
            }
            format!("{sender}/StatusNotifierItem")
        };
        target(&id).map_err(Error::InvalidArgs)?;
        let Some(check) = self.items.lock().await.reserve(sender.as_str(), &id)? else {
            return Ok(());
        };
        // Owner loss can remove the reservation while the bus responds.
        let live = check
            .get_or_init(|| dbus.name_has_owner(BusName::Unique(sender.clone())))
            .await;
        let mut items = self.items.lock().await;
        if items.finish(&id, &check, live)? {
            Self::status_notifier_item_registered(&emitter, &id).await?;
        }
        Ok(())
    }

    async fn register_status_notifier_host(&self, _service: String) {}

    #[zbus(property)]
    async fn registered_status_notifier_items(&self) -> Vec<String> {
        self.items.lock().await.registered()
    }
    #[zbus(property)]
    fn is_status_notifier_host_registered(&self) -> bool {
        true
    }
    #[zbus(property)]
    fn protocol_version(&self) -> i32 {
        0
    }
    #[zbus(signal)]
    async fn status_notifier_item_registered(
        emitter: &SignalEmitter<'_>,
        service: &str,
    ) -> zbus::Result<()>;
    #[zbus(signal)]
    async fn status_notifier_item_unregistered(
        emitter: &SignalEmitter<'_>,
        service: &str,
    ) -> zbus::Result<()>;
    #[zbus(signal)]
    async fn status_notifier_host_registered(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn admissions_enforce_owner_and_global_limits_without_replacing_items() {
        let mut registry = Registry::default();
        for index in 0..MAX_TRAY_ITEMS {
            if index == MAX_ITEMS_PER_OWNER {
                assert!(matches!(
                    registry.reserve(":1.0", ":1.0/OneMore"),
                    Err(Error::LimitsExceeded(_))
                ));
            }
            let owner = format!(":1.{}", index / MAX_ITEMS_PER_OWNER);
            let id = format!("{owner}/Item{index}");
            let check = registry.reserve(&owner, &id).unwrap().unwrap();
            assert!(registry.finish(&id, &check, &Ok(true)).unwrap());
        }

        assert!(matches!(
            registry.reserve(":1.999", ":1.999/NewItem"),
            Err(Error::LimitsExceeded(_))
        ));
        assert!(registry.reserve(":1.0", ":1.0/Item0").unwrap().is_none());
        assert_eq!(registry.registered().len(), MAX_TRAY_ITEMS);
        assert_eq!(registry.remove_owner(":1.0").len(), MAX_ITEMS_PER_OWNER);
        assert!(registry.reserve(":1.999", ":1.999/NewItem").is_ok());
    }

    #[test]
    fn owner_loss_cancels_pending_and_registered_items_without_affecting_other_owners() {
        let mut registry = Registry::default();
        for (owner, id) in [(":1.2", ":1.2/Ready"), (":1.22", ":1.22/Ready")] {
            let check = registry.reserve(owner, id).unwrap().unwrap();
            assert!(registry.finish(id, &check, &Ok(true)).unwrap());
        }
        let pending = ":1.2/Pending";
        let check = registry.reserve(":1.2", pending).unwrap().unwrap();
        let duplicate = registry.reserve(":1.2", pending).unwrap().unwrap();
        assert!(Arc::ptr_eq(&check, &duplicate));
        assert_eq!(registry.registered(), [":1.2/Ready", ":1.22/Ready"]);

        assert_eq!(registry.remove_owner(":1.2"), [":1.2/Ready"]);
        assert!(registry.finish(pending, &check, &Ok(true)).is_err());
        let delayed = registry.reserve(":1.2", pending).unwrap().unwrap();
        assert!(registry.finish(pending, &delayed, &Ok(false)).is_err());
        assert!(!registry.0.contains_key(pending));
        assert_eq!(registry.registered(), [":1.22/Ready"]);
    }
}
