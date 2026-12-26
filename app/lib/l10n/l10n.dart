import 'package:material_ui/material_ui.dart';

import '../src/rust/api/vault.dart' show AppLanguageView;
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this)!;
}

/// Returns `null` for [AppLanguageView.system] so Flutter follows the OS locale.
Locale? resolveAppLocale(AppLanguageView language) => switch (language) {
  AppLanguageView.system => null,
  AppLanguageView.en => const Locale('en'),
  AppLanguageView.zhHans => const Locale('zh'),
};
