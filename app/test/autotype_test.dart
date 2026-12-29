import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/pages/autotype_picker.dart';
import 'package:keeva/pages/workspace_draft_fields.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/l10n_test_helper.dart';

Widget _wrap(
  Widget child, {
  TargetPlatform platform = TargetPlatform.macOS,
  Locale locale = kTestLocaleEn,
}) => MaterialApp(
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: kTestSupportedLocales,
  locale: locale,
  theme: keevaTheme(brightness: Brightness.light, platform: platform),
  builder: (context, inner) => KFocusVisibility(child: inner!),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

AutoTypeView _sampleView({
  String sessionId = 'session-1',
  AutoTypePhaseView phase = const AutoTypePhaseView.pendingConfirm(),
  List<AutoTypeCandidateView>? candidates,
  bool canPerform = true,
}) => AutoTypeView(
  sessionId: sessionId,
  targetTitle: 'Sign in - Example Cloud',
  targetApp: 'ExampleBrowser',
  phase: phase,
  canPerform: canPerform,
  candidates:
      candidates ??
      const [
        AutoTypeCandidateView(
          entryId: 'e-1',
          groupId: 'g-1',
          title: 'Example Cloud',
          username: 'alex@example.invalid',
          matchLevel: AutoTypeMatchLevelView.association,
          matchedPattern: '*Example Cloud*',
          sequencePreview: '{USERNAME}{TAB}{PASSWORD}{ENTER}',
        ),
        AutoTypeCandidateView(
          entryId: 'e-2',
          groupId: 'g-1',
          title: 'Cloud Backup',
          username: 'ops@example.invalid',
          matchLevel: AutoTypeMatchLevelView.title,
          sequencePreview: '{USERNAME}{TAB}{PASSWORD}',
        ),
        AutoTypeCandidateView(
          entryId: 'e-3',
          groupId: 'g-2',
          title: 'Manual Entry',
          username: 'user@example.invalid',
          matchLevel: AutoTypeMatchLevelView.manual,
          sequencePreview: '{PASSWORD}{ENTER}',
        ),
      ],
);

void main() {
  late AccessFixture api;
  const platform = PlatformChannel();

  setUpAll(() {
    api = AccessFixture();
    RustLib.initMock(api: api);
  });

  Future<EffectHost> createHost(WidgetTester tester) async {
    final host = EffectHost(
      platform,
      observeSystemEvents: false,
      observeFileDrops: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    return host;
  }

  group('AutoTypeDialog', () {
    testWidgets(
      'renders target window, candidates, match badges, pattern, and sequence preview',
      (tester) async {
        final host = await createHost(tester);
        await tester.pumpWidget(
          _wrap(
            AutoTypeDialog(initial: _sampleView(), host: host, onClose: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('autotype-target-app')), findsOneWidget);
        expect(find.text('ExampleBrowser'), findsOneWidget);
        expect(find.text('Sign in - Example Cloud'), findsOneWidget);
        expect(find.text('Association'), findsOneWidget);
        expect(find.text('Title'), findsOneWidget);
        expect(find.text('Manual'), findsOneWidget);
        expect(find.text('Pattern: *Example Cloud*'), findsOneWidget);
        expect(
          find.text('Sequence: {USERNAME}{TAB}{PASSWORD}{ENTER}'),
          findsOneWidget,
        );
        expect(find.text('alex@example.invalid'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('search filters candidates via readView', (tester) async {
      final host = await createHost(tester);
      final queries = <String?>[];
      final initial = _sampleView();
      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: initial,
            host: host,
            readView: ({String? search}) {
              queries.add(search);
              if (search == 'Manual') {
                return _sampleView(candidates: [initial.candidates.last]);
              }
              if (search == 'Nothing') {
                return _sampleView(candidates: const []);
              }
              return initial;
            },
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('autotype-search')),
          matching: find.byType(TextField),
        ),
        'Manual',
      );
      await tester.pumpAndSettle();

      expect(queries.last, 'Manual');
      expect(find.byKey(const Key('autotype-candidate-e-3')), findsOneWidget);
      expect(find.byKey(const Key('autotype-candidate-e-1')), findsNothing);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('autotype-search')),
          matching: find.byType(TextField),
        ),
        'Nothing',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('autotype-empty')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('confirm selects candidate and closes on completion', (
      tester,
    ) async {
      final host = await createHost(tester);
      final confirmed = <(String, String)>[];
      var closed = false;
      var completed = false;
      AutoTypeView? current = _sampleView();

      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: current,
            host: host,
            readView: ({String? search}) => current,
            confirm: ({required sessionId, required entryId}) async {
              confirmed.add((sessionId, entryId));
              current = _sampleView(phase: const AutoTypePhaseView.completed());
            },
            onCompleted: () => completed = true,
            onClose: () => closed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('autotype-candidate-e-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('autotype-confirm')));
      await tester.pumpAndSettle();

      expect(confirmed, [('session-1', 'e-2')]);
      expect(completed, isTrue);
      expect(closed, isTrue);
    });

    testWidgets('confirm shows inline error when AutoTypeErrorView is thrown', (
      tester,
    ) async {
      final host = await createHost(tester);
      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: _sampleView(),
            host: host,
            confirm: ({required sessionId, required entryId}) async {
              throw AutoTypeErrorView.focusChanged;
            },
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('autotype-confirm')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('autotype-inline-error')), findsOneWidget);
      expect(find.textContaining('focus changed'), findsOneWidget);
    });

    testWidgets('cancel and failed dismiss invoke callbacks', (tester) async {
      final host = await createHost(tester);
      final cancelled = <String>[];
      final dismissed = <String>[];
      var closedCount = 0;

      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: _sampleView(),
            host: host,
            cancel: ({required sessionId}) => cancelled.add(sessionId),
            onClose: () => closedCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('autotype-cancel')));
      await tester.pumpAndSettle();
      expect(cancelled, ['session-1']);
      expect(closedCount, 1);

      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            key: const ValueKey('failed-dialog'),
            initial: _sampleView(
              sessionId: 'session-2',
              phase: const AutoTypePhaseView.failed(
                error: AutoTypeErrorView.permissionDenied,
              ),
              canPerform: false,
            ),
            host: host,
            dismiss: ({required sessionId}) => dismissed.add(sessionId),
            onClose: () => closedCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('autotype-error-notice')), findsOneWidget);
      expect(find.textContaining('Accessibility permission'), findsOneWidget);
      await tester.tap(find.byKey(const Key('autotype-dismiss')));
      await tester.pumpAndSettle();
      expect(dismissed, ['session-2']);
      expect(closedCount, 2);
    });
  });

  group('Desktop Global Auto-Type settings', () {
    test('formatAutoTypeHotkey formats labels per platform', () {
      const hotkey = AutoTypeHotkeyView(
        modifiers: autoTypeModCtrl | autoTypeModAlt,
        key: 'a',
      );
      expect(
        formatAutoTypeHotkey(hotkey, TargetPlatform.windows),
        'Ctrl+Alt+A',
      );
      expect(formatAutoTypeHotkey(hotkey, TargetPlatform.linux), 'Ctrl+Alt+A');
      expect(formatAutoTypeHotkey(hotkey, TargetPlatform.macOS), '⌃⌥A');

      const macHotkey = AutoTypeHotkeyView(
        modifiers: autoTypeModMeta | autoTypeModShift,
        key: 'space',
      );
      expect(formatAutoTypeHotkey(macHotkey, TargetPlatform.macOS), '⇧⌘Space');
      expect(
        formatAutoTypeHotkey(
          const AutoTypeHotkeyView(modifiers: autoTypeModCtrl, key: 'digit5'),
          TargetPlatform.windows,
        ),
        'Ctrl+5',
      );
    });

    testWidgets(
      'enable without hotkey prompts recorder; valid combo saves; alwaysConfirm saves',
      (tester) async {
        final host = await createHost(tester);
        AutoTypeSettingsView state = const AutoTypeSettingsView(
          enabled: false,
          alwaysConfirm: true,
          capability: AutoTypeCapabilityView.ready,
        );
        final saves = <(bool, AutoTypeHotkeyView?, bool)>[];

        await tester.pumpWidget(
          _wrap(
            AutofillSettings(
              host: host,
              onBusyChanged: (_) {},
              readAutoTypeSettings: () => state,
              saveAutoTypeSettings:
                  ({
                    required enabled,
                    AutoTypeHotkeyView? hotkey,
                    required alwaysConfirm,
                  }) async {
                    saves.add((enabled, hotkey, alwaysConfirm));
                    state = AutoTypeSettingsView(
                      enabled: enabled && hotkey != null,
                      hotkey: hotkey,
                      alwaysConfirm: alwaysConfirm,
                      capability: state.capability,
                    );
                    return state;
                  },
            ),
            platform: TargetPlatform.linux,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('autotype-enabled')));
        await tester.pumpAndSettle();
        expect(saves, isEmpty);
        expect(find.byKey(const Key('autotype-hotkey-notice')), findsOneWidget);

        // Bare key without modifier is rejected.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.pumpAndSettle();
        expect(saves, isEmpty);
        expect(find.textContaining('modifier key'), findsOneWidget);

        // Ctrl+Alt+A saves.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(saves.length, 1);
        expect(saves.first.$1, isTrue);
        expect(
          saves.first.$2,
          const AutoTypeHotkeyView(
            modifiers: autoTypeModCtrl | autoTypeModAlt,
            key: 'a',
          ),
        );
        expect(find.text('Ctrl+Alt+A'), findsOneWidget);

        await tester.tap(find.byKey(const Key('autotype-always-confirm')));
        await tester.pumpAndSettle();
        expect(saves.last.$3, isFalse);
      },
    );

    testWidgets(
      'permissionRequired shows refresh and macOS accessibility deep-link; conflict & unsupported banners render',
      (tester) async {
        final host = await createHost(tester);
        var refreshed = false;
        api.autoTypeAccessibilityOpenCalls = 0;
        api.autoTypeAccessibilityOpenResult = true;

        await tester.pumpWidget(
          _wrap(
            AutofillSettings(
              host: host,
              onBusyChanged: (_) {},
              readAutoTypeSettings: () => const AutoTypeSettingsView(
                enabled: true,
                hotkey: AutoTypeHotkeyView(
                  modifiers: autoTypeModMeta,
                  key: 'a',
                ),
                alwaysConfirm: true,
                capability: AutoTypeCapabilityView.permissionRequired,
                hotkeyError: AutoTypeErrorView.hotkeyConflict,
              ),
              refreshAutoTypeCapability: () async {
                refreshed = true;
                return AutoTypeCapabilityView.permissionRequired;
              },
            ),
            platform: TargetPlatform.macOS,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('autotype-permission-notice')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('autotype-hotkey-error-notice')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('autotype-refresh-capability')));
        await tester.pumpAndSettle();
        expect(refreshed, isTrue);

        await tester.tap(find.byKey(const Key('autotype-open-accessibility')));
        await tester.pumpAndSettle();
        expect(api.autoTypeAccessibilityOpenCalls, 1);

        api.autoTypeAccessibilityOpenResult = false;
        await tester.tap(find.byKey(const Key('autotype-open-accessibility')));
        await tester.pumpAndSettle();
        expect(api.autoTypeAccessibilityOpenCalls, 2);
        expect(find.byType(KStatusToast), findsOneWidget);

        await tester.pumpWidget(
          _wrap(
            AutofillSettings(
              key: const ValueKey('linux-unsupported'),
              host: host,
              onBusyChanged: (_) {},
              readAutoTypeSettings: () => const AutoTypeSettingsView(
                enabled: false,
                alwaysConfirm: true,
                capability: AutoTypeCapabilityView.unsupported,
              ),
            ),
            platform: TargetPlatform.linux,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('autotype-unsupported-notice')),
          findsOneWidget,
        );
        expect(find.textContaining('Wayland'), findsOneWidget);
      },
    );
  });

  group('WorkspaceDraftAutoTypeSection', () {
    testWidgets(
      'toggle, chip insert, and association add/edit/remove emit updates',
      (tester) async {
        var latest = const DraftAutoTypeView(
          enabled: true,
          defaultSequence: '',
          associations: [],
        );
        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => WorkspaceDraftAutoTypeSection(
                draftId: 'd-1',
                autotype: latest,
                readOnly: false,
                onChanged: (next) => setState(() => latest = next),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('draft-autotype-enabled')));
        await tester.pumpAndSettle();
        expect(latest.enabled, isFalse);

        await tester.tap(
          find.byKey(const ValueKey('draft-autotype-chip-{USERNAME}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('draft-autotype-chip-{TAB}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('draft-autotype-chip-{PASSWORD}')),
        );
        await tester.pumpAndSettle();
        expect(latest.defaultSequence, '{USERNAME}{TAB}{PASSWORD}');

        await tester.tap(
          find.byKey(const Key('draft-autotype-add-association')),
        );
        await tester.pumpAndSettle();
        expect(latest.associations.length, 1);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('draft-autotype-assoc-window-0')),
            matching: find.byType(TextField),
          ),
          '*GitHub*',
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('draft-autotype-assoc-sequence-0')),
            matching: find.byType(TextField),
          ),
          '{TOTP}{ENTER}',
        );
        await tester.pumpAndSettle();

        expect(
          latest.associations.single,
          const DraftAutoTypeAssociationView(
            window: '*GitHub*',
            sequence: '{TOTP}{ENTER}',
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey('draft-autotype-assoc-remove-0')),
        );
        await tester.pumpAndSettle();
        expect(latest.associations, isEmpty);
        expect(
          find.byKey(const Key('draft-autotype-no-associations')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
