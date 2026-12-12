import 'dart:typed_data';

class DpiAndPaddingPatcher {
  /// Returns the byte offset of the JFIF APP0 units field (`densityUnits`),
  /// walking JPEG markers so APP1/EXIF or COM segments ahead of APP0 still match.
  static int? _findJfifUnitsOffset(Uint8List jpeg) {
    if (jpeg.length < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) return null;
    int pos = 2;
    while (pos + 1 < jpeg.length) {
      while (pos < jpeg.length && jpeg[pos] == 0xFF) {
        pos++;
      }
      if (pos >= jpeg.length) break;
      final marker = jpeg[pos];
      pos++;
      // Stuffing byte (0x00), EOI (0xD9), SOS (0xDA): stop marker scan.
      if (marker == 0x00 || marker == 0xD9 || marker == 0xDA) break;
      // Standalone markers without payload length (RST0..RST7, TEM, SOI).
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) continue;
      if (pos + 1 >= jpeg.length) break;
      final segLen = (jpeg[pos] << 8) | jpeg[pos + 1];
      if (segLen < 2 || pos + segLen > jpeg.length) break;
      if (marker == 0xE0 &&
          segLen >= 14 &&
          pos + 13 < jpeg.length &&
          jpeg[pos + 2] == 0x4A && // 'J'
          jpeg[pos + 3] == 0x46 && // 'F'
          jpeg[pos + 4] == 0x49 && // 'I'
          jpeg[pos + 5] == 0x46 && // 'F'
          jpeg[pos + 6] == 0x00) {
        // Units field is at payload offset 7 (after len[2] + "JFIF\0"[5] + ver[2]).
        return pos + 9;
      }
      pos += segLen;
    }
    return null;
  }

  /// Writes exact DPI into JFIF APP0 header (or inserts APP0 if missing).
  static Uint8List patchJfifDpiHeader(Uint8List jpeg, int dpi) {
    final out = Uint8List.fromList(jpeg);
    final unitsOffset = _findJfifUnitsOffset(out);
    if (unitsOffset != null && unitsOffset + 4 < out.length) {
      out[unitsOffset] = 0x01; // Units: 1 = dots per inch
      out[unitsOffset + 1] = (dpi >> 8) & 0xFF;
      out[unitsOffset + 2] = dpi & 0xFF;
      out[unitsOffset + 3] = (dpi >> 8) & 0xFF;
      out[unitsOffset + 4] = dpi & 0xFF;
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
    final unitsOffset = _findJfifUnitsOffset(jpeg);
    if (unitsOffset != null &&
        unitsOffset + 2 < jpeg.length &&
        jpeg[unitsOffset] == 0x01) {
      return (jpeg[unitsOffset + 1] << 8) | jpeg[unitsOffset + 2];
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
