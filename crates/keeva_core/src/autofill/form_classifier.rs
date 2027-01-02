//! Zero-dependency form, field, and description classifier shared across
//! `keeva_core` (Android Autofill) and the Chrome extension WebAssembly module.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FormFieldRole {
    Username,
    Password,
    Totp,
}

impl FormFieldRole {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Username => "username",
            Self::Password => "password",
            Self::Totp => "totp",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct WebFormFieldInput<'a> {
    pub field_type: &'a str,
    pub autocomplete: &'a str,
    pub hints: &'a str,
    pub input_mode: &'a str,
    pub pattern: &'a str,
    pub max_length: i32,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct WebFormInspection {
    pub username: Option<usize>,
    pub password: Option<usize>,
    pub totp: Option<usize>,
    pub totp_cells: Vec<usize>,
    pub explicit_totp: Vec<usize>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum WebCaptureKind {
    #[default]
    None,
    Login,
    Signup,
    ChangePassword,
}

impl WebCaptureKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Login => "login",
            Self::Signup => "signup",
            Self::ChangePassword => "changePassword",
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct WebCaptureInspection {
    pub kind: WebCaptureKind,
    pub username: Option<usize>,
    pub current_password: Option<usize>,
    pub new_password: Option<usize>,
    pub confirm_password: Option<usize>,
}

fn is_separator(ch: char) -> bool {
    // Match JS `[\s_-]` including Unicode whitespace and BOM.
    ch.is_whitespace() || ch == '\u{feff}' || matches!(ch, '_' | '-')
}

fn skip_separators(text: &str) -> &str {
    text.trim_start_matches(is_separator)
}

fn strip_ascii_prefix<'a>(text: &'a str, prefix: &str) -> Option<&'a str> {
    debug_assert!(prefix.is_ascii());
    let bytes = text.as_bytes();
    let pbytes = prefix.as_bytes();
    if bytes.len() >= pbytes.len() && bytes[..pbytes.len()].eq_ignore_ascii_case(pbytes) {
        // Every byte matched in `prefix` is ASCII, so `pbytes.len()` is a UTF-8 char boundary.
        Some(&text[pbytes.len()..])
    } else {
        None
    }
}

fn matches_separated_pair(text: &str, first: &str, second: &str) -> bool {
    strip_ascii_prefix(text, first)
        .is_some_and(|rest| strip_ascii_prefix(skip_separators(rest), second).is_some())
}

fn matches_separated_optional(text: &str, first: &str, optionals: &[&str], last: &str) -> bool {
    let Some(after_first) = strip_ascii_prefix(text, first) else {
        return false;
    };
    let rest = skip_separators(after_first);
    if strip_ascii_prefix(rest, last).is_some() {
        return true;
    }
    optionals.iter().any(|opt| {
        strip_ascii_prefix(rest, opt)
            .is_some_and(|after_opt| strip_ascii_prefix(skip_separators(after_opt), last).is_some())
    })
}

pub fn is_login_description(description: &str) -> bool {
    for (idx, _) in description.char_indices() {
        let sub = &description[idx..];
        if matches_separated_pair(sub, "sign", "in")
            || matches_separated_pair(sub, "log", "in")
            || sub.starts_with("登录")
            || sub.starts_with("登入")
        {
            return true;
        }
    }
    false
}

fn is_secondary_auth_link(label: &str) -> bool {
    const SIMPLE_CJK: &[&str] = &[
        "立即注册",
        "免费注册",
        "注册账号",
        "注册",
        "忘记密码",
        "找回密码",
    ];
    for (idx, _) in label.char_indices() {
        let sub = &label[idx..];
        if strip_ascii_prefix(sub, "register").is_some()
            || SIMPLE_CJK.iter().any(|word| sub.starts_with(word))
            || matches_separated_pair(sub, "sign", "up")
            || matches_separated_optional(sub, "create", &["an", "a"], "account")
            || matches_separated_optional(sub, "forgot", &["your"], "password")
        {
            return true;
        }
    }
    false
}

fn is_hard_non_login_path(path: &str) -> bool {
    const SIMPLE_ASCII: &[&str] = &[
        "register",
        "registration",
        "subscribe",
        "newsletter",
        "checkout",
        "shipping",
    ];
    const PASSWORD_PREFIXES: &[&str] = &["change", "reset", "forgot", "recover", "update"];
    for (idx, _) in path.char_indices() {
        let sub = &path[idx..];
        if SIMPLE_ASCII
            .iter()
            .any(|word| strip_ascii_prefix(sub, word).is_some())
            || matches_separated_pair(sub, "sign", "up")
            || matches_separated_pair(sub, "contact", "us")
            || matches_separated_optional(sub, "create", &["an", "a"], "account")
            || PASSWORD_PREFIXES
                .iter()
                .any(|prefix| matches_separated_optional(sub, prefix, &["your"], "password"))
        {
            return true;
        }
    }
    false
}

pub fn build_form_description(path: &str, control_labels: &[&str], owner_meta: &[&str]) -> String {
    let has_explicit_login_control = !is_hard_non_login_path(path)
        && (control_labels
            .iter()
            .any(|label| is_login_description(label) && !is_secondary_auth_link(label))
            || owner_meta.iter().any(|label| is_login_description(label)));

    let mut parts = Vec::with_capacity(1 + control_labels.len() + owner_meta.len());
    parts.push(path);
    for label in control_labels {
        let trimmed = label.trim();
        if trimmed.is_empty() {
            continue;
        }
        if has_explicit_login_control
            && is_secondary_auth_link(trimmed)
            && !is_login_description(trimmed)
        {
            continue;
        }
        parts.push(trimmed);
    }
    for meta in owner_meta {
        let trimmed = meta.trim();
        if !trimmed.is_empty() {
            parts.push(trimmed);
        }
    }
    parts.join(" ")
}

pub fn is_non_login_description(description: &str) -> bool {
    const SIMPLE_ASCII: &[&str] = &[
        "register",
        "registration",
        "subscribe",
        "newsletter",
        "checkout",
        "shipping",
    ];
    const SIMPLE_CJK: &[&str] = &[
        "订阅",
        "订购",
        "注册",
        "註冊",
        "创建账号",
        "修改密码",
        "重置密码",
        "更改密碼",
        "忘记密码",
    ];
    const PASSWORD_PREFIXES: &[&str] = &["change", "reset", "forgot", "recover", "update"];

    for (idx, _) in description.char_indices() {
        let sub = &description[idx..];
        if SIMPLE_ASCII
            .iter()
            .any(|word| strip_ascii_prefix(sub, word).is_some())
            || SIMPLE_CJK.iter().any(|word| sub.starts_with(word))
            || matches_separated_pair(sub, "sign", "up")
            || matches_separated_pair(sub, "contact", "us")
            || matches_separated_optional(sub, "create", &["an", "a"], "account")
            || PASSWORD_PREFIXES
                .iter()
                .any(|prefix| matches_separated_optional(sub, prefix, &["your"], "password"))
        {
            return true;
        }
    }
    false
}

pub fn is_non_text_html_input(html_input_type: &str) -> bool {
    matches!(
        html_input_type,
        "hidden"
            | "checkbox"
            | "radio"
            | "submit"
            | "button"
            | "reset"
            | "file"
            | "image"
            | "range"
            | "color"
            | "date"
            | "datetime-local"
            | "month"
            | "time"
            | "week"
    )
}

const DISALLOWED_AUTOCOMPLETE_PREFIXES: &[&str] =
    &["cc-", "address-", "bday-", "honorific-", "transaction-"];

const DISALLOWED_AUTOCOMPLETE_EXACT: &[&str] = &[
    "billing",
    "shipping",
    "name",
    "given-name",
    "additional-name",
    "family-name",
    "nickname",
    "organization-title",
    "organization",
    "street-address",
    "country",
    "country-name",
    "postal-code",
    "bday",
    "sex",
    "url",
    "photo",
    "language",
    "impp",
    "search",
];

