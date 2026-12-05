import 'package:flutter/material.dart';

enum AsmThemePreset {
  purple,
  blue,
  green,
  gold,
  orange,
  red,
  black,
  accounting,
  cyberNeon,
  crimsonRose,
}

enum AsmSurfaceStyle {
  glass,
  neoClean,
  flatSharp,
}

enum AsmHomeLayout {
  bento,
  executive,
  classic,
}

class AsmTheme {
  static Color seedColor(AsmThemePreset preset) {
    switch (preset) {
      case AsmThemePreset.purple:
        return const Color(0xFF7C3AED);
      case AsmThemePreset.blue:
        return const Color(0xFF2563EB);
      case AsmThemePreset.green:
        return const Color(0xFF059669);
      case AsmThemePreset.gold:
        return const Color(0xFFD97706);
      case AsmThemePreset.orange:
        return const Color(0xFFEA580C);
      case AsmThemePreset.red:
        return const Color(0xFFDC2626);
      case AsmThemePreset.black:
        return const Color(0xFF334155);
      case AsmThemePreset.accounting:
        return const Color(0xFF0F766E);
      case AsmThemePreset.cyberNeon:
        return const Color(0xFF4F46E5);
      case AsmThemePreset.crimsonRose:
        return const Color(0xFFE11D48);
    }
  }

  static List<Color> heroGradient(AsmThemePreset preset, bool isDark) {
    switch (preset) {
      case AsmThemePreset.purple:
        return isDark
            ? [const Color(0xFF4C1D95), const Color(0xFF312E81)]
            : [const Color(0xFF7C3AED), const Color(0xFF4F46E5)];
      case AsmThemePreset.blue:
        return isDark
            ? [const Color(0xFF1E3A8A), const Color(0xFF0F172A)]
            : [const Color(0xFF2563EB), const Color(0xFF0284C7)];
      case AsmThemePreset.green:
        return isDark
            ? [const Color(0xFF064E3B), const Color(0xFF0F172A)]
            : [const Color(0xFF059669), const Color(0xFF0D9488)];
      case AsmThemePreset.gold:
        return isDark
            ? [const Color(0xFF78350F), const Color(0xFF1C1917)]
            : [const Color(0xFFD97706), const Color(0xFFB45309)];
      case AsmThemePreset.orange:
        return isDark
            ? [const Color(0xFF7C2D12), const Color(0xFF18181B)]
            : [const Color(0xFFEA580C), const Color(0xFFDC2626)];
      case AsmThemePreset.red:
        return isDark
            ? [const Color(0xFF7F1D1D), const Color(0xFF18181B)]
            : [const Color(0xFFDC2626), const Color(0xFF9F1239)];
      case AsmThemePreset.black:
        return isDark
            ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
            : [const Color(0xFF1E293B), const Color(0xFF334155)];
      case AsmThemePreset.accounting:
        return isDark
            ? [const Color(0xFF134E4A), const Color(0xFF0F172A)]
            : [const Color(0xFF0F766E), const Color(0xFF0284C7)];
      case AsmThemePreset.cyberNeon:
        return [const Color(0xFF312E81), const Color(0xFF0E7490)];
      case AsmThemePreset.crimsonRose:
        return isDark
            ? [const Color(0xFF881337), const Color(0xFF1E1B4B)]
            : [const Color(0xFFE11D48), const Color(0xFF9333EA)];
    }
  }

  static String presetLabel(AsmThemePreset preset, bool isAr) {
    switch (preset) {
      case AsmThemePreset.purple:
        return isAr ? 'ليلكي ملكي 2026' : 'Royal Violet 2026';
      case AsmThemePreset.blue:
        return isAr ? 'ياقوتي محيطي' : 'Ocean Sapphire';
      case AsmThemePreset.green:
        return isAr ? 'زمردي تنفيذي' : 'Executive Mint';
      case AsmThemePreset.gold:
        return isAr ? 'كهرماني ذهبي' : 'Desert Amber';
      case AsmThemePreset.orange:
        return isAr ? 'مرجاني تجاري' : 'Commerce Coral';
      case AsmThemePreset.red:
        return isAr ? 'أحمر قيادي' : 'Executive Crimson';
      case AsmThemePreset.black:
        return isAr ? 'أوبسيديان ليلي' : 'Pro Obsidian';
      case AsmThemePreset.accounting:
        return isAr ? 'تيل محاسبي' : 'Ledger Teal';
      case AsmThemePreset.cyberNeon:
        return isAr ? 'سايبر نيون' : 'Cyber Indigo';
      case AsmThemePreset.crimsonRose:
        return isAr ? 'وردي عصري' : 'Modern Rose';
    }
  }

