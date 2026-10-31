import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../core/theme/app_theme.dart';
import 'auth_widgets.dart';

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _checkLoading = false;
  bool _resendLoading = false;
  String? _message;
  bool _messageIsError = false;

  String get _email => ref.read(authRepositoryProvider).currentUser?.email ?? '';

  @override
  void initState() {
    super.initState();
    _sendInitialEmail();
  }

  static const _kPrefSentAt = 'verify_email_sent_at_ms';

  /// Sends the e-mail when the screen opens – but not on every cold start of
  /// an unverified user: that hit Firebase's `too-many-requests`, and then
  /// "Send again" failed too. "Send again" itself is never throttled here.
  Future<void> _sendInitialEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = '${_kPrefSentAt}_${_email.toLowerCase()}';
      final last = prefs.getInt(key) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < const Duration(hours: 1).inMilliseconds) return;
      await ref.read(authRepositoryProvider).sendEmailVerification();
      await prefs.setInt(key, now);
    } catch (_) {
      // Error ignored – the user can use the "Send again" button
    }
  }

  Future<void> _check() async {
    setState(() {
      _checkLoading = true;
      _message = null;
    });
    try {
      final verified = await ref.read(authRepositoryProvider).reloadAndCheckVerified();
      if (!mounted) return;
      if (verified) {
        // E-mail confirmed – proceed; the router will check onboarding
        context.go(AppRoutes.home);
      } else {
        setState(() {
          _message = AppLocalizations.of(context).verifyEmailNotVerified;
          _messageIsError = true;
        });
      }
    } catch (e, st) {
      // Offline, or the account was disabled/deleted – used to escape
      // unhandled (a fatal in Crashlytics) with no message for the user.
      reportError(e, st, 'E-mail verification check failed');
      if (!mounted) return;
      setState(() {
        _message = errorMessage(AppLocalizations.of(context), e);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _checkLoading = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resendLoading = true;
      _message = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendEmailVerification();
      if (!mounted) return;
      setState(() {
        _message = AppLocalizations.of(context).verifyEmailResent;
        _messageIsError = false;
      });
    } catch (e, st) {
      if (e is! FirebaseAuthException || e.code != 'too-many-requests') {
        reportError(e, st, 'Resending the verification e-mail failed');
      }
      if (!mounted) return;
      setState(() {
        _message = errorMessage(AppLocalizations.of(context), e);
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _resendLoading = false);
    }
  }

  Future<void> _logout() async {
    await ref.read(authRepositoryProvider).signOut();
    if (mounted) context.go(AppRoutes.login);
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AuthLogo()),
                  const SizedBox(height: 40),

                  AuthCard(
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.mark_email_unread_outlined,
                              size: 30,
                              color: theme.colorScheme.onPrimaryContainer),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        l10n.verifyEmailTitle,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.verifyEmailBody,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),

                      // E-mail address – bold, single line, on a soft pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: colors.ground,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _email,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Spam hint
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(Icons.info_outline,
                                size: 14,
                                color: theme.colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              l10n.verifyEmailSpamHint,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Message (success or error)
                      if (_message != null) ...[
                        AuthMessageBox(_message!, isError: _messageIsError),
                        const SizedBox(height: 14),
                      ],

                      // Button: I confirmed
                      GradientButton(
                        onPressed: _checkLoading ? null : _check,
                        child: _checkLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Text(l10n.verifyEmailCheck),
                      ),
                      const SizedBox(height: 10),

                      // Send again
                      OutlinedButton.icon(
                        onPressed: _resendLoading ? null : _resend,
                        icon: _resendLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_outlined, size: 18),
                        label: Text(l10n.verifyEmailResend),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                          side: BorderSide(color: colors.outlineSoft),
                          textStyle: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Log out
                  Center(
                    child: TextButton.icon(
                      onPressed: _logout,
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: Text(
                        l10n.verifyEmailLogout,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
