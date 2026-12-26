//! Windows: what the media app in front of the system's own media controls plays, and play, pause and skip.
//! Browsers and most players report there; reading it needs no permission.
#![cfg_attr(not(windows), allow(dead_code))]

/// A short name from an application user model id, which may be a file name (`Spotify.exe`), a package
/// (`Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic`) or, for Firefox, a hash of its folder.
fn app_name(id: &str) -> String {
    if id == "308046B0AF4A39CB" {
        return "Firefox".into();
    }
    let id = id.rsplit('!').next().unwrap_or(id);
    let id = id.strip_suffix(".exe").unwrap_or(id);
    id.rsplit(['.', '\\']).next().unwrap_or(id).to_string()
}

#[cfg(windows)]
mod imp {
    use super::app_name;
    use crate::system::Playing;
    use windows::Media::Control::{
        GlobalSystemMediaTransportControlsSession as Session, GlobalSystemMediaTransportControlsSessionManager as Manager,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus as Status,
    };

    /// The session the system's controls would act on; none when nothing plays.
    fn current() -> Option<Session> {
        Manager::RequestAsync().ok()?.join().ok()?.GetCurrentSession().ok()
    }

    pub fn now_playing() -> Option<Playing> {
        let session = current()?;
        let state = match session.GetPlaybackInfo().ok()?.PlaybackStatus().ok()? {
            Status::Playing => "playing",
            Status::Paused => "paused",
            _ => return None,
        };
        let meta = session.TryGetMediaPropertiesAsync().ok()?.join().ok()?;
        let clean = |s: windows::core::Result<windows::core::HSTRING>| {
            s.map(|s| s.to_string_lossy().chars().filter(|c| !c.is_control()).collect::<String>()).unwrap_or_default()
        };
        Some(Playing {
            app: app_name(&clean(session.SourceAppUserModelId())),
            state: state.into(),
            track: clean(meta.Title()),
            artist: clean(meta.Artist()),
        })
    }

    /// `app` is what the dashboard showed: a different player in front now is not the one meant.
    pub fn media(app: &str, action: &str) -> Result<(), String> {
        let session = current()
            .filter(|s| s.SourceAppUserModelId().is_ok_and(|id| app_name(&id.to_string_lossy()) == app))
            .ok_or("the player is gone")?;
        let asked = match action {
            "playpause" => session.TryTogglePlayPauseAsync(),
            "next" => session.TrySkipNextAsync(),
            "previous" => session.TrySkipPreviousAsync(),
            _ => return Err("unknown media action".into()),
        };
        match asked.and_then(|a| a.join()) {
            Ok(true) => Ok(()),
            _ => Err("the player did not answer".into()),
        }
    }
}

#[cfg(windows)]
pub use imp::{media, now_playing};

#[cfg(test)]
mod tests {
    use super::app_name;

    #[test]
    fn a_player_is_named_after_its_id() {
        assert_eq!(app_name("Spotify.exe"), "Spotify");
        assert_eq!(app_name("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify"), "Spotify");
        assert_eq!(app_name("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic"), "ZuneMusic");
        assert_eq!(app_name("chrome"), "chrome");
        assert_eq!(app_name("308046B0AF4A39CB"), "Firefox");
    }
}
