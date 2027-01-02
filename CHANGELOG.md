# Changelog

All notable changes to Keeva are documented in this file.

## [1.2.5] - 2027-01-02

Full diff: https://github.com/iamdennisme/keeva/compare/v1.2.4...v1.2.5

### 中文

#### 功能改进

- **Windows 便携版数据目录隔离**：Windows 便携版应用数据与密钥统一存放在便携目录下的 `user-data` 目录中，打包脚本自动排除 `user-data` 并校验相关常量，同时更新中英文 README 说明。
- **跨端 UI/UX 与扩展体验打磨**：修复 macOS、Android、国际化及 Chrome 扩展中的焦点管理、布局细节、反馈提示与文案问题，并在 `.gitattributes` 中将 Flutter 桌面端生成注册文件固定为 LF 换行。

#### 问题修复

- **分步登录与人机验证凭据保存（#32）**：桌面浏览器扩展通过 Rust WASM 导出 `is_non_submit_action`、`pick_hidden_capture_username` 与 PSL `registrable_domain`，支持拦截 `button[type=button]`、`[role=button]` 与可信 Enter 提交，并在 worker 内存中暂存第一步用户名、支持同站 HTTPS 重定向保留保存提示；新增 `U4` Google 风格分步登录 + 人机验证夹具。
- **Android 分步登录用户名保留（#32）**：Rust 层提取隐藏保存用户名并在内存中按同源/同站与原生包名隔离暂存（TTL 5 分钟），Android 侧通过 `FLAG_DELAY_SAVE`、`clientState` 与多 `FillContext` 合并保留分步登录用户名并补齐 JNI 桥接与单测。
- **Android 自动填充兼容模式加固**：新增 `is_password_field_hint` 文本提示兜底并排除 OTP/搜索/密保/显示密码等负向词，推断前置用户名时优先选择聚焦节点；兼容模式 `AssistStructure` 解析补齐 `EditText` 类名兜底、缺失 `TYPE_CLASS_TEXT` 的密码/邮箱变体识别及 `contentDescription` 合并去重；API 33+ `Dataset` 同步设置 `dialogPresentation` 与 `Field` presentation。

### English

#### Improvements

- **Windows portable user-data directory**: Isolated Windows portable app data and keys under the portable `user-data` directory, excluded `user-data` in packaging scripts with constant checks, and documented the layout in both README files.
- **Cross-platform UI/UX and extension polish**: Resolved RefineTaste audit findings across macOS, Android, i18n, and Chrome extension focus, layout, feedback, and copy; pinned Flutter desktop generated registrant files to LF in `.gitattributes`.

#### Bug fixes

