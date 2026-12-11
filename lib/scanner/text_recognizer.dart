import 'dart:typed_data';

/// Reads the text in a photo of a page. The scanner works without one (the
/// person types the date); an on-device reader can be plugged in here and the
/// date suggestion switches on by itself. Nothing in this interface sends
/// anything off the device.
abstract class PageTextReader {
  /// Text found in a JPEG page, or an empty string if none.
  Future<String> read(Uint8List jpeg);
}

class ScannerText {
  ScannerText._();

  /// Set at startup when a reader is available. Null means "type it in".
  static PageTextReader? reader;
}
