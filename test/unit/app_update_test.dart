import 'dart:async';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/providers.dart';
import 'package:document_shrinking/core/settings_store.dart';
import 'package:document_shrinking/core/update/app_update_service.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/home/home_shell.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/l10n/app_localizations.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAppUpdateService implements AppUpdateService {
  PlayUpdateInfo nextInfo;
  final StreamController<AppUpdatePhase> statusController =
      StreamController<AppUpdatePhase>.broadcast();
  int checks = 0;
  int immediateStarts = 0;
  int flexibleStarts = 0;
  int completes = 0;
  bool flexibleResult = true;

  _FakeAppUpdateService(this.nextInfo);

  @override
  Stream<AppUpdatePhase> get statusStream => statusController.stream;

  @override
  Future<PlayUpdateInfo> checkForUpdate() async {
    checks++;
    return nextInfo;
  }

  @override
  Future<bool> startImmediateUpdate() async {
    immediateStarts++;
    return true;
  }

  @override
  Future<bool> startFlexibleUpdate() async {
    flexibleStarts++;
    return flexibleResult;
  }

  @override
  Future<bool> completeUpdate() async {
    completes++;
    return true;
  }
}

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

class _DelayedSettingsStore implements SettingsStoreBase {
  final Completer<Map<String, dynamic>> completer = Completer();
  final Map<String, dynamic> saved = {};

  @override
  Future<Map<String, dynamic>> load() => completer.future;

  @override
  Future<void> save(Map<String, dynamic> values) async {
    saved.addAll(values);
  }
}