const USERNAME_POSITIVE_WORDS: &[&str] = &[
    "user",
    "username",
    "userid",
    "uname",
    "login",
    "loginid",
    "loginname",
    "signin",
    "email",
    "mail",
    "account",
    "acct",
    "identifier",
    "uid",
    "phone",
    "mobile",
    "tel",
    "cellphone",
    "member",
    "passport",
    "handle",
];

const USERNAME_POSITIVE_CJK: &[&str] =
    &["账号", "帐号", "用户名", "邮箱", "手机号", "手机", "登录名"];

const USERNAME_HARD_NEGATIVE_WORDS: &[&str] = &[
    "search", "query", "keyword", "keywords", "filter", "captcha", "verify", "vcode", "smscode",
    "sms", "otp", "totp", "2fa", "mfa", "coupon", "promo", "voucher", "card", "cvv", "cvc", "iban",
    "comment", "message", "subject", "title",
];

const USERNAME_SOFT_NEGATIVE_WORDS: &[&str] = &[
    "zip",
    "zipcode",
    "postal",
    "postcode",
    "address",
    "street",
    "city",
    "state",
    "country",
    "firstname",
    "lastname",
    "givenname",
    "familyname",
    "fullname",
    "company",
    "organization",
    "org",
];

const USERNAME_HARD_NEGATIVE_CJK: &[&str] = &[
    "搜索",
    "查找",
    "筛选",
    "验证码",
    "校验码",
    "图形码",
    "动态码",
    "优惠",
    "银行卡",
];

const USERNAME_SOFT_NEGATIVE_CJK: &[&str] = &["地址", "邮编", "姓名", "昵称"];

const OTP_POSITIVE_WORDS: &[&str] = &[
    "otp",
    "totp",
    "2fa",
    "mfa",
    "twofactor",
    "twostep",
    "authcode",
    "authenticator",
    "googlecode",
    "mfacode",
    "otpcode",
    "totpcode",
    "onetimecode",
];

const OTP_POSITIVE_CJK: &[&str] = &[
    "动态码",
    "动态口令",
    "双因素",
    "两步验证",
    "二步验证",
    "二次验证",
    "身份验证器",
    "一次性密码",
    "一次性验证码",
    "一次性口令",
];

const OTP_CONTEXTUAL_WORDS: &[&str] = &[
    "code",
    "vcode",
    "verifycode",
    "verificationcode",
    "passcode",
    "seccode",
];

const OTP_CONTEXTUAL_CJK: &[&str] = &["验证码", "校验码", "安全码", "口令"];

const OTP_CONTEXT_WORDS: &[&str] = &[
    "verify",
    "verification",
    "sudo",
    "twofactor",
    "twostep",
    "2fa",
    "mfa",
    "otp",
    "totp",
    "authenticator",
    "authenticate",
    "reauthenticate",
    "challenge",
];

const OTP_CONTEXT_CJK: &[&str] = &[
    "验证",
    "确认访问",
    "确认身份",
    "二次验证",
    "两步验证",
    "二步验证",
    "双因素",
    "身份验证",
    "安全确认",
];

const OTP_NEGATIVE_WORDS: &[&str] = &[
    "captcha", "img", "image", "pic", "postal", "postcode", "zip", "zipcode", "coupon", "promo",
    "voucher", "discount", "gift", "redeem", "referral", "invite", "country", "area", "currency",
    "product", "order", "cvv", "cvc", "card", "search", "query",
];

const OTP_NEGATIVE_CJK: &[&str] = &[
    "图形", "图片", "邮编", "区号", "优惠", "邀请", "折扣", "兑换", "礼品", "搜索", "查找",
];

fn collect_ascii_words(text: &str) -> Vec<&str> {
    let bytes = text.as_bytes();
    let mut words = Vec::new();
    let mut start = 0;
    while start < bytes.len() {
        while start < bytes.len() && !bytes[start].is_ascii_alphanumeric() {
            start += 1;
        }
        let mut end = start;
        while end < bytes.len() && bytes[end].is_ascii_alphanumeric() {
            end += 1;
        }
        if end > start {
            words.push(&text[start..end]);
        }
        start = end;
    }
    words
}

fn contains_ascii_word(text: &str, words: &[&str]) -> bool {
    collect_ascii_words(text).into_iter().any(|word| {
        words
            .iter()
            .any(|candidate| word.eq_ignore_ascii_case(candidate))
    })
}

fn has_ascii_word(words: &[&str], candidates: &[&str]) -> bool {
    words.iter().any(|word| {
        candidates
            .iter()
            .any(|candidate| word.eq_ignore_ascii_case(candidate))
    })
}

fn has_ascii_pair(words: &[&str], first: &[&str], second: &[&str]) -> bool {
    words.windows(2).any(|pair| {
        first.iter().any(|a| pair[0].eq_ignore_ascii_case(a))
            && second.iter().any(|b| pair[1].eq_ignore_ascii_case(b))
    })
}

fn has_ascii_triple(words: &[&str], first: &[&str], second: &[&str], third: &[&str]) -> bool {
    words.windows(3).any(|triple| {
        first.iter().any(|a| triple[0].eq_ignore_ascii_case(a))
            && second.iter().any(|b| triple[1].eq_ignore_ascii_case(b))
            && third.iter().any(|c| triple[2].eq_ignore_ascii_case(c))
    })
}

fn is_repeat_mask(token: &str, min_len: usize, max_len: usize) -> bool {
    let mut chars = token.chars();
    let Some(first) = chars.next() else {
        return false;
    };
    let canonical = match first {
        'x' | 'X' => 'x',
        '0' | '*' | '•' | '●' | '#' => first,
        _ => return false,
    };
    let mut count = 1usize;
    for ch in chars {
        let norm = if matches!(ch, 'x' | 'X') { 'x' } else { ch };
        if norm != canonical {
            return false;
        }
        count += 1;
    }
    (min_len..=max_len).contains(&count)
}

fn is_split_mask_pair(a: &str, b: &str) -> bool {
    (is_repeat_mask(a, 3, 4) && a.eq_ignore_ascii_case(b)) || (a == "123" && b == "456")
}

pub fn has_masked_otp_placeholder(text: &str) -> bool {
    let tokens: Vec<&str> = text.split_whitespace().collect();
    for token in &tokens {
        if is_repeat_mask(token, 6, 8) || matches!(*token, "123456" | "12345678") {
            return true;
        }
        if let Some((a, b)) = token.split_once('-')
            && !b.contains('-')
            && is_split_mask_pair(a, b)
        {
            return true;
        }
    }
    tokens
        .windows(2)
        .any(|pair| is_split_mask_pair(pair[0], pair[1]))
}

fn contains_any_substr(text: &str, needles: &[&str]) -> bool {
    needles.iter().any(|needle| text.contains(needle))
}

pub fn is_disallowed_autocomplete_token(token: &str) -> bool {
    DISALLOWED_AUTOCOMPLETE_PREFIXES
        .iter()
        .any(|prefix| strip_ascii_prefix(token, prefix).is_some())
        || DISALLOWED_AUTOCOMPLETE_EXACT
            .iter()
            .any(|exact| token.eq_ignore_ascii_case(exact))
}

pub fn has_disallowed_autocomplete(autocomplete: &str) -> bool {
    autocomplete.split_whitespace().any(|token| {
        strip_ascii_prefix(token, "section-").is_none()
            && !token.eq_ignore_ascii_case("webauthn")
            && is_disallowed_autocomplete_token(token)
    })
}

fn has_autocomplete_token(autocomplete: &str, expected: &str) -> bool {
    autocomplete
        .split_whitespace()
        .any(|token| token.eq_ignore_ascii_case(expected))
}

fn is_email_address_ascii_word(words: &[&str], idx: usize) -> bool {
    idx > 0
        && (words[idx - 1].eq_ignore_ascii_case("email")
            || words[idx - 1].eq_ignore_ascii_case("mail"))
}

