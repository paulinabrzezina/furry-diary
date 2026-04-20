import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_button.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageController = PageController();
  int _currentPage = 0;

  bool? _notificationsGranted;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _next() {
    if (_currentPage < 2) {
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
    // Invalidate provider tak żeby router natychmiast widział nową wartość
    ref.invalidate(onboardingDoneProvider);
    if (mounted) context.go(AppRoutes.home);
  }

  Future<void> _finishAndAddPet() async {
    await completeOnboarding();
    ref.invalidate(onboardingDoneProvider);
    if (!mounted) return;
    // Przechodzimy do home jako bazy stosu, a po klatce pushujemy formularz
    context.go(AppRoutes.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.push(AppRoutes.petAdd);
    });
  }

  Future<void> _requestNotifications() async {
    final status = await Permission.notification.request();
    setState(() => _notificationsGranted = status.isGranted);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;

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
            SafeArea(
              child: Column(
          children: [
            // Kropki postępu
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(3, (i) {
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

            // Strony
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _currentPage = i),
                children: [
                  _Step1Language(l10n: l10n),
                  _Step2Notifications(
                    l10n: l10n,
                    granted: _notificationsGranted,
                    onRequest: _requestNotifications,
                  ),
                  _Step3Pet(
                    l10n: l10n,
                    onAddPet: _finishAndAddPet,
                  ),
                ],
              ),
            ),

            // Przyciski nawigacji
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                children: [
                  GradientButton(
                    onPressed: _next,
                    child: Text(
                      _currentPage == 2 ? l10n.onboardingFinish : l10n.onboardingNext,
                    ),
                  ),
                  // "Pomiń" na krokach 1 i 2 przechodzi do następnego kroku;
                  // na kroku 3 nie ma sensu (jest "Zaczynamy")
                  if (_currentPage < 2) ...[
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

// ─── Shared animal icon with gradient + white glow ──────────────────────────

class _AnimalIcon extends StatelessWidget {
  const _AnimalIcon({required this.assetPath});
  final String assetPath;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 108,
      height: 108,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: SvgPicture.asset(
              assetPath,
              width: 88,
              height: 88,
              colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
            ),
          ),
          ShaderMask(
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colorScheme.primary, const Color(0xFF571C90)],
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

// ─── Krok 1: Język ──────────────────────────────────────────────────────────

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
          _LanguageOption(label: 'Polski', languageCode: 'pl'),
          const SizedBox(height: 12),
          _LanguageOption(label: 'English', languageCode: 'en'),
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

    return GestureDetector(
      onTap: () => setLocale(ref, Locale(languageCode)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colorScheme.primary : colorScheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
          color: selected ? colorScheme.primary.withValues(alpha: 0.08) : null,
        ),
        child: Row(
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.normal,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurface,
                  ),
            ),
            const Spacer(),
            if (selected)
              Icon(Icons.check_circle, color: colorScheme.primary, size: 22),
          ],
        ),
      ),
    );
  }
}

// ─── Krok 2: Powiadomienia ───────────────────────────────────────────────────

class _Step2Notifications extends StatelessWidget {
  const _Step2Notifications({
    required this.l10n,
    required this.granted,
    required this.onRequest,
  });

  final AppLocalizations l10n;
  final bool? granted;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const SizedBox(height: 32),
          const _AnimalIcon(assetPath: 'assets/images/species/dog.svg'),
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
          if (granted == null)
            OutlinedButton.icon(
              onPressed: onRequest,
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(l10n.onboardingStep2Allow),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          else if (granted == true)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle, color: Colors.green.shade600),
                const SizedBox(width: 8),
                Text(
                  l10n.onboardingStep2Allowed,
                  style: TextStyle(
                      color: Colors.green.shade700,
                      fontWeight: FontWeight.w600),
                ),
              ],
            )
          else
            Text(
              l10n.onboardingStep2Denied,
              style: TextStyle(color: colorScheme.error),
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }
}

// ─── Krok 3: Dodaj zwierzaka ─────────────────────────────────────────────────

class _Step3Pet extends StatelessWidget {
  const _Step3Pet({required this.l10n, required this.onAddPet});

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
            l10n.onboardingStep3Title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.onboardingStep3Subtitle,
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
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
