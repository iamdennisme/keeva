# 架构与开发

[English](ARCHITECTURE.md) | **简体中文** · [README](../README.zh-CN.md) · [更新日志](../CHANGELOG.md) · [安全报告](../.github/SECURITY.md)

[![CI](https://github.com/iamdennisme/keeva/actions/workflows/ci.yml/badge.svg)](https://github.com/iamdennisme/keeva/actions/workflows/ci.yml)

[分层设计](#分层设计) · [安全模型](#安全模型) · [平台基线](#平台基线) · [源码构建](#源码构建) · [仓库结构](#仓库结构)

## 分层设计

Keeva 将业务规则、加解密与宿主状态机收敛在 Rust 中。Flutter 只负责界面呈现，各端原生宿主在共享契约下提供薄操作系统调用。

```mermaid
flowchart TD
    UI["Flutter 界面 (app/lib)"] -->|"类型化意图与投影 (FRB)"| Facade["Rust 门面与 HostRuntime (crates/keeva_facade)"]
    UI -.->|"窗口与菜单通道"| Channel["薄 UI 通道 (app/lib/platform)"]
    Facade -->|"业务规则与状态机"| Core["Rust 核心 (crates/keeva_core)"]
    Facade -->|"HTTPS / TLS (rustls-platform-verifier)"| Remote["WebDAV / Dropbox / OneDrive"]
    Core -->|"无状态原子能力与不透明令牌"| Platform["平台契约 (crates/keeva_platform)"]
    Platform -->|"C-ABI (桌面) / JNI (Android)"| Hosts["原生宿主 (Swift / Kotlin / C++)"]
    Hosts <-->|"本地 IPC / Native Messaging (Noise WASM)"| Ext["Chrome 扩展 (extensions/chrome)"]
```

### 分层边界

依赖严格单向流动。替换 Flutter 只需接入新的 UI 消费方，新增操作系统只需实现无状态平台契约。

| 层级 | 目录 | 职责 | 禁止项 |
| --- | --- | --- | --- |
| Flutter 界面 | [`app/lib/`](../app/lib/) | 页面、导航、未提交输入、`DomainRevisions` 与 `GlobalNoticeView` 推流订阅 | 业务规则、密码库 IO、HTTPS 请求 |
| Rust 门面 | [`crates/keeva_facade/`](../crates/keeva_facade/) | 异步优先 FRB 边界、`HostRuntime`、`AppStorage`、`LocalIpcServer`、系统 TLS（`rustls-platform-verifier`） | UI 状态、让 URL 或秘密跨越 Dart FFI |
| Rust 核心 | [`crates/keeva_core/`](../crates/keeva_core/) | 纯 `std` KDBX 4.0/4.1 编解码、业务规则、Android/Chrome 共用表单分类器、`KVSE\x01` 安全存储信封、`epoch` 与 `generation` 撤销 | `std::fs`、`unsafe` 代码、平台 `cfg` 分支、HTTP 或 FRB 依赖 |
| 原生消息助手 | [`crates/keeva_native_host/`](../crates/keeva_native_host/) | 统一的桌面端 Chrome Native Messaging Helper，经本地 IPC 连接 `HostRuntime` | 解析密码库或持有持久化状态 |
| 平台契约 | [`crates/keeva_platform/`](../crates/keeva_platform/) | 无状态原子操作、不透明令牌、中立钥匙串策略与跨端合约测试 | 有状态会话、直接网络调用 |
| 原生宿主 | [`app/`](../app/) | 桌面薄 C-ABI 与 Android JNI 原生能力、钥匙串、截屏与自动填充 | 密码库解析、信封编解码、直连远端 HTTP |

桌面端关闭主窗口时保持 Rust 会话已解锁，并释放主 Flutter 引擎降低内存占用；从托盘、Dock 或设置入口再次打开时在单引擎主窗口中重新挂载 UI（窗口位置与尺寸持久化在 Rust `AppStorage`）。

Rust 与 Flutter 之间通过单一推流通道和强类型命令返回值通信。调用 `attach_ui` 会原子注册接收端并将 `UiPushFrame::Bootstrap` 作为第 0 帧发出，随后按五个领域（`access`、`workspace`、`settings`、`autofill`、`diagnostics`）推送单调递增的 `DomainRevisions`。推流接收端的挂载仅由 FRB `attach_ui` 负责，桌面原生宿主只在隐藏或销毁引擎时调用单向 `keeva_host_detach_ui`，与 `keeva/ui/events` 通道生命周期解耦。全局通知与启动意图通过同一推流中的 `GlobalNoticeView` 和 `UiLaunchIntentView` 传递，各 FRB 命令直接返回强类型结果，不再传递无类型事件列表。

静态与契约门禁由 [`tools/check_arch.py`](../tools/check_arch.py)、[`tools/check_ui.py`](../tools/check_ui.py)、[`tools/gen_tokens.py`](../tools/gen_tokens.py) 的 `--check` 模式和 [`crates/keeva_platform/tests/contract.rs`](../crates/keeva_platform/tests/contract.rs) 共同承担，校验分层边界、设计令牌、状态反馈组件、零跳测与各端能力一致性。

## 安全模型

### 写入核验

- 保存前，Rust 核对文件身份与内容哈希，发现外部修改时阻断覆盖并保留草稿。
- 原生宿主执行原子替换与刷盘：macOS 使用 `F_FULLFSYNC`，Android SAF 使用 `fd.sync()`，Windows 使用 `FlushFileBuffers` 与 `ReplaceFileW`，Linux 使用 `renameat` 与 `fsync`。
- 刷盘完成后，Rust 重新读回并解密确认成功才报告已保存。
- 遇到不确定 IO 或网络结果（`OutcomeUncertain`）时触发读回核对，不盲目重试。

### 内存与撤销

- 手动锁定、切库、空闲超时、系统锁屏、睡眠或退出会通过 `Zeroizing` 清零草稿与已解码秘密。
- 生命周期切换递增单调 `epoch` 与 `generation` 计数器，丢弃迟到的平台或网络回调。
- 补丁后的 [`vendor/keepass/`](../vendor/keepass/) 中，Argon2id KDF 改用操作系统映射内存块。

### 远端传输与离线缓存

- WebDAV 对公网地址强制使用 HTTPS，仅对字面量私有局域网、回环及 Tailscale CGNAT 地址允许直连（绕过代理、限制同源重定向）的 HTTP 连接，阻断 HTTPS 降级重定向；对反代忽略 `Accept-Encoding: identity` 返回的 `gzip`/`deflate` 响应执行有界流式解压并移除已失效的线缆长度头；优先校验强或无引号 `ETag` 与 `If-Match`，在服务端缺失或弱化 `ETag` 时回退为写前全量密文 SHA-256 校验、无条件 `PUT` 与写后全量回读校验，并在新建远端库前检查目标是否存在。
- Dropbox 使用 PKCE OAuth（macOS/Android 回调 `keeva://auth/dropbox`，Windows/Linux 本地回环回调 `http://127.0.0.1:28741/auth/dropbox`），校验 `update(rev)` 与 `strict_conflict`，支持自定义 App Key。
- OneDrive 使用 Microsoft identity platform v2.0 的 OAuth 2.0 PKCE（macOS 与 Android 回调 `keeva://auth/onedrive`，Windows 与 Linux 双栈回环回调 `http://localhost:28741/auth/onedrive`），绑定 `/v1.0/me/drive` 的账号与驱动器标识，在直传和分会话上传中通过 `If-Match` 校验 `DriveItem.eTag`，并支持自定义客户端 ID。
- 联网验证通过的远端库在本机保留加密只读缓存，断网时照常解锁、搜索、复制密码和查看验证码，同时禁止修改远端文件。

### 系统与浏览器隔离

- 敏感剪贴板写入附带所有权令牌，定时清除只删除 Keeva 写入的内容；Linux 同步附加 `x-kde-passwordManagerHint`。
- macOS 启用 `EnableSecureEventInput` 与 `NSWindow.sharingType = .none`；Android Release 启用 `FLAG_SECURE` 与 `android:allowBackup="false"`；Windows 启用 `WDA_EXCLUDEFROMCAPTURE`。
- [`extensions/chrome/`](../extensions/chrome/) 通过统一的 Rust Native Messaging Helper 与 Rust/WASM Noise 协议本地配对，复用编译进 WASM 的纯 Rust 表单分类器与协议常量，统一使用可清零的 WASM `rqrr` 解码二维码，提供两阶段只读释放、同源分步接力与 HTTPS 防降级保护。
- Keeva 不发送遥测。诊断日志默认关闭，仅写本地文件，并按白名单脱敏。

### KDBX 与密钥文件

- 支持 KeePass XML v1.0/v2.0、32 字节二进制、64 位十六进制文本、SHA-256 密钥文件以及本地 `.keyx` 生成。
- 保存时保留未知字段、自定义图标、UUID、保护标记与元数据；无法保证无损往返时阻断写入。
- 打开时兼容受限长度的 KDBX 4 `EndOfHeader` 标记，保存时写回标准标记。
- 受限文本及 PNG、JPEG、简单 WebP 静态图片附件纯内存解码预览，不写临时文件。

## 平台基线

| 平台 | 最低基线 | 宿主与系统能力范围 |
| --- | --- | --- |
| macOS | 15.0+（`arm64`） | Swift 宿主、C-ABI 桥接、Touch ID（`biometryCurrentSet`）、Data Protection 钥匙串、单帧屏幕扫码、托盘、单引擎设置页、Rust Native Messaging Helper、拖拽式 DMG |
| Windows | 11 22H2+（`x64` 或 `arm64`） | Win32 C++ runner、C-ABI 桥接、DPAPI（`DeviceUnlocked` 凭据）与 TPM + Windows Hello（`BiometricProtected` 凭据）、单帧屏幕扫码、托盘、单引擎设置页、Named Pipe IPC、Rust Native Messaging Helper、Rust + Direct2D 单文件 `setup.exe` 与免安装便携 `.zip` |
| Linux | `x64` 或 `arm64` 桌面端 | GTK3 C++ runner、C-ABI 桥接、`libsecret-1` 钥匙串、XDG Desktop Portal 屏幕扫码、托盘、单引擎设置页、Unix Domain Socket IPC、Rust Native Messaging Helper、`.deb` 与 `.tar.gz` |
| Android | 12 / API 31+（`arm64-v8a`，16 KB 页对齐） | Kotlin 宿主、JNI 桥接、SAF IO、Keystore 生物识别、相机与相册扫码、`AutofillService`、`CredentialProviderService`（Android 14 / API 34+） |
| Chrome | 桌面版 Chrome | Rust/WASM Noise 配对、两阶段只读填充、同源接力、网页扫码、WebAuthn 通行密钥选择界面 |

> [!NOTE]
> `make check`、`make test`、`make test-swift`、`make test-linux`、`make test-android` 或 `make test-extension` 通过不代表真机硬件、签名安装包或系统服务已完成验收。人工验收清单在 GitHub Issues 追踪。

## 源码构建

开发与测试仅使用 `test-vaults/` 中本机生成的合成 KDBX 文件，严禁打开真实密码库。中国大陆网络环境可按需设置 `KEEVA_CARGO_ARGS='--config config/cargo-china.toml'`。

```sh
fenv install
make check    # 令牌同步、UI 规范、架构边界、rustfmt/clippy、dart format/analyze
make test     # Rust workspace + 假平台全流程，以及 Flutter 单测与交互测试
```

<details>
<summary>前置环境与各平台 SDK</summary>

- Rust（锁定在 [`rust-toolchain.toml`](../rust-toolchain.toml)，含 `rustfmt` 与 `clippy`）。
- Flutter（锁定在 [`.flutter-version`](../.flutter-version)，经 [fenv](https://github.com/gavinliu/fenv) 调用；可用 `FLUTTER=flutter DART=dart` 覆盖）。
- Python 3（打包、宣传图合成、官网资源同步与安装包测试还需 `Pillow`）。
- macOS 需要 Xcode。
- Windows 需要 Visual Studio 与 CMake（用于构建与打包 `setup.exe`）。
- Linux 需要 `clang`、`cmake`、`ninja-build`、`pkg-config`、`libgtk-3-dev`、`libsecret-1-dev`、`libayatana-appindicator3-dev`、`libgdk-pixbuf-2.0-dev`、`libpng-dev` 与 `liblzma-dev`。
- Android 需要 Android SDK、NDK `28.2.13676358` 与 `aarch64-linux-android` Rust 目标。
- Chrome 扩展需要 Node.js 与 `wasm32-unknown-unknown` Rust 目标。

</details>

<details>
<summary>各平台构建、原生测试与资源命令</summary>

```sh
# macOS（Apple 芯片）
make build-rust && make build-macos
make build-macos-release
make test-swift

# Linux（x64 或 arm64）
make build-rust-linux && make build-linux
make build-linux-release
make test-linux
make package-linux && make test-package-linux

# Android（arm64-v8a，16 KB 页对齐）
make build-rust-android && make build-android
make build-android-release
make test-android

# Chrome 扩展（构建后在 chrome://extensions 加载 extensions/chrome/）
make build-extension && make test-extension

# KDBX 跨工具互操作测试
make test-interop

# 宣传截图与官网资源同步
make showcase && python3 -B tools/sync_website_assets.py
```

在 Windows 11（`x64` 或 `arm64`）上，使用 `make test-windows` 运行 C++/WinRT 原生测试，使用 `make package-windows` 打包安装器。全部代码生成（`make tokens`、`make icons`、`make frb`）、校验与打包目标见 [`Makefile`](../Makefile)。

</details>

<details>
<summary>可选本地配置（云同步 OAuth 客户端标识与正式版签名）</summary>

源码不内置 Dropbox 或 OneDrive 的 OAuth 客户端标识。你可以在编译期通过 `.env` 注入，或在运行后进入**设置**的**高级**页填写自定义值。

1. 将 [`.env.example`](../.env.example) 复制为被 Git 忽略的 `.env`。
2. 如需启用 Dropbox，在 [Dropbox 开发者后台](https://www.dropbox.com/developers/apps) 创建 Scoped Access 应用，添加回调地址 `keeva://auth/dropbox`（macOS 与 Android）和 `http://127.0.0.1:28741/auth/dropbox`（Windows 与 Linux），勾选 `account_info.read`、`files.metadata.read`、`files.content.read`、`files.content.write`，并将公开的 App key（不要填写 App secret）写入 `.env` 中的 `KEEVA_DROPBOX_CLIENT_ID`。
3. 如需启用 Microsoft OneDrive，在 [Microsoft Entra 管理中心](https://entra.microsoft.com/) 注册支持**任何组织目录中的账户和个人 Microsoft 账户**的公共客户端应用，在**移动和桌面应用程序**平台下添加回调地址 `keeva://auth/onedrive` 和 `http://localhost:28741/auth/onedrive`，勾选 Microsoft Graph 委托权限 `offline_access`、`User.Read`、`Files.ReadWrite`，并将公开的应用程序（客户端）ID 写入 `.env` 中的 `KEEVA_ONEDRIVE_CLIENT_ID`。

Debug 构建与自动化测试不需要正式签名。如需构建签名版 macOS 或 Android 安装包，请将 [`.signing.env.example`](../.signing.env.example) 复制为 `.signing.env` 并设置权限 `600`：

```sh
cp .signing.env.example .signing.env
chmod 600 .signing.env
```

</details>

## 仓库结构

| 路径 | 职责 |
| --- | --- |
| [`app/`](../app/) | 共享 Flutter 界面与 macOS、Android、Windows、Linux 原生宿主 |
| [`crates/keeva_core/`](../crates/keeva_core/) | 业务规则、KDBX 编解码、状态机及 `epoch` 与 `generation` 撤销 |
| [`crates/keeva_facade/`](../crates/keeva_facade/) | FRB 门面、`HostRuntime`、`LocalIpcServer` 与共享 HTTPS 传输 |
| [`crates/keeva_native_host/`](../crates/keeva_native_host/) | 统一的桌面端 Chrome Native Messaging Helper 与本地 IPC 桥接 |
| [`crates/keeva_platform/`](../crates/keeva_platform/) | 无状态平台操作、回执类型与跨端合约测试 |
| [`extensions/chrome/`](../extensions/chrome/) | Chrome 自动填充扩展与 Rust/WASM Noise 配对模块 |
| [`vendor/keepass/`](../vendor/keepass/) | 带解析上限与 OS 映射 Argon2id 内存补丁的 `keepass-rs` |
| [`design/`](../design/) | [设计令牌](../design/tokens.json)、[字形定义](../design/glyphs.json)、[应用图标](../design/keeva_icon.svg)与品牌图形 |
| [`docs/`](./) | 架构文档、[第三方声明](THIRD_PARTY_NOTICES.md)与 [`screenshots/`](screenshots/) |
| [`website/`](../website/) | 双语静态官网与隐私政策 |
| [`installer/`](../installer/) | macOS、Windows 与 Linux 安装器共享规范 |
| [`tools/`](../tools/) | 生成器、架构与 UI 门禁、宣传图同步及签名打包脚本 |
| [`AGENTS.md`](../AGENTS.md) | 仓库开发规则与安全边界 |
