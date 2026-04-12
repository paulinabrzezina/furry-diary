import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class PawSvgIcon extends StatelessWidget {
  const PawSvgIcon({super.key, this.size = 24, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurface;
    return SvgPicture.asset(
      'assets/icons/paw.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
    );
  }
}
