use keepass::db::{EntryRef, fields};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub enum Template {
    Login,
    SecureNote,
    BankCard,
    Identity,
    Server,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub enum TemplateFieldKind {
    Title,
    Username,
    Password,
    Url,
    Notes,
    Cardholder,
    CardNumber,
    ExpiryDate,
    SecurityCode,
    FullName,
    IdNumber,
    BirthDate,
    Host,
    Port,
    PrivateKey,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct TemplateFieldSpec {
    pub kind: TemplateFieldKind,
    pub storage_key: &'static str,
    pub protected: bool,
}

impl TemplateFieldKind {
    /// Returns the canonical language-neutral persistent KDBX field key.
    pub const fn storage_key(self) -> &'static str {
        match self {
            Self::Title => fields::TITLE,
            Self::Username => fields::USERNAME,
            Self::Password => fields::PASSWORD,
            Self::Url => fields::URL,
            Self::Notes => fields::NOTES,
            Self::Cardholder => "Cardholder",
            Self::CardNumber => "CardNumber",
            Self::ExpiryDate => "ExpiryDate",
            Self::SecurityCode => "SecurityCode",
            Self::FullName => "FullName",
            Self::IdNumber => "IdNumber",
            Self::BirthDate => "BirthDate",
            Self::Host => "Host",
            Self::Port => "Port",
            Self::PrivateKey => "PrivateKey",
        }
    }

    pub fn from_storage_key(template: Option<Template>, key: &str) -> Option<Self> {
        const STANDARD: [TemplateFieldKind; 5] = [
            TemplateFieldKind::Title,
            TemplateFieldKind::Username,
            TemplateFieldKind::Password,
            TemplateFieldKind::Url,
            TemplateFieldKind::Notes,
        ];
        if let Some(kind) = STANDARD
            .into_iter()
            .find(|kind| key.eq_ignore_ascii_case(kind.storage_key()))
        {
            return Some(kind);
        }
        template.and_then(|t| {
            t.field_specs()
                .iter()
                .find(|spec| key.eq_ignore_ascii_case(spec.storage_key))
                .map(|spec| spec.kind)
        })
    }
}

const fn spec(kind: TemplateFieldKind, protected: bool) -> TemplateFieldSpec {
    TemplateFieldSpec {
        kind,
        storage_key: kind.storage_key(),
        protected,
    }
}

const LOGIN_SPECS: [TemplateFieldSpec; 5] = [
    spec(TemplateFieldKind::Title, false),
    spec(TemplateFieldKind::Username, false),
    spec(TemplateFieldKind::Password, true),
    spec(TemplateFieldKind::Url, false),
    spec(TemplateFieldKind::Notes, false),
];
const SECURE_NOTE_SPECS: [TemplateFieldSpec; 2] = [
    spec(TemplateFieldKind::Title, false),
    spec(TemplateFieldKind::Notes, false),
];
const BANK_CARD_SPECS: [TemplateFieldSpec; 6] = [
    spec(TemplateFieldKind::Title, false),
    spec(TemplateFieldKind::Cardholder, false),
    spec(TemplateFieldKind::CardNumber, true),
    spec(TemplateFieldKind::ExpiryDate, false),
    spec(TemplateFieldKind::SecurityCode, true),
    spec(TemplateFieldKind::Notes, false),
];
const IDENTITY_SPECS: [TemplateFieldSpec; 5] = [
    spec(TemplateFieldKind::Title, false),
    spec(TemplateFieldKind::FullName, false),
    spec(TemplateFieldKind::IdNumber, true),
    spec(TemplateFieldKind::BirthDate, false),
    spec(TemplateFieldKind::Notes, false),
];
const SERVER_SPECS: [TemplateFieldSpec; 7] = [
    spec(TemplateFieldKind::Title, false),
    spec(TemplateFieldKind::Username, false),
    spec(TemplateFieldKind::Password, true),
    spec(TemplateFieldKind::Host, false),
    spec(TemplateFieldKind::Port, false),
    spec(TemplateFieldKind::PrivateKey, true),
    spec(TemplateFieldKind::Notes, false),
];

impl Template {
    pub fn key(self) -> &'static str {
        match self {
            Self::Login => "login",
            Self::SecureNote => "secureNote",
            Self::BankCard => "bankCard",
            Self::Identity => "identity",
            Self::Server => "server",
        }
    }

    pub fn supports_totp(self) -> bool {
        matches!(self, Self::Login)
    }

    /// Protected type metadata must never affect public entry projections.
    pub(crate) fn from_entry(entry: &EntryRef<'_>) -> Option<Self> {
        let value = entry.fields.get("Keeva.Type")?;
        if value.is_protected() {
            return None;
        }
        Self::from_key(value.get().as_str())
    }

    pub fn from_key(key: &str) -> Option<Self> {
        [
            Self::Login,
            Self::SecureNote,
            Self::BankCard,
            Self::Identity,
            Self::Server,
        ]
        .into_iter()
        .find(|template| template.key() == key)
    }

    pub const fn field_specs(self) -> &'static [TemplateFieldSpec] {
        match self {
            Self::Login => &LOGIN_SPECS,
            Self::SecureNote => &SECURE_NOTE_SPECS,
            Self::BankCard => &BANK_CARD_SPECS,
            Self::Identity => &IDENTITY_SPECS,
            Self::Server => &SERVER_SPECS,
        }
    }
}

