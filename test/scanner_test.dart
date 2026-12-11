import 'dart:convert';
import 'dart:typed_data';

import 'package:family_vault/scanner/expiry_detector.dart';
import 'package:family_vault/scanner/pdf_builder.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny but structurally valid JPEG header: SOI, optional EXIF orientation, SOF0, EOI.
Uint8List jpeg(int w, int h, {int orientation = 0, int comps = 3}) {
  final b = <int>[0xFF, 0xD8];
  if (orientation != 0) {
    final tiff = <int>[0x49, 0x49, 0x2A, 0, 8, 0, 0, 0, 1, 0, 0x12, 0x01, 3, 0, 1, 0, 0, 0, orientation, 0, 0, 0, 0, 0, 0, 0];
    final body = [0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
    b.addAll([0xFF, 0xE1, (body.length + 2) >> 8, (body.length + 2) & 255, ...body]);
  }
  b.addAll([0xFF, 0xC0, 0, 8 + 3 * comps, 8, h >> 8, h & 255, w >> 8, w & 255, comps, for (var i = 0; i < comps; i++) ...[i + 1, 0x11, 0]]);
  b.addAll([0xFF, 0xD9]);
  return Uint8List.fromList(b);
}

void main() {
  group('PDF builder', () {
    test('reads size and EXIF rotation from a JPEG', () {
      final a = JpegInfo.parse(jpeg(1200, 1600));
      expect((a.width, a.height, a.components, a.orientation), (1200, 1600, 3, 1));
      expect(JpegInfo.parse(jpeg(1200, 1600, orientation: 6)).orientation, 6);
      expect(JpegInfo.parse(jpeg(100, 100, comps: 1)).components, 1);
    });

    test('rejects things that are not photos', () {
      expect(() => JpegInfo.parse(Uint8List.fromList([1, 2, 3, 4, 5])), throwsFormatException);
      expect(() => JpegInfo.parse(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])), throwsFormatException);
      expect(() => PdfBuilder.fromJpegs([]), throwsFormatException);
      expect(() => JpegInfo.parse(jpeg(10, 10, comps: 4)), throwsFormatException);
    });

    test('makes a PDF whose xref offsets point at the objects', () {
      final pdf = PdfBuilder.fromJpegs([jpeg(1200, 1600), jpeg(1600, 1200, orientation: 6), jpeg(800, 800)], title: 'Passport (copy)');
      expect(PdfBuilder.looksLikePdf(pdf), isTrue);
      expect(PdfBuilder.pageCount(pdf), 3);
      final text = latin1.decode(pdf);
      expect(text.endsWith('%%EOF\n'), isTrue);
      final start = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(text)!.group(1)!);
      expect(text.substring(start, start + 4), 'xref');
      final entries = RegExp(r'(\d{10}) 00000 n ').allMatches(text).map((m) => int.parse(m.group(1)!)).toList();
      expect(entries.length, 3 + 3 * 3);
      for (var n = 0; n < entries.length; n++) {
        expect(text.substring(entries[n], entries[n] + '${n + 1} 0 obj'.length), '${n + 1} 0 obj');
      }
      expect(text.contains('Passport \\(copy\\)'), isTrue);
    });

    test('rotated photos get /Rotate and swapped page shape', () {
      final text = latin1.decode(PdfBuilder.fromJpegs([jpeg(1600, 1200, orientation: 6)]));
      expect(text.contains('/Rotate 90'), isTrue);
      final upright = latin1.decode(PdfBuilder.fromJpegs([jpeg(1200, 1600)]));
      expect(upright.contains('/Rotate'), isFalse);
      expect(upright.contains('/MediaBox [0 0 595.00 793.33]'), isTrue);
    });

    test('keeps the JPEG bytes untouched', () {
      final j = jpeg(300, 200);
      final pdf = PdfBuilder.fromJpegs([j]);
      expect(latin1.decode(pdf).contains(latin1.decode(j)), isTrue);
    });
  });

  group('expiry detector', () {
    final now = DateTime(2026, 12, 11);
    DateTime? best(String t, {bool dayFirst = false}) => ExpiryDetector.best(t, now: now, dayFirst: dayFirst)?.date;

    test('passport style: picks expiry, not birth or issue', () {
      const text = 'PASSPORT\nDate of birth 14 MAR 1985\nDate of issue 02 JUN 2019\nDate of expiry 01 JUN 2029\n';
      expect(best(text), DateTime(2029, 6, 1));
    });
    test('licence and policy phrasing', () {
      expect(best('Licence valid until 15/08/2028'), DateTime(2028, 8, 15));
      expect(best('Policy period 01-01-2026 to 31-12-2026. Renewal due: 31/12/2026'), DateTime(2026, 12, 31));
      expect(best('Expires: Mar 3, 2027'), DateTime(2027, 3, 3));
      expect(best('EXP 2031-04-30'), DateTime(2031, 4, 30));
    });
    test('card style MM/YY is the last day of the month', () {
      expect(best('VALID THRU 09/28'), DateTime(2028, 9, 30));
      expect(best('4111 1111 1111 1111  12/27  JOHN DOE'), DateTime(2027, 12, 31));
    });
    test('ambiguous dates follow dayFirst; unambiguous ones do not', () {
      expect(best('Expires 03/04/2028'), DateTime(2028, 3, 4));
      expect(best('Expires 03/04/2028', dayFirst: true), DateTime(2028, 4, 3));
      expect(best('Expires 25/04/2028'), DateTime(2028, 4, 25));
      expect(best('Expires 04/25/2028', dayFirst: true), DateTime(2028, 4, 25));
    });
    test('rejects impossible dates, past-only text, and nonsense', () {
      expect(best('Expires 31/02/2028'), isNull);
      expect(best('Date of birth 01/02/1990'), isNull);
      expect(best('Issued 05/05/2015'), isNull);
      expect(best('Hello world, nothing here'), isNull);
      expect(best(''), isNull);
    });
    test('a keyword on another line does not claim a date', () {
      expect(best('Expiry notice\n12/12/2030 something else'), isNot(DateTime(2030, 12, 12)).or(isNull));
    });
    test('passport machine-readable zone', () {
      const mrz = 'P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\nL898902C36UTO7408122F2906017<<<<<<<<<<<<<<06';
      expect(ExpiryDetector.fromMrz(mrz, now: now), DateTime(2029, 6, 1));
      expect(ExpiryDetector.fromMrz('nothing', now: now), isNull);
    });
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
