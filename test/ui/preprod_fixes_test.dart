import 'dart:io';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/ads/admob_controller.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/monetization/entitlement.dart';
import 'package:document_shrinking/core/utils/temp_files.dart';
import 'package:document_shrinking/features/home_search/custom_preset_dialog.dart';
import 'package:document_shrinking/features/pro/pro_pricing.dart';
import 'package:document_shrinking/features/settings/settings_screen.dart';
import 'package:document_shrinking/features/studio_editor/studio_editor_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:document_shrinking/models/portal_preset.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _UmpRefreshAdService implements AdService {
  final ValueNotifier<bool> _ready = ValueNotifier(false);
  bool requiredNow = false;
  int queries = 0;

  @override
  bool get canShowAds => _ready.value;

  @override
  ValueListenable<bool> get ready => _ready;

  @override
  String get bannerUnitId => '';

  @override
  String get nativeUnitId => '';

  @override
  Future<void> initialize() async {}

  @override
  Future<RewardOutcome> showRewarded() async => RewardOutcome.unavailable;

  @override
  Future<RewardOutcome> showRewardedInterstitial() async =>
      RewardOutcome.unavailable;

  @override
  Future<bool> showProcessingInterstitial() async => false;

  @override
  Future<bool> showAppOpenIfAllowed({
    required DateTime? backgroundedAt,
    required bool firstLaunch,
  }) async =>
      false;

  @override
  void suppressNextAppOpen() {}

  @override
  void clearAppOpenSuppression() {}

  @override
  bool shouldRequestCollapsible(String placementKey) => false;

  @override
  void markCollapsibleExpanded(String placementKey) {}

  @override
  void setEnabled(bool enabled) {}

  @override
  Future<bool> privacyOptionsRequired() async {
    queries++;
    return requiredNow;
  }

  @override
  Future<void> showPrivacyOptions() async {}

  void markReady({required bool required}) {
    requiredNow = required;
    _ready.value = true;
  }

  @override
  void dispose() => _ready.dispose();
}

void main() {
  test('ProPricing.trialEnd uses exact calendar months and clamps month-end',
      () {
    expect(ProPricing.trialEnd('P1M', DateTime(2026, 1, 31)), '28 Feb 2026');
    expect(ProPricing.trialEnd('P1M', DateTime(2024, 1, 31)), '29 Feb 2024');
    expect(ProPricing.trialEnd('P1Y', DateTime(2024, 2, 29)), '28 Feb 2025');
    expect(ProPricing.trialEnd('P7D', DateTime(2026, 12, 21)), '28 Dec 2026');
  });

  test('TempFiles.purgeInboundShareDir removes <temp>/shared leftovers',
      () async {
    final root = await Directory.systemTemp.createTemp('snapspec_shared_test_');
    final orig = TempFiles.tempRoot;
    TempFiles.tempRoot = () async => root;
    addTearDown(() async {
      TempFiles.tempRoot = orig;
      if (await root.exists()) await root.delete(recursive: true);
    });

    final shared = Directory('${root.path}/shared/batch-1');
    await shared.create(recursive: true);
    final file = File('${shared.path}/0_sample.pdf')
      ..writeAsBytesSync([1, 2, 3]);
    expect(await file.exists(), isTrue);

    await TempFiles.purgeInboundShareDir();
    expect(await Directory('${root.path}/shared').exists(), isFalse);
  });

  testWidgets('CustomPresetDialog rejects maxKb < minKb instead of clamping',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);

    PortalPreset? result;
    await t.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(highContrast: false),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async =>
                  result = await CustomPresetDialog.show(ctx),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();

    await t.enterText(
        find.widgetWithText(TextFormField, 'Form / Portal name'), 'Test Form');
    await t.enterText(
        find.widgetWithText(TextFormField, 'Document name'), 'Photo');
    await t.enterText(find.widgetWithText(TextFormField, 'Min KB'), '500');
    await t.enterText(find.widgetWithText(TextFormField, 'Max KB'), '100');

    await t.tap(find.text('Save spec'));
    await t.pumpAndSettle();

    expect(find.text('≥ Min KB'), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('SettingsScreen refreshes Privacy choices when ads.ready flips',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);

    final ads = _UmpRefreshAdService();
    addTearDown(ads.dispose);

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(ads),
          isProProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: const SettingsScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Privacy choices'), findsNothing);
    expect(ads.queries, 1);

    // UMP finishes after Settings opened.
    ads.markReady(required: true);
    await t.pumpAndSettle();
    expect(find.text('Privacy choices'), findsOneWidget);
    expect(ads.queries, 2);
  });

  testWidgets('StudioEditorScreen asks before discarding queued uploads',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);

    final im = img.Image(width: 100, height: 100);
    img.fill(im, color: img.ColorRgb8(200, 200, 200));
    final jpg = Uint8List.fromList(img.encodeJpg(im));
    const preset = PortalPreset(
      presetId: 'test_photo',
      category: 'Exams',
      portalName: 'Test Exam',
      slotName: 'Photo',
      docFormat: 'JPG',
      targetWidthPx: 200,
      targetHeightPx: 230,
      targetDpi: 200,
      minSizeKb: 10,
      maxSizeKb: 50,
    );

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(DocumentRepository()),
          adServiceProvider.overrideWithValue(NoAdService()),
          isProProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                  builder: (_) => StudioEditorScreen(
                    preset: preset,
                    initialBytes: jpg,
                    initialFileName: 'photo.jpg',
                  ),
                )),
                child: const Text('Open Studio'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open Studio'));
    await t.pumpAndSettle();

    // Back triggers discard dialog instead of silently popping.
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await t.tap(find.text('Keep editing'));
    await t.pumpAndSettle();
    expect(find.byType(StudioEditorScreen), findsOneWidget);

    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.byType(StudioEditorScreen), findsNothing);
  });
}
