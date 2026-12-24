// material_ui needs Flutter 3.47, too new for many apps this supports.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models.dart';
import '../strings.dart';
import '../updater.dart';

typedef AppUpdateDialogBuilder =
    Widget Function(
      BuildContext context,
      AppUpdater updater,
      UpdateState state,
    );

final _open = Expando<bool>();

String _megabytes(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

/// Shows the update dialog and keeps it in step with [updater].
///
/// A mandatory update cannot be dismissed. Does nothing when a dialog for the
/// same updater is already open.
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdater updater, {
  AppUpdateStrings? strings,
  AppUpdateDialogBuilder? builder,
}) async {
  if (_open[updater] ?? false) return;
  _open[updater] = true;
  final navigator = Navigator.of(context, rootNavigator: true);
  var dismissed = false;
  ModalRoute<Object?>? route;
  // The release can be withdrawn while the dialog is open.
  void closeWhenGone() {
    final current = route;
    if (updater.value.status == UpdateStatus.upToDate &&
        current != null &&
        current.isActive) {
      navigator.removeRoute(current);
    }
  }

  updater.addListener(closeWhenGone);
  try {
    // A router replacing its pages (splash to home, login redirect) silently
    // removes the dialog with them, so bring it back until the user closes it.
    while (!dismissed && updater.value.hasUpdate) {
      final host = navigator.context;
      if (!host.mounted) break;
      await _show(
        host,
        dismissible: !updater.value.mandatory,
        builder: (context) {
          route = ModalRoute.of(context);
          return ValueListenableBuilder(
            valueListenable: updater,
            builder: (context, state, _) => PopScope(
              canPop: !state.mandatory,
              onPopInvokedWithResult: (didPop, _) => dismissed |= didPop,
              child:
                  builder?.call(context, updater, state) ??
                  AppUpdateDialog(updater: updater, strings: strings),
            ),
          );
        },
      );
      if (!dismissed) await WidgetsBinding.instance.endOfFrame;
    }
  } finally {
    updater.removeListener(closeWhenGone);
    _open[updater] = null;
  }
  if (!dismissed) return;
  updater.installWhenReady = false;
  if (updater.value.status != UpdateStatus.downloading) await updater.snooze();
}

/// Checks right away and reports the outcome: the dialog when there is an
/// update, a snack bar otherwise. Meant for a "Check for updates" button.
///
/// The snack bar needs a `ScaffoldMessenger`; without one use the result.
Future<UpdateState> checkForAppUpdate(
  BuildContext context,
  AppUpdater updater, {
  AppUpdateStrings? strings,
  AppUpdateDialogBuilder? builder,
}) async {
  final state = await updater.check();
  if (!context.mounted) return state;
  if (state.hasUpdate) {
    await showAppUpdateDialog(
      context,
      updater,
      strings: strings,
      builder: builder,
    );
    return state;
  }
  final texts = strings ?? AppUpdateStrings.of(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        state.status == UpdateStatus.failed
            ? '${texts.checkFailed} ${texts.error(state.error!.code)}'
            : texts.upToDate,
      ),
    ),
  );
  return state;
}

// Unlike showDialog this does not require MaterialLocalizations above it, which
// apps built on material_ui or cupertino do not have.
Future<void> _show(
  BuildContext context, {
  required bool dismissible,
  required WidgetBuilder builder,
}) {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: AppUpdateStrings.of(context).later,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 150),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) {
      Widget child = themes.wrap(SafeArea(child: Builder(builder: builder)));
      if (Localizations.of<MaterialLocalizations>(
            context,
            MaterialLocalizations,
          ) ==
          null) {
        child = Localizations.override(
          context: context,
          delegates: const [_FallbackLocalizations()],
          child: child,
        );
      }
      return child;
    },
  );
}

class _FallbackLocalizations
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackLocalizations();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      DefaultMaterialLocalizations.load(locale);

  @override
  bool shouldReload(_FallbackLocalizations old) => false;
}