fn has_negative_cjk_address(hint: &str) -> bool {
    const EMAIL_CJK_PREFIXES: &[&str] = &["邮箱", "郵箱", "邮件", "郵件", "电邮", "電郵", "信箱"];
    for (idx, _) in hint.match_indices("地址") {
        let prefix = hint[..idx].trim_end_matches(is_separator);
        if EMAIL_CJK_PREFIXES.iter().any(|word| prefix.ends_with(word)) {
            continue;
        }
        let ascii_tail_start = prefix
            .char_indices()
            .rfind(|(_, ch)| !ch.is_ascii_alphanumeric())
            .map_or(0, |(pos, ch)| pos + ch.len_utf8());
        let ascii_tail = &prefix[ascii_tail_start..];
        if ascii_tail.eq_ignore_ascii_case("email") || ascii_tail.eq_ignore_ascii_case("mail") {
            continue;
        }
        return true;
    }
    false
}

fn is_hard_negative_username_hint(hint: &str) -> bool {
    contains_ascii_word(hint, USERNAME_HARD_NEGATIVE_WORDS)
        || contains_any_substr(hint, USERNAME_HARD_NEGATIVE_CJK)
}

pub fn is_negative_username_hint(hint: &str) -> bool {
    if is_hard_negative_username_hint(hint) {
        return true;
    }
    let words = collect_ascii_words(hint);
    if words.iter().enumerate().any(|(idx, word)| {
        USERNAME_SOFT_NEGATIVE_WORDS
            .iter()
            .any(|candidate| word.eq_ignore_ascii_case(candidate))
            && !(word.eq_ignore_ascii_case("address") && is_email_address_ascii_word(&words, idx))
    }) {
        return true;
    }
    USERNAME_SOFT_NEGATIVE_CJK.iter().any(|needle| {
        if *needle == "地址" {
            has_negative_cjk_address(hint)
        } else {
            hint.contains(needle)
        }
    })
}

pub fn is_login_field_name(name: &str) -> bool {
    if is_negative_username_hint(name) {
        return false;
    }
    contains_ascii_word(name, USERNAME_POSITIVE_WORDS)
        || contains_any_substr(name, USERNAME_POSITIVE_CJK)
}

pub fn is_password_field_hint(hint: &str) -> bool {
    if is_otp_field_hint(hint) {
        return false;
    }
    const PASSWORD_NEGATIVE_WORDS: &[&str] = &[
        "search", "query", "filter", "captcha", "sms", "smscode", "vcode", "otp", "totp", "2fa",
        "mfa", "coupon", "promo", "voucher", "card", "cvv", "cvc", "iban", "hint", "question",
        "answer", "forgot", "show", "hide", "toggle", "reveal", "comment", "message", "subject",
        "title",
    ];
    const PASSWORD_NEGATIVE_CJK: &[&str] = &[
        "搜索",
        "查找",
        "筛选",
        "验证码",
        "校验码",
        "图形码",
        "动态码",
        "动态密码",
        "短信密码",
        "密码提示",
        "密码问题",
        "密保",
        "忘记密码",
        "找回密码",
        "显示密码",
        "隐藏密码",
        "查看密码",
        "银行卡",
        "优惠",
    ];
    if contains_ascii_word(hint, PASSWORD_NEGATIVE_WORDS)
        || contains_any_substr(hint, PASSWORD_NEGATIVE_CJK)
    {
        return false;
    }
    const PASSWORD_POSITIVE_WORDS: &[&str] = &[
        "password",
        "passwd",
        "pswd",
        "pwd",
        "newpassword",
        "currentpassword",
        "confirmpassword",
        "oldpassword",
        "userpassword",
        "loginpassword",
    ];
    const PASSWORD_POSITIVE_CJK: &[&str] = &["密码", "密碼"];
    contains_ascii_word(hint, PASSWORD_POSITIVE_WORDS)
        || contains_any_substr(hint, PASSWORD_POSITIVE_CJK)
}

pub fn is_negative_otp_hint(hint: &str) -> bool {
    contains_ascii_word(hint, OTP_NEGATIVE_WORDS) || contains_any_substr(hint, OTP_NEGATIVE_CJK)
}

pub fn is_otp_field_hint(hint: &str) -> bool {
    if is_negative_otp_hint(hint) {
        return false;
    }
    if contains_any_substr(hint, OTP_POSITIVE_CJK) {
        return true;
    }
    let words = collect_ascii_words(hint);
    has_ascii_word(&words, OTP_POSITIVE_WORDS)
        || has_ascii_pair(&words, &["two", "2"], &["factor", "step"])
        || has_ascii_pair(
            &words,
            &["auth", "authentication", "authenticator"],
            &["code", "token"],
        )
        || has_ascii_triple(
            &words,
            &["one"],
            &["time"],
            &["code", "password", "passcode", "pin"],
        )
}

pub fn is_contextual_otp_hint(hint: &str) -> bool {
    if is_negative_otp_hint(hint) || is_login_field_name(hint) {
        return false;
    }
    if contains_any_substr(hint, OTP_CONTEXTUAL_CJK) || has_masked_otp_placeholder(hint) {
        return true;
    }
    let words = collect_ascii_words(hint);
    has_ascii_word(&words, OTP_CONTEXTUAL_WORDS)
        || has_ascii_pair(&words, &["6", "six", "8", "eight"], &["digit", "digits"])
}

pub fn is_otp_context(description: &str) -> bool {
    if is_login_description(description) || contains_any_substr(description, OTP_CONTEXT_CJK) {
        return true;
    }
    let words = collect_ascii_words(description);
    has_ascii_word(&words, OTP_CONTEXT_WORDS)
        || has_ascii_pair(&words, &["confirm"], &["access", "identity"])
        || has_ascii_pair(&words, &["two", "2"], &["factor", "step"])
        || has_ascii_pair(&words, &["one"], &["time"])
        || has_ascii_pair(&words, &["re"], &["authenticate"])
}

pub fn is_preceding_username_hints_eligible(autocomplete: &str, hints: &str) -> bool {
    !has_disallowed_autocomplete(autocomplete)
        && !has_autocomplete_token(autocomplete, "one-time-code")
        && !is_negative_username_hint(hints)
        && !is_otp_field_hint(hints)
        && !is_contextual_otp_hint(hints)
}

fn is_preceding_username_field(field: &WebFormFieldInput<'_>) -> bool {
    if !is_text_field_type(field.field_type) {
        return false;
    }
    if field.field_type == "email" || has_autocomplete_token(field.autocomplete, "email") {
        return !has_disallowed_autocomplete(field.autocomplete)
            && !has_autocomplete_token(field.autocomplete, "one-time-code")
            && !is_hard_negative_username_hint(field.hints)
            && !is_otp_field_hint(field.hints);
    }
    is_preceding_username_hints_eligible(field.autocomplete, field.hints)
}

pub fn classify_field_role(
    field_type: &str,
    autocomplete: &str,
    name_or_id: &str,
    description: &str,
) -> Option<FormFieldRole> {
    if is_non_login_description(description) {
        return None;
    }
    let mut has_username = false;
    let mut has_current_password = false;
    let mut has_new_password = false;
    let mut has_one_time_code = false;
    let mut has_email = false;
    for token in autocomplete.split_whitespace() {
        if strip_ascii_prefix(token, "section-").is_some() || token.eq_ignore_ascii_case("webauthn")
        {
            continue;
        }
        if is_disallowed_autocomplete_token(token) {
            return None;
        }
        if token.eq_ignore_ascii_case("username") {
            has_username = true;
        } else if token.eq_ignore_ascii_case("current-password") {
            has_current_password = true;
        } else if token.eq_ignore_ascii_case("new-password") {
            has_new_password = true;
        } else if token.eq_ignore_ascii_case("one-time-code") {
            has_one_time_code = true;
        } else if token.eq_ignore_ascii_case("email") {
            has_email = true;
        }
    }
    let login = is_login_description(description);
    if field_type == "password" {
        if has_one_time_code && !has_current_password && !has_new_password {
            return Some(FormFieldRole::Totp);
        }
        if has_new_password && !has_current_password {
            return login.then_some(FormFieldRole::Password);
        }
        return Some(FormFieldRole::Password);
    }
    let is_text_type = matches!(field_type, "text" | "email" | "tel");
    if is_text_type || field_type == "number" {
        if has_one_time_code {
            return Some(FormFieldRole::Totp);
        }
        if is_otp_field_hint(name_or_id) {
            return Some(FormFieldRole::Totp);
        }
        if is_text_type && has_username {
            return Some(FormFieldRole::Username);
        }
        if field_type != "email"
            && !has_email
            && is_contextual_otp_hint(name_or_id)
            && is_otp_context(description)
        {
            return Some(FormFieldRole::Totp);
        }
        if is_text_type && login {
            if (field_type == "email" || has_email) && !is_hard_negative_username_hint(name_or_id) {
                return Some(FormFieldRole::Username);
            }
            if is_login_field_name(name_or_id) {
                return Some(FormFieldRole::Username);
            }
        }
    }
    None
}