  static String surfaceLabel(AsmSurfaceStyle style, bool isAr) {
    switch (style) {
      case AsmSurfaceStyle.glass:
        return isAr ? 'زجاجي متوهج (Glass 2026)' : 'Frosted Glass 2026';
      case AsmSurfaceStyle.neoClean:
        return isAr ? 'نيو-مورفيك ناعم' : 'Neo-Clean Elevated';
      case AsmSurfaceStyle.flatSharp:
        return isAr ? 'مسطح هندسي Minimal' : 'Flat Minimal Sharp';
    }
  }

  static String layoutLabel(AsmHomeLayout layout, bool isAr) {
    switch (layout) {
      case AsmHomeLayout.bento:
        return isAr ? 'شبكة Bento 2026' : 'Bento Grid 2026';
      case AsmHomeLayout.executive:
        return isAr ? 'بطاقات تنفيذية' : 'Executive Cards';
      case AsmHomeLayout.classic:
        return isAr ? 'قائمة حديثة' : 'Modern List';
    }
  }

  static BoxDecoration glassBox(
    BuildContext context, {
    required AsmSurfaceStyle surfaceStyle,
    required double radius,
    Color? accent,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tint = accent ?? theme.colorScheme.primary;

    switch (surfaceStyle) {
      case AsmSurfaceStyle.glass:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [tint.withOpacity(0.16), const Color(0xFF172033).withOpacity(0.92)]
                : [Colors.white, tint.withOpacity(0.05)],
          ),
          border: Border.all(
            color: isDark ? tint.withOpacity(0.28) : tint.withOpacity(0.16),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: tint.withOpacity(isDark ? 0.14 : 0.08),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        );
      case AsmSurfaceStyle.neoClean:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: isDark ? const Color(0xFF1A2234) : Colors.white,
          border: Border.all(
            color: isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.05),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.25 : 0.07),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        );
      case AsmSurfaceStyle.flatSharp:
        return BoxDecoration(
          borderRadius: BorderRadius.circular(radius * 0.6),
          color: isDark ? const Color(0xFF141B29) : const Color(0xFFFDFEFE),
          border: Border.all(
            color: theme.colorScheme.outlineVariant,
            width: 1.2,
          ),
        );
    }
  }

  static ThemeData build({
    required Brightness brightness,
    required AsmThemePreset preset,
    AsmSurfaceStyle surfaceStyle = AsmSurfaceStyle.glass,
    double cornerRadius = 18.0,
    bool compactDensity = false,
  }) {
    final seed = seedColor(preset);
    final isDark = brightness == Brightness.dark;
    final bgSurface = isDark
        ? (preset == AsmThemePreset.black || preset == AsmThemePreset.cyberNeon
            ? const Color(0xFF090D16)
            : const Color(0xFF0F172A))
        : const Color(0xFFF4F7FB);

    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      surface: bgSurface,
    );

    final cardColor = isDark
        ? (preset == AsmThemePreset.black || preset == AsmThemePreset.cyberNeon
            ? const Color(0xFF121927)
            : const Color(0xFF182235))
        : Colors.white;

    final effectiveRadius = surfaceStyle == AsmSurfaceStyle.flatSharp ? (cornerRadius * 0.55) : cornerRadius;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bgSurface,
      visualDensity: compactDensity ? VisualDensity.compact : VisualDensity.standard,
      cardTheme: CardTheme(
        color: cardColor,
        elevation: surfaceStyle == AsmSurfaceStyle.neoClean && !isDark ? 2 : 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(effectiveRadius),
          side: BorderSide(
            color: surfaceStyle == AsmSurfaceStyle.glass
                ? seed.withOpacity(isDark ? 0.25 : 0.14)
                : (isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.06)),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? Colors.white.withOpacity(0.05) : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          borderSide: BorderSide(color: colorScheme.outlineVariant.withOpacity(0.7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          borderSide: BorderSide(color: seed, width: 1.6),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compactDensity ? 10 : 14,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 18,
            vertical: compactDensity ? 10 : 14,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 18,
            vertical: compactDensity ? 10 : 14,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(effectiveRadius * 0.78),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compactDensity ? 10 : 13,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardColor,
        indicatorColor: seed.withOpacity(isDark ? 0.28 : 0.14),
        elevation: 6,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? seed : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(effectiveRadius * 0.7),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cardColor,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.08),
      ),
    );
  }
}
