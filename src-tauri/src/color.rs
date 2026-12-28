//! Colour on a Mac: a see-through colour over the menu bar, and the screen's colour picker.

use crate::settings::TintSettings;

/// What the menu bar gets: the colour at its left and right ends (the same for one colour), how solid it
/// is in percent, and whether a line runs along the bottom.
#[derive(Clone, Debug, PartialEq)]
pub struct Paint {
    pub from: [u8; 3],
    pub to: [u8; 3],
    pub opacity: u32,
    pub line: bool,
}

const TROUBLE_RED: [u8; 3] = [255, 59, 48];

/// The parts of "#rrggbb"; the "#" may be left out, as a shell would read it as a comment.
pub fn rgb(text: &str) -> Option<[u8; 3]> {
    let text = text.trim();
    let digits = text.strip_prefix('#').unwrap_or(text);
    if digits.len() != 6 || !digits.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let n = u32::from_str_radix(digits, 16).ok()?;
    let [_, r, g, b] = n.to_be_bytes();
    Some([r, g, b])
}

/// A colour as it is kept: "#rrggbb" in lower case.
pub fn hex(text: &str) -> Option<String> {
    rgb(text).map(|[r, g, b]| format!("#{r:02x}{g:02x}{b:02x}"))
}

/// What to draw for these settings. `trouble`: the internet is down or the battery is low.
pub fn paint(cfg: &TintSettings, trouble: bool) -> Option<Paint> {
    if trouble && cfg.trouble {
        // Red has to be seen, however faint the usual colour is.
        return Some(Paint { from: TROUBLE_RED, to: TROUBLE_RED, opacity: cfg.opacity.max(30), line: cfg.line });
    }
    let from = rgb(&cfg.color)?;
    let to = match cfg.style.as_str() {
        "solid" => from,
        "gradient" => rgb(&cfg.color2)?,
        _ => return None,
    };
    Some(Paint { from, to, opacity: cfg.opacity, line: cfg.line })
}

/// Whether the settings ask for anything now or may later, so the menu bar has to be looked after.
pub fn wanted(cfg: &TintSettings) -> bool {
    cfg.style != "off" || cfg.trouble
}

/// Whether something is wrong that the menu bar turns red for. `battery` is (percent, on the adapter);
/// `low` is the low-battery alert's level, 20% where that alert is off.
pub fn trouble(offline: bool, battery: Option<(f32, bool)>, low: u32) -> bool {
    let low = if low > 0 { low } else { 20 };
    offline || battery.is_some_and(|(percent, on_ac)| !on_ac && percent <= low as f32)
}

/// Where a screen's menu bar is, from its frame and the part apps may use (AppKit: [x, y, width,
/// height] from the bottom left). `None` where it has none, as with a menu bar that hides itself.
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub fn strip(frame: [f64; 4], visible: [f64; 4]) -> Option<[f64; 4]> {
    let top = frame[1] + frame[3];
    let height = top - (visible[1] + visible[3]);
    (15.0..=60.0).contains(&height).then(|| [frame[0], top - height, frame[2], height])
}

/// Draws `paint` over every screen's menu bar, or takes it away. Main thread only; does nothing when
/// what is on screen already is right.
#[cfg(not(target_os = "macos"))]
pub fn show(_: Option<&Paint>) {}

/// Opens the screen's colour picker; the colour clicked is copied as "#rrggbb". Main thread only.
#[cfg(not(target_os = "macos"))]
pub fn pick() {}

#[cfg(target_os = "macos")]
pub use mac::{pick, show};

#[cfg(target_os = "macos")]
mod mac {
    use super::{strip, Paint};
    use block2::RcBlock;
    use objc2::rc::Retained;
    use objc2::runtime::Bool;
    use objc2::{AnyThread, MainThreadMarker, MainThreadOnly};
    use objc2_app_kit::{
        NSBackingStoreType, NSBezierPath, NSColor, NSColorSampler, NSColorSpace, NSGradient, NSImage, NSImageScaling, NSImageView,
        NSPasteboard, NSPasteboardTypeString, NSScreen, NSStatusWindowLevel, NSWindow, NSWindowCollectionBehavior, NSWindowStyleMask,
    };
    use objc2_foundation::{NSPoint, NSRect, NSSize, NSString};
    use std::cell::RefCell;

