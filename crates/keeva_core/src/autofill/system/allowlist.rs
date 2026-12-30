use crate::autofill::matching::Target;
use crate::url::website_address;

use super::{SystemCallingOrigin, SystemFillTarget};

const MAX_LABEL_CHARS: usize = 128;

pub const OWN_ANDROID_PACKAGE: &str = "tech.taicheng.keeva";

/// Android browser packages trusted to supply authentic web domains for auto-matching.
pub(super) const TRUSTED_ANDROID_BROWSERS: &[&str] = &[
    "com.android.chrome",
    "com.chrome.beta",
    "com.chrome.dev",
    "com.chrome.canary",
    "org.mozilla.firefox",
    "org.mozilla.firefox_beta",
    "org.mozilla.fenix",
    "org.mozilla.fenix.nightly",
    "org.mozilla.fennec_fdroid",
    "org.mozilla.focus",
    "org.torproject.torbrowser",
    "com.microsoft.emmx",
    "com.microsoft.emmx.beta",
    "com.microsoft.emmx.canary",
    "com.microsoft.emmx.dev",
    "com.brave.browser",
    "com.brave.browser_beta",
    "com.brave.browser_nightly",
    "com.sec.android.app.sbrowser",
    "com.sec.android.app.sbrowser.beta",
    "com.vivaldi.browser",
    "com.vivaldi.browser.snapshot",
    "com.opera.browser",
    "com.opera.browser.beta",
    "com.opera.mini.native",
    "com.opera.gx",
    "com.opera.touch",
    "com.duckduckgo.mobile.android",
    "org.cromite.cromite",
    "app.vanadium.browser",
    "mark.via",
    "mark.via.gp",
    "com.kiwibrowser.browser",
    "com.yandex.browser",
    "com.ecosia.android",
    "alook.browser",
    "alook.browser.google",
    "com.mmbox.xbrowser",
    "com.mycompany.app.soulbrowser",
    "com.quark.browser",
    "com.UCMobile",
    "com.UCMobile.intl",
    "com.tencent.mtt",
    "com.android.browser",
    "com.mi.globalbrowser",
    "com.huawei.browser",
    "com.vivo.browser",
    "com.heytap.browser",
    "com.hihonor.browser",
];

/// Official Google Password Manager privileged Android browser allowlist (`apps.json`),
/// synced via `tools/update_privileged_browsers.py` (`type == "android"`, `"build": "release"` only).
/// `org.cromite.cromite` and `mark.via*` remain trusted for package-name AutofillService matching,
/// but have no entry in Google's official GPM allowlist.
pub const PRIVILEGED_ANDROID_BROWSERS_JSON: &str =
    include_str!("../../../resources/privileged_android_browsers.json");

/// Parse and canonicalize an OS-reported HTTP(S) calling origin without path/query/fragment.
pub fn parse_calling_origin(raw_origin: &str) -> Option<SystemCallingOrigin> {
    let trimmed = raw_origin.trim();
    if trimmed.is_empty() || trimmed.ends_with('?') || trimmed.ends_with('#') {
        return None;
    }
    let parsed = website_address(trimmed).ok()?;
    if parsed.path() != "/" || parsed.query().is_some() || parsed.fragment().is_some() {
        return None;
    }
    let origin = parsed.origin().ascii_serialization();
    let web_scheme = parsed.scheme().to_owned();
    let web_domain = origin.strip_prefix(&format!("{web_scheme}://"))?.to_owned();
    Some(SystemCallingOrigin {
        origin,
        web_domain,
        web_scheme,
    })
}

pub(crate) fn resolve_target_components(
    target: &SystemFillTarget,
) -> (Option<String>, Option<Target>, String) {
    if is_own_android_package(target.app_id.as_deref()) {
        return (None, None, String::new());
    }
    let app_id = sanitize_package_name(target.app_id.as_deref());
    let trusted_web = parse_trusted_web_target(target, app_id.as_deref());
    let target_label = trusted_web
        .as_ref()
        .map(Target::origin_str)
        .or_else(|| app_id.clone())
        .unwrap_or_default();
    (app_id, trusted_web, target_label)
}

#[cfg(test)]
pub(super) fn resolve_target_label(target: &SystemFillTarget) -> String {
    resolve_target_components(target).2
}

pub(crate) fn is_trusted_android_browser(package_name: &str) -> bool {
    TRUSTED_ANDROID_BROWSERS.contains(&package_name)
}

pub(crate) fn is_own_android_package(app_id: Option<&str>) -> bool {
    app_id.is_some_and(|id| id.trim() == OWN_ANDROID_PACKAGE)
}

pub(crate) fn sanitize_package_name(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty()
        || trimmed.len() > MAX_LABEL_CHARS
        || trimmed.chars().any(|c| c.is_control() || c.is_whitespace())
        || trimmed.contains("..")
        || trimmed.contains('/')
        || trimmed.contains('\\')
    {
        return None;
    }
    Some(trimmed.to_owned())
}

fn parse_trusted_web_target(target: &SystemFillTarget, app_id: Option<&str>) -> Option<Target> {
    let trusted =
        target.web_origin_verified_by_os || app_id.is_some_and(is_trusted_android_browser);
    if !trusted {
        return None;
    }
    let raw_domain = target.web_domain.as_deref()?.trim();
    if raw_domain.is_empty() || raw_domain.chars().any(char::is_control) {
        return None;
    }
    let candidate = if let Some((scheme, _)) = raw_domain.split_once("://") {
        if let Some(expected) = target
            .web_scheme
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            && !scheme.eq_ignore_ascii_case(expected)
        {
            return None;
        }
        raw_domain.to_owned()
    } else {
        let scheme = match target.web_scheme.as_deref().map(str::trim) {
            None | Some("") => "https",
            Some(s) if s.eq_ignore_ascii_case("https") => "https",
            Some(s) if s.eq_ignore_ascii_case("http") => "http",
            Some(_) => return None,
        };
        format!("{scheme}://{raw_domain}")
    };
    let parsed = website_address(&candidate).ok()?;
    Some(Target::from_origin_url(parsed))
}
