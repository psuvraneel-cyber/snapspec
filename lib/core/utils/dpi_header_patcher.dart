import 'dart:typed_data';

class DpiAndPaddingPatcher {
  /// Writes exact DPI into JFIF APP0 header bytes 13..17 (or inserts APP0 if missing)
  static Uint8List patchJfifDpiHeader(Uint8List jpeg, int dpi) {
    final out = Uint8List.fromList(jpeg);
    if (out.length > 20 &&
        out[0] == 0xFF &&
        out[1] == 0xD8 &&
        out[2] == 0xFF &&
        out[3] == 0xE0 &&
        out[6] == 0x4A && // 'J'
        out[7] == 0x46 && // 'F'
        out[8] == 0x49 && // 'I'
        out[9] == 0x46) {
      // 'F'
      out[13] = 0x01; // Units: 1 = dots per inch
      out[14] = (dpi >> 8) & 0xFF;
      out[15] = dpi & 0xFF;
      out[16] = (dpi >> 8) & 0xFF;
      out[17] = dpi & 0xFF;
      return out;
    }

    // If encoder omitted APP0 JFIF segment, inject an 18-byte JFIF APP0 segment right after SOI (0xFFD8)
    if (out.length > 4 && out[0] == 0xFF && out[1] == 0xD8) {
      final builder = BytesBuilder(copy: false);
      builder.add([
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, // APP0 marker
        0x00, 0x10, // Length = 16 bytes
        0x4A, 0x46, 0x49, 0x46, 0x00, // "JFIF\0"
        0x01, 0x01, // Version 1.1
        0x01, // Units: 1 = DPI
        (dpi >> 8) & 0xFF, dpi & 0xFF, // X-density
        (dpi >> 8) & 0xFF, dpi & 0xFF, // Y-density
        0x00, 0x00, // No thumbnail
      ]);
      builder.add(out.sublist(2));
      return builder.toBytes();
    }
    return out;
  }

  /// Reads back the X-density DPI from a JFIF header for compliance auditing
  static int? readJfifDpi(Uint8List jpeg) {
    if (jpeg.length > 20 &&
        jpeg[0] == 0xFF &&
        jpeg[1] == 0xD8 &&
        jpeg[2] == 0xFF &&
        jpeg[3] == 0xE0 &&
        jpeg[6] == 0x4A &&
        jpeg[7] == 0x46 &&
        jpeg[8] == 0x49 &&
        jpeg[9] == 0x46 &&
        jpeg[13] == 0x01) {
      return (jpeg[14] << 8) | jpeg[15];
    }
    return null;
  }

  /// Inserts standard 0xFFFE COM segment(s) immediately before EOI (0xFFD9)
  /// so ultra-clean signatures or photos below minKb land strictly inside [minKb, maxKb].
  /// Supports arbitrary padding sizes through chunked 0xFFFE COM markers.
  static Uint8List injectJpegCommentPadding(
      Uint8List jpeg, int totalExtraBytes) {
    if (totalExtraBytes < 4 || jpeg.length < 4) return jpeg;

    int eoiIndex = -1;
    // Strictly verify that EOI (0xFF, 0xD9) is at the end of the JPEG stream.
    // Limit backward scan to trailing 64 bytes to prevent accidentally matching
    // 0xFF 0xD9 byte sequences inside compressed image entropy or metadata.
    for (int i = jpeg.length - 2; i >= 0; i--) {
      if (jpeg[i] == 0xFF && jpeg[i + 1] == 0xD9) {
        eoiIndex = i;
        break;
      }
      if (jpeg.length - i > 64) break;
    }
    if (eoiIndex == -1) return jpeg;

    final prefix = jpeg.sublist(0, eoiIndex);
    final suffix = jpeg.sublist(eoiIndex);

    final builder = BytesBuilder(copy: false);
    builder.add(prefix);

    int remaining = totalExtraBytes;
    while (remaining > 0) {
      int segmentBytes;
      if (remaining > 65533) {
        segmentBytes = 65530;
      } else {
        segmentBytes = remaining;
      }

      if (remaining - segmentBytes > 0 && remaining - segmentBytes < 4) {
        segmentBytes -= (4 - (remaining - segmentBytes));
      }

      final int payloadLen = segmentBytes - 2;
      builder.addByte(0xFF);
      builder.addByte(0xFE);
      builder.addByte((payloadLen >> 8) & 0xFF);
      builder.addByte(payloadLen & 0xFF);
      if (payloadLen > 2) {
        builder.add(Uint8List(payloadLen - 2));
      }
      remaining -= segmentBytes;
    }

    builder.add(suffix);
    return builder.toBytes();
  }
}
