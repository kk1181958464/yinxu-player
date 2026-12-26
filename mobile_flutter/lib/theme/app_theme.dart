import 'package:material_ui/material_ui.dart';

class AppColors {
  static const bg = Color(0xFF08080A);
  static const bgShell = Color(0xFF08080A);
  static const bgContent = Color(0xFF111114);
  static const bgTopBar = Colors.transparent;
  static const bgTabBar = Colors.transparent;
  static const bgPlayer = Color(0xFF151519);

  static const surface1 = Color(0xFF16161A);
  static const surface2 = Color(0xFF1E1E23);
  static const surface3 = Color(0xFF2A2A30);
  static const dialogBg = Color(0xFF18181D);
  static const queueBg = Color(0xFF16161B);

  static const hover = Color(0x0EFFFFFF); // rgba(255,255,255,0.055)
  static const hoverStrong = Color(0x17FFFFFF); // rgba(255,255,255,0.09)
  static const hairline = Color(0x14FFFFFF); // rgba(255,255,255,0.08)
  static const hairlineStrong = Color(0x24FFFFFF); // rgba(255,255,255,0.14)

  static const text = Color(0xFFF5F5F7);
  static const text2 = Color(0xA8EBEBF5); // rgba(235,235,245,0.66)
  static const text3 = Color(0x80EBEBF5); // rgba(235,235,245,0.50)

  static const accent = Color(0xFFFA2D48);
  static const accentFill = Color(0xFFE0112E);
  static const accentFillHover = Color(0xFFD20F29);
  static const accentSoft = Color(0x24FA2D48); // rgba(250,45,72,0.14)
  static const errorText = Color(0xFFFF9AA4);
  static const success = Color(0xFF7AD6A8);
  static const successBright = Color(0xFF7DDEA0);
  static const warning = Color(0xFFFF9AA4);
}

ThemeData buildAppTheme() {
  const baseScheme = ColorScheme.dark(
    primary: AppColors.accentFill,
    onPrimary: Colors.white,
    secondary: AppColors.accent,
    onSecondary: Colors.white,
    surface: AppColors.surface1,
    onSurface: AppColors.text,
    error: AppColors.errorText,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: baseScheme,
    scaffoldBackgroundColor: AppColors.bgShell,
    canvasColor: AppColors.bgShell,
    dividerColor: AppColors.hairline,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.white.withValues(alpha: 0.05),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.dialogBg,
      contentTextStyle: const TextStyle(color: AppColors.text, fontSize: 12.5),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.hairline),
      ),
    ),
  );
}
