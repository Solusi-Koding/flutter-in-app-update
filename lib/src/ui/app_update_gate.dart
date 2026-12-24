import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models.dart';
import '../strings.dart';
import '../updater.dart';
import 'app_update_dialog.dart';

/// Checks for updates on launch and on every return to the app, and prompts
/// when there is one.
///
/// Works around a page or, for routers, inside `MaterialApp.builder`:
///
/// ```dart
/// MaterialApp.router(
///   routerConfig: router,
///   builder: (context, child) =>
///       AppUpdateGate(updater: updater, child: child!),
/// )
/// ```
class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({
    super.key,
    required this.updater,
    required this.child,
    this.enabled = true,
    this.strings,
    this.dialogBuilder,
  });

  final AppUpdater updater;
  final Widget child;

  /// Set to false to hold prompts back, for example during checkout.
  final bool enabled;
  final AppUpdateStrings? strings;

  /// Replaces the built-in dialog. The builder runs again on every change.
  final AppUpdateDialogBuilder? dialogBuilder;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> {
  late final AppLifecycleListener _lifecycle;
  late UpdateStatus _lastStatus = widget.updater.value.status;
  bool _prompting = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _run);
    widget.updater.addListener(_onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void didUpdateWidget(AppUpdateGate old) {
    super.didUpdateWidget(old);
    if (old.updater != widget.updater) {
      old.updater.removeListener(_onChange);
      widget.updater.addListener(_onChange);
      _lastStatus = widget.updater.value.status;
    }
    if (old.updater != widget.updater || (!old.enabled && widget.enabled)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.updater.removeListener(_onChange);
    super.dispose();
  }

  // A download that was hidden just finished.
  void _onChange() {
    final status = widget.updater.value.status;
    final finished =
        _lastStatus == UpdateStatus.downloading && status == UpdateStatus.ready;
    _lastStatus = status;
    if (finished) scheduleMicrotask(_prompt);
  }

  Future<void> _run() async {
    if (!mounted || !widget.enabled) return;
    await widget.updater.check(force: false);
    if (!mounted || !await widget.updater.shouldPrompt()) return;
    await _prompt();
  }

  Future<void> _prompt() async {
    if (_prompting || !mounted || !widget.enabled) return;
    _prompting = true;
    try {
      final updater = widget.updater;
      // Play brings its own consent screen, a second dialog would only annoy.
      if (updater.value.channel == UpdateChannel.play &&
          updater.value.status == UpdateStatus.available) {
        await updater.update();
        if (!updater.value.mandatory) return;
      }
      if (!mounted || !updater.value.hasUpdate) return;
      var navigator = _navigator();
      // Routers that resolve their first route asynchronously have none yet.
      for (var i = 0; navigator == null && i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (!mounted) return;
        navigator = _navigator();
      }
      if (navigator == null) return;
      await showAppUpdateDialog(
        navigator.context,
        updater,
        strings: widget.strings,
        builder: widget.dialogBuilder,
      );
    } finally {
      _prompting = false;
    }
  }

  // Inside MaterialApp.builder the navigator sits below this widget.
  NavigatorState? _navigator() {
    final above = Navigator.maybeOf(context, rootNavigator: true);
    if (above != null) return above;
    NavigatorState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is NavigatorState) {
        found = element.state as NavigatorState;
      } else {
        element.visitChildElements(visit);
      }
    }

    context.visitChildElements(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
