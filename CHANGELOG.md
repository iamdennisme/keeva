# Changelog

All notable changes to Keeva are documented in this file.

## [1.1.1] - 2026-12-25

Full diff: https://github.com/iamdennisme/keeva/compare/v1.1.0...v1.1.1

### 中文

#### 体验优化

- **桌面设置融入主窗口**：macOS、Windows、Linux 的设置界面统一在主窗口内打开，不再启动独立设置窗口，降低内存占用。从系统托盘打开设置可直接回到主窗口设置页，并记住主窗口位置与大小。
- **大密码库与多核解锁提速**：恢复多线程 Argon2id 密钥派生，优化大库批量导入、历史清理与导出快照，并将大文件读写与刷新移出主界面线程，大库浏览、搜索、编辑与滚动更流畅。
- **验证码列表与界面刷新减负**：隔离验证码列表每秒倒计时刷新，减少空闲界面与长菜单开销，消除重新锁定后的多余开屏等待。
- **Chrome 扩展与移动端更轻快**：Chrome 扩展与 Android 共享同一套 Rust/WASM 表单识别与二维码识别逻辑，移除多余全页面监听与滚动遍历，新增 macOS 快捷键 `Command+Shift+K`。Android 将大库读取、图片选择、安全存储回调与初始化移出主线程。

#### 安全与互操作加固

- **统一加密封装与安全存储**：四端统一由 Rust 负责本地敏感数据加密封装与防篡改校验。macOS 正式版严禁将密钥明文写入本地文件，Chrome 扩展移除明文二维码识别路径并增强内存清零与网页脚本隔离。
- **统一桌面浏览器通信助手**：macOS、Windows、Linux 共享同一套 Rust 原生消息助手与身份校验，统一消息队列背压与断连处理。
- **标准 KDBX 跨语言键名与打包校验**：新建模板字段、导入项与回收站使用语言无关的标准英文键名，老密码库中的中文自定义字段保持原样无损读写。Android 正式包强制检查 16 KB 页对齐，完善 Windows 安装包签名与 Linux `.deb` 卸载清理。

#### 问题修复

- 修复 Dropbox 新建或读写含中文等非 ASCII 名称的密码库时请求失败的问题。
- 修复从 Bitwarden JSON/CSV 导入裸 Base32 验证码后无法算码且无法编辑，以及银行卡/证件条目丢失模板类型的问题。
- 修复多项底层稳定性问题：Linux 托盘菜单点击释放竞争、旧版 GNOME 主题读取崩溃、退出漏排空与剪贴板大图异常，Android 通行密钥创建取消误报为不支持、外链 URL 校验不一致，Windows 退出卸载动态库与本地目录刷盘失败。
- 修复设置文件单个字段损坏导致清空全部配置、编辑草稿放弃后附件选择卡死、CSV 导出双击重复提交、诊断页卸载竞态、自动填充搜索乱序覆盖与弹窗报错被吞等问题。
- 修复 Chrome 扩展离线失败后缓存卡死、只读密码库验证码操作不一致与部分界面多语言缺失问题。

### English

#### Improvements

- **In-Window Settings on Desktop**: Settings on macOS, Windows, and Linux now open inside the main window instead of spawning a separate window, reducing memory usage. Opening Settings from the system tray focuses the main window on the Settings view and restores saved window bounds.
- **Faster Large Vaults and Multi-Core Unlock**: Restored multi-threaded Argon2id key derivation, sped up batch import, history pruning, and export snapshots, and moved heavy file I/O and refreshes off the UI thread for smoother browsing, search, editing, and scrolling.
- **Lighter TOTP and UI Updates**: Isolated per-second countdown rebuilds in the authenticator list, reduced idle rendering and long-menu overhead, and skipped redundant cold-start splash delays after re-locking.
- **Leaner Chrome Extension and Android Startup**: Shared the Rust/WASM form classifier and QR decoder between Chrome and Android, removed global style/class DOM observers and scroll-time full-DOM walks, and added the macOS `Command+Shift+K` shortcut. Moved Android large-vault reads, image picks, secure-store callbacks, and runtime initialization off the main thread.

#### Security & Compatibility

- **Unified Encrypted Storage Envelope**: All four platforms now use one Rust-owned encrypted envelope with tamper verification. Signed macOS releases never fall back to plaintext key files on disk. The Chrome extension removed the plaintext QR decoder path and hardened memory zeroization and MAIN-world script isolation.
- **Shared Desktop Native Messaging Helper**: macOS, Windows, and Linux now share one Rust Native Messaging helper with unified peer verification, bounded backpressure, and disconnect ordering.
- **Canonical KDBX Keys and Packaging Checks**: Newly created templates, imports, and recycle bins use language-neutral English keys while existing custom fields in older vaults round-trip unchanged. Added mandatory 16 KB ELF page-alignment checks for Android releases, Windows installer signing upload support, and safer Linux `.deb` uninstall cleanup.

