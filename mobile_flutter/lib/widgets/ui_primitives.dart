import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'cover_art.dart';

enum AppBtnVariant { primary, secondary, ghost, glass }

class AppButton extends StatelessWidget {
  final String label;
  final Widget? icon;
  final VoidCallback? onPressed;
  final AppBtnVariant variant;
  final double height;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final bool block;
  final bool showDot;

  const AppButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = AppBtnVariant.secondary,
    this.height = 32,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.fontSize = 12,
    this.block = false,
    this.showDot = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    Color bg;
    Color fg;
    Border? border;

    switch (variant) {
      case AppBtnVariant.primary:
        bg = AppColors.accentFill;
        fg = Colors.white;
        border = null;
        break;
      case AppBtnVariant.secondary:
        bg = Colors.white.withValues(alpha: 0.09);
        fg = AppColors.text;
        border = null;
        break;
      case AppBtnVariant.ghost:
        bg = Colors.transparent;
        fg = AppColors.text2;
        border = Border.all(color: AppColors.hairline, width: 1);
        break;
      case AppBtnVariant.glass:
        bg = Colors.white.withValues(alpha: 0.13);
        fg = Colors.white;
        border = Border.all(color: Colors.white.withValues(alpha: 0.14), width: 1);
        break;
    }

    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Ink(
            height: height,
            width: block ? double.infinity : null,
            padding: padding,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: border,
            ),
            child: Row(
              mainAxisSize: block ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  IconTheme(
                    data: IconThemeData(color: fg, size: fontSize + 2),
                    child: icon!,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.05,
                  ),
                ),
                if (showDot) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accent.withValues(alpha: 0.28),
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: 40,
        height: 24,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? AppColors.accentFill : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 18,
            height: 18,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EqualizerBars extends StatefulWidget {
  const EqualizerBars({super.key});

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _barHeight(double t, double phase) {
    final v = (t + phase) % 1.0;
    final tri = v < 0.5 ? v * 2 : (1.0 - v) * 2;
    return 0.35 + 0.65 * Curves.easeInOut.transform(tri);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        return SizedBox(
          height: 13,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(_barHeight(_ctrl.value, 0.0)),
              const SizedBox(width: 2),
              _bar(_barHeight(_ctrl.value, 0.22)),
              const SizedBox(width: 2),
              _bar(_barHeight(_ctrl.value, 0.44)),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(double factor) {
    return Container(
      width: 2,
      height: 13 * factor,
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}

class MediaCardTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String cover;
  final double size;
  final VoidCallback onTap;

  const MediaCardTile({
    super.key,
    required this.title,
    this.subtitle = '',
    this.cover = '',
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: size,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x42000000),
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: CoverArt(
                url: cover,
                size: size,
                radius: 8,
                imageSize: 320,
                fallbackName: title,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.text2,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class StatePanel extends StatelessWidget {
  final IconData? icon;
  final String? title;
  final String description;
  final Widget? action;
  final bool compact;

  const StatePanel({
    super.key,
    this.icon,
    this.title,
    required this.description,
    this.action,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: 18,
        vertical: compact ? 30 : 40,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 28, color: AppColors.text3),
            const SizedBox(height: 10),
          ],
          if (title != null && title!.isNotEmpty) ...[
            Text(
              title!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.text2,
              fontSize: 12,
              height: 1.6,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}

class FormErrorBanner extends StatelessWidget {
  final String message;
  const FormErrorBanner({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 15, color: AppColors.errorText),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.errorText,
                fontSize: 11.8,
                height: 1.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MobileTopBar extends StatelessWidget {
  final String title;
  final bool showBack;
  final VoidCallback? onBack;
  final bool showSearch;
  final VoidCallback? onSearch;
  final VoidCallback? onAvatar;
  final String avatarUrl;
  final String displayName;

  const MobileTopBar({
    super.key,
    required this.title,
    this.showBack = false,
    this.onBack,
    this.showSearch = true,
    this.onSearch,
    this.onAvatar,
    required this.avatarUrl,
    required this.displayName,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 顶部系统状态栏区域使用纯深黑底，与下方导航栏和首页内容清晰分层
        if (topInset > 0)
          Container(
            height: topInset,
            color: AppColors.bg,
          ),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: const BoxDecoration(
            color: Color(0xFF121216),
            border: Border(
              top: BorderSide(color: Color(0x0DFFFFFF), width: 0.5),
              bottom: BorderSide(color: AppColors.hairline, width: 1),
            ),
          ),
          child: Row(
            children: [
              if (showBack)
                GestureDetector(
                  onTap: onBack,
                  behavior: HitTestBehavior.opaque,
                  child: const SizedBox(
                    width: 34,
                    height: 36,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        Icons.chevron_left_rounded,
                        color: AppColors.text2,
                        size: 26,
                      ),
                    ),
                  ),
                )
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.asset(
                    'assets/brand-mark.png',
                    width: 24,
                    height: 24,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              if (showSearch)
                GestureDetector(
                  onTap: onSearch,
                  behavior: HitTestBehavior.opaque,
                  child: const SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(
                      Icons.search_rounded,
                      color: AppColors.text2,
                      size: 21,
                    ),
                  ),
                ),
              const SizedBox(width: 2),
              GestureDetector(
                onTap: onAvatar,
                child: CoverArt(
                  url: avatarUrl,
                  size: 30,
                  circular: true,
                  imageSize: 120,
                  fallbackName: displayName,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