fn is_text_field_type(field_type: &str) -> bool {
    matches!(field_type, "text" | "email" | "tel")
}

fn has_otp_pattern_digit_bounds(pattern: &str) -> bool {
    let mut rest = pattern;
    while let Some(idx) = rest.find('{') {
        let after = &rest[idx + 1..];
        if after.starts_with("6}") || after.starts_with("7}") || after.starts_with("8}") {
            return true;
        }
        if let Some(after_six) = after.strip_prefix('6') {
            let trimmed = after_six.trim_start_matches(char::is_whitespace);
            if let Some(after_comma) = trimmed.strip_prefix(',') {
                let tail = after_comma.trim_start_matches(char::is_whitespace);
                if tail.starts_with("7}") || tail.starts_with("8}") {
                    return true;
                }
            }
        }
        rest = after;
    }
    false
}

fn is_numeric_otp_fallback_input(field: &WebFormFieldInput<'_>) -> bool {
    if is_negative_otp_hint(field.hints) || is_login_field_name(field.hints) {
        return false;
    }
    if !field.input_mode.eq_ignore_ascii_case("numeric") && field.field_type != "number" {
        return false;
    }
    if (6..=8).contains(&field.max_length) {
        return true;
    }
    has_otp_pattern_digit_bounds(field.pattern)
}

fn is_otp_fallback_field(field: &WebFormFieldInput<'_>) -> bool {
    if has_disallowed_autocomplete(field.autocomplete) {
        return false;
    }
    let has_one_time_code = has_autocomplete_token(field.autocomplete, "one-time-code");
    if field.field_type == "password" {
        return has_one_time_code
            && !has_autocomplete_token(field.autocomplete, "current-password")
            && !has_autocomplete_token(field.autocomplete, "new-password");
    }
    let is_text_or_number = is_text_field_type(field.field_type) || field.field_type == "number";
    if !is_text_or_number {
        return false;
    }
    if has_one_time_code {
        return true;
    }
    if has_autocomplete_token(field.autocomplete, "username")
        || has_autocomplete_token(field.autocomplete, "email")
        || field.field_type == "email"
    {
        return false;
    }
    is_otp_field_hint(field.hints)
        || is_contextual_otp_hint(field.hints)
        || is_numeric_otp_fallback_input(field)
}

pub fn classify_fallback_role(field: &WebFormFieldInput<'_>) -> Option<FormFieldRole> {
    if is_otp_fallback_field(field) {
        return Some(FormFieldRole::Totp);
    }
    if field.field_type == "password" {
        return Some(FormFieldRole::Password);
    }
    if is_text_field_type(field.field_type) {
        return Some(FormFieldRole::Username);
    }
    None
}

