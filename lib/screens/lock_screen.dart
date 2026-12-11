import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../drive/drive_status.dart';
import '../drive/google_drive_account.dart';
import '../services/biometric_unlock.dart';
import '../services/reminders.dart';
import '../services/storage_service.dart';
import '../services/vault_crypto.dart';
import '../theme/app_theme.dart';
import 'main_navigation_screen.dart';
import 'recovery_code_screen.dart';

/// Unlock, first-time setup, restore on a new phone, and old-PIN upgrade.
///
/// Day to day the vault opens with the fingerprint (Android). The passphrase
/// is needed at setup and as a fallback; the recovery code (printed at setup)
/// replaces a forgotten passphrase. Google sign-in only reaches the user's
/// own Drive for backups: it never holds a key, so Google cannot read the
/// vault.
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

enum _Step { loading, welcome, create, unlock, recovery, restore, legacyPin, legacyUpgrade }

class _LockScreenState extends State<LockScreen> {
  static const _fingerprintOfferedKey = 'fingerprint_offer_shown';
  static const _recoveryOfferedKey = 'recovery_code_offer_shown';

  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  _Step _step = _Step.loading;
  bool _busy = false;
  bool _obscure = true;
  bool _hasRecovery = false;

  /// With fingerprint unlock on, the passphrase box stays hidden until asked.
  bool _showPassphrase = true;
  String _error = '';
  DateTime? _blockedUntil;
  Timer? _ticker;

