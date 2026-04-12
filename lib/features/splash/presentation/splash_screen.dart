import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final AnimationController _loaderController;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final Animation<double> _progress;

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
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _progress = CurvedAnimation(
      parent: _loaderController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _loaderController.dispose();
    super.dispose();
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
                // Paw centered at right edge of fill, clamped inside bar
                final pawLeft = (fillWidth - 22).clamp(0.0, barWidth - 22.0);

                return SizedBox(
                  height: 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Bar — background + fill fully clipped together
                      Positioned(
                        top: 14,
                        left: 0,
                        width: barWidth,
                        height: 16,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Stack(
                            children: [
                              // Background
                              Container(color: const Color(0xFF5E3B81)),
                              // Fill (grows left → right, never overflows clip)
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
                      // Glow — mirrors fill but outside the clip so shadow is visible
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
                                  color: const Color(0xFFC997F3).withOpacity(0.6),
                                  blurRadius: 14,
                                  spreadRadius: 3,
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Paw — outside the clip so it can float above the bar
                      Positioned(
                        left: pawLeft,
                        top: 0,
                        child: Transform.rotate(
                          angle: 30 * math.pi / 180,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Rozmyta kopia — symulacja cienia
                              Transform.translate(
                                offset: const Offset(2, 5),
                                child: RepaintBoundary(
                                  child: ImageFiltered(
                                    imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                                    child: SvgPicture.asset(
                                      'assets/icons/paw.svg',
                                      width: 36,
                                      colorFilter: ColorFilter.mode(
                                        const Color(0xFF5E1FA8).withOpacity(0.5),
                                        BlendMode.srcIn,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Właściwa ikona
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
            const Text(
              'Loading...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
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
            // Above logo — left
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
                        Colors.white.withOpacity(0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Above logo — right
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
                        Colors.white.withOpacity(0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Background paw — bottom-left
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
                        Colors.white.withOpacity(0.1),
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Background paw — bottom-right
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
                        Colors.white.withOpacity(0.1),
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
                            color: const Color(0xFFD4A8FF).withOpacity(0.15),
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
