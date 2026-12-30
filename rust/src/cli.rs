use crate::settings::{valid_format, valid_method};
use serde_json::{Value, json};

fn language(args: &[String]) -> Option<&str> {
    args.iter()
        .take_while(|arg| *arg != "--")
        .enumerate()
        .filter_map(|(i, arg)| {
            if arg == "--language" {
                args.get(i + 1).map(String::as_str)
            } else {
                arg.strip_prefix("--language=")
            }
        })
        .filter(|v| matches!(*v, "vi" | "ja" | "en"))
        .last()
}

fn validate(p: &Value) -> &'static str {
    let number = |key: &str| p[key].as_u64().unwrap_or(1);
    let (w, h) = (number("width"), number("height"));
    if !(1..=100).contains(&number("quality")) {
        "error.quality"
    } else if !(1..=100).contains(&number("resizePercent")) {
        "error.resizePercent"
    } else if !(1..=32768).contains(&w) || !(1..=32768).contains(&h) {
        "error.dimensions"
    } else if p["resizeEnabled"] == true
        && p["resizeMode"] == "dimensions"
        && p["resizeMethod"] != "scale"
        && w * h > 256_000_000
    {
        "error.pixelLimit"
    } else {
        ""
    }
}

// Only explicit overrides go back to the native host. Null clears the output folder.
pub(crate) fn parse(args: &[u8]) -> Option<Vec<u8>> {
    let args: Vec<String> = serde_json::from_slice(args).ok()?;
    let mut paths = Vec::new();
    let mut options = json!({});
    if let Some(lang) = language(&args) {
        options["language"] = lang.into();
    }
    let (mut help, mut s3) = (false, false);
    let (mut argument, mut error) = ("", "");
    let mut tokens = args.iter().map(String::as_str).peekable();
    while let Some(token) = tokens.next() {
        if token == "--" {
            paths.extend(tokens);
            break;
        }
        if token == "-" || !token.starts_with('-') {
            paths.push(token);
            continue;
        }
        let (key, inline) = token
            .split_once('=')
            .map_or((token, None), |(k, v)| (k, Some(v)));
        match key {
            "--help" | "-h" | "--overwrite" | "--no-overwrite" | "--webp" | "--no-resize"
            | "--s3"
                if inline.is_some() =>
            {
                error = "cli.flagValue"
            }
            "--help" | "-h" => help = true,
            "--overwrite" => {
                options["overwrite"] = true.into();
                options["outputDirectory"] = Value::Null;
            }
            "--no-overwrite" => options["overwrite"] = false.into(),
            "--webp" => options["format"] = "webp".into(),
            "--no-resize" => options["resizeEnabled"] = false.into(),
            "--s3" => s3 = true,
            "--file" | "--quality" | "--output" | "--format" | "--resize" | "--resize-percent"
            | "--width" | "--height" | "--language" => {
                let v = inline
                    .or_else(|| tokens.next_if(|s| !s.starts_with("--")))
                    .unwrap_or("");
                if v.is_empty() {
                    error = "cli.missingValue";
                } else {
                    match key {
                        "--file" => paths.push(v),
                        "--quality" | "--width" | "--height" => {
                            options[&key[2..]] = v.parse::<u64>().unwrap_or(0).into()
                        }
                        "--output" => {
                            options["outputDirectory"] = v.into();
                            options["overwrite"] = false.into();
                        }
                        "--format" if valid_format(v) => options["format"] = v.into(),
                        "--format" => error = "error.format",
                        "--resize" if valid_method(v) => {
                            options["resizeEnabled"] = true.into();
                            options["resizeMode"] = "dimensions".into();
                            options["resizeMethod"] = v.into();
                        }
                        "--resize" => error = "error.resizeMethod",
                        "--resize-percent" => {
                            options["resizeEnabled"] = true.into();
                            options["resizeMode"] = "percent".into();
                            options["resizePercent"] = v.parse::<u64>().unwrap_or(0).into();
                        }
                        "--language" if !matches!(v, "vi" | "en" | "ja") => error = "cli.language",
                        _ => {}
                    }
                }
            }
            _ => error = "cli.unknownOption",
        }
        if !error.is_empty() {
            argument = key;
            break;
        }
    }
    if error.is_empty() {
        error = validate(&options);
    }
    serde_json::to_vec(&json!({"paths":paths,"options":options,"s3":s3,"help":help,"argument":argument,"error":error})).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse_args(args: &[&str]) -> Value {
        serde_json::from_slice(&parse(&serde_json::to_vec(args).unwrap()).unwrap()).unwrap()
    }

    #[test]
    fn explicit_overrides_and_positional_paths() {
        let p = parse_args(&[
            "--output",
            "out",
            "--overwrite",
            "--no-resize",
            "--file=-a",
            "--",
            "--s3",
        ]);
        assert_eq!(
            p["options"],
            json!({"outputDirectory":null,"overwrite":true,"resizeEnabled":false})
        );
        assert_eq!(p["paths"], json!(["-a", "--s3"]));
        assert_eq!(p["s3"], false);
        assert_eq!(parse_args(&["--output=out"])["options"]["overwrite"], false);
    }

    #[test]
    fn invalid_flags_do_not_disclose_inline_values() {
        let p = parse_args(&["--aws-secret=secret", "--language=ja"]);
        assert_eq!(p["argument"], "--aws-secret");
        assert_eq!(p["options"]["language"], "ja");
        assert_eq!(parse_args(&["--quality=80.5"])["error"], "error.quality");
        assert_eq!(
            parse_args(&["--resize", "cover", "--width=32768", "--height=32768"])["error"],
            "error.pixelLimit"
        );
        assert_eq!(parse_args(&["--s3=false"])["error"], "cli.flagValue");
        assert_eq!(
            parse_args(&["--file", "--help"])["error"],
            "cli.missingValue"
        );
    }
}
