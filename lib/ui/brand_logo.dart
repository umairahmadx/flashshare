import 'package:flutter/material.dart';

/// The Flash Share brand mark from `assets/`. Uses the dark-background mark in
/// light mode and the light-background mark in dark mode so the rounded tile
/// always stays visible against the page surface.
class BrandLogo extends StatelessWidget {
  final double size;
  final double radius;

  const BrandLogo({super.key, this.size = 36, this.radius = 10});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        isDark ? 'assets/logo_dark.png' : 'assets/logo_light.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    );
  }
}
