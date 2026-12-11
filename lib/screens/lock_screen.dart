import 'dart:async';

import 'package:flutter/material.dart';
import '../services/biometric_unlock.dart';
import '../services/reminders.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'main_navigation_screen.dart';

/// Unlock / first-time setup / old-PIN upgrade screen.
class LockScreen extends StatefulWidget {
  /// Known state from app start; if null the screen looks it up itself.
  final VaultSecurityState? initialState;
  final VoidCallback? onThemeToggle;
  final bool isDarkMode;

  /// What to show once unlocked. Normally the whole app; autofill passes its picker.
  final WidgetBuilder? afterUnlock;

  const LockScreen({
    super.key,
    this.initialState,
    this.onThemeToggle,
    this.isDarkMode = true,
    this.afterUnlock,
  });

  @override
  State<LockScreen> createState() => _LockScreenState();
}

enum _Step { loading, create, unlock, legacyPin, legacyUpgrade }

class _LockScreenState extends State<LockScreen> {
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  _Step _step = _Step.loading;
  bool _busy = false;
  bool _obscure = true;
  String _error = '';
  DateTime? _blockedUntil;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final state = widget.initialState ?? await StorageService.instance.securityState();
    final blocked = await StorageService.instance.unlockBlockedUntil();
    if (!mounted) return;
    setState(() {
      _step = switch (state) {
        VaultSecurityState.notSetUp => _Step.create,
        VaultSecurityState.passphrase => _Step.unlock,
        VaultSecurityState.legacyPin => _Step.legacyPin,
      };
    });
    _setBlocked(blocked);
    if (_step == _Step.unlock && BiometricUnlock.instance.value) _tryFingerprint();
  }

  Future<void> _tryFingerprint() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    final ok = await BiometricUnlock.instance.unlock();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _openVault();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _setBlocked(DateTime? until) {
    _ticker?.cancel();
    setState(() => _blockedUntil = until);
    if (until == null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (DateTime.now().isAfter(until)) {
        t.cancel();
        setState(() {
          _blockedUntil = null;
          _error = '';
        });
      } else {
        setState(() {});
      }
    });
  }

  String _formatWait(Duration d) {
    if (d.inMinutes >= 1) return '${d.inMinutes}m ${d.inSeconds % 60}s';
    return '${d.inSeconds + 1}s';
  }

  void _openVault() {
    if (widget.afterUnlock != null) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: widget.afterUnlock!));
      return;
    }
    Reminders.instance.scheduleSoon();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => MainNavigationScreen(
          onThemeToggle: widget.onThemeToggle,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  String? _checkNewPassphrase() {
    final p = _passCtrl.text;
    final problem = PassphrasePolicy.validate(p);
    if (problem != null) return problem;
    if (p != _confirmCtrl.text) return 'The two passphrases do not match.';
    return null;
  }

  void _handleResult(UnlockResult r, String wrongText) {
    if (r.lockedUntil != null) {
      _setBlocked(r.lockedUntil);
      _error = 'Too many wrong attempts. Please wait before trying again.';
    } else {
      _error = wrongText;
    }
  }

  Future<void> _submit() async {
    if (_busy || _blockedUntil != null) return;
    final storage = StorageService.instance;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      switch (_step) {
        case _Step.loading:
          break;
        case _Step.create:
          final problem = _checkNewPassphrase();
          if (problem != null) {
            _error = problem;
            break;
          }
          await storage.createVault(_passCtrl.text);
          if (mounted) _openVault();
        case _Step.unlock:
          final r = await storage.unlock(_passCtrl.text);
          if (r.ok) {
            if (mounted) _openVault();
          } else {
            _handleResult(r, 'Incorrect passphrase.');
            _passCtrl.clear();
          }
        case _Step.legacyPin:
          final r = await storage.unlockLegacyPin(_passCtrl.text);
          _passCtrl.clear();
          if (r.ok) {
            _step = _Step.legacyUpgrade;
          } else {
            _handleResult(r, 'Incorrect PIN.');
          }
        case _Step.legacyUpgrade:
          final problem = _checkNewPassphrase();
          if (problem != null) {
            _error = problem;
            break;
          }
          await storage.completeLegacyMigration(_passCtrl.text);
          if (mounted) _openVault();
      }
    } catch (e) {
      _error = 'Could not open the vault: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final (title, subtitle) = switch (_step) {
      _Step.loading => ('FamilyVault', ''),
      _Step.create => (
          'Create a vault passphrase',
          'Your passphrase encrypts everything in this vault. It cannot be recovered if you forget it, so write it down somewhere safe.'
        ),
      _Step.unlock => ('Welcome back.', 'Everything inside is encrypted on this device. Enter your passphrase to open it.'),
      _Step.legacyPin => (
          'Security upgrade',
          'Enter your old PIN one last time. You will then choose a stronger passphrase.'
        ),
      _Step.legacyUpgrade => (
          'Choose a passphrase',
          'Your vault will be re-encrypted with AES-256. Use at least ${PassphrasePolicy.minLength} characters; a few random words works well.'
        ),
    };
    final isNew = _step == _Step.create || _step == _Step.legacyUpgrade;
    final isPin = _step == _Step.legacyPin;
    final blocked = _blockedUntil != null;

    final l = context.ledger;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: l.wax,
            border: Border.all(color: Color.alphaBlend(Colors.black.withAlpha(30), l.wax), width: 3),
          ),
          child: const Text('F',
              style: TextStyle(fontFamily: AppFonts.serif, fontStyle: FontStyle.italic, fontSize: 26, height: 1, color: Color(0xFFF4EFE6))),
        ),
        const SizedBox(height: 28),
        Text(title, style: theme.textTheme.displaySmall),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: theme.textTheme.bodyLarge?.copyWith(color: l.muted),
        ),
        const SizedBox(height: 24),
        if (_step == _Step.loading)
          const CircularProgressIndicator()
        else ...[
          TextField(
            key: const Key('passphraseField'),
            controller: _passCtrl,
            obscureText: _obscure,
            enabled: !_busy && !blocked,
            autofocus: true,
            keyboardType: isPin ? TextInputType.number : TextInputType.visiblePassword,
            autofillHints: isNew ? const [AutofillHints.newPassword] : const [AutofillHints.password],
            textInputAction: isNew ? TextInputAction.next : TextInputAction.done,
            onSubmitted: (_) => isNew ? null : _submit(),
            decoration: InputDecoration(
              labelText: isPin ? 'Old PIN' : (isNew ? 'New passphrase' : 'Passphrase'),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          if (isNew) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('confirmField'),
              controller: _confirmCtrl,
              obscureText: _obscure,
              enabled: !_busy,
              keyboardType: TextInputType.visiblePassword,
              autofillHints: const [AutofillHints.newPassword],
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Confirm passphrase'),
            ),
          ],
          if (_error.isNotEmpty || blocked) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withAlpha(25),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                blocked
                    ? 'Too many wrong attempts. Try again in ${_formatWait(_blockedUntil!.difference(DateTime.now()))}.'
                    : _error,
                style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              key: const Key('submitButton'),
              onPressed: _busy || blocked ? null : _submit,
              child: _busy
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: l.paper))
                  : Text(switch (_step) {
                      _Step.create => 'Create encrypted vault',
                      _Step.legacyUpgrade => 'Upgrade encryption',
                      _Step.legacyPin => 'Continue',
                      _ => 'Open the vault',
                    }),
            ),
          ),
          if (_step == _Step.unlock && BiometricUnlock.instance.value) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: TextButton.icon(
                key: const Key('fingerprintButton'),
                onPressed: _busy || blocked ? null : _tryFingerprint,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Use fingerprint'),
              ),
            ),
          ],
        ],
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(child: content),
            ),
          ),
        ),
      ),
    );
  }
}
