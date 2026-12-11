import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/totp.dart';
import '../theme/app_theme.dart';

/// Shows the current 2-step code for a saved key, counting down, tap to copy.
class TotpCode extends StatefulWidget {
  final String secret;
  const TotpCode({super.key, required this.secret});

  @override
  State<TotpCode> createState() => _TotpCodeState();
}

class _TotpCodeState extends State<TotpCode> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.ledger;
    final totp = Totp.parse(widget.secret);
    if (totp == null) {
      return Text('That is not a valid 2-step key.', style: TextStyle(color: l.wax, fontSize: 13));
    }
    final now = DateTime.now();
    final code = totp.codeAt(now);
    final left = totp.secondsLeft(now);
    return InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: code));
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('2-step code copied')));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(Totp.grouped(code),
                style: TextStyle(fontFamily: AppFonts.mono, fontSize: 28, letterSpacing: 2, color: left <= 5 ? l.wax : null)),
            const Spacer(),
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(value: left / totp.period, strokeWidth: 3, color: left <= 5 ? l.wax : l.muted),
            ),
            const SizedBox(width: 8),
            Text('${left}s', style: TextStyle(color: l.muted, fontFeatures: AppFonts.tabular)),
          ],
        ),
      ),
    );
  }
}
