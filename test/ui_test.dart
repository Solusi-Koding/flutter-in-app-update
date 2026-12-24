// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_update_all/in_app_update_all.dart';

import 'fakes.dart';

void main() {
  late AppRelease release;

  AppUpdater create() {
    final updater = _StaticUpdater(() => release);
    addTearDown(updater.dispose);
    return updater;
  }

  setUp(() {
    release = AppRelease(
      version: AppVersion.tryParse('2.0.0')!,
      notes: 'Faster',
    );
  });

  testWidgets('prompts from MaterialApp.builder and Later snoozes', (
    tester,
  ) async {
    final updater = create();
    Widget app() => MaterialApp(
      builder: (context, child) =>
          AppUpdateGate(updater: updater, child: child!),
      home: const Scaffold(body: Text('home')),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Faster'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(await updater.shouldPrompt(), isFalse);
  });

  testWidgets('a mandatory prompt survives back and barrier taps', (
    tester,
  ) async {
    release = AppRelease(version: release.version, mandatory: true);
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(updater: create(), child: const Text('x')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Later'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Update required'), findsOneWidget);
  });

  testWidgets('closes when the release is withdrawn', (tester) async {
    release = AppRelease(version: release.version, mandatory: true);
    final updater = create();
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(updater: updater, child: const Text('home')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    release = AppRelease(version: AppVersion.tryParse('1.0.0')!);
    await updater.check();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('home'), findsOneWidget);

    // A later release must be able to open it again.
    release = AppRelease(version: AppVersion.tryParse('3.0.0')!);
    await updater.check();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('comes back when the app replaces its routes', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        builder: (context, child) =>
            AppUpdateGate(updater: create(), child: child!),
        home: const Text('splash'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    key.currentState!.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Text('home')),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('waits for a router that builds its navigator late', (
    tester,
  ) async {
    final delegate = _LateRouterDelegate();
    addTearDown(delegate.dispose);
    final updater = create();
    await tester.pumpWidget(
      MaterialApp.router(
        routerDelegate: delegate,
        builder: (context, child) =>
            AppUpdateGate(updater: updater, child: child!),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AlertDialog), findsNothing);

    delegate.showPages();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('works without any Material ancestor, in any locale', (
    tester,
  ) async {
    final updater = create();
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        locale: const Locale('id'),
        supportedLocales: const [Locale('id')],
        localizationsDelegates: const [DefaultWidgetsLocalizations.delegate],
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          pageBuilder: (context, _, _) => builder(context),
        ),
        builder: (context, child) =>
            AppUpdateGate(updater: updater, child: child!),
        home: Center(child: AppUpdateTile(updater: updater)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Pembaruan tersedia'), findsOneWidget);
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('long notes scroll on a small screen', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    release = AppRelease(
      version: release.version,
      notes: 'A long line of notes\n' * 80,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateGate(updater: create(), child: const SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Update').hitTestable(), findsOneWidget);
  });

  testWidgets('the tile reports when there is nothing new', (tester) async {
    release = AppRelease(version: AppVersion.tryParse('1.0.0')!);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AppUpdateTile(updater: create())),
      ),
    );
    await tester.tap(find.byType(AppUpdateTile));
    await tester.pumpAndSettle();
    expect(find.text('You have the latest version.'), findsNWidgets(2));
  });
}

class _LateRouterDelegate extends RouterDelegate<Object>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Object> {
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  bool _ready = false;

  void showPages() {
    _ready = true;
    notifyListeners();
  }

  @override
  Widget build(BuildContext context) => _ready
      ? Navigator(
          key: navigatorKey,
          pages: const [MaterialPage<void>(child: Text('home'))],
          onDidRemovePage: (_) {},
        )
      : const SizedBox();

  @override
  Future<void> setNewRoutePath(Object configuration) async {}
}

/// Serves canned states: fake async cannot drive the real file and socket work.
class _StaticUpdater extends AppUpdater {
  _StaticUpdater(this._release) : super(native: FakeNative());

  final AppRelease Function() _release;
  UpdateState _state = const UpdateState();

  @override
  UpdateState get value => _state;

  @override
  Future<UpdateState> check({bool force = true}) async {
    final installed = AppVersion.tryParse('1.0.0')!;
    final release = _release();
    final newer = release.version.isNewerThan(installed);
    _state = UpdateState(
      status: newer ? UpdateStatus.available : UpdateStatus.upToDate,
      channel: UpdateChannel.direct,
      installed: installed,
      release: newer ? release : null,
      mandatory: release.mandatory,
    );
    notifyListeners();
    return _state;
  }

  @override
  Future<void> snooze() async => _snoozed = true;
  bool _snoozed = false;

  @override
  Future<bool> shouldPrompt() async =>
      _state.hasUpdate && (_state.mandatory || !_snoozed);
}
