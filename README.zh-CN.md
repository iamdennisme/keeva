<div align="center">
  <img src="design/keeva-mark.png" alt="Keeva" width="80" height="80" />
  <h1>Keeva</h1>
  <p>跨平台、本地优先的 KeePass 密码管理器。</p>
  <p>
    <a href="https://github.com/iamdennisme/keeva/releases"><img src="https://img.shields.io/github/v/release/iamdennisme/keeva?style=flat-square&color=18181B" alt="最新版本" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-52525B?style=flat-square" alt="Apache-2.0" /></a>
    <a href="https://github.com/iamdennisme/keeva/actions/workflows/ci.yml"><img src="https://github.com/iamdennisme/keeva/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://t.me/+Z3Kn1Tr4pSQwYjcx"><img src="https://img.shields.io/badge/Telegram-%E5%8A%A0%E5%85%A5%E4%BA%A4%E6%B5%81%E7%BE%A4-26A5E4?style=flat-square&logo=telegram&logoColor=white" alt="加入 Telegram 交流群" /></a>
  </p>
  <p>
    <a href="https://keeva.taicheng.tech/">官网</a> ·
    <a href="#下载">下载</a> ·
    <a href="CHANGELOG.md">更新日志</a> ·
    <a href="docs/ARCHITECTURE.zh-CN.md">架构与构建</a> ·
    <a href="https://t.me/+Z3Kn1Tr4pSQwYjcx"><strong>Telegram 交流群</strong></a>
  </p>
  <p><a href="README.md">English</a> · <strong>简体中文</strong></p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hero-dark.png" />
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/hero-light.png" />
  <img src="docs/screenshots/hero-light.png" alt="Keeva macOS 沉浸式工作区与 Android 移动端界面" width="100%" />
</picture>

<p align="center"><sub>macOS 沉浸式工作区与 Android 移动端 · 液态玻璃</sub></p>

