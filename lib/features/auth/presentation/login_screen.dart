import 'dart:math' as math;
import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_button.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _loading = false;
  bool _googleLoading = false;
  String? _errorMessage;
  bool _obscurePassword = true;

  // Ochrona przed brute-force — blokada po kolejnych nieudanych próbach
  int _failedAttempts = 0;
  DateTime? _lockedUntil;

  static const _maxAttempts = 5;
  static const _lockDurations = [30, 120, 300]; // sekundy: 30s, 2min, 5min
  static const _kPrefAttempts = 'auth_failed_attempts';
  static const _kPrefLockedUntil = 'auth_locked_until_ms';

  bool get _isLocked =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  String _lockMessage(AppLocalizations l10n) {
    final remaining = _lockedUntil!.difference(DateTime.now());
    final secs = remaining.inSeconds + 1;
    if (secs >= 60) {
      final mins = (secs / 60).ceil();
      return l10n.authTooManyAttemptsMins(mins);
    }
    return l10n.authTooManyAttemptsSecs(secs);
  }

  Future<void> _loadLockState() async {
    final prefs = await SharedPreferences.getInstance();
    final attempts = prefs.getInt(_kPrefAttempts) ?? 0;
    final lockedUntilMs = prefs.getInt(_kPrefLockedUntil) ?? 0;
    if (!mounted) return;
    setState(() {
      _failedAttempts = attempts;
      if (lockedUntilMs > 0) {
        _lockedUntil = DateTime.fromMillisecondsSinceEpoch(lockedUntilMs);
      }
    });
  }

  void _recordFailure() {
    _failedAttempts++;
    if (_failedAttempts >= _maxAttempts) {
      final lockIndex = ((_failedAttempts - _maxAttempts) ~/ _maxAttempts)
          .clamp(0, _lockDurations.length - 1);
      final duration = _lockDurations[lockIndex];
      _lockedUntil = DateTime.now().add(Duration(seconds: duration));
    }
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt(_kPrefAttempts, _failedAttempts);
      prefs.setInt(_kPrefLockedUntil,
          _lockedUntil?.millisecondsSinceEpoch ?? 0);
    });
  }

  Future<void> _clearLockState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPrefAttempts);
    await prefs.remove(_kPrefLockedUntil);
  }

  @override
  void initState() {
    super.initState();
    _loadLockState();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);

    if (_isLocked) {
      setState(() => _errorMessage = _lockMessage(l10n));
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).signIn(
            email: _emailCtrl.text.trim(),
            password: _passwordCtrl.text,
          );
      _failedAttempts = 0;
      _lockedUntil = null;
      _clearLockState().ignore();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      _recordFailure();
      ref.read(authRepositoryProvider).logFailedAttempt(_emailCtrl.text.trim()).ignore();
      setState(() {
        _errorMessage = _isLocked
            ? _lockMessage(l10n)
            : switch (e.code) {
                'user-not-found' ||
                'wrong-password' ||
                'invalid-credential' =>
                  l10n.authErrorInvalidCredentials,
                'invalid-email' => l10n.authErrorInvalidEmail,
                'too-many-requests' => l10n.authTooManyAttemptsBlocked,
                _ => l10n.authErrorGeneric,
              };
      });
    } catch (_) {
      if (mounted) setState(() => _errorMessage = l10n.authErrorGeneric);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _googleLoading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on Exception catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = AppLocalizations.of(context).authErrorGeneric);
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE8D0FF), Color(0xFFF8F0FF)],
          ),
        ),
        child: Stack(
        children: [
          // Łapki w tle — identyczne jak na splash screenie
          Positioned(
            top: 100,
            left: -5,
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Transform.rotate(
                  angle: -30 * math.pi / 180,
                  child: SvgPicture.asset(
                    'assets/icons/paw.svg',
                    width: 105,
                    colorFilter: ColorFilter.mode(
                      Colors.white.withValues(alpha: 0.35),
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 120,
            right: -42,
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Transform.rotate(
                  angle: 20 * math.pi / 180,
                  child: SvgPicture.asset(
                    'assets/icons/paw.svg',
                    width: 95,
                    colorFilter: ColorFilter.mode(
                      Colors.white.withValues(alpha: 0.35),
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: -20,
            bottom: 110,
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Transform.rotate(
                  angle: 25 * math.pi / 180,
                  child: SvgPicture.asset(
                    'assets/icons/paw.svg',
                    width: 100,
                    colorFilter: ColorFilter.mode(
                      Colors.white.withValues(alpha: 0.85),
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: -20,
            bottom: 40,
            child: RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                child: Transform.rotate(
                  angle: -25 * math.pi / 180,
                  child: SvgPicture.asset(
                    'assets/icons/paw.svg',
                    width: 100,
                    colorFilter: ColorFilter.mode(
                      Colors.white.withValues(alpha: 0.85),
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Treść
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Logo
                      Text(
                        'FurryDiary',
                    style: GoogleFonts.pacifico(
                      fontSize: 52,
                      color: const Color(0xFF571C90),
                      shadows: const [
                        Shadow(
                          color: Colors.white,
                          offset: Offset(0, 2),
                          blurRadius: 16,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 72),

                  // Email
                  TextFormField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: l10n.authEmail,
                      prefixIcon: const Icon(Icons.email_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return l10n.authErrorInvalidEmail;
                      final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
                      if (!emailRegex.hasMatch(v.trim())) return l10n.authErrorInvalidEmail;
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Hasło
                  TextFormField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: l10n.authPassword,
                      prefixIcon: const Icon(Icons.lock_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                        onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    validator: (v) => (v == null || v.isEmpty)
                        ? l10n.authErrorWeakPassword
                        : null,
                  ),
                  const SizedBox(height: 8),

                  // Zapomniane hasło
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _showResetDialog(context, l10n),
                      child: Text(l10n.authForgotPassword),
                    ),
                  ),

                  // Komunikat błędu
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(_errorMessage!,
                        style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 12),

                  // Przycisk logowania
                  GradientButton(
                    onPressed: (_loading || _isLocked) ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(l10n.authLoginButton),
                  ),
                  const SizedBox(height: 12),

                  // Separator
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          l10n.authOrSeparator,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Przycisk Google
                  OutlinedButton(
                    onPressed: (_loading || _googleLoading) ? null : _signInWithGoogle,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFDDDDDD)),
                    ),
                    child: _googleLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SvgPicture.asset(
                                'assets/icons/google.svg',
                                width: 20,
                                height: 20,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                l10n.authContinueWithGoogle,
                                style: const TextStyle(
                                  color: Color(0xFF3C4043),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),

                  // Link do rejestracji
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(l10n.authNoAccount),
                      TextButton(
                        onPressed: () => context.go(AppRoutes.register),
                        child: Text(l10n.authRegisterLink),
                      ),
                    ],
                  ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Future<void> _showResetDialog(
      BuildContext context, AppLocalizations l10n) async {
    final ctrl = TextEditingController(text: _emailCtrl.text);
    final formKey = GlobalKey<FormState>();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.authForgotPassword),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: ctrl,
            keyboardType: TextInputType.emailAddress,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.authEmail),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return l10n.formFieldRequired;
              if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) {
                return l10n.authErrorInvalidEmail;
              }
              return null;
            },
          ),
        ),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.authResetPasswordButton,
            onCancel: () => Navigator.pop(ctx),
            onAction: () async {
              if (!formKey.currentState!.validate()) return;
              final messenger = ScaffoldMessenger.of(context);
              await ref
                  .read(authRepositoryProvider)
                  .sendPasswordResetEmail(ctrl.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.authResetPasswordSent)),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
