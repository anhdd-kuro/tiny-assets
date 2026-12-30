//! Tiny Assets core. The AppKit host owns all borrowed buffers for the duration
//! of each call. Inputs are read-only and may not overlap mutable outputs.
mod cli;
mod engine;
mod queue;
mod settings;

use std::{panic::catch_unwind, ptr, slice};

unsafe fn input<'a>(p: *const u8, n: usize) -> Option<&'a [u8]> {
    if p.is_null() || n > isize::MAX as usize {
        return None;
    }
    Some(unsafe { slice::from_raw_parts(p, n) })
}

// A short buffer is a size query. Never publish partial JSON.
unsafe fn write(bytes: &[u8], out: *mut u8, cap: usize) -> u64 {
    if bytes.len() <= cap && !out.is_null() {
        unsafe { ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len()) };
    }
    bytes.len() as u64
}

macro_rules! json_export {
    ($name:ident, $handler:path, $( $ptr:ident, $len:ident ),+) => {
        #[unsafe(no_mangle)]
        unsafe extern "C" fn $name($($ptr:*const u8,$len:usize,)+ out:*mut u8, cap:usize) -> u64 {
            let encoded = catch_unwind(|| $handler($(unsafe {input($ptr,$len)}?),+));
            match encoded {
                Ok(Some(bytes)) => unsafe {write(&bytes,out,cap)},
                _ => 0
            }
        }
    };
}
json_export!(ta_cli, cli::parse, args, n);
json_export!(ta_form, settings::form, pane, n, settings, m);
json_export!(ta_preset, settings::preset, settings, n);
json_export!(ta_queue, queue::transition, state, n, event, m);
json_export!(ta_summary, queue::summary, state, n);

#[unsafe(no_mangle)]
unsafe extern "C" fn ta_component_palette(out: *mut u8, cap: usize) -> u64 {
    let palette = serde_json::json!({
        "canvas":0x0a0a0a, "surface":0x141414, "raised":0x1b1b1b, "line":0x262626,
        "ink":0xffffff, "muted":0x979797, "accent":0xe0354e, "primary":0xdc1f3a,
        "hover":0x262626, "selected":0x5a2236
    });
    unsafe { write(palette.to_string().as_bytes(), out, cap) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ta_sidebar(out: *mut u8, cap: usize) -> u64 {
    let items = b"images|settings.images|photo
automation|settings.automation|bolt
general|settings.general|slider.horizontal.3
cloud|s3.heading|icloud
history|history.heading|clock.arrow.circlepath";
    unsafe { write(items, out, cap) }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ta_table(width: f64, columns: *mut f64, len: usize) -> bool {
    if columns.is_null() || len < 3 || width < 420.0 || !width.is_finite() {
        return false;
    }
    let status_width = if width > 660.0 { 220.0 } else { 158.0 };
    let time = width - 138.0;
    unsafe {
        columns
            .cast::<[f64; 3]>()
            .write([32.0, time - status_width, time])
    };
    true
}

#[unsafe(no_mangle)]
extern "C" fn ta_row_fill(active: bool, interaction: u64, selected_fill: u64) -> u64 {
    match interaction {
        2 => 3,
        _ if active => selected_fill,
        1 => 2,
        _ => 0,
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ta_disclose(
    current: *const u8,
    n: usize,
    clicked: *const u8,
    m: usize,
) -> bool {
    let Some(id) = (unsafe { input(clicked, m) }) else {
        return false;
    };
    // An empty NSData may expose a null pointer before the first selection.
    !id.is_empty() && (n == 0 || unsafe { input(current, n) }.is_some_and(|old| old != id))
}

#[test]
fn disclosure_opens_switches_and_closes() {
    let select = |old: &[u8], new: &[u8]| unsafe {
        ta_disclose(old.as_ptr(), old.len(), new.as_ptr(), new.len())
    };
    assert!(unsafe { ta_disclose(ptr::null(), 0, b"a".as_ptr(), 1) });
    assert!(select(b"a", b"b"));
    assert!(!select(b"a", b"a"));
    assert!(!select(b"a", b""));
    assert_ne!(ta_row_fill(true, 1, 3), ta_row_fill(false, 1, 3));
}

#[test]
fn table_preserves_timestamp_and_rejects_short_buffers() {
    let mut cols = [0.0; 3];
    assert!(!unsafe { ta_table(520., cols.as_mut_ptr(), 2) });
    assert_eq!(cols, [0.0; 3]);
    assert!(unsafe { ta_table(520., cols.as_mut_ptr(), 3) });
    let narrow = cols;
    assert!(unsafe { ta_table(850., cols.as_mut_ptr(), 3) });
    assert!(cols[1] - cols[0] > narrow[1] - narrow[0]);
    assert_eq!(520. - narrow[2], 850. - cols[2]);
}

fn corner(
    key: &[u8],
    [left, bottom, w, h]: [f64; 4],
    [mx, my]: [f64; 2],
    nearby: bool,
) -> Option<[f64; 4]> {
    if w <= 0. || h <= 0. {
        return None;
    }
    let (x, y, dx, dy, width, height, radius) = match key {
        b"topCenter" => (left + w / 2., bottom + h, -160., -88., 320., 80., 220.),
        b"topRight" => (left + w, bottom + h, -132., -124., 112., 104., 180.),
        b"topLeft" => (left, bottom + h, 20., -124., 112., 104., 180.),
        b"bottomRight" => (left + w, bottom, -132., 20., 112., 104., 180.),
        b"bottomLeft" => (left, bottom, 20., 20., 112., 104., 180.),
        _ => return None,
    };
    if nearby && (mx - x).hypot(my - y) > radius {
        return None;
    }
    Some([x + dx, y + dy, width, height])
}

#[unsafe(no_mangle)]
unsafe extern "C" fn ta_corner(
    position: *const u8,
    n: usize,
    area: *const f64,
    a: usize,
    point: *const f64,
    p: usize,
    nearby: bool,
    rect: *mut f64,
    r: usize,
) -> bool {
    if a != 4 || p != 2 || r != 4 || area.is_null() || point.is_null() || rect.is_null() {
        return false;
    }
    let Some(pos) = (unsafe { input(position, n) }) else {
        return false;
    };
    let bounds = unsafe { area.cast::<[f64; 4]>().read() };
    let mouse = unsafe { point.cast::<[f64; 2]>().read() };
    let Some(frame) = corner(pos, bounds, mouse, nearby) else {
        return false;
    };
    unsafe { rect.cast::<[f64; 4]>().write(frame) };
    true
}

#[test]
fn nearby_uses_screen_coordinates() {
    let bounds = [-1440., 30., 1440., 830.];
    assert_eq!(
        corner(b"topCenter", bounds, [-720., 875.], true),
        Some([-880., 772., 320., 80.])
    );
    assert_eq!(
        corner(b"topLeft", bounds, [-1440., 860.], true),
        Some([-1420., 736., 112., 104.])
    );
    assert_eq!(corner(b"topCenter", bounds, [-720., 500.], true), None);
}
