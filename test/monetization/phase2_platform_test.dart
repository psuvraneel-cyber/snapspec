import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/ads/reward_gate.dart';
import 'package:document_shrinking/core/billing/billing_service.dart';
import 'package:document_shrinking/core/billing/pro_controller.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/database/vault_store.dart';
import 'package:document_shrinking/core/monetization/allowance.dart'
    show clockProvider;
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/settings_store.dart';
import 'package:document_shrinking/features/pro/pro_widgets.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/document_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrackingBillingService extends FakeBillingService {
  int restoreCalls = 0;
  int refreshCalls = 0;

  _TrackingBillingService({super.active});

  @override
  Future<bool?> restore() async {
    restoreCalls++;
    return active;
  }

  @override
  Future<bool?> hasActivePro() async {
    refreshCalls++;
    return active;
  }
}

void main() {
  group('Phase 2 — Billing, Ads & Storage Hardening', () {
    test(
        'PurchaseUpdate implements value equality and ProController notifies on repeated cancel',
        () async {
      expect(
        const PurchaseUpdate(PurchaseState.cancelled),
        equals(const PurchaseUpdate(PurchaseState.cancelled)),
      );
      final billing = FakeBillingService(available: demoPlans);
      final container = ProviderContainer(
        overrides: [billingServiceProvider.overrideWithValue(billing)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(proControllerProvider)..listen();
      final states = <PurchaseState?>[];
      ctrl.lastUpdate.addListener(() {
        if (ctrl.lastUpdate.value != null) {
          states.add(ctrl.lastUpdate.value!.state);
        }
      });

      billing.emit(const PurchaseUpdate(PurchaseState.cancelled));
      await Future<void>.delayed(Duration.zero);
      billing.emit(const PurchaseUpdate(PurchaseState.cancelled));
      await Future<void>.delayed(Duration.zero);

      expect(states, [PurchaseState.cancelled, PurchaseState.cancelled]);
    });

    testWidgets(
        'ProSettingsCard Restore purchases calls restore(), not refresh()',
        (tester) async {
      final billing = _TrackingBillingService(active: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [billingServiceProvider.overrideWithValue(billing)],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: const Scaffold(body: ProSettingsCard()),
          ),
        ),
      );

      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      expect(billing.restoreCalls, 1);
      expect(billing.refreshCalls, 0);
      expect(
          find.text('SnapSpec Pro is active on this phone.'), findsOneWidget);
    });

    testWidgets('RewardGate checks live connectivity after visiting ProScreen',
        (tester) async {
      var online = true;
      final ads = NoAdService(outcome: RewardOutcome.unavailable);
      bool? gateResult;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adServiceProvider.overrideWithValue(ads),
            connectivityCheckProvider.overrideWithValue(() async => online),
          ],
          child: MaterialApp(
            theme: buildAppTheme(highContrast: false),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    gateResult = await RewardGate.run(
                      context,
                      action: 'run tool',
                      onGetPro: (_) async {
                        online = false; // User drops offline on ProScreen.
                        return false;
                      },
                    );
                  },
                  child: const Text('Start'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get SnapSpec Pro'));
      await tester.pumpAndSettle();

      expect(gateResult, isFalse);
      expect(ads.rewardedShown, 0);
    });

    test('FileVaultStore serializes concurrent saveIndex calls cleanly',
        () async {
      final tmp = await Directory.systemTemp.createTemp('snapspec_vault_conc_');
      try {
        final store = FileVaultStore(rootResolver: () async => tmp);
        final doc = DocumentRecord(
          documentId: 'd1',
          title: 'Test',
          sourceMimeType: 'image/jpeg',
          originalLocalUri: 'a.jpg',
          originalSizeBytes: 1000,
          sha256Checksum: 'abc',
          createdAt: DateTime(2026, 1, 1),
        );
        final futures = <Future<void>>[];
        for (var i = 0; i < 10; i++) {
          final uri = await store.writeOutput(
              'v$i', 'jpg', Uint8List.fromList([i, i + 1]));
          futures.add(store.saveIndex(
            [doc],
            [
              for (var j = 0; j <= i; j++)
                DocumentVersion(
                  versionId: 'v$j',
                  documentId: 'd1',
                  presetId: 'ssc_mts_photo',
                  versionNumber: 1,
                  outputLocalUri: uri,
                  outputMimeType: 'image/jpeg',
                  outputSizeBytes: 2,
                  targetMinKb: 1,
                  targetMaxKb: 50,
                  outputWidthPx: 200,
                  outputHeightPx: 230,
                  outputDpi: 200,
                  jpegQualityApplied: 90,
                  paddingBytesAdded: 0,
                  whiteBgFilterApplied: false,
                  complianceStatus: 'PASSED',
                  processingDurationMs: 10,
                  createdAt: DateTime(2026, 1, 1, 0, j),
                ),
            ],
          ));
        }
        await Future.wait(futures);
        final loaded = await store.load();
        expect(loaded.versions.length, 10);
      } finally {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test('DocumentRepository.loadVault awaits load & keeps concurrent saves',
        () async {
      final tmp = await Directory.systemTemp.createTemp('snapspec_repo_conc_');
      try {
        final store = FileVaultStore(rootResolver: () async => tmp);
        final repo = DocumentRepository(store: store);

        final loadFuture = repo.loadVault();
        // Concurrent save while loadVault is in flight:
        final doc = DocumentRecord(
          documentId: 'd_new',
          title: 'Concurrent Doc',
          sourceMimeType: 'image/jpeg',
          originalLocalUri: 'a.jpg',
          originalSizeBytes: 500,
          sha256Checksum: 'def',
          createdAt: DateTime(2026, 2, 1),
        );
        final ver = DocumentVersion(
          versionId: 'v_new',
          documentId: 'd_new',
          presetId: 'ssc_mts_photo',
          versionNumber: 1,
          outputLocalUri: 'mem',
          outputMimeType: 'image/jpeg',
          outputSizeBytes: 3,
          targetMinKb: 1,
          targetMaxKb: 50,
          outputWidthPx: 200,
          outputHeightPx: 230,
          outputDpi: 200,
          jpegQualityApplied: 85,
          paddingBytesAdded: 0,
          whiteBgFilterApplied: false,
          complianceStatus: 'PASSED',
          processingDurationMs: 12,
          createdAt: DateTime(2026, 2, 1),
        );
        await repo.saveDocumentVersion(doc, ver,
            outputBytes: Uint8List.fromList([1, 2, 3]));
        await loadFuture;

        expect(repo.vaultLoaded, isTrue);
        expect(repo.allVersions.any((v) => v.versionId == 'v_new'), isTrue);
      } finally {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test('SettingsStore recovers from corrupt primary file via .bak backup',
        () async {
      final tmp = await Directory.systemTemp.createTemp('snapspec_set_bak_');
      try {
        final store = SettingsStore(dir: () async => tmp);
        await store.save({'high_contrast': true, 'pro_active': true});
        // Corrupt the primary settings.json file.
        final mainFile =
            File('${tmp.path}${Platform.pathSeparator}settings.json');
        await mainFile.writeAsString('{corrupt-json', flush: true);

        final reloaded = SettingsStore(dir: () async => tmp);
        final map = await reloaded.load();
        expect(map['high_contrast'], isTrue);
        expect(map['pro_active'], isTrue);
      } finally {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test('EntitlementNotifier respects 14-day offline trust boundary', () {
      var now = DateTime(2026, 6, 1);
      final container = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(() => now)],
      );
      addTearDown(container.dispose);

      container.read(entitlementProvider.notifier).confirmed(active: true);
      expect(container.read(isProProvider), isTrue);

      now = now.add(const Duration(days: 15));
      container.invalidate(clockProvider);
      expect(container.read(isProProvider), isFalse);
    });
  });
}
