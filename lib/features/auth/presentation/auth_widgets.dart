import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_theme.dart';

/// Background of the login / register screens: a cool grey gradient with
/// blurred white paw prints (as on the splash screen). Dark mode swaps in the
/// app's dark ground with barely visible violet paws.
class AuthBackground extends StatelessWidget {
  const AuthBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pawTop = isDark
        ? AppTheme.accentOnDark.withValues(alpha: 0.05)
        : Colors.white.withValues(alpha: 0.35);
    final pawBottom = isDark
        ? AppTheme.accentOnDark.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.85);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: isDark
            ? AppTheme.gradientDark
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFE9ECF1), Color(0xFFF8F9FB)],
              ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 100,
            left: -5,
            child: _Paw(size: 105, angle: -30, color: pawTop),
          ),
          Positioned(
            top: 120,
            right: -42,
            child: _Paw(size: 95, angle: 20, color: pawTop),
          ),
          Positioned(
            left: -20,
            bottom: 110,
            child: _Paw(size: 100, angle: 25, color: pawBottom),
          ),
          Positioned(
            right: -20,
            bottom: 40,
            child: _Paw(size: 100, angle: -25, color: pawBottom),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _Paw extends StatelessWidget {
  const _Paw({required this.size, required this.angle, required this.color});

  final double size;

  /// Rotation in degrees.
  final double angle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Transform.rotate(
          angle: angle * math.pi / 180,
          child: SvgPicture.asset(
            'assets/icons/paw.svg',
            width: size,
            colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          ),
        ),
      ),
    );
  }
}

/// "FurryDiary" wordmark.
class AuthLogo extends StatelessWidget {
  const AuthLogo({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Text(
      'FurryDiary',
      style: GoogleFonts.pacifico(
        fontSize: 52,
        color: isDark ? AppTheme.accentOnDark : AppTheme.accent,
        shadows: isDark
            ? null
            : const [
                Shadow(
                  color: Colors.white,
                  offset: Offset(0, 2),
                  blurRadius: 16,
                ),
              ],
      ),
    );
  }
}

/// White rounded card holding the form. Inputs inside sit on the page
/// ground colour so they stand out from the card.
class AuthCard extends StatelessWidget {
  const AuthCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppTheme.accent.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Theme(
        data: theme.copyWith(
          inputDecorationTheme:
              theme.inputDecorationTheme.copyWith(fillColor: colors.ground),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// Error (or, with `isError: false`, success) message inside the form card.
class AuthMessageBox extends StatelessWidget {
  const AuthMessageBox(this.message, {super.key, this.isError = true});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isError
        ? colors.dangerFg
        : (isDark ? const Color(0xFF8BD6A0) : const Color(0xFF1E6B34));
    final bg = isError
        ? colors.dangerBg
        : (isDark ? const Color(0xFF16331F) : const Color(0xFFE3F4E8));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 20,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Don't have an account? Sign up" style row below the card.
class AuthSwitchRow extends StatelessWidget {
  const AuthSwitchRow({
    super.key,
    required this.question,
    required this.action,
    required this.onPressed,
  });

  final String question;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          question,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        TextButton(
          onPressed: onPressed,
          child: Text(
            action,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
