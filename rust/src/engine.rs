//! Compression policy behind the same ABI as the Blood implementation.
use serde_json::Value;
use std::ptr;

unsafe extern "C" {
    fn ta_open_image(input: *const u8, len: usize, info: *mut u64, count: usize) -> *const u8;
    fn ta_render_image(
        image: *const u8,
        suffix: *const u8,
        len: usize,
        ratio: f64,
        crop: u64,
        width: u64,
        height: u64,
        info: *mut u64,
        count: usize,
    ) -> *const u8;
    fn ta_close_image(image: *const u8);
}

struct Image(*const u8);
impl Drop for Image {
    fn drop(&mut self) {
        // Only constructed from a successful ta_open_image; render borrows the handle.
        unsafe { ta_close_image(self.0) }
    }
}

struct Geometry {
    ratio: f64,
    crop: u64,
    width: u64,
    height: u64,
}

fn geometry(opts: &Value, w: u64, h: u64) -> Option<Geometry> {
    if w == 0 || h == 0 {
        return None;
    }
    let mut g = Geometry {
        ratio: 1.0,
        crop: 0,
        width: 0,
        height: 0,
    };
    if !opts
        .get("resizeEnabled")
        .map_or(Some(false), Value::as_bool)?
    {
        return Some(g);
    }
    let method = opts
        .get("resizeMethod")
        .map_or(Some("fit"), Value::as_str)?;
    g.width = opts.get("width").map_or(Some(1200), Value::as_u64)?;
    g.height = opts.get("height").map_or(Some(1200), Value::as_u64)?;
    match opts
        .get("resizeMode")
        .map_or(Some("dimensions"), Value::as_str)?
    {
        "percent" => {
            let p = opts.get("resizePercent").map_or(Some(50), Value::as_u64)?;
            if !(1..=100).contains(&p) {
                return None;
            }
            // Dimensions are bounded to 256 MP by the decoder.
            g.width = ((w * p + 50) / 100).max(1);
            g.height = ((h * p + 50) / 100).max(1);
        }
        "dimensions" if (1..=32768).contains(&g.width) => {
            if method == "scale" {
                g.ratio = (g.width as f64 / w as f64).min(1.0);
                return Some(g);
            }
            if !(1..=32768).contains(&g.height) || g.width * g.height > 256_000_000 {
                return None;
            }
            g.crop = match method {
                "fit" => 0,
                "cover" => 1,
                "thumb" => 2,
                _ => return None,
            };
        }
        _ => return None,
    }
    let x = g.width as f64 / w as f64;
    let y = g.height as f64 / h as f64;
    g.ratio = if g.crop == 0 { x.min(y) } else { x.max(y) }.min(1.0);
    Some(g)
}

fn encode(input: &[u8], options: &[u8], info: &mut [u64; 8]) -> Option<*const u8> {
    info[7] = 2;
    if input.is_empty() || input.len() > 500_000_000 {
        return None;
    }
    let opts: Value = serde_json::from_slice(options).ok()?;
    if !opts.is_object() {
        return None;
    }
    let q = opts.get("quality").map_or(Some(80), Value::as_u64)?;
    if !(1..=100).contains(&q) {
        return None;
    }
    // The source buffer lives through rendering and the final Image::drop.
    let raw = unsafe { ta_open_image(input.as_ptr(), input.len(), info.as_mut_ptr(), info.len()) };
    if raw.is_null() {
        return None;
    }
    let image = Image(raw);
    info[5] = match opts.get("format").map_or(Some("original"), Value::as_str)? {
        "original" => info[6],
        "png" => 1,
        "jpeg" => 2,
        "webp" => 3,
        "avif" => 4,
        _ => return None,
    };
    let g = geometry(&opts, info[3], info[4])?;
    let fast = opts["speedPriority"].as_bool().unwrap_or(false);
    let suffix = match info[5] {
        1 if fast => format!(".png[keep=none,palette,Q={q},compression=6,effort=3,filter=none]"),
        1 if q == 95 => ".png[keep=none,compression=6]".to_owned(),
        1 if q == 80 => format!(".png[keep=none,palette,Q={q},compression=7,effort=5,filter=none]"),
        1 => format!(".png[keep=none,palette,Q={q},compression=9,effort=7,filter=none]"),
        2 if fast => format!(".jpg[keep=none,Q={q},optimize-coding]"),
        2 if q == 95 => {
            format!(".jpg[keep=none,Q={q},interlace,optimize-coding,subsample-mode=off]")
        }
        2 => {
            let scans = if q == 80 { "" } else { "optimize-scans," };
            format!(
                ".jpg[keep=none,Q={q},interlace,trellis-quant,quant-table=3,overshoot-deringing,{scans}optimize-coding]"
            )
        }
        3 => {
            let effort = if fast {
                1
            } else if matches!(q, 80 | 95) {
                4
            } else {
                6
            };
            format!(".webp[keep=none,Q={q},effort={effort}]")
        }
        4 => {
            let effort = if fast {
                2
            } else if q == 80 {
                3
            } else {
                4
            };
            format!(".avif[keep=none,Q={q},effort={effort},subsample-mode=off]")
        }
        _ => return None,
    };
    info[7] = 3;
    // Render synchronously copies the suffix. The host frees the output with g_free.
    Some(unsafe {
        ta_render_image(
            image.0,
            suffix.as_ptr(),
            suffix.len(),
            g.ratio,
            g.crop,
            g.width,
            g.height,
            info.as_mut_ptr(),
            info.len(),
        )
    })
}

