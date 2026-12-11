import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'text_recognizer.dart';

/// Reads page text with Google ML Kit's on-device Latin model. The model is
/// part of the app, so nothing is uploaded. The photo is written to a temp
/// file only for the length of the read, then deleted.
class MlKitPageReader implements PageTextReader {
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Turns the reader on where it works. Safe to call more than once.
  static void install() {
    if (supported) ScannerText.reader ??= MlKitPageReader();
  }

  @override
  Future<String> read(Uint8List jpeg) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/fv_ocr_${const Uuid().v4()}.jpg');
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      await file.writeAsBytes(jpeg, flush: true);
      final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
      return result.text;
    } finally {
      await recognizer.close();
      if (await file.exists()) await file.delete();
    }
  }
}
