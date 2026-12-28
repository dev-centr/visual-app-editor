import 'package:flutter/material.dart';

class Bench {
  static const bg = Color(0xFF14181B);
  static const panel = Color(0xFF1D2428);
  static const panelAlt = Color(0xFF232B30);
  static const panelHover = Color(0xFF283238);
  static const rail = Color(0xFF101315);
  static const border = Color(0xFF2E373D);
  static const borderSubtle = Color(0xFF242C31);
  static const accent = Color(0xFF4B8BFF);
  static const accentSoft = Color(0x284B8BFF);
  static const text = Color(0xFFE6EAED);
  static const muted = Color(0xFF8A969E);
  static const canvas = Color(0xFF0E1113);

  static const success = Color(0xFF3FB950);
  static const warning = Color(0xFFE3B341);
  static const danger = Color(0xFFF85149);

  static const uiFamily = 'Roboto';
  static const uiFallback = ['Segoe UI', 'SF Pro Text', 'Ubuntu', 'sans-serif'];
  static const monoFamily = 'Consolas';
  static const monoFallback = ['Menlo', 'DejaVu Sans Mono', 'monospace'];

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: panel,
    ).copyWith(
      primary: accent,
      onPrimary: const Color(0xFF0A1426),
      surface: panel,
      surfaceContainerHighest: panelAlt,
      outline: border,
      error: danger,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: uiFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      dividerColor: border,
      visualDensity: VisualDensity.compact,
    );

    final textTheme = base.textTheme.apply(
      fontFamily: uiFamily,
      bodyColor: text,
      displayColor: text,
    );

    TextStyle uiStyle({
      double? fontSize,
      FontWeight? fontWeight,
      Color? color,
    }) =>
        TextStyle(
          fontFamily: uiFamily,
          fontFamilyFallback: uiFallback,
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
        );

    return base.copyWith(
      textTheme: textTheme,
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: panelAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        hintStyle: uiStyle(color: muted, fontSize: 12),
        labelStyle: uiStyle(color: muted, fontSize: 12),
        floatingLabelStyle: uiStyle(color: muted, fontSize: 11.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: danger),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: borderSubtle),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return const Color(0xFF0A1426);
          return muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return panelAlt;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return border;
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: border),
        ),
        titleTextStyle: uiStyle(color: text, fontSize: 16, fontWeight: FontWeight.w600),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: panelAlt,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: border),
        ),
        textStyle: uiStyle(color: text, fontSize: 12.5),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: const WidgetStatePropertyAll(false),
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) || states.contains(WidgetState.dragged)) {
            return muted.withValues(alpha: 0.55);
          }
          return border.withValues(alpha: 0.85);
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: const Color(0xFF0A1426),
          disabledBackgroundColor: panelAlt,
          disabledForegroundColor: muted.withValues(alpha: 0.7),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: uiStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: uiStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: uiStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
          side: const WidgetStatePropertyAll(BorderSide(color: border)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return accentSoft;
            return Colors.transparent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return text;
            return muted;
          }),
          textStyle: WidgetStatePropertyAll(uiStyle(fontSize: 12, fontWeight: FontWeight.w500)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: muted,
          hoverColor: text.withValues(alpha: 0.08),
          highlightColor: accent.withValues(alpha: 0.14),
          disabledForegroundColor: muted.withValues(alpha: 0.35),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: panelAlt,
        selectedColor: accentSoft,
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        labelStyle: uiStyle(fontSize: 11.5, color: text),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1, space: 1),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 350),
        decoration: BoxDecoration(
          color: const Color(0xFF0C0F12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border),
        ),
        textStyle: uiStyle(color: text, fontSize: 11.5),
      ),
    );
  }
}
