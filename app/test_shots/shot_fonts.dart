import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:keeva/theme/theme.dart';

const _latinPath = String.fromEnvironment('FONT_LATIN');
const _hanPath = String.fromEnvironment('FONT_HAN');
const _menloPath = '/System/Library/Fonts/Menlo.ttc';
const _appleSystemUiFamily = '.AppleSystemUIFont';

final Map<String, Future<void>> _loadedFamilies = {};

Future<void> _loadOnce(String key, Future<void> Function() loader) =>
    _loadedFamilies.putIfAbsent(key, loader);

Future<void> _loadFileFamily(String family, String path) =>
    _loadOnce('file:$family:$path', () async {
      final bytes = await File(path).readAsBytes();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    });

Future<void> _loadBundledLatin() => _loadOnce('bundled:latin', () async {
  const dir = 'assets/fonts/misans_latin';
  await (FontLoader(kBundledLatinFontFamily)
        ..addFont(rootBundle.load('$dir/MiSansLatin_Regular.ttf'))
        ..addFont(rootBundle.load('$dir/MiSansLatin_Medium.ttf'))
        ..addFont(rootBundle.load('$dir/MiSansLatin_Semibold.ttf')))
      .load();
});

Future<void> _loadBundledHan() => _loadOnce('bundled:han', () async {
  const dir = 'assets/fonts/misans_10k';
  await (FontLoader(kBundledFontFamily)
        ..addFont(rootBundle.load('$dir/MiSans_Regular.ttf'))
        ..addFont(rootBundle.load('$dir/MiSans_Medium.ttf'))
        ..addFont(rootBundle.load('$dir/MiSans_Semibold.ttf')))
      .load();
});

/// Loads screenshot fonts once per test isolate.
Future<void> loadShotFonts({
  bool includeMenlo = false,
  bool includeBundledLatin = false,
  bool includeBundledHan = false,
  String errorMessage = 'FONT_LATIN / FONT_HAN 未设置；请用 make shots 运行。',
}) async {
  if (_latinPath.isEmpty || _hanPath.isEmpty) {
    throw StateError(errorMessage);
  }
  await _loadFileFamily('ShotLatin', _latinPath);
  await _loadFileFamily('ShotHan', _hanPath);
  if (includeMenlo) {
    await _loadFileFamily('Menlo', _menloPath);
  }
  if (includeBundledLatin) {
    await _loadBundledLatin();
  }
  if (includeBundledHan) {
    await _loadBundledHan();
  }
}

/// Loads PingFang under Flutter's headless macOS system font family once per isolate.
Future<void> loadAppleSystemWindowFont() =>
    _loadFileFamily(_appleSystemUiFamily, _hanPath);
