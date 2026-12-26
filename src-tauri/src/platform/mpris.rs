//! Linux: what media players are playing, and play, pause and skip, over MPRIS: the session bus interface
//! that browsers and music and video players offer to the desktop's own controls.

use crate::system::Playing;
use gio::glib::{Variant, VariantDict, VariantTy};
use gio::prelude::*;

const PREFIX: &str = "org.mpris.MediaPlayer2.";
const PATH: &str = "/org/mpris/MediaPlayer2";
const PLAYER: &str = "org.mpris.MediaPlayer2.Player";
/// A player that hangs must not hold the dashboard up.
const WAIT_MS: i32 = 800;

fn call(
    bus: &gio::DBusConnection,
    name: &str,
    path: &str,
    interface: &str,
    method: &str,
    args: Option<&Variant>,
    reply: &str,
) -> Option<Variant> {
    bus.call_sync(
        Some(name),
        path,
        interface,
        method,
        args,
        VariantTy::new(reply).ok(),
        gio::DBusCallFlags::NO_AUTO_START,
        WAIT_MS,
        gio::Cancellable::NONE,
    )
    .ok()
}

fn properties(bus: &gio::DBusConnection, name: &str, interface: &str) -> Option<VariantDict> {
    let reply = call(bus, name, PATH, "org.freedesktop.DBus.Properties", "GetAll", Some(&(interface,).to_variant()), "(a{sv})")?;
    Some(VariantDict::new(Some(&reply.child_value(0))))
}

fn text(dict: &VariantDict, key: &str) -> String {
    let value = dict.lookup_value(key, None).and_then(|v| v.str().map(str::to_string));
    value.unwrap_or_default().chars().filter(|c| !c.is_control()).collect()
}

/// One player's answer: what it plays and in which state. `None` when it has stopped.
fn read(app: String, player: &VariantDict) -> Option<Playing> {
    let state = text(player, "PlaybackStatus").to_lowercase();
    if !matches!(state.as_str(), "playing" | "paused") {
        return None;
    }
    let meta = VariantDict::new(player.lookup_value("Metadata", None).as_ref());
    let artists = meta.lookup_value("xesam:artist", None).and_then(|v| v.get::<Vec<String>>()).unwrap_or_default();
    let artist = artists.join(", ").chars().filter(|c| !c.is_control()).collect();
    Some(Playing { app, state, track: text(&meta, "xesam:title"), artist })
}

/// Every player on the bus that has not stopped, with its bus name.
fn players(bus: &gio::DBusConnection) -> Vec<(String, Playing)> {
    let Some(names) = call(bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames", None, "(as)") else {
        return Vec::new();
    };
    let mut names: Vec<String> = names.child_value(0).get().unwrap_or_default();
    names.retain(|n| n.starts_with(PREFIX));
    names.sort();
    names
        .into_iter()
        .take(8)
        .filter_map(|name| {
            let identity = properties(bus, &name, "org.mpris.MediaPlayer2").map(|d| text(&d, "Identity")).unwrap_or_default();
            // `org.mpris.MediaPlayer2.firefox.instance_1_23` is `firefox` when the player gives no name.
            let app = if identity.is_empty() { name[PREFIX.len()..].split('.').next().unwrap_or_default().to_string() } else { identity };
            let playing = read(app, &properties(bus, &name, PLAYER)?)?;
            Some((name, playing))
        })
        .collect()
}

fn bus() -> Option<gio::DBusConnection> {
    gio::bus_get_sync(gio::BusType::Session, gio::Cancellable::NONE).ok()
}

/// Whether there is a session bus to ask.
pub fn readable() -> bool {
    std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some()
        || std::env::var_os("XDG_RUNTIME_DIR").is_some_and(|d| std::path::Path::new(&d).join("bus").exists())
}

/// The player that is playing, else the first paused one.
pub fn now_playing() -> Option<Playing> {
    pick(players(&bus()?).into_iter().map(|(_, p)| p).collect())
}

fn pick(mut players: Vec<Playing>) -> Option<Playing> {
    let at = players.iter().position(|p| p.state == "playing").unwrap_or(0);
    (at < players.len()).then(|| players.swap_remove(at))
}

/// play/pause, next or previous track in the player the dashboard showed as `app`.
pub fn media(app: &str, action: &str) -> Result<(), String> {
    let method = match action {
        "playpause" => "PlayPause",
        "next" => "Next",
        "previous" => "Previous",
        _ => return Err("unknown media action".into()),
    };
    let bus = bus().ok_or("there is no session bus")?;
    // Two windows of one browser answer to the same name: the one that plays is meant.
    let mut matching: Vec<_> = players(&bus).into_iter().filter(|(_, p)| p.app == app).collect();
    matching.sort_by_key(|(_, p)| p.state != "playing");
    let (name, _) = matching.into_iter().next().ok_or("the player is gone")?;
    call(&bus, &name, PATH, PLAYER, method, None, "()").map(|_| ()).ok_or_else(|| "the player did not answer".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn player(state: &str, title: &str) -> VariantDict {
        let meta = VariantDict::new(None);
        meta.insert("xesam:title", title);
        meta.insert("xesam:artist", vec!["A".to_string(), "B".to_string()]);
        let d = VariantDict::new(None);
        d.insert("PlaybackStatus", state);
        d.insert_value("Metadata", &meta.end());
        d
    }

    #[test]
    fn a_player_is_read_and_the_playing_one_wins() {
        let playing = read("mpv".into(), &player("Playing", "Song\u{1b}")).expect("playing");
        assert_eq!((playing.state.as_str(), playing.track.as_str(), playing.artist.as_str()), ("playing", "Song", "A, B"));
        assert!(read("mpv".into(), &player("Stopped", "Song")).is_none());
        let paused = read("vlc".into(), &player("Paused", "Other")).expect("paused");
        assert_eq!(pick(vec![paused, playing]).map(|p| p.app).as_deref(), Some("mpv"));
        assert!(pick(Vec::new()).is_none());
    }
}
