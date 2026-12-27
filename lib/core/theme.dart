import 'package:flutter/material.dart';

/// 应用主题 —— 清新运动风：翡翠绿主色 + 珊瑚橙点缀 + 暖白背景。
ThemeData lightTheme() => AppTheme._build();

const List<String> _cjkFallback = ['AppCJK'];

/// 全站颜色令牌（与 ThemeData 的色彩方案保持一致，供渐变/图表等直接引用）。
class AppColors {
  static const primary = Color(0xFF0E9F6E);
  static const primaryDark = Color(0xFF0A7D58);
  static const primarySoft = Color(0xFFD9F5E9);
  static const accent = Color(0xFFFF7A45);
  static const amber = Color(0xFFF5A524);
  static const blue = Color(0xFF3B82F6);
  static const bg = Color(0xFFF4F7F4);
  static const ink = Color(0xFF14231B);
  static const muted = Color(0xFF5F7066);
  static const border = Color(0xFFE1EAE4);
  static const surfaceSoft = Color(0xFFF2F7F3);
  static const protein = accent;
  static const fat = amber;
  static const carb = blue;
}

class AppTheme {
  static const seed = AppColors.primary;

  static ThemeData _build() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    );
    final scheme = baseScheme.copyWith(
      primary: AppColors.primary,
      onPrimary: Colors.white,
      primaryContainer: AppColors.primarySoft,
      onPrimaryContainer: const Color(0xFF043B27),
      secondary: AppColors.accent,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFFFE8DC),
      onSecondaryContainer: const Color(0xFF5C260A),
      tertiary: AppColors.amber,
      onTertiary: const Color(0xFF3D2A00),
      tertiaryContainer: const Color(0xFFFFF1D6),
      onTertiaryContainer: const Color(0xFF4C3400),
      surface: Colors.white,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      outline: const Color(0xFF78877E),
      outlineVariant: AppColors.border,
      error: const Color(0xFFD94A4A),
      onError: Colors.white,
      errorContainer: const Color(0xFFFDE3E2),
      onErrorContainer: const Color(0xFF5E1313),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF8FBF8),
      surfaceContainer: AppColors.surfaceSoft,
      surfaceContainerHigh: const Color(0xFFEAF1EC),
      surfaceContainerHighest: const Color(0xFFE4EDE7),
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      // Web 预览用运行时注册的 AppCJK 中文回退字体；Android 上走系统字体
      fontFamilyFallback: const ['AppCJK'],
      scaffoldBackgroundColor: AppColors.bg,
    );

    final textTheme = base.textTheme
        .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink)
        .copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        color: AppColors.ink,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: AppColors.ink,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.ink,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 18,
        color: AppColors.ink,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 15,
        color: AppColors.ink,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 14,
        color: AppColors.ink,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(
        fontSize: 15,
        height: 1.5,
        color: AppColors.ink,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.45,
        color: AppColors.ink,
      ),
      bodySmall: base.textTheme.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.4,
        color: AppColors.muted,
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 14,
      ),
      labelMedium: base.textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
      labelSmall: base.textTheme.labelSmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
      ),
    );

    final borderSide = BorderSide(color: AppColors.border);
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: borderSide,
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        toolbarHeight: 60,
        iconTheme: IconThemeData(color: AppColors.ink, size: 23),
        actionsIconTheme: IconThemeData(color: AppColors.ink, size: 23),
        titleTextStyle: TextStyle(fontFamilyFallback: _cjkFallback, 
          color: AppColors.ink,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: Colors.white,
        selectedColor: AppColors.primarySoft,
        checkmarkColor: AppColors.primary,
        showCheckmark: false,
        labelStyle: const TextStyle(fontFamilyFallback: _cjkFallback, 
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        secondaryLabelStyle: const TextStyle(fontFamilyFallback: _cjkFallback, 
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppColors.primaryDark,
        ),
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceSoft,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: Color(0xFFD94A4A)),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: Color(0xFFD94A4A), width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: Color(0xFF93A29A), fontSize: 14),
        labelStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: AppColors.muted, fontSize: 14),
        floatingLabelStyle: const TextStyle(fontFamilyFallback: _cjkFallback, 
          color: AppColors.primaryDark,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: AppColors.muted, fontSize: 11.5),
        errorStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: Color(0xFFD94A4A), fontSize: 11.5),
        prefixIconColor: AppColors.muted,
        suffixIconColor: AppColors.muted,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFC9D8D0),
          disabledForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primaryDark,
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primaryDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 3,
        highlightElevation: 5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
        extendedTextStyle: TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14, fontWeight: FontWeight.w700),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.primarySoft,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(fontFamilyFallback: _cjkFallback, 
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.primaryDark : AppColors.muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? AppColors.primary : AppColors.muted,
          );
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(fontFamilyFallback: _cjkFallback, 
          color: AppColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(fontFamilyFallback: _cjkFallback, 
          color: AppColors.muted,
          fontSize: 14,
          height: 1.5,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        modalBackgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        showDragHandle: true,
        dragHandleColor: Color(0xFFD3DFD8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1B2A23),
        contentTextStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500),
        actionTextColor: const Color(0xFF9EEBCB),
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 24,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: AppColors.primary,
        textColor: AppColors.ink,
        titleTextStyle: TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.ink),
        subtitleTextStyle: TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 12.5, height: 1.4, color: AppColors.muted),
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? AppColors.primary
                : Colors.white;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.ink;
          }),
          side: const WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.muted;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AppColors.primary
              : Colors.transparent;
        }),
        side: const BorderSide(color: AppColors.muted, width: 1.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? Colors.white
              : const Color(0xFFFDFEFD);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AppColors.primary
              : const Color(0xFFD5E0D9);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: Color(0xFFE4EDE7),
        circularTrackColor: Color(0xFFE4EDE7),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamilyFallback: _cjkFallback, fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.ink),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF24352C),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(fontFamilyFallback: _cjkFallback, color: Colors.white, fontSize: 12),
      ),
      iconTheme: const IconThemeData(color: AppColors.ink, size: 24),
    );
  }
}