pub(crate) const STANDARD_NAMES: [&str; 5] = [
    fields::TITLE,
    fields::USERNAME,
    fields::PASSWORD,
    fields::URL,
    fields::NOTES,
];

// Reserve both English and legacy Chinese standard labels for new custom keys.
// Imported keys keep their spelling and remain editable by their exact stored name.
pub(crate) const STANDARD_LABELS: [&str; 10] = [
    "Title",
    "UserName",
    "Password",
    "URL",
    "Notes",
    "标题",
    "用户名",
    "密码",
    "网址",
    "备注",
];

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum StandardField {
    Username,
    Password,
    Url,
    Notes,
}

impl StandardField {
    pub(crate) const ALL: [Self; 4] = [Self::Username, Self::Password, Self::Url, Self::Notes];

    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::Username => fields::USERNAME,
            Self::Password => fields::PASSWORD,
            Self::Url => fields::URL,
            Self::Notes => fields::NOTES,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn template_field_specs_expose_semantic_kinds_with_canonical_kdbx_storage_keys() {
        let bank_card: Vec<_> = Template::BankCard
            .field_specs()
            .iter()
            .map(|spec| (spec.kind, spec.storage_key, spec.protected))
            .collect();
        assert_eq!(
            bank_card,
            [
                (TemplateFieldKind::Title, fields::TITLE, false),
                (TemplateFieldKind::Cardholder, "Cardholder", false),
                (TemplateFieldKind::CardNumber, "CardNumber", true),
                (TemplateFieldKind::ExpiryDate, "ExpiryDate", false),
                (TemplateFieldKind::SecurityCode, "SecurityCode", true),
                (TemplateFieldKind::Notes, fields::NOTES, false),
            ]
        );
        assert_eq!(
            TemplateFieldKind::from_storage_key(Some(Template::BankCard), "Cardholder"),
            Some(TemplateFieldKind::Cardholder)
        );
        assert_eq!(
            TemplateFieldKind::from_storage_key(Some(Template::Identity), "IdNumber"),
            Some(TemplateFieldKind::IdNumber)
        );
        assert_eq!(
            TemplateFieldKind::from_storage_key(Some(Template::Server), "PrivateKey"),
            Some(TemplateFieldKind::PrivateKey)
        );
        assert_eq!(
            TemplateFieldKind::from_storage_key(Some(Template::BankCard), "持卡人"),
            None
        );
        assert!(Template::Login.supports_totp());
        assert!(!Template::BankCard.supports_totp());
        assert!(!Template::SecureNote.supports_totp());
        assert!(!Template::Identity.supports_totp());
        assert!(!Template::Server.supports_totp());
    }

    #[test]
    fn standard_labels_reserve_english_and_chinese_names() {
        for standard in STANDARD_NAMES {
            assert!(
                STANDARD_LABELS.contains(&standard),
                "STANDARD_LABELS missing {standard}"
            );
        }
        for legacy in ["标题", "用户名", "密码", "网址", "备注"] {
            assert!(
                STANDARD_LABELS.contains(&legacy),
                "STANDARD_LABELS missing {legacy}"
            );
        }
    }

    #[test]
    fn legacy_chinese_custom_fields_round_trip_unchanged_as_custom_fields() {
        use keepass::{
            Database, DatabaseKey,
            config::{DatabaseVersion, KdfConfig},
        };

        let mut db = Database::new();
        db.config.version = DatabaseVersion::KDB4(1);
        db.config.kdf_config = KdfConfig::Aes { rounds: 1 };
        let entry_id = {
            let mut root = db.root_mut();
            let mut entry = root.add_entry();
            entry.set_unprotected(fields::TITLE, "Legacy Card");
            entry.set_unprotected("Keeva.Type", Template::BankCard.key());
            entry.set_unprotected("持卡人", "Zhang San");
            entry.set_protected("卡号", "4111-0000-0000-1111");
            entry.set_unprotected("有效期", "12/30");
            entry.set_protected("安全码", "123");
            entry.id()
        };

        let key = DatabaseKey::new().with_password("synthetic-roundtrip-only");
        let mut bytes = Vec::new();
        db.save(&mut bytes, key.clone()).expect("save kdbx");
        let reloaded = Database::open(&mut bytes.as_slice(), key).expect("reopen kdbx");
        let entry = reloaded.entry(entry_id).expect("entry exists");

        assert_eq!(Template::from_entry(&entry), Some(Template::BankCard));
        for (legacy_key, expected_value, expected_protected) in [
            ("持卡人", "Zhang San", false),
            ("卡号", "4111-0000-0000-1111", true),
            ("有效期", "12/30", false),
            ("安全码", "123", true),
        ] {
            assert_eq!(
                TemplateFieldKind::from_storage_key(Some(Template::BankCard), legacy_key),
                None,
                "legacy key {legacy_key} must stay a custom field"
            );
            let value = entry
                .fields
                .get(legacy_key)
                .expect("legacy field preserved");
            assert_eq!(value.get().as_str(), expected_value);
            assert_eq!(value.is_protected(), expected_protected);
        }
    }
}
