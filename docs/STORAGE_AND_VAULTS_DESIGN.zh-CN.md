# Keeva 存储与密码库设计规范

**结论**：密码库 = `.kdbx` 加密文件；存储 = 文件所在的存储空间（内置 `本机` 与可添加的 `云存储`，当前仅支持 `WebDAV` 与 `Dropbox`）。界面沿用 Keeva 现有设计语言（`KAmbientCanvas`、`KAccessStage`、`KField`、`KVaultBadge`、`SettingsSection`/`SettingsRows`、`VaultPickerMenu`、`KDialogShell`）。设置拆分为 `密码库` 与 `存储`；`新建密码库` 拆分为「选择位置与目录」和「填写信息」两步，表单采用实时字段级校验与不可提交置灰按钮。

本设计覆盖 GitHub Issue #27（更改库文件路径、多库打开与选择、默认目录规避安装目录、随时添加云存储），并为后续接入更多云存储预留 Rust Core 扩展模型。Phase 0–3 已在 `feat/storage-vaults` 实现。

## 1. 概念与两步交互

| 概念 | 定义 | 示例 |
| :--- | :--- | :--- |
| 密码库 | 独立的 `.kdbx` 加密文件 | `个人主库.kdbx`、`家庭共享.kdbx` |
| 存储 | 密码库所在位置，分为内置 `本机` 与外部 `云存储` | `本机`、`WebDAV`、`Dropbox` |

- 全局将「远端连接」「远端来源」统一替换为「存储」「云存储」。
- **添加云存储**：在 `设置 -> 存储` 管理 WebDAV 与 Dropbox；`本机` 内置，无需添加，也不在此页展示。
- **用时再选择**：在 `解锁`、`打开`、`新建` 或 `移动` 密码库时选择存储位置和具体目录。

## 2. 核心界面规范

所有视觉样式严格对齐 [tokens.json](../design/tokens.json)：4 色光球 `KAmbientCanvas`、`32px` 磨砂玻璃 `authCard`、全圆角 `pill` 按钮、`liquidField` 输入框、分层磨砂设置/工作区面板；`本机` 作为默认来源不显示额外行内图标，仅云存储（`WebDAV` / `Dropbox`）展示无底框的纯色紧凑图标（对齐现有 `KRemoteInlineMark`）。

### 2.1 `解锁页`（`UnlockPage`）

沿用 `KAmbientCanvas` + `KAccessStage` 居中舞台。触控端及无系统菜单栏的桌面端右上角保留 `生成密码` 与 `设置` 图标按钮，中部为品牌徽标。

4 种状态：

1. **常规锁定态**：标题位为 `VaultPickerTrigger(style: title)`（仅云库行尾带 `KRemoteInlineMark` 图标，`本机` 不加冗余图标），点击展开 `VaultPickerMenu`（`最近打开`、圆形 `KVaultBadge`、单行状态标签、云库图标、`i` 详情弹层、`打开` 与 `新建`）。下方复用 `UnlockFormCard`：`主密码`（`KField` 无冗余 placeholder）、`密钥文件`（+ 移除按钮，配合 Issue #26 修复即时刷新）、主按钮 `解锁`（主密码为空且未附加密钥文件时灰色不可点击）、次按钮 `触控 ID 解锁`。
2. **欢迎态（无目标库）**：`Keeva` 标题；有历史库时显示 `选择密码库`；下方 `打开密码库` 与 `新建密码库`。
3. **文件丢失态**：保留 `VaultPickerTrigger`；`AccessRecoveryCard` 显示 `找不到密码库文件` 与原路径，主按钮 `重新定位`，次按钮 `其他密码库…`。
4. **授权过期态**：`AccessRecoveryCard` 显示 `<存储名> 授权已过期`，主按钮 `重新授权`，次按钮 `离线只读打开`（有缓存时）与 `其他密码库…`。

删除云存储若影响当前锁定目标库，自动移除该记录并回退到下一个可用库；列表为空时回到欢迎态。

### 2.2 `设置 -> 密码库`（`SettingsCategory.vaults`）

