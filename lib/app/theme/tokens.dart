import 'package:flutter/material.dart';

/// Tokens from DESIGN.md front-matter (the values the 12 exported screens actually render).
class OmniColors {
  static const surface = Color(0xFF0B1326);
  static const surfaceLow = Color(0xFF131B2E);
  static const surfaceContainer = Color(0xFF171F33);
  static const surfaceHigh = Color(0xFF222A3D);
  static const surfaceHighest = Color(0xFF2D3449);
  static const onSurface = Color(0xFFDAE2FD);
  static const onSurfaceVariant = Color(0xFFC7C4D8);
  static const outline = Color(0xFF918FA1);
  static const outlineVariant = Color(0xFF464555);
  static const primary = Color(0xFFC3C0FF);
  static const primaryContainer = Color(0xFF4F46E5);
  static const secondary = Color(0xFFD0BCFF);
  static const tertiary = Color(0xFF4EDEA3); // emerald accent
  static const error = Color(0xFFFFB4AB);
  static const warning = Color(0xFFF59E0B);
  static const violet = Color(0xFF8B5CF6);
  static const hairline = Color(0x14F8FAFC); // rgba(248,250,252,.08)
}

class OmniSpace {
  static const xs = 4.0, sm = 8.0, md = 16.0, lg = 24.0, xl = 40.0;
  static const gutter = 12.0, margin = 16.0, marginWide = 32.0;
}

class OmniRadius {
  static const sm = 6.0, base = 8.0, lg = 16.0, xl = 24.0;
}

class OmniBreakpoints {
  static const tablet = 768.0, desktop = 1024.0, maxContent = 1440.0;
}

class OmniMotion {
  static const fast = Duration(milliseconds: 150);
  static const base = Duration(milliseconds: 250);
  static const curve = Curves.easeOutCubic;
}
