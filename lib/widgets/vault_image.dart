import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../scanner/pdf_builder.dart';

import '../services/storage_service.dart';
import '../theme/app_theme.dart';

/// Shows an attached photo or document page. Files kept by the vault are
/// encrypted on the device, so the bytes are decrypted in memory here and
/// never written back to disk in the clear.
class VaultImage extends StatefulWidget {
  const VaultImage(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.fallbackLabel = 'Photo attached',
  });

  final String path;
  final BoxFit fit;
  final double? width;
  final double? height;
  final String fallbackLabel;

  @override
  State<VaultImage> createState() => _VaultImageState();
}

class _VaultImageState extends State<VaultImage> {
  Future<Uint8List>? _bytes;

  bool get _isRemote => widget.path.startsWith('blob:') || widget.path.startsWith('http');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VaultImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _load();
  }

  void _load() {
    _bytes = _isRemote ? null : StorageService.instance.readAttachment(widget.path);
  }

  Widget _fallback(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: Center(
      child: Text(widget.fallbackLabel, style: TextStyle(fontSize: 12, color: context.ledger.muted)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_isRemote) {
      return Image.network(
        widget.path,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (c, _, _) => _fallback(c),
      );
    }
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.hasError) return _fallback(context);
        if (!snap.hasData) {
          return SizedBox(
            width: widget.width,
            height: widget.height ?? 80,
            child: Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: context.ledger.muted),
              ),
            ),
          );
        }
        if (PdfBuilder.looksLikePdf(snap.data!)) return _PdfTile(snap.data!);
        return Image.memory(
          snap.data!,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (c, _, _) => _fallback(c),
        );
      },
    );
  }
}


/// A scanned PDF: pages are not drawn here, but it can be saved out to open
/// in any PDF viewer.
class _PdfTile extends StatelessWidget {
  final Uint8List bytes;
  const _PdfTile(this.bytes);

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final pages = PdfBuilder.pageCount(bytes);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(Icons.picture_as_pdf_outlined, size: 36, color: l.wax),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PDF${pages == null ? '' : ', $pages page${pages == 1 ? '' : 's'}'}', style: TextStyle(fontSize: 15, color: l.ink)),
                Text('Encrypted in the vault', style: TextStyle(fontSize: 12, color: l.muted)),
              ],
            ),
          ),
          TextButton(
            onPressed: () async {
              final saved = await FilePicker.saveFile(dialogTitle: 'Save PDF', fileName: 'scan.pdf', bytes: bytes);
              if (saved != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF saved. It is no longer encrypted there.')));
              }
            },
            child: const Text('Save a copy'),
          ),
        ],
      ),
    );
  }
}