/// The default dialog. It follows the app's theme.
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({super.key, required this.updater, this.strings});

  final AppUpdater updater;
  final AppUpdateStrings? strings;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: updater,
    builder: (context, state, _) {
      final texts = strings ?? AppUpdateStrings.of(context);
      return AlertDialog(
        icon: Icon(_icon(state)),
        title: Text(_title(state, texts)),
        scrollable: true,
        content: _Content(state: state, texts: texts),
        actions: _actions(context, state, texts),
      );
    },
  );

  IconData _icon(UpdateState state) => switch (state.status) {
    UpdateStatus.ready => Icons.check_circle_outline,
    UpdateStatus.permissionRequired => Icons.shield_outlined,
    UpdateStatus.failed => Icons.error_outline,
    _ => Icons.system_update_outlined,
  };

  String _title(UpdateState state, AppUpdateStrings texts) =>
      switch (state.status) {
        UpdateStatus.downloading => texts.downloading,
        UpdateStatus.ready => texts.ready,
        UpdateStatus.permissionRequired => texts.permission,
        UpdateStatus.installing => texts.installing,
        UpdateStatus.failed => texts.failed,
        _ => state.mandatory ? texts.required : texts.available,
      };

  List<Widget> _actions(
    BuildContext context,
    UpdateState state,
    AppUpdateStrings texts,
  ) {
    void close() => Navigator.of(context).pop();
    final direct = state.channel == UpdateChannel.direct;

    Widget? dismiss(String label) => state.mandatory
        ? null
        : TextButton(onPressed: close, child: Text(label));
    Widget primary(String label) =>
        FilledButton(onPressed: updater.update, child: Text(label));

    return switch (state.status) {
      UpdateStatus.downloading => [
        if (direct)
          TextButton(onPressed: updater.pause, child: Text(texts.pause)),
        ?dismiss(texts.hide),
      ],
      UpdateStatus.installing => [?dismiss(texts.hide)],
      UpdateStatus.checking => const <Widget>[],
      UpdateStatus.ready => [?dismiss(texts.later), primary(texts.install)],
      UpdateStatus.permissionRequired => [
        ?dismiss(texts.later),
        primary(texts.openSettings),
      ],
      UpdateStatus.paused => [?dismiss(texts.later), primary(texts.resume)],
      UpdateStatus.failed => [
        ?dismiss(texts.later),
        TextButton(
          onPressed: updater.openStorePage,
          child: Text(direct ? texts.openBrowser : texts.openStore),
        ),
        if (state.error?.code != UpdateErrorCode.incompatible)
          primary(texts.retry),
      ],
      _ => [?dismiss(texts.later), primary(texts.update)],
    };
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.state, required this.texts});

  final UpdateState state;
  final AppUpdateStrings texts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final release = state.release;
    final notes = release?.notes;
    final size = release?.size;
    final showsProgress =
        state.status == UpdateStatus.downloading ||
        state.status == UpdateStatus.paused;
    final showsNotes = switch (state.status) {
      UpdateStatus.available ||
      UpdateStatus.paused ||
      UpdateStatus.ready => notes != null,
      _ => false,
    };

    final body = switch (state.status) {
      UpdateStatus.downloading =>
        state.mandatory ? null : texts.downloadingBody,
      UpdateStatus.paused => texts.pausedBody,
      UpdateStatus.ready => texts.readyBody,
      UpdateStatus.permissionRequired => texts.permissionBody,
      UpdateStatus.installing => texts.installingBody,
      UpdateStatus.failed => texts.error(
        state.error?.code ?? UpdateErrorCode.unknown,
      ),
      _ => state.mandatory ? texts.requiredBody : texts.availableBody,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (release != null) ...[
          Text(
            [
              if (state.installed != null)
                '${state.installed!.name} → ${release.version.name}'
              else
                release.version.name,
              if (size != null) _megabytes(size),
            ].join('  ·  '),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 12),
        ],
        if (body != null) Text(body),
        if (showsProgress) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: state.status == UpdateStatus.paused
                ? state.progress ?? 0
                : state.progress,
          ),
          const SizedBox(height: 8),
          Text(
            state.total > 0
                ? '${_megabytes(state.received)} / ${_megabytes(state.total)}'
                : _megabytes(state.received),
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (showsNotes) ...[
          const SizedBox(height: 16),
          Text(texts.whatsNew, style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(notes!),
        ],
      ],
    );
  }
}
