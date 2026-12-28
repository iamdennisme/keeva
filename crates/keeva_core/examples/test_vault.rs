//! 生成本地手动验收与 UI 回归用的唯一合成测试库（KDBX 4.1，低成本 AES KDF，主密码 123456）。
//! 用法：cargo run -p keeva_core --example test_vault -- test-vaults/test-fixture.kdbx

use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use keepass::db::{Value, fields};
use keepass::{
    Database, DatabaseKey,
    config::{DatabaseVersion, KdfConfig},
};
use keeva_core::passkey::{PasskeyRecord, crypto::generate_p256_keypair, write_record};

/// 最小有效 1x1 蓝色 PNG（合成附件预览样本）。
const SYNTHETIC_PNG: &[u8] = &[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
    0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0x60, 0xA8, 0xF8, 0x0F,
    0x00, 0x02, 0x04, 0x01, 0x00, 0x62, 0x6D, 0x91, 0x5E, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
    0x44, 0xAE, 0x42, 0x60, 0x82,
];

fn main() {
    let out = std::env::args_os()
        .nth(1)
        .unwrap_or_else(|| "test-vaults/test-fixture.kdbx".into());
    if let Some(parent) = std::path::Path::new(&out).parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).expect("create output dir");
    }

    let keypair = generate_p256_keypair().expect("generate synthetic p256 keypair");

    let mut db = Database::new();
    db.config.version = DatabaseVersion::KDB4(1);
    db.config.kdf_config = KdfConfig::Aes { rounds: 10 };

    let (github_id, bin_uuid) = {
        let mut root = db.root_mut();
        root.name = "Keeva 测试库".into();

        // 1. 完整登录条目：TOTP + 2 个附件（文本 + PNG）+ 2 个历史版本 + 标签 + 多行备注
        let mut github = root.add_entry();
        github.set_unprotected(fields::TITLE, "GitHub 演示");
        github.set_unprotected(fields::USERNAME, "demo@example.invalid");
        github.set_protected(fields::PASSWORD, "DemoPass!123456");
        github.set_unprotected(fields::URL, "https://github.com");
        github.set_protected(
            "otp",
            "otpauth://totp/KeevaDemo:demo@example.invalid?secret=JBSWY3DPEHPK3PXP&issuer=KeevaDemo",
        );
        github.tags.push("开发".into());
        github.tags.push("常用".into());
        github.add_attachment(
            "recovery-codes.txt",
            Value::unprotected(b"SYNTHETIC-CODE-0001\nSYNTHETIC-CODE-0002\n".to_vec()),
        );
        github.add_attachment("demo-badge.png", Value::unprotected(SYNTHETIC_PNG.to_vec()));
        let github_id = github.id();

        github.set_unprotected(fields::NOTES, "第一版合成备注。");
        let v1 = (*github).clone();
        github.history.get_or_insert_default().append_entry(v1);

        github.set_unprotected(fields::NOTES, "第二版合成备注，用于测试历史记录列表。");
        let v2 = (*github).clone();
        github.history.get_or_insert_default().append_entry(v2);

        github.set_unprotected(
            fields::NOTES,
            "用于测试阅读态与编辑态对齐、密码显示、多行备注展示。\n第二行合成备注。",
        );

        // 2. 通行密钥演示条目
        let mut passkey_entry = root.add_entry();
        passkey_entry.set_unprotected(fields::TITLE, "Passkey 演示");
        passkey_entry.set_unprotected(fields::USERNAME, "passkey@example.invalid");
        passkey_entry.set_protected(fields::PASSWORD, "Passkey#123456");
        passkey_entry.set_unprotected(fields::URL, "https://auth.example.invalid");
        passkey_entry.tags.push("安全".into());
        passkey_entry.tags.push("常用".into());
        let cred_id = b"synthetic-test-vault-cred-01".to_vec();
        let user_handle = b"synthetic-test-vault-user-01".to_vec();
        write_record(
            &mut passkey_entry,
            &PasskeyRecord {
                credential_id_b64: URL_SAFE_NO_PAD.encode(&cred_id),
                credential_id: cred_id,
                rp_id: "auth.example.invalid".into(),
                user_handle_b64: URL_SAFE_NO_PAD.encode(&user_handle),
                user_handle,
                username: "passkey@example.invalid".into(),
                user_display_name: Some("演示用户".into()),
                private_key_pem: keypair.private_key_pem.clone(),
            },
        );

        // 3. 简易条目
        let mut simple = root.add_entry();
        simple.set_unprotected(fields::TITLE, "简易条目");
        simple.set_unprotected(fields::USERNAME, "simple-user");
        simple.set_protected(fields::PASSWORD, "Simple#123456");

        // 4. 纯验证码条目（测试 TOTP-only 提示横幅）
        let mut totp_only = root.add_entry();
        totp_only.set_unprotected(fields::TITLE, "纯验证码示例");
        totp_only.set_protected(
            "otp",
            "otpauth://totp/KeevaTotp:totp@example.invalid?secret=KRSXG5CTMVRXEZLU&issuer=KeevaTotp",
        );
        totp_only.tags.push("安全".into());

        // 5-7. 工作分组（3 层嵌套）
        let mut work = root.add_group();
        work.name = "工作".into();

        let mut server = work.add_entry();
        server.set_unprotected(fields::TITLE, "测试服务器");
        server.set_unprotected(fields::USERNAME, "ops-admin");
        server.set_protected(fields::PASSWORD, "Server#123456");
        server.set_unprotected(fields::URL, "https://panel.example.invalid:8443");
        server.set_unprotected(fields::NOTES, "内网演示节点");
        server.set_protected("API Token", "syn-token-0000");
        server.set_unprotected("主机端口", "10.0.0.12:8443");
        server.set_unprotected("机房区域", "华东一区");
        server.tags.push("运维".into());

        let mut cloud = work.add_group();
        cloud.name = "云服务".into();
        let mut storage = cloud.add_entry();
        storage.set_unprotected(fields::TITLE, "对象存储");
        storage.set_unprotected(fields::USERNAME, "storage-key");
        storage.set_protected(fields::PASSWORD, "Bucket#123456");
        storage.set_protected("Access Secret", "syn-secret-9999");
        storage.tags.push("开发".into());
        storage.tags.push("运维".into());

        let mut east = cloud.add_group();
        east.name = "华东生产".into();
        let mut db_entry = east.add_entry();
        db_entry.set_unprotected(fields::TITLE, "数据库集群");
        db_entry.set_unprotected(fields::USERNAME, "db-readonly");
        db_entry.set_protected(fields::PASSWORD, "Cluster#123456");
        db_entry.set_unprotected(fields::URL, "https://db.example.invalid");
        db_entry.tags.push("运维".into());
        db_entry.tags.push("安全".into());

        // 8-10. 个人分组（含长多行备注 + 银行卡字段）
        let mut personal = root.add_group();
        personal.name = "个人".into();

        let mut mail = personal.add_entry();
        mail.set_unprotected(fields::TITLE, "个人邮箱");
        mail.set_unprotected(fields::USERNAME, "alice@example.invalid");
        mail.set_protected(fields::PASSWORD, "Mail#123456");
        mail.set_unprotected(fields::URL, "https://mail.example.invalid");
        mail.tags.push("个人".into());

        let mut memo = personal.add_entry();
        memo.set_unprotected(fields::TITLE, "安全备忘录");
        memo.set_unprotected(
            fields::NOTES,
            "第 1 行：合成安全备忘录示例。\n\
             第 2 行：用于测试长备注折行与滚动高度。\n\
             第 3 行：阅读态默认折叠后可点击展开。\n\
             第 4 行：编辑态输入框随内容自动增高。\n\
             第 5 行：不含用户名和密码字段的纯备注条目。\n\
             第 6 行：确认左侧徽标与右侧操作顶对齐。\n\
             第 7 行：合成内容，无任何真实凭证。\n\
             第 8 行：末尾行检查。",
        );
        memo.tags.push("个人".into());
        memo.tags.push("常用".into());

        let mut card = personal.add_entry();
        card.set_unprotected(fields::TITLE, "演示银行卡");
        card.set_unprotected("卡号", "6222 0000 0000 1234");
        card.set_protected("CVV", "842");
        card.set_unprotected("有效期", "12/29");
        card.tags.push("金融".into());
        card.tags.push("个人".into());

        // 空分组
        let mut pending = root.add_group();
        pending.name = "待整理".into();

        // 回收站（含已删除条目与已删除子分组）
        let mut bin = root.add_group();
        bin.name = "回收站".into();
        let mut deleted = bin.add_entry();
        deleted.set_unprotected(fields::TITLE, "已删除条目");
        deleted.set_unprotected(fields::USERNAME, "archived-user");
        deleted.set_protected(fields::PASSWORD, "Archived#123456");
        let mut deleted_group = bin.add_group();
        deleted_group.name = "已删除分组".into();
        let mut archived = deleted_group.add_entry();
        archived.set_unprotected(fields::TITLE, "归档旧账号");
        archived.set_unprotected(fields::USERNAME, "legacy-user");
        archived.set_protected(fields::PASSWORD, "Legacy#123456");
        let bin_uuid = bin.id().uuid();

        (github_id, bin_uuid)
    };

    db.meta.recyclebin_enabled = Some(true);
    db.meta.recyclebin_uuid = Some(bin_uuid);

    assert!(db.edit_entry_attachments_without_history(
        github_id,
        &["recovery-codes.txt", "demo-badge.png"],
        &[
            (
                "recovery-codes.txt",
                b"SYNTHETIC-CODE-0001\nSYNTHETIC-CODE-0002\n",
            ),
            ("demo-badge.png", SYNTHETIC_PNG),
        ],
    ));

    let credentials = DatabaseKey::new().with_password("123456");
    let mut bytes = Vec::new();
    db.save(&mut bytes, credentials).expect("save test fixture");
    std::fs::write(&out, &bytes).expect("write test fixture");
}