void main() {
  setUp(() {
    AppUpdateCoordinator.resetForTest();
  });

  test('PlayUpdateInfo parses Play Core payload and immediate priority rules',
      () {
    final flex = PlayUpdateInfo.fromMap({
      'playAvailable': true,
      'available': true,
      'flexibleAllowed': true,
      'immediateAllowed': true,
      'availableVersionCode': 12,
      'updatePriority': 2,
      'installStatus': 0,
    });
    expect(flex.playAvailable, isTrue);
    expect(flex.available, isTrue);
    expect(flex.shouldUseImmediate, isFalse);
    expect(flex.isDownloaded, isFalse);

    final critical = PlayUpdateInfo.fromMap({
      'playAvailable': true,
      'available': true,
      'immediateAllowed': true,
      'updatePriority': 5,
    });
    expect(critical.shouldUseImmediate, isTrue);

    final downloaded = PlayUpdateInfo.fromMap({
      'playAvailable': true,
      'available': false,
      'installStatus': PlayUpdateInfo.statusDownloaded,
    });
    expect(downloaded.isDownloaded, isTrue);
  });

  testWidgets(
      'HomeShell shows Update available popup, supports Later suppression and Flexible download-to-restart flow',
      (t) async {
    _phone(t);
    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(
        playAvailable: true,
        available: true,
        flexibleAllowed: true,
        availableVersionCode: 10,
        updatePriority: 1,
      ),
    );
    addTearDown(fake.statusController.close);

    final container = ProviderContainer(
      overrides: [
        documentRepositoryProvider.overrideWithValue(DocumentRepository()),
        adServiceProvider.overrideWithValue(NoAdService()),
        connectivityCheckProvider.overrideWithValue(() async => true),
        appUpdateServiceProvider.overrideWithValue(fake),
        settingsRestoredProvider.overrideWith((ref) => true),
      ],
    );
    addTearDown(container.dispose);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildAppTheme(highContrast: false),
          home: const HomeShell(),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    // Update available pop-up appears cleanly.
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);

    // Dismissing stores version 10 so automatic checks don't nag again.
    await t.tap(find.text('Later'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(find.text('Update available'), findsNothing);
    expect(container.read(dismissedUpdateVersionProvider), 10);

    // Simulate newer release v11 -> pops up again; tapping Update now downloads.
    fake.nextInfo = const PlayUpdateInfo(
      playAvailable: true,
      available: true,
      flexibleAllowed: true,
      availableVersionCode: 11,
      updatePriority: 1,
    );
    final ctx = t.element(find.byType(HomeShell));
    unawaited(AppUpdateCoordinator.checkAndPrompt(
      ctx,
      t.state<ConsumerState<HomeShell>>(find.byType(HomeShell)).ref,
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(find.text('Update available'), findsOneWidget);

    await t.tap(find.text('Update now'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(fake.flexibleStarts, 1);
    expect(find.text('Downloading update in the background…'), findsOneWidget);

    // Emit DOWNLOADED -> Restart action appears and triggers completeUpdate().
    fake.statusController.add(AppUpdatePhase.downloaded);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    expect(find.text('SnapSpec update ready to install.'), findsOneWidget);
    await t.tap(find.text('Restart'));
    await t.pump();
    expect(fake.completes, 1);
  });

  testWidgets(
      'High priority release starts Play immediate update flow directly',
      (t) async {
    _phone(t);
    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(
        playAvailable: true,
        available: true,
        immediateAllowed: true,
        availableVersionCode: 15,
        updatePriority: 5,
      ),
    );
    addTearDown(fake.statusController.close);

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          appUpdateServiceProvider.overrideWithValue(fake),
          settingsRestoredProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildAppTheme(highContrast: false),
          home: const HomeShell(),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(fake.immediateStarts, 1);
    expect(find.text('Update available'), findsNothing);
  });

  testWidgets('SettingsScreen Version tile supports manual update check',
      (t) async {
    _phone(t);
    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(playAvailable: true, available: false),
    );
    addTearDown(fake.statusController.close);

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          appUpdateServiceProvider.overrideWithValue(fake),
          settingsRestoredProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildAppTheme(highContrast: false),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await t.pump();

    for (var i = 0; i < 12; i++) {
      final f = find.text('Version');
      if (f.evaluate().isNotEmpty && t.getCenter(f).dy < 800) break;
      await t.drag(find.byType(Scrollable).first, const Offset(0, -250));
      await t.pump();
    }
    await t.tap(find.text('Version'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(fake.checks, 1);
    expect(find.text('SnapSpec is up to date.'), findsOneWidget);
  });

  testWidgets(
      'Cold-start waits for settings restore and suppresses dismissed version',
      (t) async {
    _phone(t);
    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(
        playAvailable: true,
        available: true,
        flexibleAllowed: true,
        availableVersionCode: 10,
        updatePriority: 1,
      ),
    );
    addTearDown(fake.statusController.close);
    final delayed = _DelayedSettingsStore();

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          appUpdateServiceProvider.overrideWithValue(fake),
        ],
        child: DocumentShrinkingApp(settingsStore: delayed),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(fake.checks, 0);

    delayed.completer.complete({'dismissed_update_version': 10});
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();

    expect(fake.checks, 1);
    expect(find.text('Update available'), findsNothing);
  });

  testWidgets(
      'Resume checks are throttled by cooldown and skipped behind pushed routes',
      (t) async {
    _phone(t);
    var now = DateTime(2026, 12, 21, 12, 0);
    AppUpdateCoordinator.clock = () => now;
    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(playAvailable: true, available: false),
    );
    addTearDown(fake.statusController.close);

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          appUpdateServiceProvider.overrideWithValue(fake),
          settingsRestoredProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildAppTheme(highContrast: false),
          home: const HomeShell(),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(fake.checks, 1);

    void cycleResume() {
      for (final s in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
    }

    // Resuming immediately inside cooldown does not hit Play Core again.
    cycleResume();
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.checks, 1);

    // Advancing past cooldown while covered by a pushed route still skips.
    now = now.add(
        AppUpdateCoordinator.autoCheckCooldown + const Duration(minutes: 1));
    final nav = Navigator.of(t.element(find.byType(HomeShell)));
    nav.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Editor route'))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    cycleResume();
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.checks, 1);

    // Back on HomeShell past cooldown -> runs check.
    nav.pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    cycleResume();
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.checks, 2);
  });

  testWidgets(
      'Restart snackbar still appears via global messenger key after caller screen pops',
      (t) async {
    _phone(t);
    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    AppUpdateCoordinator.defaultMessengerKey = messengerKey;
    addTearDown(() => AppUpdateCoordinator.defaultMessengerKey = null);

    final fake = _FakeAppUpdateService(
      const PlayUpdateInfo(
        playAvailable: true,
        available: true,
        flexibleAllowed: true,
        availableVersionCode: 12,
        updatePriority: 1,
      ),
    );
    addTearDown(fake.statusController.close);

    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
          appUpdateServiceProvider.overrideWithValue(fake),
          settingsRestoredProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: messengerKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildAppTheme(highContrast: false),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen())),
                child: const Text('Open Settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();

    await t.tap(find.text('Open Settings'));
    await t.pumpAndSettle();

    for (var i = 0; i < 12; i++) {
      final f = find.text('Check for updates');
      if (f.evaluate().isNotEmpty && t.getCenter(f).dy < 800) break;
      await t.drag(find.byType(Scrollable).first, const Offset(0, -250));
      await t.pump();
    }
    await t.tap(find.text('Check for updates'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Update now'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(fake.flexibleStarts, 1);

    // Pop SettingsScreen so its BuildContext is unmounted before download ends.
    Navigator.of(t.element(find.byType(SettingsScreen))).pop();
    await t.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);

    fake.statusController.add(AppUpdatePhase.downloaded);
    await t.pump();
    await t.pumpAndSettle();
    expect(find.text('SnapSpec update ready to install.'), findsOneWidget);
    await t.tap(find.text('Restart'));
    await t.pump();
    expect(fake.completes, 1);
  });
}