    #[derive(Default)]
    struct Drawn {
        strips: Vec<[f64; 4]>,
        paint: Option<Paint>,
        windows: Vec<Retained<NSWindow>>,
    }

    thread_local! {
        static DRAWN: RefCell<Drawn> = RefCell::default();
    }

    fn color(rgb: [u8; 3], alpha: f64) -> Retained<NSColor> {
        let [r, g, b] = rgb.map(|c| f64::from(c) / 255.0);
        NSColor::colorWithSRGBRed_green_blue_alpha(r, g, b, alpha)
    }

    /// The colour as a picture of any size.
    fn picture(paint: &Paint, size: NSSize) -> Retained<NSImage> {
        let paint = paint.clone();
        let draw = RcBlock::new(move |rect: NSRect| -> Bool {
            let alpha = f64::from(paint.opacity) / 100.0;
            let (from, to) = (color(paint.from, alpha), color(paint.to, alpha));
            if let Some(gradient) = NSGradient::initWithStartingColor_endingColor(NSGradient::alloc(), &from, &to) {
                gradient.drawInRect_angle(rect, 0.0);
            }
            if paint.line {
                // Unflipped, so y 0 is the bottom edge.
                color(paint.from, 0.9).setFill();
                NSBezierPath::fillRect(NSRect::new(rect.origin, NSSize::new(rect.size.width, 1.5)));
            }
            Bool::YES
        });
        NSImage::imageWithSize_flipped_drawingHandler(size, false, &draw)
    }

    fn window(mtm: MainThreadMarker, at: [f64; 4], paint: &Paint) -> Retained<NSWindow> {
        let size = NSSize::new(at[2], at[3]);
        let frame = NSRect::new(NSPoint::new(at[0], at[1]), size);
        // SAFETY: the designated initializer, on the main thread, for a window this module keeps.
        let w = unsafe {
            NSWindow::initWithContentRect_styleMask_backing_defer(
                NSWindow::alloc(mtm),
                frame,
                NSWindowStyleMask::Borderless,
                NSBackingStoreType::Buffered,
                false,
            )
        };
        // SAFETY: `Retained` owns the window, so closing it must not release it a second time.
        unsafe { w.setReleasedWhenClosed(false) };
        w.setOpaque(false);
        w.setBackgroundColor(Some(&NSColor::clearColor()));
        w.setHasShadow(false);
        // Every click goes through to the menu bar below.
        w.setIgnoresMouseEvents(true);
        // Just above the icons, and below every menu and panel. Not in full-screen spaces, which have no
        // menu bar of their own.
        w.setLevel(NSStatusWindowLevel + 1);
        w.setCollectionBehavior(
            NSWindowCollectionBehavior::CanJoinAllSpaces
                | NSWindowCollectionBehavior::Stationary
                | NSWindowCollectionBehavior::IgnoresCycle,
        );
        let view = NSImageView::initWithFrame(NSImageView::alloc(mtm), NSRect::new(NSPoint::new(0.0, 0.0), size));
        view.setImageScaling(NSImageScaling::ScaleAxesIndependently);
        view.setImage(Some(&picture(paint, size)));
        w.setContentView(Some(&view));
        w.orderFrontRegardless();
        w
    }

    pub fn show(paint: Option<&Paint>) {
        let Some(mtm) = MainThreadMarker::new() else { return };
        let strips: Vec<[f64; 4]> = if paint.is_none() {
            Vec::new()
        } else {
            NSScreen::screens(mtm)
                .iter()
                .filter_map(|screen| {
                    let (f, v) = (screen.frame(), screen.visibleFrame());
                    strip([f.origin.x, f.origin.y, f.size.width, f.size.height], [v.origin.x, v.origin.y, v.size.width, v.size.height])
                })
                .collect()
        };
        DRAWN.with(|drawn| {
            let mut drawn = drawn.borrow_mut();
            if drawn.strips == strips && drawn.paint.as_ref() == paint {
                return;
            }
            for w in drawn.windows.drain(..) {
                w.orderOut(None);
                w.close();
            }
            drawn.windows = paint.map_or_else(Vec::new, |p| strips.iter().map(|at| window(mtm, *at, p)).collect());
            drawn.paint = paint.cloned();
            drawn.strips = strips;
        });
    }

