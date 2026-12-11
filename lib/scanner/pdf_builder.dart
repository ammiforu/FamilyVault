import 'dart:convert';
import 'dart:typed_data';

/// Builds a PDF from JPEG pages with no outside library. Each JPEG is embedded
/// as it is (no re-encoding, so no quality loss) and the camera's rotation
/// (EXIF orientation) is applied with the page's /Rotate entry.
class PdfBuilder {
  PdfBuilder._();

  static const double pageWidth = 595; // A4 width in points

  /// Throws [FormatException] when a page is not a usable JPEG.
  static Uint8List fromJpegs(List<Uint8List> pages, {String title = 'Scan'}) {
    if (pages.isEmpty) throw const FormatException('No pages to put in the PDF.');
    final infos = pages.map(JpegInfo.parse).toList();

    final out = BytesBuilder();
    final offsets = <int>[]; // byte offset of object n+1
    void obj(int n, List<int> body) {
      while (offsets.length < n) {
        offsets.add(0);
      }
      offsets[n - 1] = out.length;
      out.add(ascii.encode('$n 0 obj\n'));
      out.add(body);
      out.add(ascii.encode('\nendobj\n'));
    }

    out.add(ascii.encode('%PDF-1.4\n'));
    out.add([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]); // binary marker

    // 1 = catalog, 2 = page tree, 3 = info; page i uses 4+3i (page), 5+3i (image), 6+3i (content)
    final kids = [for (var i = 0; i < pages.length; i++) '${4 + 3 * i} 0 R'].join(' ');
    obj(1, ascii.encode('<< /Type /Catalog /Pages 2 0 R >>'));
    obj(2, ascii.encode('<< /Type /Pages /Kids [$kids] /Count ${pages.length} >>'));
    obj(3, latin1.encode('<< /Title (${_escape(title)}) /Producer (FamilyVault) >>'));

    for (var i = 0; i < pages.length; i++) {
      final info = infos[i];
      final turned = info.orientation == 6 || info.orientation == 8;
      final w = (turned ? info.height : info.width).toDouble();
      final h = (turned ? info.width : info.height).toDouble();
      final pw = pageWidth;
      final ph = pageWidth * h / w;
      final rotate = switch (info.orientation) { 3 => 180, 6 => 90, 8 => 270, _ => 0 };
      // The image is drawn in its own (unrotated) frame, then /Rotate turns the page.
      final dw = turned ? ph : pw;
      final dh = turned ? pw : ph;
      final content = ascii.encode('q ${_n(dw)} 0 0 ${_n(dh)} 0 0 cm /Im0 Do Q');
      final pageObj = 4 + 3 * i, imgObj = 5 + 3 * i, contentObj = 6 + 3 * i;
      obj(
        pageObj,
        ascii.encode('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_n(dw)} ${_n(dh)}]'
            '${rotate == 0 ? '' : ' /Rotate $rotate'} '
            '/Resources << /XObject << /Im0 $imgObj 0 R >> >> /Contents $contentObj 0 R >>'),
      );
      final header = ascii.encode('<< /Type /XObject /Subtype /Image /Width ${info.width} /Height ${info.height} '
          '/ColorSpace /${info.components == 1 ? 'DeviceGray' : 'DeviceRGB'} /BitsPerComponent 8 '
          '/Filter /DCTDecode /Length ${pages[i].length} >>\nstream\n');
      obj(imgObj, [...header, ...pages[i], ...ascii.encode('\nendstream')]);
      obj(
        contentObj,
        [...ascii.encode('<< /Length ${content.length} >>\nstream\n'), ...content, ...ascii.encode('\nendstream')],
      );
    }

    final xrefAt = out.length;
    final count = offsets.length + 1;
    final xref = StringBuffer('xref\n0 $count\n0000000000 65535 f \n');
    for (final o in offsets) {
      xref.write('${o.toString().padLeft(10, '0')} 00000 n \n');
    }
    xref.write('trailer\n<< /Size $count /Root 1 0 R /Info 3 0 R >>\nstartxref\n$xrefAt\n%%EOF\n');
    out.add(ascii.encode(xref.toString()));
    return out.toBytes();
  }

  /// Number of pages in a PDF made by [fromJpegs] (or any PDF with /Count).
  static int? pageCount(Uint8List pdf) {
    final text = latin1.decode(pdf, allowInvalid: true);
    final m = RegExp(r'/Type /Pages[^>]*?/Count (\d+)').firstMatch(text);
    return m == null ? null : int.parse(m.group(1)!);
  }

  static bool looksLikePdf(List<int> b) => b.length > 5 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46;

  static String _n(double v) => v.toStringAsFixed(2);
  static String _escape(String s) => s.replaceAll(RegExp(r'[^\x20-\x7e]'), '?').replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');
}

/// What the PDF needs from a JPEG: size, colour channels and camera rotation.
class JpegInfo {
  final int width;
  final int height;
  final int components;

  /// EXIF orientation 1..8 (1 = upright).
  final int orientation;
  const JpegInfo(this.width, this.height, this.components, this.orientation);

  static JpegInfo parse(Uint8List b) {
    if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) throw const FormatException('Not a JPEG photo.');
    var i = 2;
    var orientation = 1;
    while (i + 4 <= b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++;
        continue;
      }
      if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) {
        i += 2;
        continue;
      }
      final len = (b[i + 2] << 8) | b[i + 3];
      if (len < 2 || i + 2 + len > b.length) break;
      if (marker == 0xE1 && len >= 14 && b[i + 4] == 0x45 && b[i + 5] == 0x78 && b[i + 6] == 0x69 && b[i + 7] == 0x66) {
        orientation = _exifOrientation(b, i + 10, i + 2 + len) ?? orientation;
      }
      final isSof = marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
      if (isSof) {
        if (marker != 0xC0 && marker != 0xC1 && marker != 0xC2) throw const FormatException('Unsupported JPEG type.');
        final h = (b[i + 5] << 8) | b[i + 6];
        final w = (b[i + 7] << 8) | b[i + 8];
        final comps = b[i + 9];
        if (w == 0 || h == 0) throw const FormatException('Photo has no size.');
        if (comps != 1 && comps != 3) throw const FormatException('Unsupported photo colour format.');
        return JpegInfo(w, h, comps, orientation);
      }
      i += 2 + len;
    }
    throw const FormatException('Could not read the photo.');
  }

  static int? _exifOrientation(Uint8List b, int tiff, int end) {
    if (tiff + 8 > end) return null;
    final little = b[tiff] == 0x49;
    if (!little && b[tiff] != 0x4D) return null;
    int u16(int o) => little ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
    int u32(int o) => little ? (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) : ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]);
    final ifd = tiff + u32(tiff + 4);
    if (ifd + 2 > end) return null;
    final n = u16(ifd);
    for (var k = 0; k < n; k++) {
      final e = ifd + 2 + 12 * k;
      if (e + 12 > end) return null;
      if (u16(e) == 0x0112) {
        final v = u16(e + 8);
        return (v >= 1 && v <= 8) ? v : null;
      }
    }
    return null;
  }
}
