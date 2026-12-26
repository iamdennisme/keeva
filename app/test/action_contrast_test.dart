import 'dart:math' show max, min;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/glyphs.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/workspace_harness.dart';
import 'support/l10n_test_helper.dart';

void _expectContrast(
  WidgetTester t,
  Finder control,
  Color ink,
  double minimum,
) {
  final face = find.descendant(
    of: control,
    matching: workspaceKey('k-action-surface'),
  );
  final decoration = t.widget<DecoratedBox>(face).decoration;
  final foreground = ink.computeLuminance();
  final gradient = switch (decoration) {
    BoxDecoration(:final gradient) => gradient as LinearGradient?,
    ShapeDecoration(:final gradient) => gradient as LinearGradient?,
    _ => null,
  };
  final color = switch (decoration) {
    BoxDecoration(:final color) => color,
    ShapeDecoration(:final color) => color,
    _ => null,
  };
  for (final bg in gradient?.colors ?? [color!]) {
    final background = bg.computeLuminance();
    final ratio =
        (max(foreground, background) + .05) /
        (min(foreground, background) + .05);
    expect(ratio, greaterThanOrEqualTo(minimum), reason: '$ink on $bg');
  }
}

void main() {
  final api = AccessFixture();
  RustLib.initMock(api: api);
  for (final style in KColorStyle.values) {
    for (final brightness in Brightness.values) {
      for (final kind in [KButtonKind.primary, KButtonKind.destructive]) {
        testWidgets(
          '${style.name} ${brightness.name} 液态 ${kind.name} 按钮按下时文字可读',
          (t) async {
            await t.pumpWidget(
              MaterialApp(
                localizationsDelegates: kTestLocalizationsDelegates,
                supportedLocales: kTestSupportedLocales,
                locale: kTestLocaleZh,
                theme: keevaTheme(
                  brightness: brightness,
                  style: style,
                  surfaceMaterial: KSurfaceMaterial.liquid,
                ),
                home: Scaffold(
                  body: KButton('填入密码', kind: kind, onPressed: () {}),
                ),
              ),
            );
            final button = find.byType(KButton);
            final press = await t.startGesture(t.getCenter(button));
            await t.pump(kPressTimeout);
            await t.pump();
            _expectContrast(
              t,
              button,
              t.widget<Text>(find.text('填入密码')).style!.color!,
              4.5,
            );
            await press.up();
          },
        );
      }
    }
    for (final material in KSurfaceMaterial.values) {
      testWidgets('${style.name} ${material.name} 收藏反馈保留图标对比度', (t) async {
        await mountWorkspace(
          t,
          api,
          theme: keevaTheme(
            brightness: Brightness.light,
            style: style,
            surfaceMaterial: material,
          ),
        );
        final row = workspaceKey('entry-synthetic');
        await tapWorkspace(t, 'entry-synthetic');
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(t.getCenter(row));
        await t.pumpAndSettle();
        final rowStar = find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is IdentityGlyphIcon && w.glyph == IdentityGlyph.star,
          ),
        );
        _expectContrast(t, row, t.widget<IdentityGlyphIcon>(rowStar).color!, 3);
        await mouse.down(t.getCenter(row));
        await t.pump(kPressTimeout);
        await t.pump();
        _expectContrast(t, row, t.widget<IdentityGlyphIcon>(rowStar).color!, 3);
        await mouse.up();
        await mouse.removePointer();
        final button = workspaceKey('workspace-favorite');
        final press = await t.startGesture(t.getCenter(button));
        await t.pump(kPressTimeout);
        await t.pump();
        final star = find.descendant(
          of: button,
          matching: find.byType(GlyphIcon),
        );
        _expectContrast(t, button, t.widget<GlyphIcon>(star).color!, 3);
        await press.cancel();
      });
    }
  }
}