    pub fn pick() {
        let picked = RcBlock::new(|chosen: *mut NSColor| {
            // SAFETY: AppKit passes nil (Escape) or a colour that lives through this call.
            let Some(chosen) = (unsafe { chosen.as_ref() }) else { return };
            let Some(srgb) = chosen.colorUsingColorSpace(&NSColorSpace::sRGBColorSpace()) else { return };
            let byte = |c: f64| (c * 255.0).round().clamp(0.0, 255.0) as u8;
            let text = format!("#{:02x}{:02x}{:02x}", byte(srgb.redComponent()), byte(srgb.greenComponent()), byte(srgb.blueComponent()));
            let board = NSPasteboard::generalPasteboard();
            board.clearContents();
            // SAFETY: the type constant is AppKit's own string.
            board.setString_forType(&NSString::from_str(&text), unsafe { NSPasteboardTypeString });
            crate::alerts::notify("Colour copied", &text);
        });
        // SAFETY: the sampler keeps itself until the picking ends, and calls back on the main thread.
        unsafe { NSColorSampler::new().showSamplerWithSelectionHandler(&picked) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cfg(style: &str) -> TintSettings {
        TintSettings { style: style.into(), ..TintSettings::default() }
    }

    #[test]
    fn colours_are_read_with_and_without_the_hash_and_nothing_else() {
        assert_eq!(rgb("#0A84ff"), Some([10, 132, 255]));
        assert_eq!(hex(" 0A84FF "), Some("#0a84ff".into()));
        for wrong in ["", "#fff", "#12345g", "#1234567", "blue", "#+12345"] {
            assert_eq!(rgb(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn a_style_paints_its_colours_and_off_paints_nothing() {
        assert_eq!(paint(&cfg("off"), false), None);
        assert_eq!(paint(&cfg("solid"), false).map(|p| (p.from, p.to, p.opacity)), Some(([10, 132, 255], [10, 132, 255], 25)));
        assert_eq!(paint(&cfg("gradient"), false).map(|p| p.to), Some([191, 90, 242]));
    }

    #[test]
    fn trouble_turns_the_bar_red_only_where_asked() {
        let asks = TintSettings { trouble: true, opacity: 10, ..cfg("off") };
        assert_eq!(paint(&asks, true).map(|p| (p.from, p.opacity)), Some((TROUBLE_RED, 30)));
        assert_eq!(paint(&asks, false), None);
        assert_eq!(paint(&cfg("solid"), true).map(|p| p.from), Some([10, 132, 255]));
        assert!(wanted(&asks) && wanted(&cfg("solid")) && !wanted(&cfg("off")));
    }

    #[test]
    fn trouble_is_no_internet_or_a_low_battery() {
        assert!(trouble(true, None, 20));
        assert!(trouble(false, Some((20.0, false)), 20));
        assert!(!trouble(false, Some((5.0, true)), 20));
        assert!(!trouble(false, Some((21.0, false)), 20));
        assert!(trouble(false, Some((19.0, false)), 0), "20% where the alert is off");
        assert!(!trouble(false, None, 20));
    }

    #[test]
    fn a_settings_file_keeps_only_what_can_be_drawn() {
        let mut t = TintSettings { color: "FF8800".into(), color2: "teal".into(), opacity: 100, ..cfg("rainbow") };
        t.sanitize();
        assert_eq!((t.style.as_str(), t.color.as_str(), t.color2.as_str(), t.opacity), ("off", "#ff8800", "#bf5af2", 60));
    }

    #[test]
    fn the_menu_bar_is_the_top_of_a_screen() {
        assert_eq!(strip([0.0, 0.0, 1512.0, 982.0], [0.0, 70.0, 1512.0, 875.0]), Some([0.0, 945.0, 1512.0, 37.0]));
        assert_eq!(strip([-1920.0, -100.0, 1920.0, 1080.0], [-1920.0, -100.0, 1920.0, 1056.0]), Some([-1920.0, 956.0, 1920.0, 24.0]));
        assert_eq!(strip([0.0, 0.0, 1440.0, 900.0], [0.0, 0.0, 1440.0, 900.0]), None, "a menu bar that hides itself");
    }
}
