import 'dart:typed_data';

enum SupportedDocMime {
  jpeg('image/jpeg'),
  png('image/png'),
  pdf('application/pdf');

  final String mimeType;
  const SupportedDocMime(this.mimeType);
}

class FileValidationException implements Exception {
  final String code;
  final String message;
  const FileValidationException(this.code, this.message);
}

class FileInputValidator {
  static const int maxAllowedBytes = 25 * 1024 * 1024; // 25 MB safety ceiling

  /// Inspects magic bytes before any buffer is passed to native/isolate decoders
  static SupportedDocMime validateMagicBytes(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FileValidationException(
        'ERR_EMPTY_FILE',
        'The selected file is empty (0 bytes).',
      );
    }
    if (bytes.lengthInBytes > maxAllowedBytes) {
      throw const FileValidationException(
        'ERR_FILE_TOO_LARGE',
        'File exceeds the 25 MB safety limit.',
      );
    }

    // JPEG magic bytes: FF D8 FF
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return SupportedDocMime.jpeg;
    }

    // PNG magic bytes: 89 50 4E 47 0D 0A 1A 0A
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return SupportedDocMime.png;
    }

    // PDF magic bytes: %PDF (25 50 44 46)
    if (bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46) {
      return SupportedDocMime.pdf;
    }

    throw const FileValidationException(
      'ERR_UNSUPPORTED_MAGIC_HEADER',
      'Unsupported or corrupted file header. Only valid JPG, PNG, and PDF files are allowed.',
    );
  }

  static const Set<String> _windowsReservedNames = {
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9'
  };

  /// Sanitizes exported file names against path traversal, null bytes,
  /// Windows/Android reserved device names, and overly long filenames (> 120 chars).
  static String sanitizeExportFilename(String rawName) {
    // 1. Strip null bytes and non-printable control characters
    var cleaned = rawName
        .replaceAll('\x00', '')
        .replaceAll(RegExp(r'[\x01-\x1F\x7F]'), '')
        .replaceAll('..', '_')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();

    // 2. Strip leading dots and underscores to prevent hidden files
    cleaned = cleaned.replaceAll(RegExp(r'^[._]+'), '');

    if (cleaned.isEmpty) {
      return 'document_shrunk';
    }

    // 3. Extract stem and extension
    String stem = cleaned;
    String ext = '';
    final lastDot = cleaned.lastIndexOf('.');
    if (lastDot > 0 && lastDot < cleaned.length - 1) {
      stem = cleaned.substring(0, lastDot);
      ext = cleaned.substring(lastDot);
    }

    // 4. Guard against Windows / Android device handles (CON, PRN, AUX, NUL, COM1-9, LPT1-9),
    // including stems with trailing dots/spaces (e.g., "CON..pdf", "aux .jpg").
    final normalizedStem =
        stem.replaceAll(RegExp(r'[.\s]+$'), '').toUpperCase();
    if (_windowsReservedNames.contains(normalizedStem)) {
      stem = 'doc_$stem';
    }

    // 5. Length ceiling guard: max 120 chars to prevent FileSystemException: File name too long
    const int maxLen = 120;
    if (stem.length + ext.length > maxLen) {
      final int maxStemLen = maxLen - ext.length;
      if (maxStemLen > 0) {
        stem = stem.substring(0, maxStemLen);
      } else {
        stem = stem.substring(0, maxLen);
        ext = '';
      }
    }

    final result = '$stem$ext';
    return result.isEmpty ? 'document_shrunk' : result;
  }
}
