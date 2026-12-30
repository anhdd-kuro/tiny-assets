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
unsafe extern "C" fn ta_palette(red: bool, out: *mut u8, cap: usize) -> u64 {
    let (base, middle, end, accent, primary, tint, canvas) = if red {
        (
            0x451421, 0x78223b, 0xab1338, 0xac1d42, 0xff9caf, 0xffdae2, 0x28151d,
        )
    } else {
        (
            0x1e3932, 0x2b5148, 0x006241, 0x00754a, 0x77d6a8, 0xd4e9e2, 0x142923,
        )
    };
    let palette = serde_json::json!({"base":base,"middle":middle,"end":end,"accent":accent,
        "primary":primary,"tint":tint,"canvas":canvas});
    unsafe { write(palette.to_string().as_bytes(), out, cap) }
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
