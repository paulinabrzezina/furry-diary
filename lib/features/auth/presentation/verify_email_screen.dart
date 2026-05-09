import 'dart:math' as math;
import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/providers/onboarding_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../../../shared/widgets/gradient_button.dart';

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

  Future<void> _sendInitialEmail() async {
    try {
      await ref.read(authRepositoryProvider).sendEmailVerification();
    } catch (_) {
      // Błąd ignorowany — użytkownik może użyć przycisku "Wyślij ponownie"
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
        // E-mail potwierdzony — wchodzimy dalej; router sprawdzi onboarding
        context.go(AppRoutes.home);
      } else {
        setState(() {
          _message = AppLocalizations.of(context).verifyEmailNotVerified;
          _messageIsError = true;
        });
      }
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
    } on FirebaseAuthException catch (_) {
      if (!mounted) return;
      setState(() {
        _message = AppLocalizations.of(context).commonError;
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
            // Łapki w tle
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
                      const SizedBox(height: 48),

                      // Treść
                      Text(
                        l10n.verifyEmailBody,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),

                      // Adres e-mail — pogrubiony, jedna linia
                      Text(
                        _email,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),

                      // Podpowiedź o spamie
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.info_outline,
                              size: 14,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.4)),
                          const SizedBox(width: 4),
                          Text(
                            l10n.verifyEmailSpamHint,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 32),

                      // Komunikat (sukces lub błąd)
                      if (_message != null) ...[
                        Text(
                          _message!,
                          style: TextStyle(
                            color: _messageIsError
                                ? theme.colorScheme.error
                                : Colors.green.shade700,
                            fontWeight: FontWeight.w500,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Przycisk: potwierdziłem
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
                      const SizedBox(height: 12),

                      // Wyślij ponownie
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
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Wyloguj
                      TextButton(
                        onPressed: _logout,
                        child: Text(
                          l10n.verifyEmailLogout,
                          style: TextStyle(
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