- **侧栏**：`应用` 分组依次为 `外观`、`安全与剪贴板`、`自动填充`、**`密码库`**、**`存储`**、`高级`。解锁时下方保留 `当前密码库 · <库名>`（`常规`、`密码与密钥`、`导入与导出`）。
- **头部**：左侧 `密码库`，右侧胶囊按钮 `打开` 与主按钮 `新建`（桌面端附关闭 `X`）。不重复显示二级小标题。
- **列表行（统一单行紧凑高度）**：
  - 左侧：圆形 `KVaultBadge`（匹配 `app/lib/ui/src/k_selection_trigger.dart`，当前库使用 `primary`，其余按 `roseC`/`tealC`/`orangeC` 分配，内嵌保险库图标）。
  - 中部：单行库名（`truncate`）+ 最多一个不换行状态标签（`当前` / `不可用` / `只读`）。
  - 右侧：仅云存储显示无底框紧凑图标（`WebDAV` / `Dropbox`，悬停显示具体存储名；`本机` 留空）+ 单个 `···` 按钮。不可用库菜单为 `重新定位`、`详情`、`移除`；授权过期云库为 `重新授权`、`详情`、`移除`；其余库为 `打开`（非当前时）、`移动`、`显示文件`（本机桌面端）、`详情`、`移除`。
  - 具体存储名与完整路径统一放在 `详情` 与 `重新定位` 弹窗中查看。

### 2.3 `设置 -> 存储`（`SettingsCategory.storage`）

- **头部**：左侧 `存储`，右侧主色胶囊 `+ 添加`（桌面端附关闭 `X`）。不重复显示二级标题。移除 `高级 -> 远端连接` 下的孤立 `Dropbox App Key` 区块。
- **列表**：单张 `SettingsRows` 卡片，仅列出已添加的 WebDAV 与 Dropbox（图标、名称、域名或邮箱、失效时显示红色 `需重新授权`、`···`：`重新授权`、`删除`）。不放 `本机`、不放密码库、不放未实现服务商占位项。
- **添加弹窗**：仅列出 `WebDAV` 与 `Dropbox`。
- **级联删除规则**：
  - 无关联密码库：`仅从 Keeva 移除，不删除云端文件。` + 危险按钮 `删除`。
  - 有关联密码库：列出受影响的库（包含当前库时标记 `当前`），提示 `将同时从列表移除以下密码库，云端文件不受影响。` + 危险按钮 `删除`。确认后一并移除关联密码库；若影响当前已解锁库，则锁定关闭并返回 `解锁页`。

### 2.4 `打开密码库`（`KDialogShell` / 移动端底部弹层）

- 扁平列出存储空间：`本机`（点击唤起系统文件选择器）、已添加的 `WebDAV` 与 `Dropbox`（点击进入目录浏览并选择 `.kdbx`）。底部提供 `+ 添加存储`。

### 2.5 `新建密码库`（两步：选位置与目录 -> 填写信息）

1. **第 1 步（`1 / 2` 选择位置与目录）**：
   - `1a`（`保存到`）：列出 `本机`、已添加的 WebDAV 与 Dropbox，底部 `+ 添加存储`。
   - `1b`（选 `本机`）：目录输入框默认填入 `last_local_vault_dir ?? ~/Documents/Keeva`，实时校验目录可写性（拒绝安装目录与无写权限目录，内联提示 `无法写入此目录` 并置灰 `使用此文件夹`）。
   - `1b`（选云存储）：目录浏览器（面包屑 + 子目录展开 + 底部主按钮 `使用此文件夹`）。
2. **第 2 步（`2 / 2` 填写信息）**：
   - 顶部返回第 1 步 `1b`；紧接一条与输入框等宽的已选位置行（存储图标 + `本机 · ~/Documents/Keeva` 或 `坚果云 · /Keeva` + 右侧 `更改` 返回 `1a`），不使用孤立小胶囊。
   - 字段沿用 Keeva `KField`（`var(--kv-container)` 静息底色，标签在上方，不重复填写冗余 placeholder）：`名称`、`主密码`（输入后显示强度条）、`确认主密码`、`生成密钥文件` 开关。
   - **密钥文件位置（仅限本机）**：开启 `生成密钥文件` 后，下方展开与输入框等宽的 `密钥文件位置` 选择行（对应 Rust Core `Phase::PickKey` / `Effect::PickSaveFile` 保存 `.keyx`，不随云存储同步）。未选定有效的本机可写目录时，`创建密码库` 保持灰色不可点击态（拒绝安装目录并提示 `无法写入此目录`）；若密码库也在本机且两者目录相同，显示轻量提示 `建议与密码库分开存放`（不阻止创建）。
   - **实时校验与提交态**：失焦或输入时在对应字段下方实时显示错误（`确认主密码` 输入期间即时比对，不一致时立即红框并提示 `两次输入的主密码不一致`），不在表单底部堆叠汇总错误条。任一必填项未通过时，主按钮 `创建密码库` 保持灰色不可点击态。

### 2.6 `工作区` 与当前库 `常规`

