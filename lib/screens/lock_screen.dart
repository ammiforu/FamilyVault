import 'dart:async';

import 'package:flutter/material.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'main_navigation_screen.dart';

/// Unlock / first-time setup / old-PIN upgrade screen.
class LockScreen extends StatefulWidget {
  /// Known state from app start; if null the screen looks it up itself.
  final VaultSecurityState? initialState;
  final VoidCallback? onThemeToggle;
  final bool isDarkMode;

  const LockScreen({
    super.key,
    this.initialState,
    this.onThemeToggle,
    this.isDarkMode = true,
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
    final isWide = MediaQuery.of(context).size.width >= 600;

    final (title, subtitle) = switch (_step) {
      _Step.loading => ('FamilyVault', ''),
      _Step.create => (
          'Create a vault passphrase',
          'Your passphrase encrypts everything in this vault. It cannot be recovered if you forget it, so write it down somewhere safe.'
        ),
      _Step.unlock => ('FamilyVault', 'Enter your passphrase to unlock your encrypted vault'),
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

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppTheme.forestPrimary, AppTheme.emeraldAccent],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: AppTheme.emeraldAccent.withAlpha(45),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(Icons.shield_rounded, size: 36, color: Colors.white),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
              border: const OutlineInputBorder(),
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
              decoration: const InputDecoration(labelText: 'Confirm passphrase', border: OutlineInputBorder()),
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
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              key: const Key('submitButton'),
              onPressed: _busy || blocked ? null : _submit,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(isNew ? Icons.lock_rounded : Icons.lock_open_rounded),
              label: Text(switch (_step) {
                _Step.create => 'Create encrypted vault',
                _Step.legacyUpgrade => 'Upgrade encryption',
                _Step.legacyPin => 'Continue',
                _ => 'Unlock',
              }),
            ),
          ),
        ],
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: isWide
                  ? Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 32),
                        child: AutofillGroup(child: content),
                      ),
                    )
                  : AutofillGroup(child: content),
            ),
          ),
        ),
      ),
    );
  }
}
