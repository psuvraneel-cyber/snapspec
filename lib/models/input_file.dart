import 'dart:typed_data';

/// A file handed to the Studio (picked, captured, or shared from another app).
class InputFile {
  final Uint8List bytes;
  final String name;

  const InputFile(this.bytes, this.name);
}
