import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/pages/autotype_picker.dart';
import 'package:keeva/pages/draft_editor_controller.dart';
import 'package:keeva/pages/workspace_draft_fields.dart';
import 'package:keeva/pages/workspace_draft_layout.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/draft_fixture.dart';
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
  String? rememberPattern,
}) => AutoTypeView(
  sessionId: sessionId,
  targetTitle: 'Sign in - Example Cloud',
  targetApp: 'ExampleBrowser',
  phase: phase,
  canPerform: canPerform,
  rememberPattern: rememberPattern,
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
  late WorkspaceDraftFixture api;
  const platform = PlatformChannel();

  setUpAll(() {
    api = WorkspaceDraftFixture();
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
        expect(find.text('Auto match'), findsOneWidget);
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
      final confirmed = <(String, String, bool)>[];
      var closed = false;
      var completed = false;
      AutoTypeView? current = _sampleView();

      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: current,
            host: host,
            readView: ({String? search}) => current,
            confirm:
                ({
                  required sessionId,
                  required entryId,
                  required rememberWindow,
                }) async {
                  confirmed.add((sessionId, entryId, rememberWindow));
                  current = _sampleView(
                    phase: const AutoTypePhaseView.completed(),
                  );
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

      expect(confirmed, [('session-1', 'e-2', false)]);
      expect(completed, isTrue);
      expect(closed, isTrue);
    });

    testWidgets(
      'remember window toggle hides for association and passes flag for title/manual',
      (tester) async {
        final host = await createHost(tester);
        final confirmed = <(String, String, bool)>[];
        AutoTypeView? current = _sampleView(rememberPattern: '*ExampleApp*');

        await tester.pumpWidget(
          _wrap(
            AutoTypeDialog(
              initial: current,
              host: host,
              readView: ({String? search}) => current,
              confirm:
                  ({
                    required sessionId,
                    required entryId,
                    required rememberWindow,
                  }) async {
                    confirmed.add((sessionId, entryId, rememberWindow));
                    current = _sampleView(
                      phase: const AutoTypePhaseView.completed(),
                      rememberPattern: '*ExampleApp*',
                    );
                  },
              onClose: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First candidate (e-1) is an Association match -> toggle hidden.
        expect(find.byKey(const Key('autotype-remember-window')), findsNothing);

        // Select Title/Auto match candidate (e-2) -> toggle shown.
        await tester.tap(find.byKey(const Key('autotype-candidate-e-2')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('autotype-remember-window')),
          findsOneWidget,
        );
        expect(find.textContaining('*ExampleApp*'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('autotype-remember-window')),
        );
        await tester.tap(find.byKey(const Key('autotype-remember-window')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('autotype-confirm')));
        await tester.tap(find.byKey(const Key('autotype-confirm')));
        await tester.pumpAndSettle();

        expect(confirmed, [('session-1', 'e-2', true)]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('confirm shows inline error when AutoTypeErrorView is thrown', (
      tester,
    ) async {
      final host = await createHost(tester);
      await tester.pumpWidget(
        _wrap(
          AutoTypeDialog(
            initial: _sampleView(),
            host: host,
            confirm:
                ({
                  required sessionId,
                  required entryId,
                  required rememberWindow,
                }) async {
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
      expect(find.textContaining('"-"'), findsOneWidget);
      expect(find.textContaining('"+"'), findsOneWidget);
      api.autoTypeAccessibilityOpenCalls = 0;
      api.autoTypeAccessibilityOpenResult = true;
      await tester.tap(
        find.byKey(const Key('autotype-error-open-accessibility')),
      );
      await tester.pumpAndSettle();
      expect(api.autoTypeAccessibilityOpenCalls, 1);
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
        expect(find.byKey(const Key('autotype-hotkey-row')), findsOneWidget);
        expect(find.byKey(const Key('autotype-hotkey-notice')), findsOneWidget);
        expect(find.byKey(const Key('autotype-always-confirm')), findsNothing);

        // Bare key without modifier is rejected.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.pumpAndSettle();
        expect(saves, isEmpty);
        expect(find.textContaining('modifier key'), findsOneWidget);

        // Ctrl+Alt+A saves and reveals child settings.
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
        expect(
          find.byKey(const Key('autotype-always-confirm')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('autotype-always-confirm')));
        await tester.pumpAndSettle();
        expect(saves.last.$3, isFalse);

        // Disabling Auto-Type hides hotkey and confirmation rows while keeping the hotkey.
        await tester.tap(find.byKey(const Key('autotype-enabled')));
        await tester.pumpAndSettle();
        expect(saves.last.$1, isFalse);
        expect(
          saves.last.$2,
          const AutoTypeHotkeyView(
            modifiers: autoTypeModCtrl | autoTypeModAlt,
            key: 'a',
          ),
        );
        expect(find.byKey(const Key('autotype-hotkey-row')), findsNothing);
        expect(find.byKey(const Key('autotype-always-confirm')), findsNothing);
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
        expect(find.textContaining('"-"'), findsOneWidget);
        expect(find.textContaining('"+"'), findsOneWidget);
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

    testWidgets(
      'app resume refreshes capability automatically and updates permission banner',
      (tester) async {
        final host = await createHost(tester);
        var capability = AutoTypeCapabilityView.permissionRequired;
        var refreshCalls = 0;

        await tester.pumpWidget(
          _wrap(
            AutofillSettings(
              host: host,
              onBusyChanged: (_) {},
              readAutoTypeSettings: () => AutoTypeSettingsView(
                enabled: false,
                alwaysConfirm: true,
                capability: capability,
              ),
              refreshAutoTypeCapability: () async {
                refreshCalls++;
                capability = AutoTypeCapabilityView.ready;
                return capability;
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
        expect(refreshCalls, 0);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(refreshCalls, 1);
        expect(
          find.byKey(const Key('autotype-permission-notice')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'hotkey recording works via HardwareKeyboard without row focus and Escape cancels',
      (tester) async {
        final host = await createHost(tester);
        final saves = <(bool, AutoTypeHotkeyView?, bool)>[];
        var state = const AutoTypeSettingsView(
          enabled: false,
          alwaysConfirm: true,
          capability: AutoTypeCapabilityView.ready,
        );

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
            platform: TargetPlatform.macOS,
          ),
        );
        await tester.pumpAndSettle();

        // Disabled state hides hotkey and confirmation rows until enabled/recording.
        expect(find.byKey(const Key('autotype-hotkey-row')), findsNothing);
        expect(find.byKey(const Key('autotype-always-confirm')), findsNothing);

        // Enabling without a hotkey starts recording and reveals the hotkey row.
        await tester.tap(find.byKey(const Key('autotype-enabled')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('autotype-hotkey-row')), findsOneWidget);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(saves, isEmpty);
        expect(find.byKey(const Key('autotype-hotkey-row')), findsNothing);

        await tester.tap(find.byKey(const Key('autotype-enabled')));
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(saves.length, 1);
        expect(saves.first.$1, isTrue);
        expect(
          saves.first.$2,
          const AutoTypeHotkeyView(
            modifiers: autoTypeModCtrl | autoTypeModAlt,
            key: 'k',
          ),
        );
        expect(find.text('⌃⌥K'), findsOneWidget);
      },
    );
  });

  group('WorkspaceDraftAutoTypeSection', () {
    testWidgets(
      'starts collapsed when uncustomized, expands on toggle, and emits updates',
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

        expect(find.byKey(const Key('draft-autotype-toggle')), findsOneWidget);
        expect(find.byKey(const Key('draft-autotype-enabled')), findsNothing);

        await tester.tap(find.byKey(const Key('draft-autotype-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('draft-autotype-enabled')), findsOneWidget);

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

    testWidgets('starts expanded when already customized', (tester) async {
      await tester.pumpWidget(
        _wrap(
          WorkspaceDraftAutoTypeSection(
            draftId: 'd-2',
            autotype: const DraftAutoTypeView(
              enabled: true,
              defaultSequence: '{PASSWORD}{ENTER}',
              associations: [],
            ),
            readOnly: false,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('draft-autotype-enabled')), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'WorkspaceDraftShell shows Fill policy on Android without Auto-Type controls and full section on macOS',
      (tester) async {
        final callbacks = DraftFieldCallbacks(
          onApply: (_) => true,
          onLocalInput: (_, _) {},
          nextEditGroup: () => BigInt.one,
          onToggleReveal: (_) {},
          onRemove: (_) {},
        );

        for (final (platform, isDesktop) in [
          (TargetPlatform.android, false),
          (TargetPlatform.macOS, true),
        ]) {
          final focus = DraftEditorFocus();
          final controller = DraftEditorController(
            session: 's-1',
            initialDraft: draftModel(
              fields: [
                draftField('Title', 'Example'),
                draftField('UserName', 'alice'),
              ],
            ),
          );
          addTearDown(controller.dispose);
          addTearDown(focus.dispose);

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: kTestLocalizationsDelegates,
              supportedLocales: kTestSupportedLocales,
              locale: kTestLocaleEn,
              theme: keevaTheme(
                brightness: Brightness.light,
                platform: platform,
              ),
              builder: (context, inner) => KFocusVisibility(child: inner!),
              home: Scaffold(
                body: WorkspaceDraftShell(
                  session: 's-1',
                  controller: controller,
                  focus: focus,
                  compact: platform == TargetPlatform.android,
                  single: true,
                  saveBlock: null,
                  prompt: null,
                  fieldCallbacks: callbacks,
                  onClosePrompt: () {},
                  onCancel: () {},
                  onSave: () {},
                  onDiscard: () {},
                  onReloadLatest: () {},
                  onApply: (_) => true,
                  onSelectGroup: (_, _) {},
                  onSelectTemplate: (_) {},
                  onOpenCustomField: () {},
                  onCloseCustomField: () {},
                  onSubmitCustomField: (_, _) => null,
                  onAddStandardField: (_) {},
                  onRestoreField: (_) {},
                  onPickTags: () {},
                  onSetupTotp: () {},
                  onPickAttachment: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('workspace-draft-autotype')),
            findsOneWidget,
          );
          final toggle = find.byKey(const Key('draft-autotype-toggle'));
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          final picker = find.byKey(const Key('draft-fill-policy-picker'));
          expect(picker, findsOneWidget);
          await tester.ensureVisible(picker);
          await tester.pumpAndSettle();
          await tester.tap(picker);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('draft-fill-policy-custom')));
          await tester.pumpAndSettle();
          if (isDesktop) {
            expect(
              find.byKey(const Key('draft-autotype-enabled')),
              findsOneWidget,
            );
          } else {
            expect(
              find.byKey(const Key('draft-autotype-enabled')),
              findsNothing,
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'WorkspaceDraftShell exposes both template and user custom fields as {S:...} chips',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final callbacks = DraftFieldCallbacks(
          onApply: (_) => true,
          onLocalInput: (_, _) {},
          nextEditGroup: () => BigInt.one,
          onToggleReveal: (_) {},
          onRemove: (_) {},
        );
        final initial = draftModel(
          fields: [
            draftField('Title', 'Bank'),
            draftField('UserName', 'alice'),
            draftField(
              'CardNumber',
              '4111',
              role: FieldRoleView.custom,
              fixed: true,
            ),
            draftField(
              'CorpId',
              '1001',
              role: FieldRoleView.custom,
              fixed: false,
            ),
          ],
        );
        api.current = initial;
        addTearDown(() => api.current = null);
        final focus = DraftEditorFocus();
        final controller = DraftEditorController(
          session: 's-1',
          initialDraft: initial,
        );
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: kTestLocalizationsDelegates,
            supportedLocales: kTestSupportedLocales,
            locale: kTestLocaleEn,
            theme: keevaTheme(
              brightness: Brightness.light,
              platform: TargetPlatform.macOS,
            ),
            builder: (context, inner) => KFocusVisibility(child: inner!),
            home: Scaffold(
              body: WorkspaceDraftShell(
                session: 's-1',
                controller: controller,
                focus: focus,
                compact: false,
                single: true,
                saveBlock: null,
                prompt: null,
                fieldCallbacks: callbacks,
                onClosePrompt: () {},
                onCancel: () {},
                onSave: () {},
                onDiscard: () {},
                onReloadLatest: () {},
                onApply: (_) => true,
                onSelectGroup: (_, _) {},
                onSelectTemplate: (_) {},
                onOpenCustomField: () {},
                onCloseCustomField: () {},
                onSubmitCustomField: (_, _) => null,
                onAddStandardField: (_) {},
                onRestoreField: (_) {},
                onPickTags: () {},
                onSetupTotp: () {},
                onPickAttachment: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggle = find.byKey(const Key('draft-autotype-toggle'));
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        final picker = find.byKey(const Key('draft-fill-policy-picker'));
        await tester.ensureVisible(picker);
        await tester.pumpAndSettle();
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('draft-fill-policy-custom')));
        await tester.pumpAndSettle();

        final templateChip = find.byKey(
          const Key('draft-autotype-chip-S:CardNumber'),
        );
        final userChip = find.byKey(const Key('draft-autotype-chip-S:CorpId'));
        expect(templateChip, findsOneWidget);
        expect(userChip, findsOneWidget);
        expect(
          find.byKey(const Key('draft-autotype-chip-S:UserName')),
          findsNothing,
        );

        await tester.ensureVisible(templateChip);
        await tester.pumpAndSettle();
        await tester.tap(templateChip);
        await tester.pumpAndSettle();
        expect(controller.draft.autotype.defaultSequence, '{S:CardNumber}');

        await tester.ensureVisible(userChip);
        await tester.pumpAndSettle();
        await tester.tap(userChip);
        await tester.pumpAndSettle();
        expect(
          controller.draft.autotype.defaultSequence,
          '{S:CardNumber}{S:CorpId}',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