/// # Safety
/// Input and options must be readable throughout this call. The eight info words
/// must be writable, aligned and disjoint from those inputs.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ta_encode(
    input: *const u8,
    len: usize,
    options: *const u8,
    options_len: usize,
    info: *mut u64,
    count: usize,
) -> *const u8 {
    if info.is_null() || count < 8 {
        return ptr::null();
    }
    let info = unsafe { &mut *info.cast::<[u64; 8]>() };
    info[7] = 2;
    let Some(bytes) = (unsafe { crate::input(input, len) }) else {
        return ptr::null();
    };
    let Some(settings) = (unsafe { crate::input(options, options_len) }) else {
        return ptr::null();
    };
    encode(bytes, settings, info).unwrap_or(ptr::null())
}

/// # Safety
/// info must reference the eight words returned by ta_encode.
/// 0 error, 1 skip, 2 overwrite, 3 copy, 4 resized copy.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ta_write_mode(
    info: *const u64,
    count: usize,
    input_bytes: u64,
    ext: u64,
    flags: u64,
) -> u64 {
    if info.is_null() || count < 8 {
        return 0;
    }
    let info = unsafe { &*info.cast::<[u64; 8]>() };
    if info[7] != 0 {
        return 0;
    }
    if info[5] == info[6] {
        if info[1..3] == info[3..5] && info[0] >= input_bytes {
            return 1;
        }
        if flags & 1 == 1 && info[5] == ext {
            return 2;
        }
    }
    if flags >= 2 { 4 } else { 3 }
}

/// # Safety
/// out must be writable for cap bytes. A short buffer signals failure to files.m.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ta_output_suffix(
    mode: u64,
    attempt: u64,
    codec: u64,
    long_jpeg: bool,
    out: *mut u8,
    cap: usize,
) -> u64 {
    let ext = match codec {
        1 => "png",
        2 if long_jpeg => "jpeg",
        2 => "jpg",
        3 => "webp",
        4 => "avif",
        _ => return 0,
    };
    let prefix = if mode == 4 {
        "-resized-tinified"
    } else {
        "-tinified"
    };
    let suffix = if attempt == 0 {
        format!("{prefix}.{ext}")
    } else {
        format!("{prefix}-{attempt}.{ext}")
    };
    if out.is_null() || cap < suffix.len() {
        return 0;
    }
    unsafe { crate::write(suffix.as_bytes(), out, cap) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn resize_methods_respect_bounds() {
        let mut opts = json!({"resizeEnabled":true,"width":120,"height":100});
        assert_eq!(geometry(&opts, 480, 200).unwrap().ratio, 0.25);
        opts["resizeMethod"] = json!("cover");
        assert_eq!(geometry(&opts, 480, 200).unwrap().ratio, 0.5);
        assert_eq!(geometry(&opts, 60, 60).unwrap().ratio, 1.0);
        opts["width"] = json!(32768);
        opts["height"] = json!(32768);
        assert!(geometry(&opts, 480, 200).is_none());
        opts["resizeMode"] = json!("percent");
        opts["resizePercent"] = json!(50);
        assert_eq!(geometry(&opts, 5, 6).unwrap().width, 3);
    }

    #[test]
    fn overwrite_requires_matching_format_and_opt_in() {
        let info = [800_u64, 400, 300, 400, 300, 1, 1, 0];
        let mode = |bytes, ext, flags| unsafe {
            ta_write_mode(info.as_ptr(), info.len(), bytes, ext, flags)
        };
        assert_eq!(mode(1000, 1, 0), 3);
        assert_eq!(mode(1000, 2, 1), 3);
        assert_eq!(mode(1000, 1, 1), 2);
        assert_eq!(mode(800, 1, 1), 1);
        let mut converted = info;
        converted[5] = 2;
        assert_eq!(
            unsafe { ta_write_mode(converted.as_ptr(), 8, 500, 2, 1) },
            3
        );
    }

    #[test]
    fn names_are_collision_safe_and_never_truncated() {
        let mut out = [0_u8; 64];
        assert_eq!(
            unsafe { ta_output_suffix(4, 2, 2, true, out.as_mut_ptr(), 2) },
            0
        );
        let n = unsafe { ta_output_suffix(4, 2, 2, true, out.as_mut_ptr(), out.len()) };
        assert_eq!(&out[..n as usize], b"-resized-tinified-2.jpeg");
    }
}
