import 'dart:typed_data';

import 'package:flutter/material.dart';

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