pub fn inspect_web_form(fields: &[WebFormFieldInput<'_>], description: &str) -> WebFormInspection {
    if is_non_login_description(description) {
        return WebFormInspection::default();
    }
    let explicit_totp: Vec<usize> = fields
        .iter()
        .enumerate()
        .filter(|(_, field)| {
            has_autocomplete_token(field.autocomplete, "one-time-code")
                && classify_field_role(
                    field.field_type,
                    field.autocomplete,
                    field.hints,
                    description,
                ) == Some(FormFieldRole::Totp)
        })
        .map(|(idx, _)| idx)
        .collect();

    let password_count = fields
        .iter()
        .filter(|field| field.field_type == "password")
        .count();
    if password_count > 1 {
        return WebFormInspection {
            explicit_totp,
            ..Default::default()
        };
    }

    let mut usernames = Vec::new();
    let mut passwords = Vec::new();
    let mut totps = Vec::new();
    for (idx, field) in fields.iter().enumerate() {
        match classify_field_role(
            field.field_type,
            field.autocomplete,
            field.hints,
            description,
        ) {
            Some(FormFieldRole::Username) => usernames.push(idx),
            Some(FormFieldRole::Password) => passwords.push(idx),
            Some(FormFieldRole::Totp) => totps.push(idx),
            None => {}
        }
    }

    let password = (passwords.len() == 1).then(|| passwords[0]);
    let username = if usernames.len() == 1 {
        Some(usernames[0])
    } else if usernames.len() > 1 {
        let explicit_users: Vec<usize> = usernames
            .iter()
            .copied()
            .filter(|&idx| has_autocomplete_token(fields[idx].autocomplete, "username"))
            .collect();
        if let Some(pass_idx) = password {
            let pool = if explicit_users.is_empty() {
                &usernames
            } else {
                &explicit_users
            };
            if let Some(&before_last) = pool.iter().rfind(|&&idx| idx < pass_idx) {
                Some(before_last)
            } else if explicit_users.len() == 1 {
                Some(explicit_users[0])
            } else {
                return WebFormInspection {
                    explicit_totp,
                    ..Default::default()
                };
            }
        } else if explicit_users.len() == 1 {
            Some(explicit_users[0])
        } else {
            return WebFormInspection {
                explicit_totp,
                ..Default::default()
            };
        }
    } else if let Some(pass_idx) = password {
        (0..pass_idx)
            .rev()
            .find(|&idx| is_preceding_username_field(&fields[idx]))
    } else {
        None
    };

    let (totp, totp_cells) = if totps.len() == 1 {
        (Some(totps[0]), Vec::new())
    } else if (6..=8).contains(&totps.len()) && totps.iter().all(|&idx| fields[idx].max_length == 1)
    {
        (Some(totps[0]), totps)
    } else if totps.len() > 1 && username.is_none() && password.is_none() {
        return WebFormInspection {
            explicit_totp,
            ..Default::default()
        };
    } else {
        (None, Vec::new())
    };

    WebFormInspection {
        username,
        password,
        totp,
        totp_cells,
        explicit_totp,
    }
}

fn is_change_password_description(description: &str) -> bool {
    const PASSWORD_PREFIXES: &[&str] = &["change", "reset", "forgot", "recover", "update"];
    const SIMPLE_CJK: &[&str] = &["修改密码", "重置密码", "更改密碼", "忘记密码"];
    for (idx, _) in description.char_indices() {
        let sub = &description[idx..];
        if SIMPLE_CJK.iter().any(|word| sub.starts_with(word))
            || PASSWORD_PREFIXES
                .iter()
                .any(|prefix| matches_separated_optional(sub, prefix, &["your"], "password"))
        {
            return true;
        }
    }
    false
}

fn is_signup_description(description: &str) -> bool {
    const SIMPLE_ASCII: &[&str] = &["register", "registration"];
    const SIMPLE_CJK: &[&str] = &["注册", "註冊", "创建账号"];
    for (idx, _) in description.char_indices() {
        let sub = &description[idx..];
        if SIMPLE_ASCII
            .iter()
            .any(|word| strip_ascii_prefix(sub, word).is_some())
            || SIMPLE_CJK.iter().any(|word| sub.starts_with(word))
            || matches_separated_pair(sub, "sign", "up")
            || matches_separated_optional(sub, "create", &["an", "a"], "account")
        {
            return true;
        }
    }
    false
}

pub(crate) fn is_current_password_hint(field: &WebFormFieldInput<'_>) -> bool {
    if has_autocomplete_token(field.autocomplete, "current-password") {
        return true;
    }
    if has_autocomplete_token(field.autocomplete, "new-password") {
        return false;
    }
    const CURRENT_WORDS: &[&str] = &[
        "old",
        "current",
        "oldpassword",
        "currentpassword",
        "currpassword",
        "existing",
    ];
    const CURRENT_CJK: &[&str] = &["旧", "原", "当前", "舊", "現有"];
    contains_ascii_word(field.hints, CURRENT_WORDS) || contains_any_substr(field.hints, CURRENT_CJK)
}

fn is_confirm_password_hint(field: &WebFormFieldInput<'_>) -> bool {
    const CONFIRM_WORDS: &[&str] = &[
        "confirm",
        "confirmpassword",
        "repeat",
        "retype",
        "verify",
        "again",
    ];
    const CONFIRM_CJK: &[&str] = &["确认", "確認", "重复", "重複", "再次"];
    contains_ascii_word(field.hints, CONFIRM_WORDS) || contains_any_substr(field.hints, CONFIRM_CJK)
}

fn pick_preferred_index(candidates: &[usize], before: usize) -> Option<usize> {
    candidates
        .iter()
        .copied()
        .rfind(|&idx| idx < before)
        .or_else(|| candidates.first().copied())
}

fn find_capture_username(fields: &[WebFormFieldInput<'_>], first_password: usize) -> Option<usize> {
    let base_eligible: Vec<usize> = fields
        .iter()
        .enumerate()
        .filter(|(_, field)| {
            is_text_field_type(field.field_type)
                && !has_disallowed_autocomplete(field.autocomplete)
                && !has_autocomplete_token(field.autocomplete, "one-time-code")
                && !is_otp_field_hint(field.hints)
        })
        .map(|(idx, _)| idx)
        .collect();

    let explicit_username: Vec<usize> = base_eligible
        .iter()
        .copied()
        .filter(|&idx| has_autocomplete_token(fields[idx].autocomplete, "username"))
        .collect();
    if let Some(idx) = pick_preferred_index(&explicit_username, first_password) {
        return Some(idx);
    }

    let email_fields: Vec<usize> = base_eligible
        .iter()
        .copied()
        .filter(|&idx| {
            (fields[idx].field_type == "email"
                || has_autocomplete_token(fields[idx].autocomplete, "email"))
                && !is_hard_negative_username_hint(fields[idx].hints)
        })
        .collect();
    if let Some(idx) = pick_preferred_index(&email_fields, first_password) {
        return Some(idx);
    }

    let login_named: Vec<usize> = base_eligible
        .iter()
        .copied()
        .filter(|&idx| is_login_field_name(fields[idx].hints))
        .collect();
    if let Some(idx) = pick_preferred_index(&login_named, first_password) {
        return Some(idx);
    }

    (0..first_password)
        .rev()
        .find(|&idx| is_preceding_username_field(&fields[idx]))
}

pub fn inspect_web_capture_form(
    fields: &[WebFormFieldInput<'_>],
    description: &str,
) -> WebCaptureInspection {
    let passwords: Vec<usize> = fields
        .iter()
        .enumerate()
        .filter(|(_, field)| {
            field.field_type == "password"
                && !(has_autocomplete_token(field.autocomplete, "one-time-code")
                    && !has_autocomplete_token(field.autocomplete, "current-password")
                    && !has_autocomplete_token(field.autocomplete, "new-password"))
        })
        .map(|(idx, _)| idx)
        .collect();

    if passwords.is_empty() || passwords.len() > 3 {
        return WebCaptureInspection::default();
    }

    let is_change_desc = is_change_password_description(description);
    let is_signup_desc = is_signup_description(description);

    match *passwords.as_slice() {
        [p0, p1, p2] => {
            let username = find_capture_username(fields, p0);
            let explicit_curr: Vec<usize> = [p0, p1, p2]
                .into_iter()
                .filter(|&idx| has_autocomplete_token(fields[idx].autocomplete, "current-password"))
                .collect();
            let (current_password, new_password, confirm_password) = if explicit_curr.len() == 1 {
                let curr = explicit_curr[0];
                let rest: Vec<usize> = [p0, p1, p2]
                    .into_iter()
                    .filter(|&idx| idx != curr)
                    .collect();
                let r0 = rest[0];
                let r1 = rest[1];
                let r0_new = has_autocomplete_token(fields[r0].autocomplete, "new-password");
                let r1_new = has_autocomplete_token(fields[r1].autocomplete, "new-password");
                if (r1_new && !r0_new)
                    || (is_confirm_password_hint(&fields[r0])
                        && !is_confirm_password_hint(&fields[r1]))
                {
                    (Some(curr), Some(r1), Some(r0))
                } else {
                    (Some(curr), Some(r0), Some(r1))
                }
            } else {
                (Some(p0), Some(p1), Some(p2))
            };
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username,
                current_password,
                new_password,
                confirm_password,
            }
        }
        [p0, p1] => {
            let username = find_capture_username(fields, p0);
            let p0_curr = has_autocomplete_token(fields[p0].autocomplete, "current-password");
            let p1_curr = has_autocomplete_token(fields[p1].autocomplete, "current-password");
            let p0_new = has_autocomplete_token(fields[p0].autocomplete, "new-password");
            let p1_new = has_autocomplete_token(fields[p1].autocomplete, "new-password");

            if p0_curr && p1_new {
                return WebCaptureInspection {
                    kind: WebCaptureKind::ChangePassword,
                    username,
                    current_password: Some(p0),
                    new_password: Some(p1),
                    confirm_password: None,
                };
            }
            if p1_curr && p0_new {
                return WebCaptureInspection {
                    kind: WebCaptureKind::ChangePassword,
                    username,
                    current_password: Some(p1),
                    new_password: Some(p0),
                    confirm_password: None,
                };
            }
            if is_change_desc && !is_signup_desc {
                return if p0_curr
                    || (is_current_password_hint(&fields[p0])
                        && !is_current_password_hint(&fields[p1]))
                {
                    WebCaptureInspection {
                        kind: WebCaptureKind::ChangePassword,
                        username,
                        current_password: Some(p0),
                        new_password: Some(p1),
                        confirm_password: None,
                    }
                } else if p1_curr || is_current_password_hint(&fields[p1]) {
                    WebCaptureInspection {
                        kind: WebCaptureKind::ChangePassword,
                        username,
                        current_password: Some(p1),
                        new_password: Some(p0),
                        confirm_password: None,
                    }
                } else {
                    WebCaptureInspection {
                        kind: WebCaptureKind::ChangePassword,
                        username,
                        current_password: None,
                        new_password: Some(p0),
                        confirm_password: Some(p1),
                    }
                };
            }
            if p0_curr && !p1_curr {
                return WebCaptureInspection {
                    kind: WebCaptureKind::ChangePassword,
                    username,
                    current_password: Some(p0),
                    new_password: Some(p1),
                    confirm_password: None,
                };
            }
            if p1_curr && !p0_curr {
                return WebCaptureInspection {
                    kind: WebCaptureKind::ChangePassword,
                    username,
                    current_password: Some(p1),
                    new_password: Some(p0),
                    confirm_password: None,
                };
            }
            WebCaptureInspection {
                kind: WebCaptureKind::Signup,
                username,
                current_password: None,
                new_password: Some(p0),
                confirm_password: Some(p1),
            }
        }
        [p0] => {
            let has_curr = has_autocomplete_token(fields[p0].autocomplete, "current-password");
            let has_new = has_autocomplete_token(fields[p0].autocomplete, "new-password");
            if is_change_desc && !is_signup_desc && (has_new || !has_curr) {
                return WebCaptureInspection {
                    kind: WebCaptureKind::ChangePassword,
                    username: find_capture_username(fields, p0),
                    current_password: None,
                    new_password: Some(p0),
                    confirm_password: None,
                };
            }
            if (has_new && !has_curr) || is_signup_desc {
                return WebCaptureInspection {
                    kind: WebCaptureKind::Signup,
                    username: find_capture_username(fields, p0),
                    current_password: None,
                    new_password: Some(p0),
                    confirm_password: None,
                };
            }
            let form = inspect_web_form(fields, description);
            let username = form.username.or_else(|| find_capture_username(fields, p0));
            let password = form.password.unwrap_or(p0);
            WebCaptureInspection {
                kind: WebCaptureKind::Login,
                username,
                current_password: None,
                new_password: Some(password),
                confirm_password: None,
            }
        }
        _ => WebCaptureInspection::default(),
    }
}

/// Returns true when a button/action label unambiguously represents a non-submit
/// secondary control (password visibility toggle, cancel, back, reset, help, or recovery link).
pub fn is_non_submit_action_label(label: &str) -> bool {
    let trimmed = label.trim();
    if trimmed.is_empty() {
        return false;
    }
    const CJK_NON_SUBMIT: &[&str] = &[
        "显示密码",
        "隐藏密码",
        "查看密码",
        "取消",
        "返回",
        "上一步",
        "关闭",
        "清除",
        "重置",
        "帮助",
        "了解更多",
        "隐私",
        "条款",
        "重新发送",
        "换种方式",
        "使用其他账号",
        "忘记密码",
        "找回密码",
        "忘记邮箱",
        "忘记账号",
    ];
    if contains_any_substr(trimmed, CJK_NON_SUBMIT) {
        return true;
    }
    let words = collect_ascii_words(trimmed);
    if words.is_empty() {
        return false;
    }
    const SINGLE_WORDS: &[&str] = &[
        "cancel", "back", "previous", "close", "dismiss", "clear", "reset", "help", "privacy",
        "terms", "resend",
    ];
    if has_ascii_word(&words, SINGLE_WORDS) {
        return true;
    }
    has_ascii_pair(&words, &["show", "hide", "toggle", "reveal"], &["password"])
        || has_ascii_pair(&words, &["learn"], &["more"])
        || has_ascii_pair(&words, &["forgot"], &["password", "email", "username"])
        || has_ascii_triple(&words, &["forgot"], &["your"], &["password"])
        || has_ascii_triple(&words, &["try"], &["another"], &["way"])
        || has_ascii_triple(&words, &["use"], &["another"], &["account"])
}

/// Extracts a high-confidence hidden/readonly username field index for separated
/// password-step capture forms (for example Google's hidden `autocomplete="username"` email input).
/// Never returns password, OTP, or generic CSRF/hidden token inputs.
pub fn pick_hidden_capture_username(fields: &[WebFormFieldInput<'_>]) -> Option<usize> {
    let eligible = |field: &WebFormFieldInput<'_>| {
        field.field_type != "password"
            && !has_disallowed_autocomplete(field.autocomplete)
            && !has_autocomplete_token(field.autocomplete, "one-time-code")
            && !is_otp_field_hint(field.hints)
    };

    if let Some(idx) = fields
        .iter()
        .position(|field| eligible(field) && has_autocomplete_token(field.autocomplete, "username"))
    {
        return Some(idx);
    }

    if let Some(idx) = fields.iter().position(|field| {
        eligible(field)
            && (field.field_type == "email" || has_autocomplete_token(field.autocomplete, "email"))
            && !is_hard_negative_username_hint(field.hints)
    }) {
        return Some(idx);
    }

    fields.iter().position(|field| {
        eligible(field)
            && is_text_field_type(field.field_type)
            && is_login_field_name(field.hints)
            && !is_negative_username_hint(field.hints)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn field<'a>(
        field_type: &'a str,
        autocomplete: &'a str,
        hints: &'a str,
    ) -> WebFormFieldInput<'a> {
        WebFormFieldInput {
            field_type,
            autocomplete,
            hints,
            input_mode: "",
            pattern: "",
            max_length: -1,
        }
    }

    #[test]
    fn description_and_field_role_helpers_match_forms_policy() {
        for login in [
            "Sign in",
            "SIGN-IN",
            "log_in",
            "/login",
            "账号登录",
            "立即登入",
        ] {
            assert!(is_login_description(login));
            assert!(!is_non_login_description(login));
        }
        for non_login in [
            "Sign up",
            "Create an account",
            "Create account",
            "Create a account",
            "Change password",
            "Reset your password",
            "Forgot-your_password",
            "Recover password",
            "Update your password",
            "Subscribe to updates",
            "/login Subscribe to updates",
            "Register",
            "Checkout",
            "Shipping",
            "Contact us",
            "订阅",
            "订购",
            "注册",
            "註冊",
            "创建账号",
            "修改密码",
            "重置密码",
            "更改密碼",
            "忘记密码",
        ] {
            assert!(is_non_login_description(non_login), "{non_login}");
        }

        for name in [
            "user",
            "username",
            "userName",
            "user_name",
            "TANGRAM__PSP_11__userName",
            "login",
            "email",
            "USERNAME",
            "Email",
            "account",
            "phone",
            "手机号/用户名/邮箱",
        ] {
            assert!(is_login_field_name(name), "{name}");
        }
        for name in [
            "",
            "email1",
            "cc-number",
            "firstName",
            "search_user",
            "短信验证码",
        ] {
            assert!(!is_login_field_name(name), "{name}");
        }

        assert_eq!(
            classify_field_role("text", "section-a webauthn username", "", ""),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_field_role("password", "current-password", "", ""),
            Some(FormFieldRole::Password)
        );
        assert_eq!(
            classify_field_role("password", "", "", ""),
            Some(FormFieldRole::Password)
        );
        assert_eq!(
            classify_field_role("password", "off", "", ""),
            Some(FormFieldRole::Password)
        );
        assert_eq!(
            classify_field_role("password", "new-password", "", ""),
            None
        );
        assert_eq!(
            classify_field_role("password", "new-password", "", "Sign in"),
            Some(FormFieldRole::Password)
        );
        assert_eq!(
            classify_field_role("password", "one-time-code", "", ""),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("number", "one-time-code", "", ""),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("number", "", "otp", "Sign in"),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("email", "", "", "Log in"),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_field_role("text", "false", "TANGRAM__PSP_11__userName", "登录"),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_field_role("text", "", "login", "Sign in"),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_field_role("password", "", "", "Sign in"),
            Some(FormFieldRole::Password)
        );
        assert_eq!(
            classify_field_role("text", "cc-number", "login", "/login"),
            None
        );
        assert_eq!(
            classify_field_role("text", "given-name", "username", "Sign in"),
            None
        );
        assert_eq!(
            classify_field_role("password", "current-password", "", "Change password"),
            None
        );
        assert_eq!(
            classify_field_role("email", "email", "", "/login Subscribe to updates"),
            None
        );
        assert_eq!(
            classify_field_role("text", "current-password", "", "Sign in"),
            None
        );
        assert_eq!(
            classify_field_role("text", "section-验证码 username", "", "Sign in"),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_field_role(
                "text",
                "off",
                "app_otp app_totp XXXXXX",
                "/sessions/sudo Confirm access Verify"
            ),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role(
                "text",
                "off",
                "XXXXXX",
                "/settings/tokens Confirm access Verify"
            ),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("text", "", "two_factor_code", ""),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("text", "", "一次性密码", "/security"),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_field_role("text", "", "postal_code 000000", "Confirm access Verify"),
            None
        );
        assert_eq!(
            classify_field_role("text", "", "captcha_code 图形验证码", "Sign in Verify"),
            None
        );
        assert_eq!(
            classify_field_role("text", "", "promo_code", "Verify"),
            None
        );
        assert_eq!(
            classify_field_role("text", "", "code", "/settings/profile Save"),
            None
        );
        assert_eq!(
            classify_field_role("text", "", "user_code", "/login Sign in"),
            Some(FormFieldRole::Username)
        );
    }

    #[test]
    fn build_form_description_filters_secondary_auth_links_only_on_explicit_login_forms() {
        let baidu = build_form_description(
            "/v2/api/",
            &["账号登录", "登录", "忘记密码", "立即注册"],
            &[
                "TANGRAM__PSP_11__form",
                "https://passport.baidu.com/v2/api/?login",
            ],
        );
        assert!(!is_non_login_description(&baidu));
        assert!(is_login_description(&baidu));

        let signup = build_form_description(
            "/signup",
            &["Sign in", "Create an account"],
            &["signup-form"],
        );
        assert!(is_non_login_description(&signup));

        let no_login = build_form_description("/settings", &["忘记密码", "Save"], &[]);
        assert!(is_non_login_description(&no_login));
    }

    #[test]
    fn inspect_web_form_handles_multi_field_inferred_username_and_split_otp_cells() {
        let inferred = inspect_web_form(
            &[
                field("text", "off", "acct_x1 f0"),
                field("password", "false", "p0"),
            ],
            "",
        );
        assert_eq!(inferred.username, Some(0));
        assert_eq!(inferred.password, Some(1));

        let with_search = inspect_web_form(
            &[
                field("text", "", "search_query 搜索"),
                field("password", "false", "p0"),
            ],
            "",
        );
        assert_eq!(with_search.username, None);
        assert_eq!(with_search.password, Some(1));

        let with_code = inspect_web_form(
            &[
                field("text", "", "verify code"),
                field("password", "false", "p0"),
            ],
            "",
        );
        assert_eq!(with_code.username, None);
        assert_eq!(with_code.password, Some(1));

        let split_cells: Vec<WebFormFieldInput<'_>> = (0..6)
            .map(|_| WebFormFieldInput {
                field_type: "text",
                autocomplete: "one-time-code",
                hints: "",
                input_mode: "numeric",
                pattern: "",
                max_length: 1,
            })
            .collect();
        let split = inspect_web_form(&split_cells, "Sign in");
        assert_eq!(split.totp, Some(0));
        assert_eq!(split.totp_cells, vec![0, 1, 2, 3, 4, 5]);
        assert_eq!(split.explicit_totp, vec![0, 1, 2, 3, 4, 5]);

        let two_passwords = inspect_web_form(
            &[
                field("password", "current-password", ""),
                field("password", "new-password", ""),
                field("text", "one-time-code", ""),
            ],
            "Sign in",
        );
        assert_eq!(two_passwords.password, None);
        assert_eq!(two_passwords.username, None);
        assert_eq!(two_passwords.totp, None);
        assert_eq!(two_passwords.explicit_totp, vec![2]);

        assert_eq!(
            inspect_web_form(
                &[
                    field("text", "username", ""),
                    field("password", "current-password", "")
                ],
                "Create an account",
            ),
            WebFormInspection::default()
        );
    }

    #[test]
    fn classify_fallback_role_matches_otp_and_numeric_bounds() {
        assert_eq!(
            classify_fallback_role(&WebFormFieldInput {
                field_type: "text",
                autocomplete: "off",
                hints: "app_otp XXXXXX",
                input_mode: "numeric",
                pattern: "",
                max_length: -1,
            }),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_fallback_role(&WebFormFieldInput {
                field_type: "text",
                autocomplete: "off",
                hints: "",
                input_mode: "numeric",
                pattern: r"[0-9]{6, 8}",
                max_length: -1,
            }),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_fallback_role(&WebFormFieldInput {
                field_type: "number",
                autocomplete: "off",
                hints: "",
                input_mode: "",
                pattern: "",
                max_length: 6,
            }),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_fallback_role(&field("password", "one-time-code", "")),
            Some(FormFieldRole::Totp)
        );
        assert_eq!(
            classify_fallback_role(&field("text", "", "x9a2 f0")),
            Some(FormFieldRole::Username)
        );
        assert_eq!(
            classify_fallback_role(&field("number", "", "quantity")),
            None
        );
        assert_eq!(
            classify_fallback_role(&field("text", "cc-number", "123456")),
            Some(FormFieldRole::Username)
        );
    }

    #[test]
    fn shared_android_chrome_helpers_agree_on_input_and_autocomplete_rules() {
        assert!(is_non_text_html_input("hidden"));
        assert!(is_non_text_html_input("checkbox"));
        assert!(!is_non_text_html_input("text"));
        assert!(!is_non_text_html_input("password"));
        assert!(has_disallowed_autocomplete("section-pay cc-number"));
        assert!(!has_disallowed_autocomplete(
            "section-name webauthn username"
        ));
        assert!(!is_preceding_username_hints_eligible("", "code"));
        assert!(!is_preceding_username_hints_eligible("", "验证码"));
        assert!(!is_preceding_username_hints_eligible("one-time-code", ""));
        assert!(is_preceding_username_hints_eligible("off", "acct_x1"));
    }

    #[test]
    fn inspect_web_capture_form_classifies_change_password_signup_login_and_non_password() {
        assert_eq!(WebCaptureKind::None.as_str(), "none");
        assert_eq!(WebCaptureKind::Login.as_str(), "login");
        assert_eq!(WebCaptureKind::Signup.as_str(), "signup");
        assert_eq!(WebCaptureKind::ChangePassword.as_str(), "changePassword");

        // 3-field change password (standard order)
        let three_pw = inspect_web_capture_form(
            &[
                field("text", "username", "user"),
                field("password", "current-password", "old"),
                field("password", "new-password", "new"),
                field("password", "new-password", "confirm"),
            ],
            "Change password",
        );
        assert_eq!(
            three_pw,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: Some(0),
                current_password: Some(1),
                new_password: Some(2),
                confirm_password: Some(3),
            }
        );

        // 3-field change password (out of order autocomplete tokens)
        let reordered = inspect_web_capture_form(
            &[
                field("password", "new-password", "confirm_password"),
                field("password", "new-password", "new_password"),
                field("password", "current-password", "current"),
            ],
            "",
        );
        assert_eq!(
            reordered,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: None,
                current_password: Some(2),
                new_password: Some(1),
                confirm_password: Some(0),
            }
        );

        // 2-field current + new password via autocomplete
        let two_curr_new = inspect_web_capture_form(
            &[
                field("email", "email", "email"),
                field("password", "current-password", ""),
                field("password", "new-password", ""),
            ],
            "",
        );
        assert_eq!(
            two_curr_new,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: Some(0),
                current_password: Some(1),
                new_password: Some(2),
                confirm_password: None,
            }
        );

        // 2-field change password inferred from description + current hint
        let two_curr_hint = inspect_web_capture_form(
            &[
                field("password", "", "旧密码"),
                field("password", "", "新密码"),
            ],
            "修改密码",
        );
        assert_eq!(
            two_curr_hint,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: None,
                current_password: Some(0),
                new_password: Some(1),
                confirm_password: None,
            }
        );

        // 2-field reset password (new + confirm, no old hint)
        let two_reset = inspect_web_capture_form(
            &[
                field("password", "", "new_password"),
                field("password", "", "confirm_password"),
            ],
            "Reset your password",
        );
        assert_eq!(
            two_reset,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: None,
                current_password: None,
                new_password: Some(0),
                confirm_password: Some(1),
            }
        );

        // 1-field reset password
        let one_reset = inspect_web_capture_form(
            &[field("password", "new-password", "password")],
            "Reset password",
        );
        assert_eq!(
            one_reset,
            WebCaptureInspection {
                kind: WebCaptureKind::ChangePassword,
                username: None,
                current_password: None,
                new_password: Some(0),
                confirm_password: None,
            }
        );

        // 2-field signup
        let two_signup = inspect_web_capture_form(
            &[
                field("text", "name", "fullname"),
                field("email", "email", "email"),
                field("password", "new-password", ""),
                field("password", "new-password", "confirm"),
            ],
            "Create an account",
        );
        assert_eq!(
            two_signup,
            WebCaptureInspection {
                kind: WebCaptureKind::Signup,
                username: Some(1),
                current_password: None,
                new_password: Some(2),
                confirm_password: Some(3),
            }
        );

        // 1-field new-password signup
        let one_signup = inspect_web_capture_form(
            &[
                field("text", "username", "user"),
                field("password", "new-password", ""),
            ],
            "Sign up",
        );
        assert_eq!(
            one_signup,
            WebCaptureInspection {
                kind: WebCaptureKind::Signup,
                username: Some(0),
                current_password: None,
                new_password: Some(1),
                confirm_password: None,
            }
        );

        // Standard login
        let login = inspect_web_capture_form(
            &[
                field("text", "username", "login"),
                field("password", "current-password", "password"),
            ],
            "Sign in",
        );
        assert_eq!(
            login,
            WebCaptureInspection {
                kind: WebCaptureKind::Login,
                username: Some(0),
                current_password: None,
                new_password: Some(1),
                confirm_password: None,
            }
        );

        // OTP-only password field and non-password forms return None
        assert_eq!(
            inspect_web_capture_form(&[field("password", "one-time-code", "otp")], "Verify",),
            WebCaptureInspection::default()
        );
        assert_eq!(
            inspect_web_capture_form(&[field("text", "username", "user")], "Sign in"),
            WebCaptureInspection::default()
        );

        // More than 3 password fields returns None
        assert_eq!(
            inspect_web_capture_form(
                &[
                    field("password", "", ""),
                    field("password", "", ""),
                    field("password", "", ""),
                    field("password", "", ""),
                ],
                "",
            ),
            WebCaptureInspection::default()
        );
    }

    #[test]
    fn email_address_and_structural_signals_avoid_soft_negative_false_rejections() {
        let dedirock = [
            field(
                "email",
                "",
                "username inputEmail name@example.com Email Address",
            ),
            field(
                "password",
                "off",
                "password inputPassword Password Password",
            ),
            field("checkbox", "", "rememberme Remember Me"),
        ];
        let dedirock_desc = "/index.php/login Login https://billing.dedirock.com/index.php/login";
        let form = inspect_web_form(&dedirock, dedirock_desc);
        assert_eq!(form.username, Some(0));
        assert_eq!(form.password, Some(1));
        assert_eq!(
            inspect_web_capture_form(&dedirock, dedirock_desc),
            WebCaptureInspection {
                kind: WebCaptureKind::Login,
                username: Some(0),
                current_password: None,
                new_password: Some(1),
                confirm_password: None,
            }
        );

        for accepted in [
            "Email Address",
            "E-mail address",
            "Enter your email address",
            "邮箱地址",
            "电子邮箱地址",
            "邮件地址",
            "Email地址",
        ] {
            for field_type in ["text", "email"] {
                let fields = [field(field_type, "", accepted), field("password", "", "pw")];
                assert_eq!(
                    inspect_web_form(&fields, "Login").username,
                    Some(0),
                    "expected autofill username for ({field_type}, {accepted})"
                );
                assert_eq!(
                    inspect_web_capture_form(&fields, "Login").username,
                    Some(0),
                    "expected capture username for ({field_type}, {accepted})"
                );
            }
        }

        for rejected in [
            "Street Address",
            "Mailing Address",
            "Billing Address",
            "Address",
            "收货地址",
            "邮寄地址",
            "邮箱/收货地址",
            "邮箱地址 收货地址",
        ] {
            let fields = [field("text", "", rejected), field("password", "", "pw")];
            assert_eq!(
                inspect_web_form(&fields, "Login").username,
                None,
                "expected autofill rejection for {rejected}"
            );
            assert_eq!(
                inspect_web_capture_form(&fields, "Login").username,
                None,
                "expected capture rejection for {rejected}"
            );
        }

        for weak_profile_email in ["Company Email", "Organization Email"] {
            let email_fields = [
                field("email", "", weak_profile_email),
                field("password", "", "pw"),
            ];
            assert_eq!(
                inspect_web_form(&email_fields, "Login").username,
                Some(0),
                "expected autofill email for {weak_profile_email}"
            );
            assert_eq!(
                inspect_web_capture_form(&email_fields, "Login").username,
                Some(0),
                "expected capture email for {weak_profile_email}"
            );
        }

        let company_text = [field("text", "", "Company"), field("password", "", "pw")];
        assert_eq!(inspect_web_form(&company_text, "Login").username, None);
        assert_eq!(
            inspect_web_capture_form(&company_text, "Login").username,
            None
        );

        let search_email = [
            field("email", "", "Search email"),
            field("password", "", "pw"),
        ];
        assert_eq!(inspect_web_form(&search_email, "Login").username, None);
        assert_eq!(
            inspect_web_capture_form(&search_email, "Login").username,
            None
        );

        for hints in ["Email Address", "Company"] {
            let signup = [
                field("email", "username", hints),
                field("password", "new-password", "password"),
                field("password", "new-password", "confirm"),
            ];
            assert_eq!(
                inspect_web_capture_form(&signup, "Create account"),
                WebCaptureInspection {
                    kind: WebCaptureKind::Signup,
                    username: Some(0),
                    current_password: None,
                    new_password: Some(1),
                    confirm_password: Some(2),
                },
                "expected signup capture username for {hints}"
            );
        }
    }

    #[test]
    fn non_submit_action_label_filters_secondary_controls_and_keeps_submit_labels() {
        for non_submit in [
            "Show password",
            "Hide password",
            "Toggle password",
            "Reveal password",
            "显示密码",
            "隐藏密码",
            "查看密码",
            "Cancel",
            "Back",
            "Previous",
            "Close",
            "Dismiss",
            "Clear",
            "Reset",
            "Help",
            "Learn more",
            "Privacy",
            "Terms",
            "Resend",
            "Try another way",
            "Use another account",
            "Forgot password?",
            "Forgot your password",
            "Forgot email",
            "Forgot username",
            "取消",
            "返回",
            "上一步",
            "关闭",
            "清除",
            "重置",
            "帮助",
            "了解更多",
            "隐私",
            "条款",
            "重新发送",
            "换种方式",
            "使用其他账号",
            "忘记密码",
            "找回密码",
            "忘记邮箱",
            "忘记账号",
        ] {
            assert!(
                is_non_submit_action_label(non_submit),
                "expected non-submit for {non_submit:?}"
            );
        }

        for submit in [
            "",
            "   ",
            "Next",
            "Next / 下一步",
            "下一步",
            "Sign in",
            "Sign in / 登录",
            "Log in",
            "Continue",
            "Continue / 继续",
            "Submit",
            "Create account",
            "Sign up",
            "Update password",
            "Verify",
            "OK",
            "确认",
            "提交",
            "注册",
            "登录",
        ] {
            assert!(
                !is_non_submit_action_label(submit),
                "expected submit-eligible for {submit:?}"
            );
        }
    }

    #[test]
    fn pick_hidden_capture_username_prefers_explicit_username_and_skips_tokens() {
        assert_eq!(
            pick_hidden_capture_username(&[
                field("hidden", "", "csrf_token"),
                field("email", "username", "Username"),
            ]),
            Some(1)
        );
        assert_eq!(
            pick_hidden_capture_username(&[
                field("email", "email", "email"),
                field("text", "username", "identifier"),
            ]),
            Some(1)
        );
        assert_eq!(
            pick_hidden_capture_username(&[
                field("hidden", "", "csrf"),
                field("email", "", "search email"),
                field("email", "", "account email"),
            ]),
            Some(2)
        );
        assert_eq!(
            pick_hidden_capture_username(&[
                field("password", "username", "fake_pw"),
                field("text", "one-time-code", "otp"),
                field("hidden", "", "state"),
            ]),
            None
        );
        assert_eq!(
            pick_hidden_capture_username(&[
                field("text", "", "username"),
                field("text", "", "other"),
            ]),
            Some(0)
        );
        assert_eq!(
            pick_hidden_capture_username(&[field("text", "", "search username")]),
            None
        );
    }

    #[test]
    fn is_password_field_hint_accepts_password_terms_and_rejects_negatives() {
        for positive in [
            "password",
            "passwd",
            "pswd",
            "user_pwd",
            "login_password",
            "登录密码",
            "确认新密码",
            "密碼",
        ] {
            assert!(
                is_password_field_hint(positive),
                "expected password hint for {positive:?}"
            );
        }
        for negative in [
            "one-time password",
            "一次性密码",
            "forgot password",
            "显示密码",
            "密码提示",
            "密码问题",
            "短信密码",
            "search_password",
            "密保",
            "email",
        ] {
            assert!(
                !is_password_field_hint(negative),
                "expected non-password hint for {negative:?}"
            );
        }
    }
}
