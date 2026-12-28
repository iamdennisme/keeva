import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_draft.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/totp_preview_card.dart';

String totpSetupErrorText(
  TotpSetupErrorView error, [
  TotpSetupSourceView? source,
  TargetPlatform? platform,
  AppLocalizations? l10n,
]) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    TotpSetupErrorView.multipleQrCodes => l.webTotpErrorMultipleQrCodes,
    TotpSetupErrorView.noQrFound => l.webTotpErrorNoQrFound,
    TotpSetupErrorView.notOtpAuth => l.webTotpErrorNotOtpAuth,
    TotpSetupErrorView.unsupportedHotp => l.totpSetupErrorUnsupportedHotp,
    TotpSetupErrorView.fileReadFailed ||
    TotpSetupErrorView.invalidImage => switch (source) {
      TotpSetupSourceView.clipboardImage => l.totpSetupErrorReadClipboard,
      TotpSetupSourceView.screenCapture => l.totpSetupErrorReadScreen,
      TotpSetupSourceView.cameraImage => l.totpSetupErrorReadCamera,
      TotpSetupSourceView.photoImage => l.totpSetupErrorReadPhoto,
      _ => l.totpSetupErrorReadFile,
    },
    TotpSetupErrorView.unsupportedFormat => l.totpSetupErrorFormat,
    TotpSetupErrorView.tooLarge => l.webTotpErrorTooLarge,
    TotpSetupErrorView.clipboardEmpty => l.totpSetupErrorClipboardEmpty,
    TotpSetupErrorView.screenUnavailable =>
      source == TotpSetupSourceView.cameraImage
          ? l.totpSetupErrorNoCamera
          : l.totpSetupErrorNoDisplay,
    TotpSetupErrorView.unsupportedPlatform =>
      l.totpSetupErrorUnsupportedPlatform,
    TotpSetupErrorView.invalidConfig ||
    TotpSetupErrorView.unrecognizedTotp => l.webTotpErrorInvalidConfig,
    TotpSetupErrorView.screenPermissionDenied =>
      source == TotpSetupSourceView.cameraImage
          ? l.totpSetupErrorCameraPermission
          : (platform ?? defaultTargetPlatform) == TargetPlatform.windows
          ? l.totpSetupErrorWindowsScreen
          : (platform ?? defaultTargetPlatform) == TargetPlatform.linux
          ? l.totpSetupErrorLinuxScreen
          : l.totpSetupErrorMacScreen,
    TotpSetupErrorView.readOnly => l.totpSetupErrorReadOnly,
    TotpSetupErrorView.saveBlocked => l.commonSaveBlockedReload,
    TotpSetupErrorView.busy => l.draftIssueBusy,
    TotpSetupErrorView.staleSession ||
    TotpSetupErrorView.staleRevision ||
    TotpSetupErrorView.noDraft => l.totpSetupErrorDraftExpired,
  };
}

bool isPersistentTotpSetupError(TotpSetupErrorView error) => switch (error) {
  TotpSetupErrorView.screenPermissionDenied ||
  TotpSetupErrorView.readOnly ||
  TotpSetupErrorView.saveBlocked ||
  TotpSetupErrorView.staleSession ||
  TotpSetupErrorView.staleRevision ||
  TotpSetupErrorView.noDraft => true,
  _ => false,
};

class TotpSetupFocus {
  final input = FocusNode();
  final image = FocusNode();
  final paste = FocusNode();
  final screen = FocusNode();
  final camera = FocusNode();
  final album = FocusNode();
  final manual = FocusNode();
  final confirm = FocusNode();

  void dispose() {
    for (final node in [
      input,
      image,
      paste,
      screen,
      camera,
      album,
      manual,
      confirm,
    ]) {
      node.dispose();
    }
  }
}

class TotpSetupDropzone extends StatelessWidget {
  const TotpSetupDropzone({
    super.key,
    required this.canRead,
    required this.focusNode,
    required this.onPickImage,
  });