- **Separated multi-step login capture and save offers (#32)**: Exported `is_non_submit_action`, `pick_hidden_capture_username`, and PSL `registrable_domain` from Rust via WASM to capture `button[type=button]`, `[role=button]`, and trusted Enter submits, stage step-1 usernames in worker RAM across intermediate CAPTCHA steps, and preserve save offers across same-site HTTPS redirects while keeping saved targets locked to the submission origin. Added the `U4` Google-style multi-step + CAPTCHA fixture.
- **Android multi-step login username preservation (#32)**: Extracted hidden save usernames in Rust with 5-minute RAM staging isolated by origin/site and native package, bridged through JNI, and preserved usernames across separated Android steps using `FLAG_DELAY_SAVE`, `clientState`, and merged `FillContext` values.
- **Android autofill compat-mode hardening**: Added `is_password_field_hint` fallback rejecting OTP/search/hint/toggle negatives and preferred focused preceding username candidates. Extended `AssistStructure` parsing with `EditText` class-name fallback, password/email input-type variations without `TYPE_CLASS_TEXT`, and deduplicated `contentDescription` merging, plus API 33+ `dialogPresentation` and per-`Field` presentations on `Dataset`.

## [1.2.4] - 2027-01-01

Full diff: https://github.com/iamdennisme/keeva/compare/v1.2.3...v1.2.4

### 中文

#### 问题修复

- **Windows 无头 Windows Hello 解锁交接与回退**：去除 Windows Native Messaging Host 中 `allowForeground` 的重复 Authenticode/PID 校验，将扩展侧 `allowForeground` 超时从 `300ms` 提升至 `1500ms`，加固临时 Hello anchor 前台置前逻辑（增加 `ForceWindowToForeground`），并在 `ExternalHeadless` 遭遇 `NotForeground` 回退拉起主窗口时自动 arm 快速解锁（真正的生物识别失败仍保持关闭）（#39）。
- **锁定态浏览器配对死循环**：密码库锁定时不再暴露浏览器配对确认弹窗，避免弹窗挡在解锁页上导致点击「允许」静默失败并反复重弹；锁定态收到配对请求唤醒主窗口时自动 arm 快速解锁，解锁后自动弹出配对确认，重新锁定时自动收起。
- **跨平台测试构建**：导出 Windows 便携宿主辅助函数供非 Windows 平台的 `keeva_facade` 单测构建使用，修复 CI 编译失败。

### English

#### Bug fixes

- **Windows headless Windows Hello handoff and fallback**: Removed duplicate Authenticode/PID verification on the Windows Native Messaging Host `allowForeground` path, increased the extension `allowForeground` timeout from `300ms` to `1500ms`, strengthened transient Hello anchor foreground acquisition with `ForceWindowToForeground`, and armed auto quick unlock on `ExternalHeadless` `NotForeground` fallback while keeping genuine biometric errors disarmed (#39).
- **Locked-vault browser pairing confirmation loop**: Deferred browser pairing prompt projection while the vault is locked so the dialog no longer blocks the unlock screen and loops on denied approval under `sensitive_settings_locked()`. Armed auto quick unlock when pairing wakes a locked vault, revealed the pairing prompt automatically after unlock, and dismissed it on relock.
- **Cross-platform test builds**: Exported portable Windows host helpers across non-Windows test builds so `keeva_facade` lib tests compile cleanly on Linux and macOS.

## [1.2.3] - 2027-01-01

Full diff: https://github.com/iamdennisme/keeva/compare/v1.2.2...v1.2.3

### 中文

#### 新增功能

- **Windows 便携版与浏览器自动注册**：新增免安装便携包 `Keeva-1.2.3-windows-x64-portable.zip`（应用内更新改为打开 GitHub Releases 页面），开启浏览器自动填充时自动写入当前用户 `HKCU` Native Messaging 注册表项，检测到其他有效安装目录时提示冲突，并在自动填充设置页提供手动「注册 / 切换到当前目录 / 移除注册」操作（#42）。
- **统一填充策略与 KDBX 版本升级**：新增统一 `FillPolicy` 模型（支持按组配置自动输入策略与完整 URL / 主机名 / 主域名 / 路径匹配模式），支持 KDBX 3.x 升级至 4.0/4.1，桌面端 Auto-Type 支持 SendKeys 组合键、重复次数、扩展按键、自定义字段 `{S:...}` 快捷标签及选择器记住窗口（#40）。
- **浏览器扩展无头生物识别解锁**：macOS、Windows 与 Linux 桌面端支持在密码库锁定时直接由浏览器扩展发起无头生物识别解锁，并补齐 Windows `allowForeground` 前台交接（#39）。
- **Android 应用关联与移动端导航 dock**：Android 手动系统填充确认页新增「同时关联此应用」（`rememberApp`）选项（#41）；移动端新增底部浮动胶囊导航栏与全宽侧滑抽屉手势（#37）。

#### 功能改进

- **Windows 安装路径体验**：安装器支持自由编辑安装路径并自动追加 `\Keeva` 目录，同时补齐路径安全校验（#40）。
- **自动填充与安全细节**：优化桌面端 Auto-Type 渐进式展开、匹配范围与启动恢复；刷新 Android GPM 特权浏览器白名单；浏览器扩展请求上下文附带脱敏 `framePath`。

#### 问题修复

- **Windows 凭据与浏览器连接**：无可用 TPM 时 `DeviceUnlocked` 凭据自动回退至 DPAPI 保护（兼容已有 TPM 包装记录），解决 OneDrive / WebDAV 及扩展连接报“无法保存或读取连接凭据”的问题（#43、#41）；连接身份不可读时在设置页提供「重置连接」恢复入口（#41）；Windows 安装器补齐 Edge 与 Firefox Native Messaging Host 注册并对齐桌面 WebAuthn 扩展回退（#38）。
- **锁定态安全与跨端修复**：锁定时限制敏感设置并在锁定时自动关闭桌面设置窗口（#36），修复小视口锁定页脚溢出；修复 Android OneDrive 凭据保存失败（#35）；缓存 Android 自动填充提醒横幅状态防止重挂载闪烁（#37）；加固 KDBX 3.x 解析上限，并修复 Windows Rust 1.101 Clippy 与 MSVC `/WX` 测试编译问题。

### English

#### New features

- **Windows portable release with browser registration**: Ships unpacked `Keeva-1.2.3-windows-x64-portable.zip` (in-app updates open the GitHub Releases page). Automatically registers current-user `HKCU` Native Messaging keys when autofill is enabled, detects conflicts against other active Keeva installations, and adds manual Register / Use this folder / Remove controls in Autofill settings (#42).
- **Unified FillPolicy and KDBX upgrade**: Added a unified `FillPolicy` model (group-level Auto-Type policies plus full URL, host, domain, and path matching), KDBX 3.x to 4.0/4.1 upgrade UI, SendKeys modifiers/repeats/extended keys, `{S:...}` custom field chips, and picker remember-window support (#40).
- **Headless biometric unlock from extensions**: Added headless biometric unlock from browser extensions across macOS, Windows, and Linux with Windows `allowForeground` handoff (#39).
- **Android app linking and mobile navigation dock**: Added the "Link this app" (`rememberApp`) option on manual Android system fill confirmation (#41), plus a floating capsule bottom navigation dock and full-width drawer swipe on mobile (#37).

#### Improvements

- **Windows installer path editing**: Supports editing the install path freely, auto-appending `\Keeva`, and validating path safety (#40).
- **Autofill and platform hardening**: Refined desktop Auto-Type progressive disclosure, matching, and startup restore; refreshed the Android GPM privileged browser allowlist; included sanitized `framePath` in extension autofill context.

#### Bug fixes

- **Windows secure storage and browser connection**: Added DPAPI fallback for `DeviceUnlocked` credentials when TPM is unavailable (preserving existing TPM-wrapped records) so OneDrive, WebDAV, and extension IPC work without TPM (#43, #41); added a "Reset connection" action when saved browser connection identity is unreadable (#41); registered Windows Edge and Firefox Native Messaging Hosts in the installer and aligned desktop WebAuthn extension fallback (#38).
- **Locked-state safety and cross-platform fixes**: Restricted sensitive settings while locked and closed desktop settings windows on lock (#36), fixed locked footer overflow in tiny viewports, fixed Android OneDrive credential save failure (#35), cached Android autofill banner status to eliminate remount flicker (#37), hardened KDBX 3.x parser bounds, and fixed Windows Rust 1.101 Clippy and MSVC `/WX` test build issues.

## [1.2.2] - 2026-12-29

Full diff: https://github.com/iamdennisme/keeva/compare/v1.2.1...v1.2.2

### 中文

#### 新增功能

- **Microsoft OneDrive 同步与局域网 WebDAV**：新增 OneDrive OAuth 2.0 PKCE 云存储（支持 `/v1.0/me/drive` 账户绑定、`If-Match` 冲突校验、分会话上传与自定义客户端 ID），并允许字面量私网、回环及 Tailscale CGNAT 地址使用直连 HTTP WebDAV（附非阻塞提示）。
- **自动加密备份**：支持为每个密码库绑定一个本机目录或 WebDAV、Dropbox、OneDrive 备份目标。保存后在后台自动镜像加密 `.kdbx` 文件，也支持手动立即备份、状态展示与失败重试，不复制 `.keyx` 密钥文件。
- **桌面全局 Auto-Type**：覆盖 macOS、Windows 与 Linux，支持全局热键、窗口标题与关联匹配、选择器界面、条目级 Auto-Type 编辑与 macOS 辅助功能设置直达。
- **Android 系统保存密码**：通过 `AutofillService`（`SaveInfo` / `onSaveRequest`）与 `CredentialProviderService`（`CreatePasswordRequest`）保存新密码或更新已有条目，与桌面端统一凭据保存界面和表单分类器。

#### 功能改进

- **WebDAV 兼容性与错误提示**：支持 `gzip` 与 `deflate` 响应有界流式解压并去除 `ETag` 首尾空白；服务端缺失或弱化 `ETag` 时保持可写并回退至写前 SHA-256 校验与写后全量回读（在密码库信息中提示），同时细分网络、TLS 与无效响应打开错误。
- **界面与交互打磨**：阅读页网址支持截断与点击打开，统一历史元数据脚注与分组阅读卡，提升矢量图标与 TOTP 倒计时圆环清晰度，恢复液态玻璃通透度、阴影与徽标色彩，统一移除/删除确认列表并延迟远端浏览与自动填充忙碌指示。

#### 问题修复

- **自动填充与凭据保存**：修复英文及中文邮箱地址字段识别失败，避免空用户名登录重复提示保存（#32）；修复通过 `KP2A_URL`、`AndroidApp` 与 KeePassXC `additional_urls` 匹配条目时更新被拒绝的问题，移除失效的 Android Edge 第三方状态探测，并修正 Android CredMan 密码保存阻塞异常类型。
- **稳定性与安全修复**：修复 macOS 弹窗背景闪烁与模糊泄漏、打开新建库前未锁定当前会话、Windows 退出时 Auto-Type/剪贴板清理死锁、锁库或休眠未中止正在输入的 Auto-Type、macOS AZERTY `{CLEARFIELD}` 误触 `Cmd+Q`、Auto-Type 首次录键仍保存为关闭以及搜索忽略禁用标记的问题；修复非 ASCII 备份文件名 panic、OAuth 刷新锁保活死锁、备份并发移除复活、跨库覆盖冲突与 OneDrive/Dropbox 根目录迁移失败；修复远端移动密码库绕过 SecureStore 解密钥匙串及 OAuth token 过期未自动刷新、新建 WebDAV 连接未在写入钥匙串前校验凭据，以及设置页 OAuth 重新授权异常缺少错误弹窗提示；补齐 macOS `AXUIElement` 单窗口焦点绑定、Windows UIPI 完整性级别预检及 Linux X11 持久 scratch keymap / AltGr / GDK error trap / CapsLock 补偿。

### English

#### New features

- **Microsoft OneDrive and LAN WebDAV**: Added OneDrive OAuth 2.0 PKCE storage (`/v1.0/me/drive` binding, `If-Match` conflict checks, upload sessions, and custom Client ID) plus optional direct HTTP WebDAV for literal private LAN, loopback, and Tailscale CGNAT addresses with a non-blocking warning notice.
- **Automatic encrypted backup**: Bind one local folder or WebDAV, Dropbox, or OneDrive backup destination per vault. Mirrors encrypted `.kdbx` files in the background after saves, supports manual runs and retry UI, and never copies `.keyx` keyfiles.
- **Desktop global Auto-Type**: Added global hotkey, window and association matching, picker dialog, draft Auto-Type editor, and macOS Accessibility settings deep-link across macOS, Windows, and Linux.
- **Android password saving**: Added `AutofillService` (`SaveInfo` / `onSaveRequest`) and `CredentialProviderService` (`CreatePasswordRequest`) password saving, unified with the desktop CredentialSave UI and multi-slot form classifier.

#### Improvements

- **WebDAV compatibility and diagnostics**: Added bounded `gzip` and `deflate` response decompression and `ETag` whitespace trimming. Keeps vaults writable via prewrite SHA-256 checks and full readback verification when servers omit or weaken `ETag` (with a Vault Info notice), and splits network, TLS, and invalid-response open errors.
- **UI and visual polish**: Made reader URLs clickable with truncation, grouped reader cards, unified the history metadata footer, supersampled vector glyphs and slimmer TOTP rings, restored Liquid Glass translucency, shadows, and badge contrast, unified delete confirmation lists, and deferred remote browser and autofill busy indicators.

#### Bug fixes

- **Autofill and credential save**: Fixed English and CJK email-address field detection and empty-username login save deduplication (#32), fixed update confirmation for entries matched through `KP2A_URL`, `AndroidApp`, and KeePassXC `additional_urls`, dropped the broken Android Edge third-party autofill status probe, and returned a password-appropriate exception when Android CredMan password creation is blocked.
- **Stability and safety**: Fixed macOS modal backdrop flicker and blur leaks, locking the active session before opening Create Vault, Windows Auto-Type and clipboard quit deadlocks, in-flight Auto-Type abort on lock/sleep/shutdown, macOS AZERTY `{CLEARFIELD}` sending `Cmd+Q`, first-time Auto-Type enable staying off after recording a hotkey, and picker search ignoring disabled flags. Fixed non-ASCII backup filename panics, OAuth refresh lock-survival deadlocks, backup removal resurrection races, cross-vault overwrite conflicts, and OneDrive/Dropbox root folder relocation. Fixed remote vault relocation bypassing SecureStore decryption and skipping OAuth token auto-refresh, missing WebDAV credential pre-validation before keychain writes on connection creation, and missing error toasts when Settings storage OAuth reauthorization throws. Hardened desktop Auto-Type with macOS `AXUIElement` single-window focus binding, Windows UIPI integrity-level pre-check, and Linux X11 persistent scratch keymap, AltGr lookup, GDK error traps, and CapsLock compensation.

## [1.2.1] - 2026-12-28

Full diff: https://github.com/iamdennisme/keeva/compare/v1.2.0...v1.2.1

### 中文

#### 功能改进

- **Android 多浏览器自动填充**：扩展 Via 及更多主流 Android 浏览器的网址匹配，优化聚焦表单与域名识别；支持检测 Chrome、Brave、Vivaldi、Edge 第三方自动填充状态并一键跳转设置，新增列表顶部未开启提醒卡与设置页状态提示。
- **界面与交互打磨**：对齐条目阅读与编辑页排版，统一移动端底部弹窗、侧边栏、标签选择器与确认弹窗样式；编辑页所属分组改为内联弹出选择，并精简 Android 自动填充设置页布局。

#### 问题修复

- **Android 通行密钥兼容修复**：修复 WhatsApp 等应用因扩展字段、空可选字段、Base64 变体或空用户名导致通行密钥唤起与创建失败的问题，并修复复用引擎时的崩溃。
- **桌面端菜单与生命周期修复**：修复状态栏菜单操作未关联当前活跃窗口的问题，并修复桌面端平台通道在窗口卸载时的生命周期耦合异常。

### English

#### Improvements

- **Android multi-browser autofill**: Expanded trusted browser matching (including Via and other common Android browsers) and improved focused-form domain detection. Added third-party autofill status checks and settings deep-links for Chrome, Brave, Vivaldi, and Edge, plus an embedded home list reminder card and settings attention badge.
- **UI and interaction polish**: Aligned entry reader and editor layouts, unified mobile bottom sheets, sidebar, tag picker, and confirmation dialogs, replaced the draft group modal with an inline selector, and streamlined the Android autofill settings page.

#### Bug fixes

- **Android passkey compatibility**: Fixed passkey prompt and registration failures in apps such as WhatsApp caused by extension fields, null optional fields, Base64 variants, or empty usernames, and fixed a warm-engine reuse crash.
- **Desktop menu and lifecycle**: Fixed status bar menu actions not targeting the active window context, and decoupled desktop platform channel handling from unidirectional UI teardown.

## [1.2.0] - 2026-12-27

Full diff: https://github.com/iamdennisme/keeva/compare/v1.0.0...v1.2.0

### 中文

#### 新增功能

- **Linux 桌面端与 Android 12+**：新增 Linux `x64`（另有 `arm64` 构建）桌面版，支持钥匙串、屏幕扫码、托盘与浏览器填充，提供 `.deb`、`.tar.gz` 与本地 AUR `PKGBUILD`。Android 最低要求降至 Android 12 并校验 16 KB 页对齐。
- **Edge 与 Firefox 扩展及网页保存**：新增 Edge（`.zip`）与 Firefox 128+（`.xpi`）扩展。提交登录、注册或改密表单时可直接新建或更新密码（旧密码留存历史），解锁后自动刷新，支持客户端指纹核对与 macOS `Command+Shift+K`。
- **独立验证码与通行密钥视图**：侧边栏新增独立 TOTP 验证码区（批量刷码、置顶、临期红标、扫码即录、可设默认首页）与独立通行密钥视图。浏览器支持内联通行密钥填充与保存。
- **签名自动更新**：内置版本检查、签名校验与更新日志预览，支持跳过版本与稍后提醒。覆盖 macOS、Windows、Android 安装与 Linux 发布页跳转。
- **重写导入与导出**：支持 1Password `.1pux`（含附件）、Enpass JSON（含附件）、Bitwarden JSON（含通行密钥）及 8 种方言 CSV，支持列映射、去重与目标分组选择。导出支持 KDBX 4.1 备份与省略项审计后的明文 CSV。
- **云存储、安装器与界面升级**：分离密码库与云存储管理，支持三步建库与 Windows/Linux Dropbox 回环登录。桌面关窗保持低内存解锁，设置页改用独立窗口。重做原生 Direct2D Windows 安装器与 macOS DMG。换装单色 `K` 图标、液态玻璃导航与 Geist Mono 等宽字体，补齐全端中英双语与关于页开源许可。

#### 性能与包体积

- **解锁与大库提速**：恢复多核并行 Argon2id 解锁并及时归还内存。大库导出移至后台不阻塞浏览搜索，大条目打字、批量导入与历史清理均提速。
- **更低功耗与更轻前台**：验证码列表仅每秒局部刷新倒计时。macOS 扩展通信取消定时轮询。Android 大文件读取与填充查询移出主线程。浏览器扩展减少页面监听与扫码开销。
- **安装包瘦身**：macOS `arm64` DMG 从 `21.9 MiB` 降至 `11.3 MiB`（`-48.5%`）。Windows（Zstd 压缩、移除 WebView2）、Linux（`data.tar.xz` 与符号裁剪）与 Android（压缩 `.so`）同步减重。

#### 问题修复

- 修复第三方 KDBX 4 非空 `EndOfHeader`（#28）、非标准 `otpauth://` 与连字符 Base32（#29），以及 Bitwarden 裸 Base32 验证码和卡片/证件类型导入问题。
- 修复 Dropbox 非 ASCII 库名失败、WebDAV 非引号 `ETag` 与同名覆盖风险、远端库启动/解锁卡死，以及 Android SAF 误判只读。
- 修复 macOS 盒盖后 Touch ID 失效、后台误弹生物识别、单字段损坏清空全部配置，以及桌面更新安装前弹窗未收起。
- 修复 Firefox 通行密钥跨世界克隆、通行密钥双弹窗、MV3 动态导入与离线缓存卡死。
- 修复 Linux 托盘崩溃、旧版 GNOME 崩溃、阴影跳变与剪贴板大图，Windows 退出排空与卸载异常，Android 生物识别状态与取消误报，以及草稿附件、CSV 重复提交与只读库验证码收藏问题。

### English

#### New features

- **Linux desktop and Android 12+**: Added Linux `x64` desktop builds (with `arm64` build support), keyring integration, screen QR scan, tray, and browser autofill. Ships `.deb`, `.tar.gz`, and a local AUR `PKGBUILD`. Lowered minimum Android support to Android 12 with 16 KB page alignment checks.
- **Edge and Firefox extensions with form save**: Added Edge (`.zip`) and Firefox 128+ (`.xpi`) extensions. Submitting login, signup, or password-change forms prompts to save or update entries (old passwords stay in history). Extensions refresh after unlock, show client fingerprints, and add `Command+Shift+K` on macOS.
- **Dedicated TOTP and passkey views**: Added a sidebar TOTP view (live codes, pins, expiry warnings, QR setup, optional unlock landing) and a dedicated Passkeys view. Browsers support inline passkey autofill and saving.
- **Signed auto-update**: Added update checks, signature verification, signed release notes, skip version, and remind later. Covers macOS, Windows, and Android installs plus Linux release page links.
- **Rebuilt import and export**: Supports 1Password `.1pux` (with attachments), Enpass JSON (with attachments), Bitwarden JSON (with passkeys), and 8-dialect CSV with column mapping, duplicate skipping, and group selection. Exports KDBX 4.1 backups and audited plaintext CSV.
- **Storage, installers, and UI polish**: Separated Vaults and Cloud Storage, added 3-step vault creation, and added Dropbox loopback OAuth on Windows and Linux. Closing desktop windows keeps vaults unlocked in low memory; Settings uses an independent window. Rebuilt the Windows installer in native Direct2D and redesigned the macOS DMG. Added the monochrome `K` icon, Liquid Glass navigation, Geist Mono font, full bilingual localization, and About license lists.

#### Performance and package size

- **Faster unlock and large vaults**: Restored multi-core Argon2id unlock with immediate memory release. Background export keeps browse and search responsive; large-entry typing, imports, and history pruning run faster.
- **Lower idle work**: TOTP rows refresh only countdown text each second. macOS extension IPC dropped periodic polling. Android moved large reads and autofill queries off the main thread. Browser extensions cut style observers and QR probing overhead.
- **Smaller packages**: macOS `arm64` DMG dropped from `21.9 MiB` to `11.3 MiB` (`-48.5%`). Windows (Zstd payload, no WebView2), Linux (`data.tar.xz`, stripped binaries), and Android (compressed `.so` libraries) apply matching reductions.

#### Bug fixes

- Fixed third-party KDBX 4 non-empty `EndOfHeader` (#28), non-standard `otpauth://` URIs and hyphenated Base32 (#29), and Bitwarden bare Base32 TOTP and card or identity imports.
- Fixed Dropbox non-ASCII vault names, WebDAV unquoted `ETag` and overwrite checks, remote startup or unlock hangs, and Android SAF read-only misdetection.
- Fixed macOS Touch ID recovery after clamshell switches, unfocused biometric prompts, single corrupt settings wiping the config, and update overlays staying open during install.
- Fixed Firefox passkey cross-world cloning, passkey double popups, MV3 dynamic imports, and offline cache stalls.
- Fixed Linux tray crashes, older GNOME crashes, shadow jumps, and clipboard images. Fixed Windows shutdown drain and DLL unload, Android biometric detection and cancel errors, leaked draft attachment pickers, duplicate CSV submits, and read-only TOTP favorites.

## [1.0.0] - 2026-12-22

Initial public release: https://github.com/iamdennisme/keeva/releases/tag/v1.0.0
