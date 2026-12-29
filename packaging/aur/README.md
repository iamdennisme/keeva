# Keeva 本地 `makepkg` 安装

克隆仓库后（任意分支或 tag），直接在 `packaging/aur/` 构建并安装：

```bash
cd packaging/aur
makepkg -si
```

卸载：

```bash
sudo pacman -Rns keeva-git
```

## 行为说明

- `PKGBUILD` 直接从当前本地仓库的 `HEAD` 提交构建（`git+file://`），不会重新克隆 GitHub。
- 构建只读取已提交到 `HEAD` 的内容，不包含未提交或未跟踪的本地文件。
- 安装内容复用 `installer/spec.json` 与 `tools/linux/` 的定义：`/opt/keeva`、`/usr/bin/keeva`、桌面入口、7 个尺寸的 hicolor 图标、Chrome/Chromium Native Messaging 配置和许可证文件。
- `options=('!strip' '!lto')` 避免破坏 Flutter AOT 库（`libapp.so`）。
- `build()` 内执行 `unset RUSTFLAGS`，避免 `/etc/makepkg.conf.d/rust.conf` 的 `-C target-cpu=native` 在支持 AVX-512 IFMA 的 CPU 上触发 `curve25519-dalek v5.1.0` 编译失败。
- 运行 `makepkg` 时 `pkgver()` 会原地更新 `PKGBUILD` 中的 `pkgver=`；提交前请用 `git checkout -- packaging/aur/PKGBUILD` 还原，或将构建输出重定向到临时目录。

## 可选环境变量

- 中国大陆镜像：
  - `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`
  - `PUB_HOSTED_URL=https://pub.flutter-io.cn`
  - `FVM_FLUTTER_URL=<flutter git 镜像地址>`
  - `KEEVA_CARGO_ARGS='--config config/cargo-china.toml'`
- 复用构建缓存（默认位于 `$srcdir/.fvm` 和 `$srcdir/.pub-cache`）：
  - `FVM_CACHE_PATH=/path/to/fvm-cache`
  - `PUB_CACHE=/path/to/pub-cache`
- 编译期注入云同步 OAuth 客户端标识：
  - `KEEVA_DROPBOX_CLIENT_ID=<app key>`
  - `KEEVA_ONEDRIVE_CLIENT_ID=<application (client) id>`
