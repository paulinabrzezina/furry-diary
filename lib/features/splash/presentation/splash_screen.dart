import 'dart:math' as math;
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/migration_service.dart';
import '../../pets/data/pet_repository.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final AnimationController _loaderController;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<double> _progress;

  bool _imagesCached = false;

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fade = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _fadeController, curve: Curves.easeOutBack),
    );
    _fadeController.forward();

    _loaderController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5000),
    )..forward();

    _progress = Tween<double>(begin: 0.0, end: 0.99).animate(
      CurvedAnimation(
        parent: _loaderController,
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _loaderController.dispose();
    super.dispose();
  }

  void _precachePetPhotos(List<dynamic> pets) {
    if (_imagesCached) return;
    _imagesCached = true;
    for (final pet in pets) {
      final url = pet.photoUrl as String?;
      if (url != null && url.isNotEmpty) {
        // Downloads to the disk cache (persists across sessions) and decodes
        // into memory – ready immediately once loaded. Offline the download
        // fails; without onError that was reported as a fatal crash.
        precacheImage(
          CachedNetworkImageProvider(url),
          context,
          onError: (e, _) => debugPrint('pet photo precache failed: $e'),
        );
      }
    }
  }

  Widget _buildLoader() {
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final barWidth = constraints.maxWidth;
                final fillWidth = barWidth * _progress.value;
                final pawLeft = (fillWidth - 22).clamp(0.0, barWidth - 22.0);

                return SizedBox(
                  height: 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 14,
                        left: 0,
                        width: barWidth,
                        height: 16,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Stack(
                            children: [
                              Container(color: const Color(0xFF5E3B81)),
                              Positioned(
                                left: 0,
                                top: 0,
                                width: fillWidth,
                                height: 16,
                                child: Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [Color(0xFFC997F3), Color(0xFFEBDCF8)],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (fillWidth > 0)
                        Positioned(
                          top: 14,
                          left: 0,
                          width: fillWidth,
                          height: 16,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFC997F3).withValues(alpha: 0.6),
                                  blurRadius: 14,
                                  spreadRadius: 3,
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        left: pawLeft,
                        top: 0,
                        child: Transform.rotate(
                          angle: 30 * math.pi / 180,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Transform.translate(
                                offset: const Offset(2, 5),
                                child: RepaintBoundary(
                                  child: ImageFiltered(
                                    imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                                    child: SvgPicture.asset(
                                      'assets/icons/paw.svg',
                                      width: 36,
                                      colorFilter: ColorFilter.mode(
                                        const Color(0xFF5E1FA8).withValues(alpha: 0.5),
                                        BlendMode.srcIn,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SvgPicture.asset(
                                'assets/icons/paw.svg',
                                width: 36,
                                colorFilter: const ColorFilter.mode(
                                  Color(0xFFEFD8F7),
                                  BlendMode.srcIn,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Run the one-time data migration to the shared model.
    ref.watch(dataMigrationProvider);

    final pets = ref.watch(petsStreamProvider).valueOrNull ?? [];
    if (pets.isNotEmpty) _precachePetPhotos(pets);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFBE8DE9), Color(0xFF571C90), Color(0xFF250D4B)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: 70,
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
                        Colors.white.withValues(alpha: 0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 90,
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
                        Colors.white.withValues(alpha: 0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: -20,
              bottom: 50,
              child: RepaintBoundary(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Transform.rotate(
                    angle: 25 * math.pi / 180,
                    child: SvgPicture.asset(
                      'assets/icons/paw.svg',
                      width: 100,
                      colorFilter: ColorFilter.mode(
                        Colors.white.withValues(alpha: 0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -20,
              bottom: -20,
              child: RepaintBoundary(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Transform.rotate(
                    angle: -25 * math.pi / 180,
                    child: SvgPicture.asset(
                      'assets/icons/paw.svg',
                      width: 100,
                      colorFilter: ColorFilter.mode(
                        Colors.white.withValues(alpha: 0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 210,
              left: 0,
              right: 0,
              child: FadeTransition(
                opacity: _fade,
                child: ScaleTransition(
                  scale: _scale,
                  child: Text(
                    'FurryDiary',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.pacifico(
                      color: Colors.white,
                      fontSize: 52,
                      shadows: [const Shadow(color: Color(0x22000000), offset: Offset(1, 2), blurRadius: 3)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              left: 170,
              right: -60,
              child: Align(
                alignment: Alignment.center,
                child: FadeTransition(
                  opacity: _fade,
                  child: RepaintBoundary(
                    child: Container(
                      height: 380,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(200),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFD4A8FF).withValues(alpha: 0.15),
                            blurRadius: 60,
                            spreadRadius: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.center,
              child: FadeTransition(
                opacity: _fade,
                child: ScaleTransition(
                  scale: _scale,
                  child: Image.asset(
                    'assets/images/animals.png',
                    scale: 1.0,
                    filterQuality: FilterQuality.none,
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 170,
              left: 58,
              right: 58,
              child: _buildLoader(),
            ),
            const Positioned(
              bottom: 32,
              left: 0,
              right: 0,
              child: Text(
                'Version 1.0.0',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF9C7EC6),
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
