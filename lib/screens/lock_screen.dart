import 'package:flutter/material.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'main_navigation_screen.dart';

class LockScreen extends StatefulWidget {
  final bool isConfigured;
  final VoidCallback? onThemeToggle;
  final bool isDarkMode;

  const LockScreen({
    super.key,
    required this.isConfigured,
    this.onThemeToggle,
    this.isDarkMode = true,
  });

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _enteredPin = '';
  String _firstEnteredPin = '';
  bool _isConfirming = false;
  String _errorMessage = '';

  void _onDigitPressed(String digit) {
    if (_enteredPin.length < 6) {
      setState(() {
        _enteredPin += digit;
        _errorMessage = '';
      });

      if (_enteredPin.length == 4 || _enteredPin.length == 6) {
        _handleSubmit();
      }
    }
  }

  void _onBackspace() {
    if (_enteredPin.isNotEmpty) {
      setState(() {
        _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
        _errorMessage = '';
      });
    }
  }

  Future<void> _handleSubmit() async {
    if (!widget.isConfigured) {
      if (!_isConfirming) {
        if (_enteredPin.length < 4) return;
        setState(() {
          _firstEnteredPin = _enteredPin;
          _enteredPin = '';
          _isConfirming = true;
        });
      } else {
        if (_enteredPin == _firstEnteredPin) {
          await StorageService.instance.setupMasterPin(_enteredPin);
          await StorageService.instance.loadVaultBundle();
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => MainNavigationScreen(
                  onThemeToggle: widget.onThemeToggle,
                  isDarkMode: widget.isDarkMode,
                ),
              ),
            );
          }
        } else {
          setState(() {
            _errorMessage = 'PINs do not match. Try again.';
            _enteredPin = '';
            _firstEnteredPin = '';
            _isConfirming = false;
          });
        }
      }
    } else {
      final isValid = await StorageService.instance.verifyMasterPin(_enteredPin);
      if (isValid) {
        await StorageService.instance.loadVaultBundle();
        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => MainNavigationScreen(
                onThemeToggle: widget.onThemeToggle,
                isDarkMode: widget.isDarkMode,
              ),
            ),
          );
        }
      } else {
        if (_enteredPin.length >= 4) {
          setState(() {
            _errorMessage = 'Incorrect PIN. Please try again.';
            _enteredPin = '';
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWide = MediaQuery.of(context).size.width >= 600;
    final titleText = !widget.isConfigured
        ? (_isConfirming ? 'Confirm Master PIN' : 'Create Master PIN')
        : 'FamilyVault';

    final subtitleText = !widget.isConfigured
        ? (_isConfirming ? 'Re-enter your 4–6 digit PIN to confirm' : 'Set a local PIN to encrypt your family vault')
        : 'Enter your PIN to unlock your encrypted vault';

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
          child: const Icon(
            Icons.shield_rounded,
            size: 36,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          titleText,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitleText,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(4, (index) {
            final isFilled = index < _enteredPin.length;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: const EdgeInsets.symmetric(horizontal: 10),
              width: isFilled ? 16 : 14,
              height: isFilled ? 16 : 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isFilled ? theme.colorScheme.primary : Colors.transparent,
                border: Border.all(
                  color: isFilled
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                  width: 2,
                ),
              ),
            );
          }),
        ),
        if (_errorMessage.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.error.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _errorMessage,
              style: TextStyle(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
        const SizedBox(height: 32),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Column(
            children: [
              _buildKeyRow(['1', '2', '3']),
              const SizedBox(height: 14),
              _buildKeyRow(['4', '5', '6']),
              const SizedBox(height: 14),
              _buildKeyRow(['7', '8', '9']),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  SizedBox(
                    width: 68,
                    height: 68,
                    child: IconButton(
                      icon: Icon(
                        Icons.check_circle_rounded,
                        size: 28,
                        color: _enteredPin.length >= 4
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant.withAlpha(90),
                      ),
                      onPressed: _enteredPin.length >= 4 ? _handleSubmit : null,
                    ),
                  ),
                  _buildKeyButton('0'),
                  SizedBox(
                    width: 68,
                    height: 68,
                    child: IconButton(
                      icon: const Icon(Icons.backspace_outlined, size: 24),
                      onPressed: _onBackspace,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: isWide
                ? Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 36),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: content,
                      ),
                    ),
                  )
                : content,
          ),
        ),
      ),
    );
  }

  Widget _buildKeyRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits.map(_buildKeyButton).toList(),
    );
  }

  Widget _buildKeyButton(String digit) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 68,
      height: 68,
      child: Material(
        color: theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHighest,
        shape: CircleBorder(
          side: BorderSide(
            color: theme.dividerTheme.color ?? theme.colorScheme.outlineVariant,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _onDigitPressed(digit),
          child: Center(
            child: Text(
              digit,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