- **单行头部 + 留白**：`[K]` 与库名之间保留充足间距，不再在标题下方堆叠 `本机` / `坚果云` / `Dropbox` 文字副标题；`本机` 不显示额外文件夹图标，仅云存储显示无底框纯色图标。
- **单库态（`recent.length <= 1`）**：沿用静态 `WorkspaceNavigationVaultIdentity`，不显示下拉箭头 `∨`（保留 `i` 查看详情；新增或打开其他库走 `设置 -> 密码库`）。
- **多库态（`recent.length > 1`）**：显示 `∨` 下拉触发器，展开 `VaultPickerMenu`（未保存草稿时走确认保护）。
- 底部保留 `设置` 与 `锁定`。
- `当前密码库 -> 常规` 保留 `位置` 行（`移动` 与本机桌面端 `显示文件`）。

## 3. 明确不做

- **不将默认目录或密码库放在安装目录**：Windows `Program Files`、macOS `.app`、Linux `/opt`/`/usr` 与 AppImage 均为只读或更新易覆盖目录；默认使用 `~/Documents/Keeva` 并记住上次可写目录。
- **不支持多密码库同时解锁**：一次仅激活一个库，打开其他库时锁定上一库并清理内存密钥。
- **不在 `设置 -> 存储` 展示 `本机` 或密码库列表**。
- **不在 UI 中暴露未实现的服务商占位项**。

## 4. Rust Core 最小扩展模型

所有业务规则、路径校验、迁移事务与持久化由 Rust Core 拥有。

### 4.1 连接与来源类型

当前实现 `WebDav` 与 `Dropbox`，通过带标签枚举预留后续扩展空间：

```rust
pub enum ConnectionKind {
    WebDav,
    Dropbox,
}

pub enum ConnectionMeta {
    WebDav { base_url: String },
    Dropbox { account_id: String, email: Option<String> },
}

pub enum VaultSource {
    Local { path: String },
    WebDav { connection_id: String, path: String },
    Dropbox { connection_id: String, path: String },
}
```

启动时将 `connections-v1.json` 自动迁移为 `connections-v2.json` 并保留备份。

### 4.2 Provider 与设置扩展

- `RemoteProvider` trait：`kind`、`browse`、`download`、`upload_if_match`、`create_file`、`refresh_token`。
- `SettingsSnapshot`：新增 `last_local_vault_dir: Option<String>`（空时回退 `~/Documents/Keeva`）与 `provider_client_ids: BTreeMap<ConnectionKind, String>`（迁移原 `dropbox_app_key`）。
- `Effect::PickSaveFile`：新增 `initial_directory: Option<String>`。

### 4.3 事务与级联删除

**`VaultRelocate` 4 步事务**：

| 步骤 | 动作 | 失败处理 |
| :--- | :--- | :--- |
| 1 | 校验目标位置（拒绝安装目录、不可写目录、原路径） | 直接中止 |
| 2 | 写入目标路径 | 删除临时文件，保留原库 |
| 3 | 全量回读校验 KDBX 文件头与内容哈希 | 删除目标文件，保留原库并报错 |
| 4 | 原子更新索引与 `VaultSource` | 失败回滚内存状态，保留原库 |

**`DeleteConnection` 级联事务**：查询关联密码库供确认 -> 锁定并销毁受影响的活跃会话密钥（解锁目标回退或置空）-> 移除本地关联密码库记录（不删云端原文件）-> 删除连接记录及系统凭据库中的 token/密码。

## 5. 分阶段实施

| 阶段 | 范围 | 验收标准 |
| :--- | :--- | :--- |
| Phase 0 | 修复 Issue #26 `track_access`/`edit_access` 事件抑制 | 选择与移除密钥文件后解锁界面即时刷新 |
| Phase 1 | Rust Core v2 模型（WebDAV + Dropbox）、`DeleteConnection` 级联、`SettingsSnapshot` | 旧配置无损迁移；删除连接可级联清理关联库与活跃会话 |
| Phase 2 | `VaultRelocate` 事务与 `Effect::PickSaveFile.initial_directory` | 安装目录被拒；跨位置移动回读校验通过且保留原文件 |
| Phase 3 | Flutter 重构：`解锁` 4 态、`设置 -> 密码库`/`存储`、两步 `新建`、`打开`、`工作区` | 实时校验与置灰按钮；本机与云端均可在第 1 步选定目录；仅含 WebDAV 与 Dropbox |
| Phase 4（后续扩展） | 按需接入新 `RemoteProvider` | 复用 v2 模型与统一 UI |

## 6. 编码前待确认

1. `移动` 完成后默认保留原文件作为备份，不提供删除原文件勾选项。
2. 删除在用云存储且涉及当前已解锁库时，自动锁定关闭并返回 `解锁页`。