  /// The backup chosen on the restore step, and where it came from.
  Uint8List? _restoreBytes;
  String _restoreLabel = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final storage = StorageService.instance;
    final state = widget.initialState ?? await storage.securityState();
    final blocked = await storage.unlockBlockedUntil();
    final hasRecovery = await storage.hasRecoveryCode();
    if (!mounted) return;
    setState(() {
      _hasRecovery = hasRecovery;
      _step = switch (state) {
        VaultSecurityState.notSetUp => _Step.welcome,
        VaultSecurityState.passphrase => _Step.unlock,
        VaultSecurityState.legacyPin => _Step.legacyPin,
      };
      _showPassphrase = !(_step == _Step.unlock && BiometricUnlock.instance.value);
    });
    _setBlocked(blocked);
    if (_step == _Step.unlock && BiometricUnlock.instance.value) _tryFingerprint();
  }

  void _go(_Step step) {
    _passCtrl.clear();
    _confirmCtrl.clear();
    setState(() {
      _step = step;
      _error = '';
      _showPassphrase = !(step == _Step.unlock && BiometricUnlock.instance.value);
    });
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
    if (ok) {
      _openVault();
    } else if (!BiometricUnlock.instance.value) {
      // The stored key no longer fits (vault restored or reset).
      setState(() {
        _showPassphrase = true;
        _error = 'Enter your passphrase once to turn the fingerprint back on.';
      });
    }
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

  // ---------------------------------------------------------------- after opening

  /// The short steps after the vault is open: show a new recovery code, offer
  /// the fingerprint, and (for a new vault) offer Google Drive backups.
  Future<void> _afterOpen({String? newRecoveryCode, bool isNew = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final storage = StorageService.instance;

    var code = newRecoveryCode;
    if (code == null && !isNew && !await storage.hasRecoveryCode() && !(prefs.getBool(_recoveryOfferedKey) ?? false)) {
      await prefs.setBool(_recoveryOfferedKey, true);
      if (!mounted) return;
      final yes = await _ask(
        'Make a recovery code?',
        'A recovery code opens your vault if you forget your passphrase or get a new phone. '
            'You print it or write it down once. It takes a minute.',
        yes: 'Make one',
      );
      if (yes) code = await storage.makeNewRecoveryCode();
    }
    if (code != null && mounted) {
      await Navigator.of(context).push(MaterialPageRoute<bool>(
        builder: (_) => RecoveryCodeScreen(code: code!, firstTime: true),
      ));
    }

    final bio = BiometricUnlock.instance;
    if (BiometricUnlock.supported && !bio.value && (isNew || !(prefs.getBool(_fingerprintOfferedKey) ?? false))) {
      await prefs.setBool(_fingerprintOfferedKey, true);
      if (!mounted) return;
      final yes = await _ask(
        'Open with your fingerprint?',
        'From now on, open FamilyVault with your fingerprint or face. You will only need your passphrase if that fails.',
        yes: 'Use fingerprint',
        no: 'Not now',
      );
      if (yes) {
        final err = await bio.enable();
        if (err != null && mounted) _snack(err);
      }
    } else if (bio.value && !isNew) {
      // Opened with the passphrase although the fingerprint is on: keep the
      // fingerprint's copy of the key current (it may be stale after a restore).
      if (_step == _Step.restore) await bio.enable();
    }

    final drive = GoogleDriveAccount.instance;
    await drive.restore();
    if (isNew && GoogleDriveConfig.isSet && !drive.isConnected && mounted) {
      final yes = await _ask(
        'Keep a copy in your Google Drive?',
        'Sign in with Google to keep an encrypted copy in your own Drive, so a lost phone loses nothing. '
            'It is locked with your passphrase before it leaves this device: Google cannot read it, and neither can we.',
        yes: 'Sign in with Google',
        no: 'Not now',
      );
      if (yes) {
        try {
          await drive.connect();
          await DriveAutoBackup.maybeRun(force: true);
        } catch (e) {
          if (mounted) _snack('Could not connect Google Drive: $e. You can do it later in Settings.');
        }
      }
    }
    if (mounted) _openVault();
  }

  Future<bool> _ask(String title, String body, {required String yes, String no = 'Later'}) async {
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    );
    return r ?? false;
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  // ---------------------------------------------------------------- restore

  Future<void> _pickDriveBackup() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final drive = GoogleDriveAccount.instance;
      await drive.restore();
      if (!drive.isConnected) await drive.connect();
      final backups = await drive.vault.listBackups();
      if (backups.isEmpty) {
        _error = 'There are no FamilyVault backups in ${drive.email}\'s Google Drive. Start a new vault instead.';
        return;
      }
      final newest = backups.first;
      _restoreBytes = await drive.vault.downloadBackup(newest.id);
      final when = newest.modifiedTime?.toLocal();
      _restoreLabel = when == null ? newest.name : 'Backup from ${'$when'.split('.').first}';
      _go(_Step.restore);
    } catch (e) {
      _error = 'Could not read your Google Drive: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBackupFile() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Choose a FamilyVault backup');
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!EncryptedBackupFile.looksLikeBackup(bytes)) {
      setState(() => _error = 'That file is not a FamilyVault backup (.fvbackup).');
      return;
    }
    _restoreBytes = bytes;
    _restoreLabel = files.first.name;
    _go(_Step.restore);
  }

  // ---------------------------------------------------------------- submit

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
        case _Step.welcome:
          break;
        case _Step.create:
          final problem = _checkNewPassphrase();
          if (problem != null) {
            _error = problem;
            break;
          }
          final code = await storage.createVault(_passCtrl.text);
          if (mounted) await _afterOpen(newRecoveryCode: code, isNew: true);
        case _Step.unlock:
          final r = await storage.unlock(_passCtrl.text);
          if (r.ok) {
            if (mounted) await _afterOpen();
          } else {
            _handleResult(r, 'Incorrect passphrase.');
            _passCtrl.clear();
          }
        case _Step.recovery:
          final r = await storage.unlockWithRecoveryCode(_passCtrl.text);
          if (r.ok) {
            if (!mounted) return;
            final pass = await askNewPassphrase(context,
                canCancel: false, message: 'Your recovery code worked. Choose a new passphrase to finish.');
            if (pass != null) await storage.setPassphraseAfterRecovery(pass);
            if (mounted) await _afterOpen();
          } else {
            _handleResult(r, 'That recovery code is not right. Check each group of five.');
          }
        case _Step.restore:
          final bytes = _restoreBytes;
          if (bytes == null) break;
          if (!KeyedBackupFile.isKeyed(bytes)) {
            _error = 'This is an older backup with its own password. Start a new vault first, '
                'then restore it in More > Backup.';
            break;
          }
          await storage.restoreKeyedBackup(bytes, _passCtrl.text.trim());
          if (!mounted) return;
          if (storage.needsNewPassphrase) {
            final pass = await askNewPassphrase(context,
                canCancel: false, message: 'You used your recovery code. Choose a new passphrase to finish.');
            if (pass != null) await storage.setPassphraseAfterRecovery(pass);
          }
          if (mounted) await _afterOpen();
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
          final code = await storage.makeNewRecoveryCode();
          if (mounted) await _afterOpen(newRecoveryCode: code);
      }
    } on VaultCryptoException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'Could not open the vault: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bio = BiometricUnlock.instance.value;

    final (title, subtitle) = switch (_step) {
      _Step.loading => ('FamilyVault', ''),
      _Step.welcome => (
          'Set up FamilyVault',
          'Everything you keep here is encrypted on this device. Only you and the family you choose can read it.'
        ),
      _Step.create => (
          'Choose a passphrase',
          'You type it once now. After this your fingerprint opens the vault, and you get a recovery code to print in case you ever forget it.'
        ),
      _Step.unlock => bio && !_showPassphrase
          ? ('Welcome back.', 'Touch the fingerprint sensor to open your vault.')
          : ('Welcome back.', 'Enter your passphrase to open your vault.'),
      _Step.recovery => (
          'Use your recovery code',
          'Type the 25-letter code from your recovery sheet. Dashes and spaces do not matter. You will then choose a new passphrase.'
        ),
      _Step.restore => (
          'Restore your vault',
          '$_restoreLabel. Enter your passphrase or your recovery code to open it.'
        ),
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

    Widget wide(Widget child) => SizedBox(width: double.infinity, height: 48, child: child);
    final spinner = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: l.paper));

    final errorBox = (_error.isNotEmpty || blocked)
        ? Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Container(
              width: double.infinity,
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
          )
        : const SizedBox.shrink();

    final List<Widget> body;
    if (_step == _Step.loading) {
      body = [const CircularProgressIndicator()];
    } else if (_step == _Step.welcome) {
      body = [
        wide(FilledButton(
          key: const Key('startNewButton'),
          onPressed: _busy ? null : () => _go(_Step.create),
          child: const Text('Start a new vault'),
        )),
        const SizedBox(height: 10),
        if (GoogleDriveConfig.isSet) ...[
          wide(OutlinedButton.icon(
            key: const Key('restoreDriveButton'),
            onPressed: _busy ? null : _pickDriveBackup,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_to_drive_outlined),
            label: const Text('Restore from Google Drive'),
          )),
          const SizedBox(height: 4),
        ],
        wide(TextButton(
          onPressed: _busy ? null : _pickBackupFile,
          child: const Text('Open a backup file'),
        )),
        errorBox,
      ];
    } else if (_step == _Step.unlock && !_showPassphrase) {
      body = [
        wide(FilledButton.icon(
          key: const Key('fingerprintButton'),
          onPressed: _busy || blocked ? null : _tryFingerprint,
          icon: _busy ? spinner : const Icon(Icons.fingerprint),
          label: const Text('Open with fingerprint'),
        )),
        const SizedBox(height: 8),
        wide(TextButton(
          key: const Key('usePassphraseButton'),
          onPressed: _busy ? null : () => setState(() => _showPassphrase = true),
          child: const Text('Use passphrase instead'),
        )),
        errorBox,
      ];
    } else {
      final isRecovery = _step == _Step.recovery;
      final isRestore = _step == _Step.restore;
      body = [
        TextField(
          key: const Key('passphraseField'),
          controller: _passCtrl,
          obscureText: _obscure && !isRecovery,
          enabled: !_busy && !blocked,
          autofocus: true,
          keyboardType: isPin ? TextInputType.number : TextInputType.visiblePassword,
          textCapitalization: isRecovery ? TextCapitalization.characters : TextCapitalization.none,
          autofillHints: isRecovery || isRestore
              ? null
              : (isNew ? const [AutofillHints.newPassword] : const [AutofillHints.password]),
          textInputAction: isNew ? TextInputAction.next : TextInputAction.done,
          onSubmitted: (_) => isNew ? null : _submit(),
          decoration: InputDecoration(
            labelText: isPin
                ? 'Old PIN'
                : isRecovery
                    ? 'Recovery code'
                    : isRestore
                        ? 'Passphrase or recovery code'
                        : (isNew ? 'New passphrase' : 'Passphrase'),
            hintText: isRecovery ? 'XXXXX-XXXXX-XXXXX-XXXXX-XXXXX' : null,
            suffixIcon: isRecovery
                ? null
                : IconButton(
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
        errorBox,
        const SizedBox(height: 20),
        wide(FilledButton(
          key: const Key('submitButton'),
          onPressed: _busy || blocked ? null : _submit,
          child: _busy
              ? spinner
              : Text(switch (_step) {
                  _Step.create => 'Create my vault',
                  _Step.legacyUpgrade => 'Upgrade encryption',
                  _Step.legacyPin => 'Continue',
                  _Step.restore => 'Restore',
                  _Step.recovery => 'Open with recovery code',
                  _ => 'Open the vault',
                }),
        )),
        if (_step == _Step.unlock && bio) ...[
          const SizedBox(height: 8),
          wide(TextButton.icon(
            key: const Key('fingerprintButton'),
            onPressed: _busy || blocked ? null : _tryFingerprint,
            icon: const Icon(Icons.fingerprint),
            label: const Text('Use fingerprint'),
          )),
        ],
        if (_step == _Step.unlock && _hasRecovery)
          wide(TextButton(
            key: const Key('forgotButton'),
            onPressed: _busy ? null : () => _go(_Step.recovery),
            child: const Text('Forgot your passphrase? Use your recovery code'),
          )),
        if (_step == _Step.recovery)
          wide(TextButton(onPressed: _busy ? null : () => _go(_Step.unlock), child: const Text('Back'))),
        if (_step == _Step.create || _step == _Step.restore)
          wide(TextButton(onPressed: _busy ? null : () => _go(_Step.welcome), child: const Text('Back'))),
      ];
    }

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
        Text(subtitle, style: theme.textTheme.bodyLarge?.copyWith(color: l.muted)),
        const SizedBox(height: 24),
        ...body,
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
