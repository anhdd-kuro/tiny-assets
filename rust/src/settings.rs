use serde::{Deserialize, Serialize};
use serde_json::Value;

pub(super) fn valid_format(format: &str) -> bool {
    matches!(format, "original" | "png" | "jpeg" | "webp" | "avif")
}

pub(super) fn valid_method(method: &str) -> bool {
    matches!(method, "fit" | "cover" | "scale" | "thumb")
}

// Only these compression fields can be carried between presets.
#[derive(Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Preset {
    quality: u64,
    speed_priority: bool,
    format: String,
    resize_enabled: bool,
    resize_mode: String,
    resize_percent: u64,
    resize_method: String,
    width: u64,
    height: u64,
}

impl Default for Preset {
    fn default() -> Self {
        Self {
            quality: 80,
            speed_priority: false,
            format: "original".into(),
            resize_enabled: false,
            resize_mode: "dimensions".into(),
            resize_percent: 50,
            resize_method: "fit".into(),
            width: 1200,
            height: 1200,
        }
    }
}

pub(crate) fn preset(settings: &[u8]) -> Option<Vec<u8>> {
    let value: Value = serde_json::from_slice(settings).ok()?;
    value.as_object()?;
    let p: Preset = serde_json::from_value(value).ok()?;
    if !(1..=100).contains(&p.quality)
        || !(1..=100).contains(&p.resize_percent)
        || !(1..=32768).contains(&p.width)
        || !(1..=32768).contains(&p.height)
        || !matches!(p.resize_mode.as_str(), "dimensions" | "percent")
        || !valid_format(&p.format)
        || !valid_method(&p.resize_method)
    {
        return None;
    }
    serde_json::to_vec(&p).ok()
}

pub(crate) fn form(pane: &[u8], settings: &[u8]) -> Option<Vec<u8>> {
    let pane = std::str::from_utf8(pane).ok()?;
    let s: Value = serde_json::from_slice(settings).ok()?;
    let percent = s["resizeMode"] == "percent";
    let scale = s["resizeMethod"] == "scale";
    let mut rows = String::new();
    for row in include_str!("form.txt").lines() {
        let mut parts = row.split('|');
        if parts.next() != Some(pane) {
            continue;
        }
        let key = parts.nth(1)?;
        let disabled = match key {
            "resizePercent" if !percent => continue,
            "height" if scale => continue,
            "width" | "height" | "resizeMethod" if percent => continue,
            "resizePercent" | "resizeMode" | "width" | "height" | "resizeMethod" => {
                s["resizeEnabled"] != true
            }
            "cornerMode" | "dropCorner" => s["cornerEnabled"] == false,
            "glassOpacity" => s["glassEnabled"] != true,
            _ => false,
        };
        if disabled {
            rows.push_str("disabled");
        }
        rows.push_str(row);
        rows.push('\n');
    }
    Some(rows.into_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presets_exclude_file_and_cloud_permissions() {
        let bytes =
            preset(br#"{"quality":67,"overwrite":true,"s3Enabled":true,"outputDirectory":"/tmp"}"#)
                .unwrap();
        let p: Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(p["quality"], 67);
        assert_eq!(p["speedPriority"], false);
        let fast = preset(br#"{"quality":80,"speedPriority":true}"#).unwrap();
        assert_eq!(
            serde_json::from_slice::<Value>(&fast).unwrap()["speedPriority"],
            true
        );
        assert_eq!(p["resizePercent"], 50);
        for key in ["s3Enabled", "overwrite", "outputDirectory"] {
            assert!(p.get(key).is_none());
        }
        assert!(preset(br#"{"width":0}"#).is_none());
        assert!(preset(br#"{"resizePercent":101}"#).is_none());
        assert!(preset(b"[]").is_none());
    }

    #[test]
    fn resize_controls_follow_mode_and_method() {
        let images = |s: &[u8]| String::from_utf8(form(b"images", s).unwrap()).unwrap();
        let percent = images(br#"{"resizeEnabled":true,"resizeMode":"percent"}"#);
        assert!(percent.contains("images|number|resizePercent|") && !percent.contains("|width|"));
        let scale = images(br#"{"resizeMethod":"scale"}"#);
        assert!(!scale.contains("|height|") && scale.contains("disabledimages|number|width|"));
    }
}