> [!TIP]
> **欢迎加入 [Keeva Telegram 交流群](https://t.me/+Z3Kn1Tr4pSQwYjcx)**：遇到自动填充、同步或设备兼容问题可以直接在群里反馈，响应比 Issue 更快；也欢迎一起聊新功能想法、提前体验测试版。

## 概览

| 核心价值 | 你可以获得 |
| --- | --- |
| **全平台覆盖** | macOS、Windows、Linux、Android，以及 Chrome、Edge、Firefox 扩展。 |
| **本地缓存** | 远端库保留本地加密只读缓存，断网照常查密码和验证码。 |
| **个人掌控** | 无账号、无订阅、无服务器，标准 KDBX 文件随时迁移。 |
| **液态玻璃** | 六套深浅主题、四套图标包、单色图标与 Geist Mono 字体。 |

## 独立 TOTP 视图

实时批量刷码、常用置顶、临期红色提醒、纯验证码条目、扫码快速录入，可设为解锁后默认首页。

![Keeva macOS 与 Android 独立 TOTP 验证码视图](docs/screenshots/totp-showcase.png)

## 六套液态玻璃主题 · macOS 与 Windows 11

原生沉浸式窗口标题栏适配 macOS 与 Windows 11，提供六套浅深双色液态玻璃主题、标准材质与四套图标包。

![Keeva macOS 与 Windows 11 六套液态玻璃主题预览](docs/screenshots/themes-showcase.png)

<details>
<summary>查看更多截图：核心工作流与 Android 移动端</summary>

![快速解锁与密钥文件、远端密码库浏览与密码生成器](docs/screenshots/features-workflow.png)

![Keeva Android 移动端：指纹解锁、验证码与通行密钥、Emerald 浅色列表](docs/screenshots/mobile-showcase.png)

</details>

## 日常能力

- **无损 KDBX 4.0 / 4.1。** 多级分组、标签筛选、拼音搜索、历史版本、内存预览、撤销重做，以及独立验证码与通行密钥视图。
- **本机、Dropbox、OneDrive 与 WebDAV。** 密码库与云存储分离管理，公网强制 HTTPS，私网支持可选直连 HTTP，提供冲突校验与本地加密只读缓存。
- **自动加密备份。** 每次保存后自动将加密 `.kdbx` 镜像备份到本机目录、WebDAV、Dropbox 或 OneDrive，不复制 `.keyx` 密钥文件。
- **快速解锁与签名更新。** 支持生物识别、钥匙串与密钥文件，桌面关窗低内存常驻并秒开，设置使用独立窗口，内置签名自动更新。
- **自动填充与桌面 Auto-Type。** Chrome、Edge、Firefox 扩展支持加密配对、网页保存与更新密码、内联通行密钥；桌面端支持 macOS、Windows 与 Linux 全局 Auto-Type（热键与窗口匹配）；Android 支持系统自动填充与 Credential Manager 保存密码。
- **生成器与多格式迁移。** 随时生成密码与短语。支持导入 1Password `.1pux`、Enpass JSON、Bitwarden JSON 与 CSV，支持导出 KDBX 4.1 或明文 CSV。

## 下载

从 [GitHub Releases](https://github.com/iamdennisme/keeva/releases) 下载对应安装包，将 `<version>` 替换为版本号。

| 平台 | 最低要求 | 安装包 |
| --- | --- | --- |
| macOS | 15.0+（`arm64`） | `Keeva-<version>-macos-arm64.dmg` |
| Windows | 11 22H2+（`x64`） | `Keeva-<version>-windows-x64-setup.exe`、`Keeva-<version>-windows-x64-portable.zip`（免安装压缩包） |
| Linux | `x64` 桌面端 | `Keeva-<version>-linux-x64.deb`、`Keeva-<version>-linux-x64.tar.gz`，Arch Linux 可见 [本地 AUR 安装](packaging/aur/README.md) |
| Android | 12 / API 31+（`arm64-v8a`） | `Keeva-<version>-android-arm64.apk` |
| Chrome | 桌面版 Chrome | `Keeva-<version>-chrome-extension.zip` |
| Edge | 桌面版 Microsoft Edge | `Keeva-<version>-edge-extension.zip` |
| Firefox | 桌面版 Firefox 128+ | `Keeva-<version>-firefox-extension.xpi` |

<details>
<summary>校验文件完整性与安装浏览器扩展</summary>

1. 用 `SHA256SUMS.txt` 校验下载文件。
2. Chrome 在 `chrome://extensions`、Edge 在 `edge://extensions` 开启开发者模式并加载解压目录。
3. Firefox 在 `about:debugging#/runtime/this-firefox` 临时载入 `.xpi` 文件。
4. 同机安装 Keeva 桌面版以启用本地加密配对。
5. Windows 便携版 `.zip` 解压即用，应用数据保存在程序目录下的 `user-data\`（升级时保留该目录即可），点击更新会打开 GitHub Releases 而不是静默运行安装器；浏览器扩展注册可在自动填充设置中按当前用户管理。

</details>

## 隐私与安全

- **保存有核验。** 写前查冲突，写后读回解密确认。
- **锁定即清理。** 锁定、切库、睡眠或退出时清理内存敏感数据。
- **剪贴板与防截屏。** 定时清除仅删 Keeva 写入内容，支持平台防截屏。
- **零遥测与签名更新。** 更新直连 GitHub Releases 并校验签名。诊断日志默认关闭且仅存本地。

分层架构、安全实现与源码构建见 [docs/ARCHITECTURE.zh-CN.md](docs/ARCHITECTURE.zh-CN.md)。

## Star History

<a href="https://www.star-history.com/#iamdennisme/keeva&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date" />
    <img alt="Star 趋势图" src="https://api.star-history.com/svg?repos=iamdennisme/keeva&type=Date" width="100%" />
  </picture>
</a>

## 社区与许可证

日常交流与快速排查问题欢迎加入 [Telegram 交流群](https://t.me/+Z3Kn1Tr4pSQwYjcx)，也可以在 [GitHub Issues](https://github.com/iamdennisme/keeva/issues) 提交问题或建议。安全漏洞按 [SECURITY.md](.github/SECURITY.md) 私密提交，请勿附带真实密码库或凭据。

源代码采用 [Apache-2.0](LICENSE)。第三方署名、随包资源与 vendored 代码见 [NOTICE](NOTICE) 与[第三方声明](docs/THIRD_PARTY_NOTICES.md)。Geist Mono 采用 SIL OFL，MiSans 字体保留小米字体协议。

友情链接：[LINUX DO](https://linux.do/)
