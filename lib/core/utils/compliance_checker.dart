import 'dart:convert';
import 'dart:typed_data';

import '../../models/portal_preset.dart';
import '../pdf/pdf_objects.dart';
import 'dpi_header_patcher.dart';

/// One row of the compliance report. [passed] is null for information only.
class ComplianceCheck {
  final String label;
  final String value;
  final bool? passed;

  const ComplianceCheck(this.label, this.value, this.passed);
}

class ComplianceReport {
  final List<ComplianceCheck> checks;

  const ComplianceReport(this.checks);

  bool get allPassed => checks.every((c) => c.passed != false);
}

/// Re-reads the *output file itself* and checks it against the preset.
/// Nothing here trusts values reported by the shrink engine.
class ComplianceChecker {
  static ComplianceReport check(PortalPreset preset, Uint8List bytes) {
    final isPdf = preset.docFormat.toUpperCase() == 'PDF';
    final checks = <ComplianceCheck>[];

    final kb = bytes.lengthInBytes / 1024.0;
    final sizeOk = kb >= preset.minSizeKb && kb <= preset.maxSizeKb;

    if (isPdf) {
      final structure = pdfStructure(bytes);
      checks.add(ComplianceCheck(
        'File format',
        structure.valid
            ? 'PDF (header and end marker found)'
            : 'Not a valid PDF',
        structure.valid,
      ));
      checks.add(ComplianceCheck(
        'File size',
        '${kb.toStringAsFixed(1)} KB (allowed ${preset.minSizeKb}–${preset.maxSizeKb} KB)',
        sizeOk,
      ));
      if (structure.valid) {
        checks.add(ComplianceCheck(
          'Pages',
          structure.pageCount != null
              ? '${structure.pageCount}'
              : 'Could not count — open the file to check',
          structure.pageCount == null ? null : structure.pageCount! > 0,
        ));
      }
      return ComplianceReport(checks);
    }

    final isJpeg = bytes.length > 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[bytes.length - 2] == 0xFF &&
        bytes[bytes.length - 1] == 0xD9;
    checks.add(ComplianceCheck(
      'File format',
      isJpeg ? 'JPEG' : 'Not a valid JPEG',
      isJpeg,
    ));

    final dims = isJpeg ? jpegDimensions(bytes) : null;
    if (preset.flexibleSize) {
      checks.add(ComplianceCheck(
        'Pixel size',
        dims == null
            ? 'Could not read'
            : '${dims.$1} × ${dims.$2} px (whole photo, same shape)',
        dims == null ? false : null,
      ));
    } else {
      checks.add(ComplianceCheck(
        'Pixel size',
        dims == null
            ? 'Could not read'
            : '${dims.$1} × ${dims.$2} px (required ${preset.targetWidthPx} × ${preset.targetHeightPx})',
        dims != null &&
            dims.$1 == preset.targetWidthPx &&
            dims.$2 == preset.targetHeightPx,
      ));
    }

    checks.add(ComplianceCheck(
      'File size',
      '${kb.toStringAsFixed(1)} KB (allowed ${preset.minSizeKb}–${preset.maxSizeKb} KB)',
      sizeOk,
    ));

    final dpi = isJpeg ? DpiAndPaddingPatcher.readJfifDpi(bytes) : null;
    checks.add(ComplianceCheck(
      'DPI in file header',
      dpi == null ? 'Not set' : '$dpi DPI (required ${preset.targetDpi})',
      dpi == preset.targetDpi,
    ));

    return ComplianceReport(checks);
  }

  /// Reads width × height from the JPEG start-of-frame marker.
  static (int, int)? jpegDimensions(Uint8List b) {
    int i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      // Standalone markers without a length field.
      if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      if (marker == 0xFF) {
        i++;
        continue;
      }
      final len = (b[i + 2] << 8) | b[i + 3];
      final isSof = marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof) {
        final h = (b[i + 5] << 8) | b[i + 6];
        final w = (b[i + 7] << 8) | b[i + 8];
        return (w, h);
      }
      if (marker == 0xDA) return null; // start of scan, no SOF found
      i += 2 + len;
    }
    return null;
  }

  static ({bool valid, int? pageCount}) pdfStructure(Uint8List b) {
    if (b.length < 16) return (valid: false, pageCount: null);
    final head = latin1.decode(b.sublist(0, 5));
    final tailStart = b.length > 1024 ? b.length - 1024 : 0;
    final tail = latin1.decode(b.sublist(tailStart));
    final valid = head == '%PDF-' && tail.contains('%%EOF');
    if (!valid) return (valid: false, pageCount: null);
    try {
      final parsed = PdfFile.parse(b);
      final pages = parsed.pageRefs();
      if (pages.isNotEmpty) return (valid: true, pageCount: pages.length);
    } catch (_) {
      // Encrypted or malformed xref: fall back to uncompressed /Type /Page scan.
    }
    final text = latin1.decode(b);
    final count = RegExp(r'/Type\s*/Page(?![a-zA-Z])').allMatches(text).length;
    return (valid: true, pageCount: count > 0 ? count : null);
  }
}
