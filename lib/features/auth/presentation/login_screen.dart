import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_button.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../../../core/theme/app_theme.dart';
import 'auth_widgets.dart';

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

  // Brute-force protection – lockout after consecutive failed attempts
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  Timer? _unlockTimer;

  static const _maxAttempts = 5;
  static const _lockDurations = [30, 120, 300]; // seconds: 30s, 2min, 5min
  static const _kPrefAttempts = 'auth_failed_attempts';
  static const _kPrefLockedUntil = 'auth_locked_until_ms';

  bool get _isLocked =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  /// Rebuilds when the lockout ends – nothing else does, and the sign-in
  /// button stayed disabled until some unrelated setState.
  void _scheduleUnlock() {
    _unlockTimer?.cancel();
    final until = _lockedUntil;
    if (until == null) return;
    final wait = until.difference(DateTime.now());
    if (wait.isNegative) return;
    _unlockTimer = Timer(wait, () {
      if (mounted) setState(() {});
    });
  }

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
    _scheduleUnlock();
  }

  void _recordFailure() {
    _failedAttempts++;
    if (_failedAttempts >= _maxAttempts) {
      final lockIndex = ((_failedAttempts - _maxAttempts) ~/ _maxAttempts)
          .clamp(0, _lockDurations.length - 1);
      final duration = _lockDurations[lockIndex];
      _lockedUntil = DateTime.now().add(Duration(seconds: duration));
      _scheduleUnlock();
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
    _unlockTimer?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  /// Sign-in error codes caused by what the user typed (or by the lockout) –
  /// expected, so they aren't reported to Crashlytics.
  static const _expectedSignInErrors = {
    'user-not-found',
    'wrong-password',
    'invalid-credential',
    'invalid-email',
    'too-many-requests',
  };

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
    } on FirebaseAuthException catch (e, st) {
      if (!mounted) return;
      // Offline isn't a wrong password – it must not count towards the lock.
      if (isNetworkError(e)) {
        debugPrint('sign-in failed: [${e.code}] ${e.message}');
        setState(() => _errorMessage = l10n.commonNoConnection);
        return;
      }
      if (_expectedSignInErrors.contains(e.code)) {
        debugPrint('sign-in failed: [${e.code}] ${e.message}');
      } else {
        // Ends in the generic message – the cause must reach Crashlytics.
        reportError(e, st, 'Sign-in failed');
      }
      _recordFailure();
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
    } catch (e, st) {
      reportError(e, st, 'Sign-in failed');
      if (mounted) {
        setState(() => _errorMessage = isNetworkError(e)
            ? l10n.commonNoConnection
            : l10n.authErrorGeneric);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() { _googleLoading = true; _errorMessage = null; });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on GoogleAccountLinkingRequired catch (e) {
      if (!mounted) return;
      setState(() => _googleLoading = false);
      await _showLinkingDialog(e.email, e.googleCredential);
    } on Exception catch (e, st) {
      // The details go to Crashlytics, not on screen (raw, not localized).
      reportError(e, st, 'Google sign-in failed');
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      setState(() => _errorMessage =
          isNetworkError(e) ? l10n.commonNoConnection : l10n.authErrorGeneric);
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  Future<void> _showLinkingDialog(String email, OAuthCredential googleCredential) async {
    final l10n = AppLocalizations.of(context);
    final passwordCtrl = TextEditingController();
    bool loading = false;
    String? dialogError;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10n.authLinkAccountTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.authLinkAccountBody(email)),
              const SizedBox(height: 16),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(labelText: l10n.authPassword),
                onSubmitted: (_) async {
                  if (loading || passwordCtrl.text.isEmpty) return;
                  setDialogState(() { loading = true; dialogError = null; });
                  try {
                    await ref.read(authRepositoryProvider).linkGoogleToEmailAccount(
                      email: email,
                      password: passwordCtrl.text,
                      googleCredential: googleCredential,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                  } on Exception catch (e) {
                    setDialogState(() {
                      loading = false;
                      dialogError = e is FirebaseAuthException &&
                              (e.code == 'wrong-password' || e.code == 'invalid-credential')
                          ? l10n.authErrorWrongPassword
                          : l10n.authErrorGeneric;
                    });
                  }
                },
              ),
              if (dialogError != null) ...[
                const SizedBox(height: 8),
                Text(dialogError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
              ],
            ],
          ),
          actions: [
            DialogActions(
              cancelLabel: l10n.commonCancel,
              actionLabel: l10n.authLinkAccountButton,
              loading: loading,
              onCancel: () => Navigator.pop(ctx),
              onAction: () async {
                if (passwordCtrl.text.isEmpty) return;
                setDialogState(() { loading = true; dialogError = null; });
                try {
                  await ref.read(authRepositoryProvider).linkGoogleToEmailAccount(
                    email: email,
                    password: passwordCtrl.text,
                    googleCredential: googleCredential,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                } on Exception catch (e) {
                  setDialogState(() {
                    loading = false;
                    dialogError = e is FirebaseAuthException &&
                            (e.code == 'wrong-password' || e.code == 'invalid-credential')
                        ? l10n.authErrorWrongPassword
                        : l10n.authErrorGeneric;
                  });
                }
              },
            ),
          ],
        ),
      ),
    );
    passwordCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = AppColors.of(context);

    return Scaffold(
      body: AuthBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: AuthLogo()),
                    const SizedBox(height: 40),

                    AuthCard(
                      children: [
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
                        const SizedBox(height: 14),

                        // Password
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

                        // Forgotten password
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => _showResetDialog(context, l10n),
                            child: Text(
                              l10n.authForgotPassword,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),

                        // Error message
                        if (_errorMessage != null) ...[
                          AuthMessageBox(_errorMessage!),
                          const SizedBox(height: 12),
                        ],
                        const SizedBox(height: 4),

                        // Login button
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
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Separator
                    Row(
                      children: [
                        Expanded(child: Divider(color: colors.outlineSoft)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            l10n.authOrSeparator,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: colors.outlineSoft)),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Google button
                    OutlinedButton(
                      onPressed: (_loading || _googleLoading) ? null : _signInWithGoogle,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 52),
                        backgroundColor: theme.colorScheme.surface,
                        foregroundColor: theme.colorScheme.onSurface,
                        side: BorderSide(color: colors.outlineSoft),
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
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 12),

                    // Link to registration
                    AuthSwitchRow(
                      question: l10n.authNoAccount,
                      action: l10n.authRegisterLink,
                      onPressed: () => context.go(AppRoutes.register),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showResetDialog(
      BuildContext context, AppLocalizations l10n) async {
    final ctrl = TextEditingController(text: _emailCtrl.text);
    final formKey = GlobalKey<FormState>();
    var sending = false;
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
          StatefulBuilder(
            builder: (ctx, setDialogState) => DialogActions(
              cancelLabel: l10n.commonCancel,
              actionLabel: l10n.authResetPasswordButton,
              loading: sending,
              onCancel: () => Navigator.pop(ctx),
              onAction: () async {
                if (!formKey.currentState!.validate()) return;
                final messenger = ScaffoldMessenger.of(context);
                setDialogState(() => sending = true);
                final error = await _sendPasswordReset(ctrl.text.trim(), l10n);
                if (ctx.mounted) setDialogState(() => sending = false);
                if (error != null) {
                  // Keep the dialog open so the user can retry.
                  messenger.showSnackBar(SnackBar(content: Text(error)));
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  messenger.showSnackBar(
                    SnackBar(content: Text(l10n.authResetPasswordSent)),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Sends the reset e-mail; returns an error message, or null on success.
  Future<String?> _sendPasswordReset(
      String email, AppLocalizations l10n) async {
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
      return null;
    } on FirebaseAuthException catch (e, st) {
      switch (e.code) {
        // Same answer as for an existing account – don't reveal which
        // e-mails are registered.
        case 'user-not-found':
          return null;
        case 'invalid-email':
          return l10n.authErrorInvalidEmail;
        case 'too-many-requests':
          return l10n.authTooManyAttemptsBlocked;
      }
      reportError(e, st, 'Password reset e-mail failed');
      return errorMessage(l10n, e);
    } catch (e, st) {
      reportError(e, st, 'Password reset e-mail failed');
      return errorMessage(l10n, e);
    }
  }
}
