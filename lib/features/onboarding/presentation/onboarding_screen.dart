import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../core/theme/app_theme.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageController = PageController();
  int _currentPage = 0;

  // Onboarding has 2 steps: language (0) and add-pet (1). Notification
  // permission is NOT requested here – it's asked lazily when the user sets the
  // first reminder (NotificationService.ensurePermission), with real context.
  static const _lastPage = 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _next() {
    if (_currentPage < _lastPage) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    await completeOnboarding();
    // Invalidate the provider so the router sees the new value immediately
    ref.invalidate(onboardingDoneProvider);
    if (mounted) context.go(AppRoutes.home);
  }

  Future<void> _finishAndAddPet() async {
    await completeOnboarding();
    ref.invalidate(onboardingDoneProvider);
    if (!mounted) return;
    // Go to home as the stack base, then push the form after a frame
    context.go(AppRoutes.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.push(AppRoutes.petAdd);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The app's lavender (or dark) ground with faint blurred paws: white on
    // the light ground, a barely-there violet tint on the dark one.
    final pawColor = isDark
        ? AppTheme.accentOnDark.withValues(alpha: 0.06)
        : AppTheme.accent.withValues(alpha: 0.07);

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: isDark ? AppTheme.gradientDark : AppTheme.gradientLight,
        ),
        child: Stack(
          children: [
            Positioned(
              top: 100,
              left: -5,
              child: _BackgroundPaw(size: 105, angle: -30, color: pawColor),
            ),
            Positioned(
              top: 120,
              right: -42,
              child: _BackgroundPaw(size: 95, angle: 20, color: pawColor),
            ),
            Positioned(
              left: -20,
              bottom: 110,
              child: _BackgroundPaw(size: 100, angle: 25, color: pawColor),
            ),
            Positioned(
              right: -20,
              bottom: 40,
              child: _BackgroundPaw(size: 100, angle: -25, color: pawColor),
            ),
            SafeArea(
              child: Column(
          children: [
            // Progress dots
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_lastPage + 1, (i) {
                  final isActive = i == _currentPage;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: isActive ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: isActive
                          ? colorScheme.primary
                          : colorScheme.primary.withValues(alpha: 0.25),
                    ),
                  );
                }),
              ),
            ),

            // Pages
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _currentPage = i),
                children: [
                  _Step1Language(l10n: l10n),
                  _Step2Pet(
                    l10n: l10n,
                    onAddPet: _finishAndAddPet,
                  ),
                ],
              ),
            ),

            // Navigation buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              child: Column(
                children: [
                  GradientButton(
                    onPressed: _next,
                    child: Text(
                      _currentPage == _lastPage
                          ? l10n.onboardingFinish
                          : l10n.onboardingNext,
                    ),
                  ),
                  // "Skip" advances to the next step; on the last step it makes
                  // no sense (there's "Get started").
                  if (_currentPage < _lastPage) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _next,
                      child: Text(
                        l10n.onboardingSkip,
                        style: TextStyle(
                            color: colorScheme.onSurface.withValues(alpha: 0.5)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Blurred paw used as background decoration.
class _BackgroundPaw extends StatelessWidget {
  const _BackgroundPaw({
    required this.size,
    required this.angle,
    required this.color,
  });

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

// ─── Shared animal icon with gradient + white glow ──────────────────────────

class _AnimalIcon extends StatelessWidget {
  const _AnimalIcon({required this.assetPath});
  final String assetPath;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 108,
      height: 108,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // White glow lifts the icon off the light ground; on the dark one
          // it would read as a grey smudge, so it is skipped there.
          if (!isDark)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: SvgPicture.asset(
                assetPath,
                width: 88,
                height: 88,
                colorFilter:
                    const ColorFilter.mode(Colors.white, BlendMode.srcIn),
              ),
            ),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? const [AppTheme.accentOnDark, AppTheme.accentBright]
                  : const [AppTheme.accentBright, AppTheme.accent],
            ).createShader(bounds),
            blendMode: BlendMode.srcIn,
            child: SvgPicture.asset(
              assetPath,
              width: 88,
              height: 88,
              colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Step 1: Language ───────────────────────────────────────────────────────

class _Step1Language extends ConsumerWidget {
  const _Step1Language({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const SizedBox(height: 32),
          const _AnimalIcon(assetPath: 'assets/images/species/cat.svg'),
          const SizedBox(height: 32),
          Text(
            l10n.onboardingStep1Title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.onboardingStep1Subtitle,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.65),
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 40),
          const _LanguageOption(label: 'Polski', languageCode: 'pl'),
          const SizedBox(height: 12),
          const _LanguageOption(label: 'English', languageCode: 'en'),
        ],
      ),
    );
  }
}

class _LanguageOption extends ConsumerWidget {
  const _LanguageOption({required this.label, required this.languageCode});

  final String label;
  final String languageCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      localeProvider.select((l) => l.languageCode == languageCode),
    );
    final colorScheme = Theme.of(context).colorScheme;

    // White rounded card like the rest of the app; the selected one gets an
    // accent border and a check.
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () => setLocale(ref, Locale(languageCode)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.onSurface,
                    ),
              ),
              const Spacer(),
              if (selected)
                Icon(Icons.check_circle, color: colorScheme.primary, size: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Step 2: Add a pet ──────────────────────────────────────────────────────

class _Step2Pet extends StatelessWidget {
  const _Step2Pet({required this.l10n, required this.onAddPet});

  final AppLocalizations l10n;
  final VoidCallback onAddPet;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const SizedBox(height: 32),
          const _AnimalIcon(assetPath: 'assets/images/species/rabbit.svg'),
          const SizedBox(height: 32),
          Text(
            l10n.onboardingStep2Title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.onboardingStep2Subtitle,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 40),
          OutlinedButton.icon(
            onPressed: onAddPet,
            icon: SvgPicture.asset(
              'assets/icons/paw.svg',
              width: 20,
              height: 20,
              colorFilter: ColorFilter.mode(
                colorScheme.primary,
                BlendMode.srcIn,
              ),
            ),
            label: Text(l10n.petAddButton),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 52),
              backgroundColor: colorScheme.surface,
              side: BorderSide(color: colorScheme.primary, width: 1.5),
              textStyle: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
