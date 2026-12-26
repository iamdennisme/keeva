use std::fs;
use std::path::PathBuf;

fn main() {
    let manifest_dir =
        PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR must be set"));
    let pubspec_path = manifest_dir
        .join("..")
        .join("..")
        .join("app")
        .join("pubspec.yaml");
    println!("cargo:rerun-if-changed={}", pubspec_path.display());

    let content = fs::read_to_string(&pubspec_path)
        .unwrap_or_else(|e| panic!("failed to read {}: {e}", pubspec_path.display()));

    let mut found: Option<(&str, &str)> = None;
    for line in content.lines() {
        let Some(rest) = line.strip_prefix("version") else {
            continue;
        };
        let rest = rest.trim_start_matches([' ', '\t']);
        let Some(raw_value) = rest.strip_prefix(':') else {
            continue;
        };
        if found.is_some() {
            panic!("duplicate version line found in {}", pubspec_path.display());
        }
        let value = raw_value.split('#').next().unwrap_or("").trim();
        let (short, build) = value
            .split_once('+')
            .unwrap_or_else(|| panic!("expected version: X.Y.Z+B in {}", pubspec_path.display()));
        let short = short.trim();
        let build = build.trim();
        validate_semver(short, &pubspec_path);
        validate_build(build, &pubspec_path);
        found = Some((short, build));
    }

    let (version, build) =
        found.unwrap_or_else(|| panic!("missing version line in {}", pubspec_path.display()));
    println!("cargo:rustc-env=APP_VERSION={version}");
    println!("cargo:rustc-env=APP_BUILD_NUMBER={build}");
}

fn validate_semver(value: &str, path: &std::path::Path) {
    let parts: Vec<&str> = value.split('.').collect();
    if parts.len() != 3
        || parts.iter().any(|p| {
            p.is_empty()
                || !p.bytes().all(|b| b.is_ascii_digit())
                || (p.len() > 1 && p.starts_with('0'))
        })
    {
        panic!("invalid semver '{value}' in {}", path.display());
    }
}

fn validate_build(value: &str, path: &std::path::Path) {
    let valid = !value.is_empty()
        && value.bytes().all(|b| b.is_ascii_digit())
        && value.parse::<u64>().is_ok_and(|n| n >= 1);
    if !valid {
        panic!("invalid build number '{value}' in {}", path.display());
    }
}
