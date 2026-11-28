import 'dart:io';
import 'dart:typed_data';

import 'package:document_shrinking/core/ads/ad_service.dart';
import 'package:document_shrinking/core/database/document_repository.dart';
import 'package:document_shrinking/core/utils/binary_kb_compressor.dart';
import 'package:document_shrinking/features/gate/internet_gate.dart';
import 'package:document_shrinking/features/verification_report/verification_report_screen.dart';
import 'package:document_shrinking/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late DocumentRepository repo;
  setUp(() {
    repo = DocumentRepository()
      ..seedPresetsFromJsonString(
          File('assets/presets/portal_specs_v1.json').readAsStringSync());
  });

  Widget app(Widget home, {bool gate = false}) => ProviderScope(
        overrides: [
          documentRepositoryProvider.overrideWithValue(repo),
          adServiceProvider.overrideWithValue(NoAdService()),
          connectivityCheckProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(
          theme: buildAppTheme(highContrast: false),
          builder:
              gate ? (context, child) => InternetGate(child: child!) : null,
          home: home,
        ),
      );

  testWidgets('POLISH-1: branded boot screen shows, then hands over',
      (tester) async {
    await tester.pumpWidget(
        app(const Scaffold(body: Text('Home content')), gate: true));
    await tester.pump();
    expect(find.byType(BootScreen), findsOneWidget);
    expect(find.text('SnapSpec'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1)); // min boot time
    await tester.pumpAndSettle(); // cross-fade
    expect(find.byType(BootScreen), findsNothing);
    expect(find.text('Home content'), findsOneWidget);
  });

  testWidgets('POLISH-2: result shows measured before -> after stats',
      (tester) async {
    final preset =
        repo.allPresets.firstWhere((p) => p.presetId == 'ssc_mts_photo');
    final out = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 413, height: 531), quality: 90));
    await tester.pumpWidget(app(VerificationReportScreen(
      preset: preset,
      sourceSizeBytes: 3 * 1024 * 1024,
      result: ShrinkResult(
        outputBytes: out,
        appliedQuality: 90,
        paddedBytesCount: 0,
        width: 413,
        height: 531,
        dpi: 200,
        durationMs: 1,
      ),
    )));
    await tester.pumpAndSettle();
    final kb = (out.lengthInBytes / 1024).toStringAsFixed(1);
    expect(find.text('3.0 MB → $kb KB  ·  413 × 531 px'), findsOneWidget);
  });
}
