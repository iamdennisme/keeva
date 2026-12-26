// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Keeva';

  @override
  String get settingsWindowTitle => '设置';

  @override
  String get settingsLanguageSectionTitle => '语言';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsLanguageZhHans => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsAppearanceModeTitle => '深浅色';

  @override
  String get settingsAppearanceModeSystem => '跟随系统';

  @override
  String get settingsAppearanceModeLight => '浅色';

  @override
  String get settingsAppearanceModeDark => '深色';

  @override
  String get settingsSurfaceMaterialTitle => '界面材质';

  @override
  String get settingsSurfaceMaterialLiquid => '液态玻璃';

  @override
  String get settingsSurfaceMaterialStandard => '标准';

  @override
  String get settingsIconPackTitle => '图标风格';

  @override
  String get settingsIconPackSolar => '日蚀双色';

  @override
  String get settingsIconPackPhosphor => '磷光双色';

  @override
  String get settingsIconPackMingcute => '明萌实心';

  @override
  String get settingsIconPackHugeicons => '简约线性';

  @override
  String get settingsColorThemeTitle => '配色主题';

  @override
  String get settingsColorOcean => '海蓝';

  @override
  String get settingsColorViolet => '鸢尾紫';

  @override
  String get settingsColorEmerald => '森绿';

  @override
  String get settingsColorTerracotta => '陶红';

  @override
  String get settingsColorAmber => '琥珀';

  @override
  String get settingsColorBerry => '莓红';

  @override
  String get settingsHighContrastNotice => '已使用系统高对比度';

  @override
  String get settingsLeaveTitle => '放弃修改并关闭？';

  @override
  String get settingsLeaveDetail => '当前无法保存，未保存的修改将丢失';

  @override
  String get settingsLeaveCancel => '继续编辑';

  @override
  String get settingsLeaveDiscard => '放弃并关闭';

  @override
  String get commonCancel => '取消';

  @override
  String get commonClose => '关闭';

  @override
  String get commonRetry => '重试';

  @override
  String get commonSave => '保存';

  @override
  String get commonDelete => '删除';

  @override
  String get commonDeleting => '正在删除…';

  @override
  String get commonRemove => '移除';

  @override
  String get commonOpen => '打开';

  @override
  String get commonNew => '新建';

  @override
  String get commonAdd => '添加';

  @override
  String get commonBack => '返回';

  @override
  String get commonNext => '下一步';

  @override
  String get commonChange => '更改';

  @override
  String get commonClear => '清除';

  @override
  String get commonRefresh => '刷新';

  @override
  String get commonEdit => '编辑';

  @override
  String get commonRestore => '恢复';

  @override
  String get commonCopy => '复制';

  @override
  String get commonUpdating => '正在更新…';

  @override
  String get commonLocal => '本机';

  @override
  String get commonLocalFileEllipsis => '本机文件…';

  @override
  String get commonReauthorize => '重新授权';

  @override
  String get commonRelocate => '重新定位';

  @override
  String get commonOpenOfflineCache => '以只读离线缓存打开';

  @override
  String get commonUnnamedVault => '未命名密码库';

  @override
  String get commonUnnamedFile => '未命名文件';

  @override
  String get commonUnnamedEntry => '未命名条目';

  @override
  String get commonCurrent => '当前';

  @override
  String get commonReadOnly => '只读';

  @override
  String get commonUnavailable => '不可用';

  @override
  String get commonDetails => '详情';

  @override
  String get commonMove => '移动';

  @override
  String get commonRevealFile => '显示文件';

  @override
  String get commonExportEllipsis => '导出…';

  @override
  String get commonShow => '展开';

  @override
  String get commonHide => '收起';

  @override
  String get commonSkip => '跳过';

  @override
  String get commonLater => '稍后';

  @override
  String get commonAllow => '允许';

  @override
  String get commonDeny => '拒绝';

  @override
  String get commonRevoke => '撤销';

  @override
  String get commonReplace => '替换';

  @override
  String get commonBind => '绑定';

  @override
  String get commonLogin => '登录';

  @override
  String get commonDiscard => '放弃';

  @override
  String uiButtonBusy(String label) {
    return '$label，正在处理';
  }

  @override
  String uiChoiceSubtitleA11y(String label, String subtitle) {
    return '$label，$subtitle';
  }

  @override
  String uiSelectValueA11y(String title, String value) {
    return '$title，$value';
  }

  @override
  String get uiWindowMinimize => '最小化';

  @override
  String get uiWindowMaximize => '最大化';

  @override
  String get uiWindowRestore => '还原';

  @override
  String get uiWindowClose => '关闭';

  @override
  String uiNavItemCountA11y(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label，$count 个条目',
    );
    return '$_temp0';
  }

  @override
  String get uiRemotePathLabel => '远端路径';

  @override
  String uiRemoteFolderOnlyItemA11y(String name) {
    return '$name，仅可选择文件夹';
  }

  @override
  String get uiRemoteFolderOnly => '仅可选择文件夹';

  @override
  String get uiRemoteEmptyFolders => '此文件夹没有子文件夹';

  @override
  String get uiRemoteEmptyVaults => '此文件夹没有密码库';

  @override
  String get uiRemoteCreateHere => '在此新建密码库';

  @override
  String get uiRemoteLoadingFolder => '正在读取远端文件夹…';

  @override
  String uiRemoteFieldLabelA11y(String label, String value) {
    return '$label：$value';
  }

  @override
  String get uiStrengthVeryWeak => '很弱';

  @override
  String get uiStrengthWeak => '较弱';

  @override
  String get uiStrengthFair => '一般';

  @override
  String get uiStrengthStrong => '较强';

  @override
  String get uiStrengthVeryStrong => '强';

  @override
  String get uiStrengthLabel => '密码强度';

  @override
  String uiToastClearInSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds 秒后清除',
    );
    return '$_temp0';
  }

  @override
  String get uiToastClose => '关闭提示';

  @override
  String uiTotpRemainingSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '剩余 $seconds 秒',
    );
    return '$_temp0';
  }

  @override
  String get hostCloseSavingTitle => '正在保存…';

  @override
  String get hostCloseSavingDetail => '完成前请勿强制退出';

  @override
  String get hostCloseWindowSaveTitle => '关闭窗口前保存修改？';

  @override
  String get hostCloseWindowSaveAction => '保存并关闭';

  @override
  String get hostCloseWindowDiscardTitle => '放弃修改并关闭窗口？';

  @override
  String get hostCloseWindowDiscardAction => '放弃并关闭';

  @override
  String get hostCloseProcessSaveTitle => '退出应用前保存修改？';

  @override
  String get hostCloseProcessSaveAction => '保存并退出';

  @override
  String get hostCloseProcessDiscardTitle => '放弃修改并退出应用？';

  @override
  String get hostCloseProcessDiscardAction => '放弃并退出';

  @override
  String get hostCloseSaveDetail => '可先保存修改，或直接放弃未保存的更改';

  @override
  String get hostCloseDiscardDetail => '当前无法保存，未保存的修改将丢失';

  @override
  String get hostRevealInFinder => '在 Finder 中显示';

  @override
  String get hostRevealInExplorer => '在资源管理器中显示';

  @override
  String get hostRevealInFileManager => '在文件管理器中显示';

  @override
  String get menuOpenMain => '打开主窗口';

  @override
  String get menuGenerator => '生成密码';

  @override
  String get menuLock => '锁定密码库';

  @override
  String get menuAppSettings => '应用设置…';

  @override
  String get menuQuit => '退出 Keeva';

  @override
  String get menuNewVault => '新建密码库';

  @override
  String get menuOpenVault => '打开密码库…';

  @override
  String get menuCloseWindow => '关闭窗口';

  @override
  String get menuNewEntry => '新建条目';

  @override
  String get menuEditEntry => '编辑条目';

  @override
  String get menuRecycleEntry => '移入回收站';

  @override
  String get menuSave => '保存';

  @override
  String get menuVaultSettings => '当前密码库设置…';

  @override
  String get menuImportVault => '导入…';

  @override
  String get menuExportVault => '导出…';

  @override
  String get menuSearch => '搜索密码库';

  @override
  String get menuToggleSidebar => '切换侧栏';

  @override
  String get menuUndo => '撤销';

  @override
  String get menuRedo => '重做';

  @override
  String get menuCut => '剪切';

  @override
  String get menuCopy => '复制';

  @override
  String get menuPaste => '粘贴';

  @override
  String get menuDelete => '删除';

  @override
  String get menuSelectAll => '全选';

  @override
  String get menuUpdateFailed => '无法更新应用菜单';

  @override
  String get fieldTitle => '标题';

  @override
  String get fieldUsername => '用户名';

  @override
  String get fieldPassword => '密码';

  @override
  String get fieldUrl => '网址';

  @override
  String get fieldNotes => '备注';

  @override
  String get fieldCardholder => '持卡人';

  @override
  String get fieldCardNumber => '卡号';

  @override
  String get fieldExpiryDate => '有效期';

  @override
  String get fieldSecurityCode => '安全码';

  @override
  String get fieldFullName => '姓名';

  @override
  String get fieldIdNumber => '证件号码';

  @override
  String get fieldBirthDate => '出生日期';

  @override
  String get fieldHost => '主机';

  @override
  String get fieldPort => '端口';

  @override
  String get fieldPrivateKey => '私钥';

  @override
  String get fieldSectionHeading => '字段';

  @override
  String fieldAttachmentSlowSave(String size) {
    return '$size · 较大附件，保存可能较慢';
  }

  @override
  String get fieldSaveBlockExternalDraft => '密码库已被其他应用修改，当前内容未被覆盖。';

  @override
  String get fieldSaveBlockConflictDraft => '密码库版本冲突，当前内容未被覆盖。';

  @override
  String get fieldSaveBlockUncertainDraft => '无法确认上次保存是否成功，草稿已保留。';

  @override
  String get fieldSaveBlockExternal => '密码库已被其他应用修改。';

  @override
  String get fieldSaveBlockConflict => '密码库版本冲突。';

  @override
  String get fieldSaveBlockUncertain => '无法确认上次保存是否成功。';

  @override
  String fieldSaveBlockDraftHint(String message) {
    return '$message可先复制内容，重新加载将放弃当前草稿。';
  }

  @override
  String get fieldSaveBlockReload => '重新加载';

  @override
  String get fieldSaveBlockLoadLatest => '加载最新版';

  @override
  String get fieldSaveBlockDiscard => '放弃修改';

  @override
  String get totpIssuer => '发行方';

  @override
  String get totpConfiguration => '配置';

  @override
  String totpConfigurationValue(int digits, int period) {
    return '$digits 位 · $period 秒';
  }

  @override
  String totpRemainingShort(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '剩 $seconds 秒',
    );
    return '$_temp0';
  }

  @override
  String get totpWaitingRefresh => '等待刷新';

  @override
  String get accessClipboardGeneratedPassword => '候选密码';

  @override
  String get accessClipboardTotp => '验证码';

  @override
  String accessClipboardCustomField(String name) {
    return '「$name」';
  }

  @override
  String accessClipboardCopiedHistory(String label) {
    return '已复制历史版本 · $label';
  }

  @override
  String accessClipboardCopied(String label) {
    return '已复制$label';
  }

  @override
  String get accessLost => '当前密码库已无法访问';

  @override
  String get accessErrorWrongPassword => '主密码或密钥文件不正确，请确认后重试；如均无误，请检查文件是否被修改';

  @override
  String get accessErrorNotKdbx => '所选文件不是可读取的密码库';

  @override
  String get accessErrorUnsupportedVersion => '只支持 KDBX 4.0 和 4.1';

  @override
  String get accessErrorTooLarge => '密码库超出大小限制';

  @override
  String get accessErrorPasswordTooLong => '主密码超出长度限制';

  @override
  String get accessErrorResourceLimit => '文件过大或加密强度超出支持范围，请调整后重试';

  @override
  String get accessErrorCorrupted => '密码库文件已损坏，无法读取，请尝试打开备份';

  @override
  String get accessErrorNotFound => '找不到密码库文件，请确认文件位置后重试';

  @override
  String get accessErrorPermissionDenied => '没有权限读取所选密码库，请检查文件权限后重试';

  @override
  String get accessErrorBusy => '正在处理中，请稍候重试';

  @override
  String get accessErrorStaleSession => '密码库已锁定，请重新解锁';

  @override
  String get accessErrorNoSuchItem => '条目不存在';

  @override
  String get accessErrorInvalidWebsite => '网址无效，请检查格式后重试';

  @override
  String get accessErrorInvalidKeyFile => '密钥文件格式无效，请重新选择';

  @override
  String get accessErrorEmptyPassword => '请输入主密码';

  @override
  String get accessErrorAlreadyExists => '文件已存在，请更换文件名';

  @override
  String get accessErrorUnsupported => '当前位置不支持保存';

  @override
  String get accessErrorOutcomeUncertain => '无法确认是否已创建，请检查目标位置';

  @override
  String get accessErrorIo => '读取密码库失败，请检查文件状态后重试';

  @override
  String get accessKeyFileErrorNotFound => '找不到密钥文件，请确认文件位置后重新选择';

  @override
  String get accessKeyFileErrorPermissionDenied => '没有权限读取密钥文件，请检查文件权限或重新选择';

  @override
  String get accessKeyFileErrorTooLarge => '密钥文件过大，请确认所选文件是否正确';

  @override
  String get accessKeyFileErrorReadFailed => '无法读取密钥文件，请重新选择';

  @override
  String accessCreateKeyFileSaved(String name) {
    return '密钥文件「$name」已保存，不会自动删除';
  }

  @override
  String accessCreateKeyFileUncertain(String name) {
    return '密钥文件「$name」可能已创建，请检查目标位置';
  }

  @override
  String get accessLockReasonIdle => '闲置已自动锁定';

  @override
  String get accessLockReasonScreenLocked => '锁屏已自动锁定';

  @override
  String get accessLockReasonSleep => '睡眠已自动锁定';

  @override
  String get accessUnavailablePermissionHeading => '需要文件访问权限';

  @override
  String get accessUnavailablePermissionDesc => 'Keeva 无权读取此密码库';

  @override
  String get accessUnavailableNotFoundHeading => '找不到密码库文件';

  @override
  String get accessUnavailableNotFoundDesc => '原文件可能已移动或删除';

  @override
  String get accessUnavailableAuthExpiredHeading => '需要重新授权';

  @override
  String get accessUnavailableAuthExpiredDesc => '连接授权已失效，请重新授权';

  @override
  String get accessUnavailableNetworkHeading => '无法连接远端';

  @override
  String get accessUnavailableNetworkDesc => '请检查网络连接后重试';

  @override
  String get accessUnavailableUnreadableHeading => '无法读取密码库';

  @override
  String get accessUnavailableUnreadableDesc => '请检查文件位置或连接状态';

  @override
  String accessUnavailableAuthExpiredSource(String source) {
    return '$source 授权已过期';
  }

  @override
  String accessUnavailableOriginalPath(String description, String path) {
    return '$description\n原路径：$path';
  }

  @override
  String get accessIssueRequiresPassword => '验证已通过，但无法打开密码库，请用主密码解锁';

  @override
  String get accessIssueDifferentFile => '所选文件与原密码库不一致';

  @override
  String get accessIssueSaveFailed => '无法更新「最近打开」列表';

  @override
  String get accessQuickUnlockInvalidated => '快速解锁已失效，请用主密码解锁后重新开启';

  @override
  String accessQuickUnlockUnavailableNamed(String name) {
    return '$name暂不可用，请用主密码解锁';
  }

  @override
  String get accessQuickUnlockLabelDefault => '快速解锁';

  @override
  String get accessBiometricFaceIdAndroid => '人脸识别';

  @override
  String get accessBiometricFingerprint => '指纹';

  @override
  String get accessBiometricDevice => '设备验证';

  @override
  String accessQuickUnlockAction(String name) {
    return '使用 $name 解锁';
  }

  @override
  String accessQuickUnlockSwitchNamed(String name) {
    return '使用 $name';
  }

  @override
  String get accessQuickUnlockUnavailableGeneric => '生物识别当前不可用';

  @override
  String accessQuickUnlockUnavailableBiometric(String name) {
    return '$name当前不可用';
  }

  @override
  String get accessQuickUnlockEnableNotAvailable => '请先用主密码解锁';

  @override
  String get accessQuickUnlockEnableBusy => '正在更新快速解锁，请稍候';

  @override
  String get accessQuickUnlockEnableInvalidated => '快速解锁已失效，请重新开启';

  @override
  String get accessQuickUnlockEnableFailed => '开启快速解锁失败，请稍后重试';

  @override
  String get accessQuickUnlockDisableFailed => '关闭快速解锁失败，请稍后重试';

  @override
  String get accessPickOriginalFile => '选择原文件…';

  @override
  String get accessChooseAnotherVault => '选择其他密码库…';

  @override
  String get remoteErrorInvalidUrl => '请输入有效的 HTTPS 地址';

  @override
  String get remoteErrorInsecureTransport => '连接只支持 HTTPS 地址';

  @override
  String get remoteErrorAuthExpired => '连接授权已失效，请重新授权';

  @override
  String get remoteErrorNetworkUnavailable => '无法连接远端，请检查网络后重试';

  @override
  String get remoteErrorDropboxNotConfigured => '当前版本未启用 Dropbox 授权，无法连接';

  @override
  String get remoteErrorBusy => '连接正在使用，请稍后重试';

  @override
  String get remoteErrorTlsFailed => '无法建立安全连接，请检查服务器证书';

  @override
  String get remoteErrorInvalidPath => '远端路径无效';

  @override
  String get remoteErrorInvalidResponse => '远端返回了无法读取的数据';

  @override
  String get remoteErrorTooLarge => '远端数据超出大小限制';

  @override
  String get remoteErrorInvalidConnection => '连接信息无效，请检查后重试';

  @override
  String get remoteErrorNotStarted => '操作尚未开始，请重试';

  @override
  String get remoteErrorKeychain => '无法保存或读取连接凭据';

  @override
  String get remoteErrorStorage => '无法保存或读取连接设置';

  @override
  String get remoteErrorNotFound => '找不到远端文件';

  @override
  String get remoteErrorUnsupported => '当前连接不支持此操作';

  @override
  String get relocateErrorNotFound => '找不到原密码库文件';

  @override
  String get relocateErrorBusy => '有未保存的更改或正在进行的操作，请先完成或锁定后再移动';

  @override
  String get relocateErrorInstallDirectory => '不能将密码库移动到应用安装目录';

  @override
  String get relocateErrorNotWritable => '目标目录不可写入，请更换其他位置';

  @override
  String get relocateErrorSameLocation => '目标位置与当前位置相同';

  @override
  String get relocateErrorInvalidPath => '目标路径无效';

  @override
  String get relocateErrorWriteFailed => '写入目标文件失败，原文件未修改';

  @override
  String get relocateErrorVerifyFailed => '目标文件回读校验失败，已保留原文件';

  @override
  String get relocateErrorHeaderInvalid => '无法解析密码库文件头，已保留原文件';

  @override
  String get relocateErrorStorageFailed => '更新密码库索引失败，已保留原文件';

  @override
  String get relocateErrorRemote => '云存储读写失败，请检查网络或授权后重试';

  @override
  String get shellGeneratorClose => '关闭密码生成器';

  @override
  String get shellCopyFailed => '复制失败，请重试';

  @override
  String get shellAttachmentSaved => '附件已保存';

  @override
  String get shellAttachmentPermissionDenied => '没有权限保存到所选位置，请更换位置或检查权限';

  @override
  String get shellAttachmentNotFound => '找不到目标位置或附件，请重新尝试';

  @override
  String get shellAttachmentTooLarge => '附件超出目标位置的大小限制，请更换位置后重试';

  @override
  String get shellAttachmentSaveFailed => '附件保存失败，请检查目标位置后重试';

  @override
  String get shellWebsiteOpenFailed => '无法打开网址，请检查网址格式或默认浏览器设置';

  @override
  String get shellClipboardCleared => '剪贴板已清除';

  @override
  String get shellRecentSaveFailed => '无法更新最近打开的密码库列表，不影响当前密码库内容';

  @override
  String get unlockOpenVault => '打开密码库…';

  @override
  String get unlockNewVault => '新建密码库';

  @override
  String get unlockChecking => '正在检查…';

  @override
  String get unlockUnlocking => '正在解锁…';

  @override
  String get unlockAction => '解锁';

  @override
  String get unlockMasterPassword => '主密码';

  @override
  String get unlockHideMasterPassword => '隐藏主密码';

  @override
  String get unlockShowMasterPassword => '显示主密码';

  @override
  String get unlockKeyFileOptional => '密钥文件（可选）';

  @override
  String get unlockChooseKeyFile => '选择密钥文件';

  @override
  String unlockReplaceKeyFile(String name) {
    return '更换密钥文件 · $name';
  }

  @override
  String get unlockClearKeyFile => '移除密钥文件';

  @override
  String get createDefaultKeyFileName => '密钥文件.keyx';

  @override
  String get createDirInstallError => '无法写入此目录（不能保存在应用安装目录）';

  @override
  String get createDirInvalidError => '无法写入此目录';

  @override
  String get createExistingKeyReadError => '无法读取密钥文件';

  @override
  String get createNameRequired => '请输入名称';

  @override
  String get createPasswordMismatch => '两次输入的主密码不一致';

  @override
  String get createAbandonTitle => '放弃新建密码库？';

  @override
  String get createAbandonDetail => '已填写的内容将丢失';

  @override
  String get createAbandonCancel => '继续填写';

  @override
  String get createStepKeyFileTitle => '密钥文件';

  @override
  String get createTitle => '新建密码库';

  @override
  String get createDismissError => '关闭错误提示';

  @override
  String get createSubmitting => '正在创建…';

  @override
  String get createSubmit => '创建密码库';

  @override
  String get createConfirmPassword => '确认主密码';

  @override
  String get createShowConfirmPassword => '显示确认主密码';

  @override
  String get createHideConfirmPassword => '隐藏确认主密码';

  @override
  String get createNoFolderSelected => '尚未选择文件夹';

  @override
  String get createSaveTo => '保存到';

  @override
  String get createChooseFolder => '选择文件夹…';

  @override
  String get createCheckingFolder => '正在检查文件夹…';

  @override
  String get createAddStorage => '添加存储';

  @override
  String createLocalWithPath(String path) {
    return '本机 · $path';
  }

  @override
  String get createNoFolder => '未选择文件夹';

  @override
  String get createSameDirHint => '建议与密码库分开存放';

  @override
  String get createNoKeyFileSelected => '未选择密钥文件';

  @override
  String get createChooseFile => '选择文件…';

  @override
  String get createKeyModeNone => '不使用密钥文件';

  @override
  String get createKeyModeGenerate => '新建密钥文件';

  @override
  String createKeyModeGenerateSubtitle(String name) {
    return '生成 $name（仅存本机）';
  }

  @override
  String get createKeyModeExisting => '选择已有密钥文件';

  @override
  String get remoteConnectionMissing => '连接已删除或不存在，请返回重新选择';

  @override
  String get remoteBusyReauthDropbox => '正在重新授权 Dropbox…';

  @override
  String get remoteBusyOpenVault => '正在打开远端密码库…';

  @override
  String remoteConnectingLabel(String label) {
    return '正在连接 $label…';
  }

  @override
  String get remoteStorageActions => '存储操作';

  @override
  String get remoteBrowseFolders => '浏览文件夹';

  @override
  String get remoteBrowseVaults => '浏览密码库';

  @override
  String get remoteDeleteStorage => '删除存储';

  @override
  String remoteStorageActionFor(String name) {
    return '存储操作 · $name';
  }

  @override
  String get remoteAuthExpiredChip => '需重新授权';

  @override
  String remoteReauthLabel(String name) {
    return '正在重新授权 $name…';
  }

  @override
  String get remoteDropboxDisabledTip => '未配置 Dropbox App Key，请前往「设置 → 高级」配置。';

  @override
  String get remoteDropboxDisabledTipLabel => '查看 Dropbox 未配置提示';

  @override
  String get remoteDropboxUnconfigured => 'Dropbox（未配置 App Key）';

  @override
  String get remoteCloudStorage => '云存储';

  @override
  String get remoteDropboxAppKeyRequired => '请先配置 Dropbox App Key';

  @override
  String get remoteConfigure => '去配置';

  @override
  String get remoteTitlePickFolder => '选择存储位置';

  @override
  String get remoteTitleOpenVault => '打开密码库';

  @override
  String get remoteTitleWebdavAdd => '添加 WebDAV';

  @override
  String get remoteTitleChooseVault => '选择密码库';

  @override
  String get remoteBackToBrowser => '返回选择密码库';

  @override
  String get remoteBackToStorage => '返回存储';

  @override
  String get remoteSwitchStorage => '切换存储';

  @override
  String get remoteCloseAddStorage => '关闭添加存储';

  @override
  String get remoteClosePickFolder => '关闭选择存储位置';

  @override
  String get remoteCloseOpenVault => '关闭打开密码库';

  @override
  String get remoteUseThisFolder => '使用此文件夹';

  @override
  String get remoteStorageAdded => '已添加存储';

  @override
  String get remoteDeleteConfirmTitle => '删除存储？';

  @override
  String get remoteDeleteConfirmDetail => '仅从 Keeva 移除，不删除云端文件。';

  @override
  String get remoteDeleteConfirmAffected => '将同时从列表移除以下密码库，云端文件不受影响。';

  @override
  String get remoteWebdavName => '名称';

  @override
  String get remoteWebdavNameError => '请检查名称';

  @override
  String get remoteWebdavUrl => 'HTTPS 地址';

  @override
  String get remoteWebdavCredentialsError => '请检查用户名和密码';

  @override
  String get remoteWebdavCredentialsFormatError => '请检查用户名和密码格式';

  @override
  String get remoteWebdavShowPassword => '显示密码';

  @override
  String get remoteWebdavHidePassword => '隐藏密码';

  @override
  String get remoteWebdavUpdatingAuth => '正在更新 WebDAV 授权…';

  @override
  String get remoteWebdavConnecting => '正在连接 WebDAV…';

  @override
  String get remoteWebdavUpdateAuth => '更新授权';

  @override
  String get remoteDropboxStatusCustom => '当前：自定义';

  @override
  String get remoteDropboxStatusBuiltin => '当前：内置';

  @override
  String get remoteDropboxStatusUnconfigured => '当前：未配置';

  @override
  String get remoteDropboxStatusUnconfiguredLong => '当前：未配置（Dropbox 暂不可用）';

  @override
  String get remoteDropboxConfigure => '配置…';

  @override
  String get remoteDropboxCloseDialog => '关闭 Dropbox App Key 设置';

  @override
  String get remoteDropboxRedirectCopied => '已复制回调地址';

  @override
  String get remoteDropboxRedirectCopyFailed => '复制回调地址失败，请手动选中复制';

  @override
  String get remoteDropboxKeyRequired => '请输入 App Key';

  @override
  String get remoteDropboxResetDone => '已恢复默认 App Key';

  @override
  String get remoteDropboxClearedDone => '已清除自定义 App Key';

  @override
  String get remoteDropboxSavedDone => '已保存 Dropbox App Key';

  @override
  String get remoteDropboxSaveFailed => '保存失败，请稍后重试';

  @override
  String get remoteDropboxKeyInvalid => 'App Key 格式无效，请勿包含空格';

  @override
  String get remoteDropboxLockFirst => '请先锁定当前 Dropbox 密码库';

  @override
  String get remoteDropboxResetDefault => '恢复默认';

  @override
  String get remoteDropboxClearCustom => '清除自定义';

  @override
  String get remoteDropboxRedirectLabel => '回调地址';

  @override
  String get remoteDropboxRedirectCopy => '复制回调地址';

  @override
  String get remoteDropboxRedirectHelper => '在 Dropbox 开发者控制台将此地址添加为 OAuth 回调';

  @override
  String get remoteDropboxLockFirstDetail => '请先锁定当前 Dropbox 密码库后再修改';

  @override
  String get remoteDropboxChangeUnavailable => '当前无法修改 Dropbox App Key，请稍后重试';

  @override
  String get remoteDropboxChangeUnavailableShort => '当前暂不可修改 Dropbox App Key';

  @override
  String get remoteDropboxCustomKeyLabel => '自定义 App Key';

  @override
  String get autofillPairingTitle => '允许新的 Chrome 扩展连接？';

  @override
  String autofillPairingSubject(String id) {
    return '扩展标识：$id';
  }

  @override
  String get autofillPairingDetail => '仅在你刚点击 Chrome 扩展时允许，允许后可在解锁时自动填充';

  @override
  String get autofillPairingFailed => '处理 Chrome 扩展授权失败，请重试';

  @override
  String get autofillPasskeyTitle => '通行密钥';

  @override
  String get autofillPasskeyExpired => '通行密钥请求已过期，已重新加载';

  @override
  String get autofillPasskeyAssertFailed => '无法完成通行密钥验证，请重试';

  @override
  String get autofillPasskeyPrepareFailed => '无法准备通行密钥请求，请重试';

  @override
  String get autofillPasskeySavedNoCallback =>
      '通行密钥已保存到密码库，但无法返回给原应用或网站，请返回检查是否已生效';

  @override
  String get autofillPasskeySaveFailedNoCallback => '保存通行密钥失败，未向网站返回注册结果';

  @override
  String get autofillPasskeySaveFailed => '保存通行密钥失败，请重试';

  @override
  String get autofillConfirmTitle => '确认自动填充？';

  @override
  String autofillConfirmDetail(String target) {
    return '将此条目填入 $target';
  }

  @override
  String get autofillConfirmAction => '确认填充';

  @override
  String get autofillMatchExpired => '匹配结果已过期，已重新匹配';

  @override
  String get autofillMissingFields => '此条目缺少当前表单所需字段，请先在 Keeva 中补全';

  @override
  String get autofillFillFailed => '无法完成填充，请重试';

  @override
  String get autofillCurrentApp => '当前应用';

  @override
  String get autofillMatchApp => '应用匹配';

  @override
  String get autofillMatchHost => '精确匹配';

  @override
  String get autofillMatchSite => '同注册域名';

  @override
  String get autofillMatchManual => '手动搜索';

  @override
  String autofillMatchWithTotp(String level) {
    return '$level · 含验证码';
  }

  @override
  String get autofillUnlockTitle => '解锁 Keeva';

  @override
  String get autofillOpenMainToCreate => '请先打开 Keeva 主应用新建密码库';

  @override
  String get autofillSelectEntryTitle => '选择条目';

  @override
  String get autofillRequestSource => '请求来源';

  @override
  String get autofillMatchedEntries => '匹配条目';

  @override
  String get autofillSearchResults => '搜索结果';

  @override
  String get autofillSearchHint => '搜索条目';

  @override
  String get autofillClearSearch => '清除搜索';

  @override
  String get autofillNoMatches => '无匹配条目';

  @override
  String autofillNoSearchResults(String keyword) {
    return '未找到与「$keyword」匹配的条目';
  }

  @override
  String get autofillNoMatchesSearchHint => '无匹配条目，可输入关键词搜索';

  @override
  String get autofillSettingsUpdateFailed => '更新自动填充设置失败';

  @override
  String get autofillRevokeTitle => '撤销浏览器授权？';

  @override
  String get autofillRevokeDetail => '撤销后需重新授权';

  @override
  String get autofillRevokeAction => '撤销授权';

  @override
  String get autofillServiceStopped => '服务未启动';

  @override
  String get autofillChromeExtensionTitle => 'Chrome 扩展';

  @override
  String get autofillBrowserTitle => '浏览器自动填充';

  @override
  String get autofillAuthorizedBrowsersTitle => '已授权浏览器';

  @override
  String get autofillRefreshing => '正在刷新…';

  @override
  String get autofillNoAuthorizedExtensions => '暂无已授权扩展';

  @override
  String get autofillIssueSecureStore => '无法访问系统安全存储';

  @override
  String get autofillIssueStartFailed => '自动填充服务未能启动';

  @override
  String get autofillIssueConnectFailed => '无法连接自动填充服务';

  @override
  String get autofillAndroidOpenFailed => '无法打开，请在系统设置中开启';

  @override
  String get autofillAndroidChromeOpenFailed =>
      '无法打开 Chrome 设置，请在 Chrome 中开启“使用其他服务自动填充”';

  @override
  String get autofillAndroidChecking => '正在检查…';

  @override
  String get autofillAndroidUnavailable => '无法读取状态';

  @override
  String get autofillAndroidEnabled => '已开启';

  @override
  String get autofillAndroidDisabled => '未开启';

  @override
  String get autofillAndroidSectionTitle => '系统自动填充';

  @override
  String get autofillAndroidSubtitle => '仅响应系统自动填充请求';

  @override
  String get autofillAndroidOpenSettings => '打开系统设置';

  @override
  String get autofillAndroidChromeEnabled => 'Chrome 第三方自动填充已开启';

  @override
  String get autofillAndroidChromeDisabled => 'Chrome 第三方自动填充未开启';

  @override
  String get autofillAndroidChromeEnabledDesc => 'Chrome 已开启原生第三方自动填充';

  @override
  String get autofillAndroidChromeDisabledDesc =>
      '请在 Chrome 设置开启“使用其他服务自动填充”并重启 Chrome';

  @override
  String get autofillAndroidOpenChromeSettings => '打开 Chrome 设置';

  @override
  String autofillExtensionRowLabel(String id) {
    return 'Chrome 扩展 · $id';
  }

  @override
  String get passkeyBlockReadOnly => '密码库为只读';

  @override
  String get passkeyBlockSaveBlocked => '有未完成的修改';

  @override
  String get passkeyBlockExcluded => '此网站已有通行密钥';

  @override
  String get passkeyErrorLocked => '密码库已锁定';

  @override
  String get passkeyErrorUnsupported => '不支持此通行密钥请求';

  @override
  String get passkeyErrorUnsupportedAlgorithm => '不支持此站点算法';

  @override
  String get passkeyErrorNoMatch => '没有通行密钥';

  @override
  String get passkeyErrorExpired => '请求已过期，请重试';

  @override
  String get passkeyErrorSaveFailed => '保存失败';

  @override
  String get passkeyErrorReadbackUncertain => '保存状态未确认';

  @override
  String get passkeyErrorUnavailable => '当前无法完成请求';

  @override
  String passkeyUnverifiedSourceWithPackage(String package) {
    return '未验证来源 · $package';
  }

  @override
  String get passkeyUnverifiedSource => '未验证来源';

  @override
  String get passkeyChooseAccount => '选择账号';

  @override
  String get passkeySaveTitle => '保存通行密钥';

  @override
  String get passkeyPreparing => '正在准备…';

  @override
  String get passkeySaving => '正在保存…';

  @override
  String get passkeyCannotSave => '当前无法保存';

  @override
  String get passkeyExistingEntries => '已有条目';

  @override
  String passkeyCandidateHasKeyA11y(String title) {
    return '$title，已有密钥';
  }

  @override
  String get passkeyHasKeyChip => '已有密钥';

  @override
  String get passkeyNewEntry => '新建条目';

  @override
  String get passkeyCollapseEditInfo => '收起编辑信息';

  @override
  String get passkeyExpandEditInfo => '展开编辑信息';

  @override
  String get passkeyEditInfo => '编辑信息';

  @override
  String get passkeyOverwriteTitle => '替换通行密钥？';

  @override
  String get passkeyOverwriteDetail => '旧密钥会保留在历史记录中。';

  @override
  String get settingsPreferenceSaveFailed => '无法保存此设置，已恢复原值，请稍后重试';

  @override
  String get settingsOpenVaultFirst => '请先打开并解锁密码库';

  @override
  String get settingsCloseTitle => '关闭设置';

  @override
  String get settingsBackTitle => '返回设置';

  @override
  String get settingsCategoriesLabel => '设置分类';

  @override
  String get settingsGroupPreferences => '偏好';

  @override
  String get settingsGroupData => '数据';

  @override
  String settingsGroupCurrentVault(String name) {
    return '当前密码库 · $name';
  }

  @override
  String get settingsGroupSystem => '系统';

  @override
  String get settingsCategoryAppearance => '外观';

  @override
  String get settingsCategorySecurity => '安全';

  @override
  String get settingsCategoryAutofill => '自动填充';

  @override
  String get settingsCategoryVaults => '密码库';

  @override
  String get settingsCategoryStorage => '存储';

  @override
  String get settingsCategoryAdvanced => '高级';

  @override
  String get settingsCategoryAbout => '关于';

  @override
  String get settingsCategoryGeneral => '常规';

  @override
  String get settingsCategoryCredentials => '密码与密钥';

  @override
  String get settingsCategoryTransfer => '导入与导出';

  @override
  String settingsMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes 分钟',
    );
    return '$_temp0';
  }

  @override
  String settingsSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds 秒',
    );
    return '$_temp0';
  }

  @override
  String get settingsUnlockLandingAll => '全部';

  @override
  String get settingsUnlockLandingTotp => '二次验证码';

  @override
  String get settingsUnlockLandingLastSection => '上次停留';

  @override
  String settingsSummarySecurityWithQuick(String idle, String clipboard) {
    return '快速解锁 · 闲置 $idle · 剪贴板 $clipboard';
  }

  @override
  String settingsSummarySecurity(String idle, String clipboard) {
    return '闲置 $idle · 剪贴板 $clipboard';
  }

  @override
  String get settingsSummaryAutofill => '系统自动填充与通行密钥';

  @override
  String settingsSummaryVaultCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个密码库',
      zero: '暂无密码库',
    );
    return '$_temp0';
  }

  @override
  String settingsSummaryStorageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个云存储',
      zero: '暂无云存储',
    );
    return '$_temp0';
  }

  @override
  String settingsSummaryHistoryMax(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '保留 $count 个历史版本',
    );
    return '$_temp0';
  }

  @override
  String get settingsSummaryHistoryEnabled => '保留历史版本';

  @override
  String get settingsSummaryHistoryDisabled => '不保留历史版本';

  @override
  String get settingsSummaryCredsWithKey => '主密码 · 密钥文件';

  @override
  String get settingsSummaryDiagnosticsEnabled => '日志已开启';

  @override
  String get settingsSummaryDiagnosticsDisabled => '日志未开启';

  @override
  String get settingsSummaryDiagnosticsHasLogs => '已有日志';

  @override
  String get settingsSummaryDiagnosticsReadFailed => '日志状态读取失败';

  @override
  String get settingsSectionQuickUnlock => '快速解锁';

  @override
  String get settingsSectionAutoLock => '自动锁定';

  @override
  String get settingsSectionClipboard => '剪贴板';

  @override
  String get settingsSectionStartup => '启动';

  @override
  String get settingsUnlockLandingTitle => '解锁后默认打开';

  @override
  String get settingsQuickUnlockChecking => '正在检查快速解锁状态…';

  @override
  String settingsQuickUnlockBiometricPaused(String name) {
    return '$name · 生物识别暂不可用';
  }

  @override
  String settingsQuickUnlockUnlockWithPassword(String name) {
    return '请先用主密码解锁「$name」';
  }

  @override
  String settingsQuickUnlockCannotModify(String name) {
    return '$name · 当前暂不可修改快速解锁';
  }

  @override
  String get settingsIdleLockTitle => '闲置锁定';

  @override
  String get settingsLockOnScreen => '锁屏时锁定';

  @override
  String get settingsLockOnScreenOrSleep => '锁屏或睡眠时锁定';

  @override
  String get settingsClipboardAutoClearTitle => '自动清除剪贴板';

  @override
  String get settingsStorageReauthFailed => '重新授权失败，请稍后重试';

  @override
  String get settingsVaultCloseDetail => '关闭密码库详情';

  @override
  String get settingsVaultRemoveTitle => '移除密码库？';

  @override
  String get settingsVaultRemoveLocalDetail => '仅从列表移除，不删除本机文件。';

  @override
  String get settingsVaultRemoveRemoteDetail => '仅从列表移除，不影响云端文件。';

  @override
  String settingsVaultActionFor(String name) {
    return '密码库操作 · $name';
  }

  @override
  String get diagnosticsToggleFailed => '无法更新记录日志开关，请稍后重试';

  @override
  String get diagnosticsNoLogs => '没有可导出的日志';

  @override
  String get diagnosticsBusy => '正在处理日志，请稍后重试';

  @override
  String get diagnosticsUnavailable => '诊断日志服务暂不可用，请重启应用后重试';

  @override
  String get diagnosticsPermissionDenied => '没有读写权限，请检查日志文件夹或目标位置的权限后重试';

  @override
  String get diagnosticsExportFailed => '导出诊断日志失败，请稍后重试';

  @override
  String get diagnosticsExported => '已导出诊断日志';

  @override
  String get diagnosticsExportUncertain => '无法确认是否导出成功，请检查目标文件';

  @override
  String get diagnosticsClearTitle => '清除诊断日志？';

  @override
  String get diagnosticsClearDetailRecording =>
      '删除全部本机日志，不可撤销；当前仍在记录中，清除后会产生新日志';

  @override
  String get diagnosticsClearDetail => '删除全部本机日志，不可撤销';

  @override
  String get diagnosticsClearAction => '清除日志';

  @override
  String get diagnosticsCleared => '已清除诊断日志';

  @override
  String get diagnosticsClearPartial => '未能清除全部诊断日志，部分文件可能已删除，请稍后重试';

  @override
  String get diagnosticsClearing => '正在清除…';

  @override
  String get diagnosticsNoLogsStatus => '暂无日志';

  @override
  String get diagnosticsStatusFailed => '无法读取日志状态';

  @override
  String get diagnosticsTitle => '诊断日志';

  @override
  String get diagnosticsFooter => '诊断日志仅存本机，不含密码与路径。';

  @override
  String get diagnosticsRecording => '记录日志';

  @override
  String get diagnosticsStatusFailedHint => '请检查本机存储状态后重试';

  @override
  String get updateInstall => '安装更新';

  @override
  String get updateInstallAndRestart => '安装并重启';

  @override
  String get updateErrorNetwork => '网络连接失败';

  @override
  String get updateErrorTimeout => '连接超时';

  @override
  String get updateErrorSignatureInvalid => '签名校验失败';

  @override
  String get updateErrorKeyNotConfigured => '未配置更新公钥';

  @override
  String get updateErrorManifestInvalid => '更新清单无效';

  @override
  String get updateErrorArtifactMissing => '暂无当前系统安装包';

  @override
  String get updateErrorDownloadTooLarge => '安装包超出大小限制';

  @override
  String get updateErrorChecksumMismatch => '文件校验失败';

  @override
  String get updateErrorCancelled => '已取消下载';

  @override
  String get updateErrorHostNotAllowed => '更新地址不受信任';

  @override
  String get updateErrorInstallFailed => '启动安装失败';

  @override
  String get updateErrorUnsupported => '当前平台不支持自动更新';

  @override
  String get updateErrorIo => '读写更新文件失败';

  @override
  String get updateErrorCheckFailed => '检查更新失败';

  @override
  String get updateActionFailed => '更新操作失败';

  @override
  String get updateSaveSettingFailed => '无法保存设置';

  @override
  String updateVersionUpToDate(String version) {
    return '$version · 已是最新版本';
  }

  @override
  String updateVersionChecking(String version) {
    return '$version · 正在检查…';
  }

  @override
  String get updateCheckButton => '检查更新';

  @override
  String get updateAutoCheckTitle => '自动检查更新';

  @override
  String get updateCheckingLabel => '正在检查更新';

  @override
  String updateNewVersion(String version) {
    return '新版本 v$version';
  }

  @override
  String get updateAvailableFallback => '有可用更新';

  @override
  String get updateNowButton => '立即更新';

  @override
  String get updateVerifying => '正在校验…';

  @override
  String get updateVerifyingLabel => '正在校验';

  @override
  String updateReadyVersion(String version) {
    return 'v$version 已就绪';
  }

  @override
  String get updateReadyFallback => '更新已就绪';

  @override
  String get updateInstalling => '正在安装…';

  @override
  String get updateInstallingLabel => '正在安装';

  @override
  String get updateFallbackOpenedTitle => '已打开下载页';

  @override
  String get updateFallbackOpenedBody => '请在浏览器中完成下载';

  @override
  String get updateRecheckButton => '重新检查';

  @override
  String get updatePermissionTitle => '需要安装权限';

  @override
  String get updatePermissionBody => '请在系统设置中允许安装未知来源应用';

  @override
  String get updateCheckFailedTitle => '检查失败';

  @override
  String updateDownloadingVersion(String version) {
    return '正在下载 v$version';
  }

  @override
  String get updateDownloadingFallback => '正在下载…';

  @override
  String get updateDownloadProgressLabel => '下载进度';
}
