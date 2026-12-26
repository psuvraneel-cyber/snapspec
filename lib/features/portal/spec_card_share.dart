import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/legal.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/temp_files.dart';
import '../../../models/portal_preset.dart';

/// Generates an offline, shareable PNG checklist card and plain-text summary
/// for any portal checklist so applicants can share exact exam requirements
/// cleanly with friends or study groups.
class SpecCardShare {
  SpecCardShare._();

  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.suvraneel.snapspec';

  static String buildSummaryText(
    String portalName,
    List<PortalPreset> slots,
  ) {
    final buf = StringBuffer()
      ..writeln('$portalName — Document Rules')
      ..writeln();
    for (final s in slots) {
      final sizeRange = '${s.minSizeKb}–${s.maxSizeKb} KB';
      final px = '${s.targetWidthPx}×${s.targetHeightPx} px';
      final fmt = s.docFormat.toUpperCase();
      buf.writeln('• ${s.slotName}');
      buf.writeln(
          '  $fmt · $sizeRange · $px · ${s.targetDpi} DPI${s.requiresNameDopSlate ? ' · Name+Date strip' : ''}');
    }
    buf
      ..writeln()
      ..writeln('Checked offline with SnapSpec: $playStoreUrl')
      ..write(Legal.shortDisclaimer);
    return buf.toString();
  }

  static Future<Uint8List> renderCardPng(
    String portalName,
    List<PortalPreset> slots,
  ) async {
    const double width = 1080;
    const double pad = 56;
    const double headerH = 220;
    const double footerH = 140;
    final visibleSlots = slots.take(8).toList();
    const double rowH = 132;
    final height =
        math.max(640.0, headerH + 40 + (visibleSlots.length * rowH) + footerH);

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, width, height));

    // Light neutral card background.
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width, height),
      ui.Paint()..color = const Color(0xFFF6F7FA),
    );

    // Branded navy header.
    canvas.drawRRect(
      ui.RRect.fromRectAndCorners(
        const ui.Rect.fromLTWH(0, 0, width, headerH),
        bottomLeft: const ui.Radius.circular(36),
        bottomRight: const ui.Radius.circular(36),
      ),
      ui.Paint()..color = splashNavy,
    );

    void drawText(
      String text, {
      required double x,
      required double y,
      required double maxWidth,
      required double fontSize,
      required Color color,
      FontWeight weight = FontWeight.w500,
      int maxLines = 2,
    }) {
      final pb = ui.ParagraphBuilder(ui.ParagraphStyle(
        textDirection: TextDirection.ltr,
        maxLines: maxLines,
        ellipsis: '…',
      ))
        ..pushStyle(ui.TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: weight,
        ))
        ..addText(text);
      final p = pb.build()..layout(ui.ParagraphConstraints(width: maxWidth));
      canvas.drawParagraph(p, ui.Offset(x, y));
    }

    drawText(
      'SnapSpec · Document Checklist',
      x: pad,
      y: 44,
      maxWidth: width - pad * 2,
      fontSize: 26,
      color: const Color(0xFFC7D7FE),
      weight: FontWeight.w700,
      maxLines: 1,
    );
    drawText(
      portalName,
      x: pad,
      y: 94,
      maxWidth: width - pad * 2,
      fontSize: 40,
      color: Colors.white,
      weight: FontWeight.w800,
      maxLines: 2,
    );

    var y = headerH + 36;
    for (final s in visibleSlots) {
      final rect = ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(pad, y, width - pad * 2, rowH - 18),
        const ui.Radius.circular(22),
      );
      canvas.drawRRect(rect, ui.Paint()..color = Colors.white);
      canvas.drawRRect(
        rect,
        ui.Paint()
          ..color = const Color(0xFFE3E7EE)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      drawText(
        s.slotName,
        x: pad + 26,
        y: y + 18,
        maxWidth: width - pad * 2 - 52,
        fontSize: 27,
        color: const Color(0xFF0E1726),
        weight: FontWeight.w700,
        maxLines: 1,
      );
      drawText(
        '${s.docFormat.toUpperCase()}  ·  ${s.minSizeKb}–${s.maxSizeKb} KB  ·  '
        '${s.targetWidthPx}×${s.targetHeightPx} px  ·  ${s.targetDpi} DPI',
        x: pad + 26,
        y: y + 60,
        maxWidth: width - pad * 2 - 52,
        fontSize: 23,
        color: const Color(0xFF1E4FD6),
        weight: FontWeight.w600,
        maxLines: 1,
      );
      y += rowH;
    }

    drawText(
      'Fit & verify offline on your phone with SnapSpec\n${Legal.shortDisclaimer}',
      x: pad,
      y: height - footerH + 26,
      maxWidth: width - pad * 2,
      fontSize: 21,
      color: const Color(0xFF4B5565),
      weight: FontWeight.w500,
      maxLines: 3,
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(width.round(), height.round());
    try {
      final bd = await image.toByteData(format: ui.ImageByteFormat.png);
      return bd!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  static Future<void> shareChecklist(
    BuildContext context,
    String portalName,
    List<PortalPreset> slots,
  ) async {
    final c = AppColors.of(context);
    try {
      final png = await renderCardPng(portalName, slots);
      final safe =
          portalName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      final file = await TempFiles.writeForShare('${safe}_checklist.png', png);
      final text = buildSummaryText(portalName, slots);
      if (context.mounted) {
        try {
          ProviderScope.containerOf(context, listen: false)
              .read(adServiceProvider)
              .suppressNextAppOpen();
        } catch (_) {
          // Bare widget tests may omit ProviderScope.
        }
      }
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: text,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          'Could not share checklist: $e',
          style: TextStyle(color: c.onPrimary),
        ),
        backgroundColor: c.danger,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }
}
