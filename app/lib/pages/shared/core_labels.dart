import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/api/menu.dart';
import '../../src/rust/api/workspace_draft.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

String menuItemLabel(MenuItemActionView action, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (action) {
    MenuItemActionView.openMain => l.menuOpenMain,
    MenuItemActionView.generator => l.menuGenerator,
    MenuItemActionView.lock => l.menuLock,
    MenuItemActionView.appSettings => l.menuAppSettings,
    MenuItemActionView.quit => l.menuQuit,
    MenuItemActionView.newVault => l.menuNewVault,
    MenuItemActionView.openVault => l.menuOpenVault,
    MenuItemActionView.closeWindow => l.menuCloseWindow,
    MenuItemActionView.newEntry => l.menuNewEntry,
    MenuItemActionView.editEntry => l.menuEditEntry,
    MenuItemActionView.recycleEntry => l.menuRecycleEntry,
    MenuItemActionView.save => l.menuSave,
    MenuItemActionView.vaultSettings => l.menuVaultSettings,
    MenuItemActionView.importVault => l.menuImportVault,
    MenuItemActionView.exportVault => l.menuExportVault,
    MenuItemActionView.search => l.menuSearch,
    MenuItemActionView.toggleSidebar => l.menuToggleSidebar,
    MenuItemActionView.undo => l.menuUndo,
    MenuItemActionView.redo => l.menuRedo,
    MenuItemActionView.cut => l.menuCut,
    MenuItemActionView.copy => l.menuCopy,
    MenuItemActionView.paste => l.menuPaste,
    MenuItemActionView.delete => l.menuDelete,
    MenuItemActionView.selectAll => l.menuSelectAll,
  };
}

String templateFieldLabel(
  TemplateFieldKindView kind, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return switch (kind) {
    TemplateFieldKindView.title => l.fieldTitle,
    TemplateFieldKindView.username => l.fieldUsername,
    TemplateFieldKindView.password => l.fieldPassword,
    TemplateFieldKindView.url => l.fieldUrl,
    TemplateFieldKindView.notes => l.fieldNotes,
    TemplateFieldKindView.cardholder => l.fieldCardholder,
    TemplateFieldKindView.cardNumber => l.fieldCardNumber,
    TemplateFieldKindView.expiryDate => l.fieldExpiryDate,
    TemplateFieldKindView.securityCode => l.fieldSecurityCode,
    TemplateFieldKindView.fullName => l.fieldFullName,
    TemplateFieldKindView.idNumber => l.fieldIdNumber,
    TemplateFieldKindView.birthDate => l.fieldBirthDate,
    TemplateFieldKindView.host => l.fieldHost,
    TemplateFieldKindView.port => l.fieldPort,
    TemplateFieldKindView.privateKey => l.fieldPrivateKey,
  };
}

String fallbackVaultName(
  String? displayName,
  String? fileName, {
  AppLocalizations? l10n,
}) {
  final name = displayName?.trim();
  if (name != null && name.isNotEmpty) return name;
  final file = fileName?.trim();
  if (file != null && file.isNotEmpty) return file;
  return _l10n(l10n).commonUnnamedVault;
}

String fallbackFileName(
  String? name, {
  String? fallback,
  AppLocalizations? l10n,
}) {
  final trimmed = name?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return fallback ?? _l10n(l10n).commonUnnamedFile;
  }
  return trimmed;
}

String fallbackSaveName(List<String> extensions, {AppLocalizations? l10n}) {
  final isLog = extensions.any((ext) => ext.trim().toLowerCase() == 'log');
  return isLog ? 'keeva-diagnostics.log' : _l10n(l10n).commonUnnamedFile;
}
