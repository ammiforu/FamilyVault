import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../models/vault_item.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ledger.dart';
import 'expiry_detector.dart';
import 'pdf_builder.dart';
import 'text_recognizer.dart';

/// Photograph the pages of a document, turn them into one PDF kept encrypted
/// in the vault, and set a renewal date (suggested from the text if a reader
/// is available, otherwise typed).
class ScanDocumentScreen extends StatefulWidget {
  /// For tests: pages already captured.
  final List<Uint8List>? initialPages;
  const ScanDocumentScreen({super.key, this.initialPages});

  @override
  State<ScanDocumentScreen> createState() => _ScanDocumentScreenState();
}

class _ScanDocumentScreenState extends State<ScanDocumentScreen> {
  final _pages = <Uint8List>[];
  final _title = TextEditingController();
  final _expiry = TextEditingController();
  bool _busy = false;
  String? _hint;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialPages != null) {
      _pages.addAll(widget.initialPages!);
      WidgetsBinding.instance.addPostFrameCallback((_) => _suggestDate());
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _expiry.dispose();
    super.dispose();
  }

  Future<void> _add(ImageSource source) async {
    final picker = ImagePicker();
    final List<XFile> picked;
    if (source == ImageSource.gallery) {
      picked = await picker.pickMultiImage(imageQuality: 85, maxWidth: 2400);
    } else {
      final one = await picker.pickImage(source: source, imageQuality: 85, maxWidth: 2400);
      picked = one == null ? const [] : [one];
    }
    if (picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    for (final f in picked) {
      final bytes = await f.readAsBytes();
      try {
        JpegInfo.parse(bytes); // fail early on unsupported formats
        _pages.add(bytes);
      } on FormatException {
        _error = 'One photo was skipped because it is not a JPEG.';
      }
    }
    if (mounted) setState(() => _busy = false);
    await _suggestDate();
  }

  Future<void> _suggestDate() async {
    final reader = ScannerText.reader;
    if (reader == null || _pages.isEmpty || _expiry.text.trim().isNotEmpty) return;
    final buf = StringBuffer();
    for (final p in _pages) {
      try {
        buf.writeln(await reader.read(p));
      } catch (_) {}
    }
    final text = buf.toString();
    final mrz = ExpiryDetector.fromMrz(text);
    final best = ExpiryDetector.best(text);
    final date = mrz ?? best?.date;
    if (date != null && mounted) {
      setState(() {
        _expiry.text = DateFormat('yyyy-MM-dd').format(date);
        _hint = 'Date read from the page${best != null && best.label.isNotEmpty ? ' (near "${best.label}")' : ''}. Check it.';
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_expiry.text) ?? now.add(const Duration(days: 365)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 40),
    );
    if (d != null) setState(() => _expiry.text = DateFormat('yyyy-MM-dd').format(d));
  }

  Future<void> _save() async {
    if (_pages.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final title = _title.text.trim().isEmpty ? 'Scanned document ${DateFormat('d MMM yyyy').format(DateTime.now())}' : _title.text.trim();
      final pdf = PdfBuilder.fromJpegs(_pages, title: title);
      final path = await StorageService.instance.keepAttachmentBytes('scan.pdf', pdf);
      await StorageService.instance.addItem(VaultItem(
        id: const Uuid().v4(),
        title: title,
        category: VaultCategory.document,
        expiryDate: _expiry.text.trim(),
        attachmentPath: path,
        notes: '${_pages.length} page${_pages.length == 1 ? '' : 's'} scanned to PDF',
      ));
      if (mounted) Navigator.of(context).pop(true);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not save the scan: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    return LedgerPage(
      title: 'Scan a document',
      kicker: 'PAGES BECOME ONE ENCRYPTED PDF',
      children: [
        const SizedBox(height: 8),
        if (_pages.isEmpty)
          const EmptyNote('Add one photo per page, in order.')
        else
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _pages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => Stack(children: [
                ClipRRect(borderRadius: BorderRadius.circular(4), child: Image.memory(_pages[i], height: 150, width: 110, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(width: 110, color: context.ledger.surface, child: const Icon(Icons.image_not_supported_outlined)))),
                Positioned(
                  top: 2,
                  right: 2,
                  child: InkWell(
                    onTap: () => setState(() => _pages.removeAt(i)),
                    child: Container(color: Colors.black54, child: const Icon(Icons.close, size: 20, color: Colors.white)),
                  ),
                ),
                Positioned(left: 4, bottom: 4, child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('${i + 1}', style: const TextStyle(color: Colors.white)))),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          if (!kIsWeb)
            OutlinedButton.icon(onPressed: _busy ? null : () => _add(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined), label: Text(_pages.isEmpty ? 'Take a photo' : 'Add a page')),
          OutlinedButton.icon(onPressed: _busy ? null : () => _add(ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined), label: const Text('Choose photos')),
        ]),
        const SizedBox(height: 20),
        TextField(controller: _title, decoration: const InputDecoration(labelText: 'Name', hintText: 'Passport, Insurance card, Lease…', border: OutlineInputBorder())),
        const SizedBox(height: 14),
        TextField(
          controller: _expiry,
          onChanged: (_) => setState(() => _hint = null),
          decoration: InputDecoration(
            labelText: 'Expiry or renewal date (optional)',
            hintText: 'YYYY-MM-DD',
            helperText: _hint ?? (ScannerText.reader == null ? 'Type it or pick it. A reminder is set from this date.' : null),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(icon: const Icon(Icons.event_outlined), onPressed: _pickDate),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: l.wax))),
        const SizedBox(height: 20),
        if (_busy) const LinearProgressIndicator(),
        FilledButton(onPressed: _pages.isEmpty || _busy ? null : _save, child: Text(_pages.length > 1 ? 'Save ${_pages.length} pages as PDF' : 'Save as PDF')),
        const SizedBox(height: 8),
        Text('Pages are joined as they are, with no quality loss, then encrypted with your vault key. Nothing leaves the phone.', style: TextStyle(fontSize: 12, color: l.muted)),
      ],
    );
  }
}