#### Bug Fixes

- Fixed Dropbox failures when creating or accessing vaults with Chinese or other non-ASCII names.
- Fixed Bitwarden JSON/CSV imports leaving raw Base32 TOTP seeds unusable and uneditable, and preserving missing template types for card and identity items.
- Fixed platform-specific stability issues: Linux tray menu click use-after-free, crashes on older GNOME schemas lacking `color-scheme`, skipped shutdown drain, and clipboard image handling; Android passkey creation cancellation reporting unsupported and URL validation drift; Windows DLL unload on exit and directory flush failures.
- Fixed single corrupt settings fields resetting the entire config, leaked attachment pickers after discarding drafts, duplicate CSV export submissions, diagnostics dispose races, out-of-order autofill search results, and swallowed modal errors.
- Fixed Chrome extension offline cache poisoning, read-only vault TOTP inconsistencies, and missing localization entries.

## [1.1.0] - 2026-12-24

Full diff: https://github.com/iamdennisme/keeva/compare/v1.0.0...v1.1.0

### 中文

#### 新增功能

- **独立 TOTP 验证码视图**：侧边栏新增验证码专区，集中实时批量刷码，支持常用置顶、临期红色提醒与纯验证码条目；新建条目时可直接扫码或录入，并可在设置中将验证码列表设为解锁后的默认首页。
- **Linux 桌面端正式支持**：新增 Linux `x64` / `arm64` 桌面版，支持系统钥匙串、屏幕扫码、系统托盘、Chrome 扩展本地配对自动填充，提供 `.deb` 与 `.tar.gz` 安装包。
- **扩大 Android 系统覆盖**：最低系统要求降至 Android 12，覆盖更多在用设备。

#### 体验优化

- **桌面关窗后台保持解锁**：关闭主窗口后密码库保持解锁并降低后台内存占用，从托盘或 Dock 点击即可立刻恢复使用。
- **冷启动与解锁更顺滑**：消除启动闪屏与首帧卡顿，密码库解锁和切换响应更连贯。
- **全新单色图标与界面打磨**：换装单色雕塑感 `K` 应用图标；重设计解锁页居中密码库选择器，新增凭据实时校验与不阻塞界面的密钥文件选择；统一全端提示条、警告和空状态视觉反馈。

#### 问题修复

- 修复远端密码库在启动和快速解锁时可能长时间卡住的问题。
- 修复部分 WebDAV 服务同步失败的问题，并在新建远端密码库前检查同名文件以防误覆盖。
- 提升打开其他 KeePass 客户端生成的 KDBX 4 文件的兼容性。
- 修复部分 Android 设备生物识别状态识别不准确，以及点击解锁后缺少加载提示的问题。
- 修复 macOS 与 Windows 上 Chrome 扩展本地配对的偶发连接异常。

### English

#### New Features

- **Dedicated TOTP Authenticator View**: Added a sidebar authenticator section with live batch codes, pinned favorites, urgent expiry red alerts, and standalone TOTP-only entries. Set up codes by scanning or typing before opening the editor, and optionally land directly on the authenticator view after unlock.
- **Linux Desktop Support**: Added Linux `x64` and `arm64` desktop builds with system keyring integration, screen QR scan, system tray, Chrome extension local pairing, and `.deb` / `.tar.gz` packages.
- **Broader Android Support**: Lowered the minimum OS requirement to Android 12 to support more devices.

#### Improvements

- **Background Keep-Unlocked on Desktop**: Closing the main window keeps your vault unlocked in the background with lower memory usage and restores immediately from the tray or Dock.
- **Faster, Cleaner Startup**: Eliminated cold-start splash flicker and first-frame jank for smoother launching and vault switching.
- **Monochrome Icon and UI Polish**: Introduced the monochrome sculptural `K` app icon, redesigned the unlock screen with a centered vault switcher, added live credential validation and non-blocking key-file selection, and unified status notices and empty states across platforms.

#### Bug Fixes

- Fixed remote vault startup and quick-unlock hangs.
- Fixed WebDAV sync failures with certain servers and added a pre-create filename check to avoid accidental overwrites.
- Improved compatibility when opening KDBX 4 files created by other KeePass apps.
- Fixed inaccurate biometric capability detection on Android and missing loading feedback after starting an unlock.
- Fixed occasional local pairing errors between desktop apps and the Chrome extension on macOS and Windows.

## [1.0.0] - 2026-12-22

Initial public release: https://github.com/iamdennisme/keeva/releases/tag/v1.0.0