  final bool canRead;
  final FocusNode focusNode;
  final VoidCallback onPickImage;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final body = Padding(
      padding: const EdgeInsets.all(KSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.sm,
        children: [
          GlyphIcon(Glyph.paperclip, color: ui.colors.onSurfaceVariant),
          Text(l.totpSetupDropHint, style: ui.style(ui.type.body)),
          Text(
            l.totpSetupSupportedFormats,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
    return DecoratedBox(
      key: const Key('workspace-totp-dropzone'),
      decoration: kCornerDecoration(
        color: ui.colors.container,
        side: BorderSide(color: ui.colors.outline),
        borderRadius: BorderRadius.circular(KRadius.control),
      ),
      child: canRead
          ? KListAction(
              label: l.totpSetupDropA11y,
              focusNode: focusNode,
              onPressed: onPickImage,
              child: body,
            )
          : Semantics(
              button: true,
              enabled: false,
              label: l.totpSetupDropA11y,
              child: ExcludeSemantics(child: body),
            ),
    );
  }
}

class TotpSetupSources extends StatelessWidget {
  const TotpSetupSources({
    super.key,
    required this.desktop,
    required this.canRead,
    required this.imageFocus,
    required this.pasteFocus,
    required this.screenFocus,
    required this.cameraFocus,
    required this.albumFocus,
    required this.manualFocus,
    required this.onPickImage,
    required this.onPasteImage,
    required this.onScanScreen,
    required this.onCaptureCamera,
    required this.onPickPhoto,
    required this.onEnterManual,
  });

  final bool desktop, canRead;
  final FocusNode imageFocus,
      pasteFocus,
      screenFocus,
      cameraFocus,
      albumFocus,
      manualFocus;
  final VoidCallback onPickImage,
      onPasteImage,
      onScanScreen,
      onCaptureCamera,
      onPickPhoto,
      onEnterManual;

  Widget _mobileSources(BuildContext context, AppLocalizations l) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final mutedColor = canRead ? c.onSurfaceVariant : ui.disabled;
    final trailing = GlyphIcon(
      Glyph.chevronRight,
      size: KIconSize.sm,
      color: mutedColor,
    );
    return KSheetGroup(
      children: [
        KMenuRow(
          key: const Key('workspace-totp-mobile-scan'),
          focusNode: cameraFocus,
          label: l.totpSetupScanQr,
          leading: GlyphIcon(
            Glyph.qrScan,
            color: canRead ? c.primary : ui.disabled,
          ),
          status: trailing,
          minHeight: KControlShared.sheetOptionHeight,
          closeOnPressed: false,
          onPressed: canRead ? onCaptureCamera : null,
        ),
        KMenuRow(
          key: const Key('workspace-totp-mobile-album'),
          focusNode: albumFocus,
          label: l.totpSetupPickAlbum,
          leading: GlyphIcon(Glyph.photo, color: mutedColor),
          status: trailing,
          minHeight: KControlShared.sheetOptionHeight,
          closeOnPressed: false,
          onPressed: canRead ? onPickPhoto : null,
        ),
        KMenuRow(
          key: const Key('workspace-totp-paste'),
          focusNode: pasteFocus,
          label: l.totpSetupReadClipboard,
          leading: GlyphIcon(Glyph.clipboard, color: mutedColor),
          status: trailing,
          minHeight: KControlShared.sheetOptionHeight,
          closeOnPressed: false,
          onPressed: canRead ? onPasteImage : null,
        ),
        KMenuRow(
          key: const Key('workspace-totp-manual'),
          focusNode: manualFocus,
          label: l.totpSetupManualInput,
          leading: GlyphIcon(Glyph.key, color: mutedColor),
          status: trailing,
          minHeight: KControlShared.sheetOptionHeight,
          closeOnPressed: false,
          onPressed: canRead ? onEnterManual : null,
        ),
      ],
    );
  }

  Widget _desktopSources(BuildContext context, AppLocalizations l) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.md,
    children: [
      TotpSetupDropzone(
        canRead: canRead,
        focusNode: imageFocus,
        onPickImage: onPickImage,
      ),
      Wrap(
        spacing: KSpace.sm,
        runSpacing: KSpace.sm,
        alignment: WrapAlignment.spaceBetween,
        children: [
          KButton(
            Theme.of(context).platform == TargetPlatform.macOS
                ? l.totpSetupReadClipboardMac
                : l.totpSetupReadClipboardOther,
            key: const Key('workspace-totp-paste'),
            focusNode: pasteFocus,
            glyph: Glyph.clipboard,
            capsule: true,
            kind: KButtonKind.secondary,
            layout: KButtonLayout.compact,
            onPressed: canRead ? onPasteImage : null,
          ),
          KButton(
            l.totpSetupScanScreen,
            key: const Key('workspace-totp-screen'),
            focusNode: screenFocus,
            glyph: Glyph.qrScan,
            capsule: true,
            kind: KButtonKind.secondary,
            layout: KButtonLayout.compact,
            onPressed: canRead ? onScanScreen : null,
          ),
          KButton(
            l.totpSetupManualInput,
            key: const Key('workspace-totp-manual'),
            focusNode: manualFocus,
            glyph: Glyph.key,
            capsule: true,
            kind: KButtonKind.secondary,
            layout: KButtonLayout.compact,
            onPressed: canRead ? onEnterManual : null,
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => desktop
      ? _desktopSources(context, context.l10n)
      : _mobileSources(context, context.l10n);
}

class TotpSetupPersistentMessage extends StatelessWidget {
  const TotpSetupPersistentMessage({
    super.key,
    required this.error,
    this.source,
  });

  final TotpSetupErrorView error;
  final TotpSetupSourceView? source;

  @override
  Widget build(BuildContext context) {
    final permission = error == TotpSetupErrorView.screenPermissionDenied;
    return KNotice(
      key: Key(
        permission ? 'workspace-totp-permission' : 'workspace-totp-guard',
      ),
      tone: permission ? KNoticeTone.warning : KNoticeTone.error,
      body: totpSetupErrorText(
        error,
        source,
        Theme.of(context).platform,
        context.l10n,
      ),
    );
  }
}

class TotpSetupPanel extends StatelessWidget {
  const TotpSetupPanel({
    super.key,
    required this.hasTotp,
    required this.desktop,
    required this.busy,
    required this.manual,
    this.revealManual = false,
    required this.canRead,
    required this.preview,
    required this.countdown,
    required this.persistentError,
    required this.lastSource,
    required this.inputError,
    this.inlineError,
    required this.inputController,
    required this.inputFocus,
    required this.confirmFocus,
    required this.sources,
    required this.onClose,
    required this.onPasteShortcut,
    required this.onReselect,
    required this.onConfirm,
    required this.onPreviewManual,
    required this.onManualInputChanged,
    this.onToggleRevealManual,
    required this.onCancelRead,
  });

  final bool hasTotp, desktop, busy, manual, revealManual, canRead;
  final TotpPreviewView? preview;
  final TotpCountdownController countdown;
  final TotpSetupErrorView? persistentError;
  final TotpSetupSourceView? lastSource;
  final String? inputError;
  final String? inlineError;
  final TextEditingController inputController;
  final FocusNode inputFocus, confirmFocus;
  final Widget sources;
  final VoidCallback onClose,
      onPasteShortcut,
      onReselect,
      onConfirm,
      onPreviewManual,
      onManualInputChanged,
      onCancelRead;
  final VoidCallback? onToggleRevealManual;

  bool get _canReselect =>
      preview != null ||
      persistentError == TotpSetupErrorView.screenPermissionDenied ||
      manual;

  Widget _buildPreview(TotpPreviewView active) => ValueListenableBuilder<int>(
    valueListenable: countdown,
    builder: (_, _, _) => TotpPreviewCard(
      keyPrefix: 'workspace-totp',
      issuer: active.issuer,
      account: active.account,
      digits: active.digits,
      period: active.period,
      code: active.code,
      remainingMs: countdown.remainingMs,
    ),
  );

  Widget? _buildFooter(AppLocalizations l, bool compact) {
    final active = preview;
    if (active == null && !manual) {
      return null;
    }
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: KSpace.sm,
      runSpacing: KSpace.sm,
      children: [
        if (!compact || active != null)
          KButton(l.commonCancel, capsule: true, onPressed: onClose),
        if (active != null)
          KButton(
            active.replacesExisting ? l.draftChangeTemplateAction : l.commonAdd,
            key: const Key('workspace-totp-confirm'),
            focusNode: confirmFocus,
            kind: KButtonKind.primary,
            capsule: true,
            onPressed: busy ? null : onConfirm,
          )
        else if (manual)
          KButton(
            l.totpSetupPreview,
            key: const Key('workspace-totp-manual-preview'),
            kind: KButtonKind.primary,
            capsule: true,
            onPressed: busy || inputController.text.trim().isEmpty
                ? null
                : onPreviewManual,
          ),
      ],
    );
  }

  Widget _buildBody(AppLocalizations l, KUi ui, bool compact) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.md,
    children: [
      if (preview case final active?) ...[
        _buildPreview(active),
        if (active.replacesExisting)
          Text(
            l.totpSetupOverwriteNotice,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
      ] else if (manual)
        KField(
          label: l.totpSetupManualLabel,
          hint: l.totpSetupManualHint,
          fieldKey: const Key('workspace-draft-prompt-input'),
          controller: inputController,
          focusNode: inputFocus,
          reserveValidationSpace: false,
          sensitive: true,
          obscure: !revealManual,
          trailing: onToggleRevealManual == null
              ? null
              : KIconAction(
                  key: const Key('workspace-totp-manual-reveal'),
                  label: revealManual
                      ? l.totpSetupHideSecret
                      : l.totpSetupShowSecret,
                  glyph: revealManual ? Glyph.eyeOff : Glyph.eye,
                  style: KIconActionStyle.round,
                  onPressed: busy ? null : onToggleRevealManual,
                ),
          error: inputError,
          enabled: !busy,
          onChanged: (_) => onManualInputChanged(),
          onSubmitted: (_) => onPreviewManual(),
        )
      else
        sources,
      if (busy) ...[
        Semantics(
          liveRegion: true,
          child: Row(
            spacing: KSpace.sm,
            children: [
              const KSpinner(key: Key('workspace-totp-reading-spinner')),
              Expanded(
                child: Text(switch (lastSource) {
                  TotpSetupSourceView.clipboardImage =>
                    l.totpSetupReadingClipboard,
                  TotpSetupSourceView.screenCapture =>
                    l.totpSetupScanningScreen,
                  TotpSetupSourceView.cameraImage => l.totpSetupScanningQr,
                  _ => l.totpSetupReadingImage,
                }, style: ui.style(ui.type.body)),
              ),
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: KButton(
            l.totpSetupCancelScan,
            key: const Key('workspace-totp-cancel-read'),
            onPressed: onCancelRead,
          ),
        ),
      ],
      if (persistentError case final error?)
        TotpSetupPersistentMessage(error: error, source: lastSource)
      else if (inlineError case final message?)
        KNotice(
          key: const Key('workspace-totp-inline-error'),
          tone: KNoticeTone.error,
          body: message,
        ),
      if (!compact && _canReselect)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: KButton(
            l.totpSetupReselect,
            key: const Key('workspace-totp-reselect'),
            kind: KButtonKind.quiet,
            onPressed: busy ? null : onReselect,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): busy
            ? onCancelRead
            : onClose,
        if (desktop && !manual) ...{
          const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
              onPasteShortcut,
          const SingleActivator(LogicalKeyboardKey.keyV, control: true):
              onPasteShortcut,
        },
      },
      child: KDialogShell(
        compact: compact,
        title: hasTotp ? l.totpSetupReplaceTitle : l.totpSetupTitle,
        leading: compact && _canReselect
            ? KIconAction(
                key: const Key('workspace-totp-reselect'),
                label: l.totpSetupReselect,
                glyph: Glyph.back,
                style: KIconActionStyle.frostedClose,
                onPressed: busy ? null : onReselect,
              )
            : null,
        closeKey: const Key('workspace-totp-close'),
        onClose: onClose,
        focusClose: true,
        bodyPadding: compact
            ? const EdgeInsets.fromLTRB(
                KSpace.lg,
                KSpace.md,
                KSpace.lg,
                KSpace.lg,
              )
            : null,
        footer: _buildFooter(l, compact),
        child: _buildBody(l, ui, compact),
      ),
    );
  }
}
