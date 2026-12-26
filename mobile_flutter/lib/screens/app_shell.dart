import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/playlist.dart';
import '../providers/app_provider.dart';
import '../providers/player_provider.dart';
import '../providers/vip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/mini_player_bar.dart';
import '../widgets/ui_primitives.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'login_screen.dart';
import 'playlist_screen.dart';
import 'search_screen.dart';
import 'vip_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // 与 MobileTabBar.vue 保持完全一致的 Tab 顺序：0 首页, 1 搜索, 2 会员, 3 我的
  int _tab = 0;
  PlaylistItem? _openedPlaylist;

  void _selectTab(int idx) {
    setState(() {
      _openedPlaylist = null;
      _tab = idx;
    });
  }

  void _openPlaylist(PlaylistItem pl) {
    setState(() {
      _openedPlaylist = pl;
      _tab = 3;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();

    if (!app.ready) {
      return const _BootScreen();
    }

    if (!app.apiReady) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.errorText, size: 34),
                const SizedBox(height: 12),
                const Text(
                  '音乐服务未连接',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  app.bootError.isNotEmpty ? app.bootError : '无法连接音乐服务，请稍后重试',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.text2, fontSize: 13, height: 1.6),
                ),
                const SizedBox(height: 18),
                AppButton(
                  label: '重新连接',
                  variant: AppBtnVariant.primary,
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  fontSize: 13,
                  onPressed: () => app.retryBootstrap(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (!app.loggedIn) {
      return const LoginScreen();
    }

    final hasQueue = context.select<PlayerProvider, bool>((p) => p.currentSong != null);
    final vipToast = context.select<VipProvider, VipToast?>((v) => v.toast);
    final inPlaylist = _openedPlaylist != null;
    final media = MediaQuery.of(context);
    final topInset = media.viewPadding.top;
    final bottomInset = media.viewPadding.bottom;
    // 底部一体化悬浮底座高度：有播放条时约 116px，无播放条时约 56px，加上下安全距离
    final dockClearance = bottomInset + (hasQueue ? 132.0 : 74.0);

    return PopScope(
      canPop: !inPlaylist && _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (inPlaylist) {
          setState(() => _openedPlaylist = null);
        } else if (_tab != 0) {
          setState(() => _tab = 0);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bgShell,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 全局通顶通底深邃黑曜石画布（无底部弯角切割线，列表自然流到底部并羽化）
            const Positioned.fill(
              child: ColoredBox(color: Color(0xFF0C0C0F)),
            ),

            // 顶部轻柔氛围红晕直接通顶延伸至状态栏背后（歌单页由自己的封面弥散光替代）
            if (!inPlaylist)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: topInset + 220,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.2, -1.05),
                        radius: 1.35,
                        colors: [
                          AppColors.accent.withValues(alpha: 0.085),
                          AppColors.accent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 主内容区（通过 MediaQuery.padding.bottom 通知各页面留足底部悬浮底座滚动余量）
            Positioned.fill(
              child: MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(bottom: dockClearance),
                ),
                child: inPlaylist
                    ? PlaylistScreen(
                        playlist: _openedPlaylist!,
                        onBack: () => setState(() => _openedPlaylist = null),
                      )
                    : IndexedStack(
                        index: _tab,
                        children: [
                          HomeScreen(onOpenProfile: () => _selectTab(3)),
                          const SearchScreen(),
                          const VipScreen(),
                          LibraryScreen(
                            onOpenPlaylist: _openPlaylist,
                            onOpenVip: () => _selectTab(2),
                          ),
                        ],
                      ),
              ),
            ),

            // 状态栏底部极轻暗角羽化：保证滚动内容经过状态栏时柔和隐入、状态图标清晰
            if (topInset > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: topInset + 18,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.bgShell.withValues(alpha: 0.62),
                          AppColors.bgShell.withValues(alpha: 0.22),
                          AppColors.bgShell.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.62, 1.0],
                      ),
                    ),
                  ),
                ),
              ),

            // 底部向上羽化的柔和暗雾，让歌曲列表自然沉入一体悬浮底座下方
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: dockClearance + 28,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        AppColors.bgShell.withValues(alpha: 0.96),
                        AppColors.bgShell.withValues(alpha: 0.72),
                        AppColors.bgShell.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.56, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            // 方案 1：迷你播控 + 底部菜单合二为一的悬浮圆角磨砂底座
            Positioned(
              left: 10,
              right: 10,
              bottom: bottomInset + 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x99000000),
                      blurRadius: 32,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xE816161B),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                          width: 0.7,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (hasQueue) const MiniPlayerBar(),
                          _MobileTabBar(
                            currentIndex: _tab,
                            onSelect: _selectTab,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // VIP 领取结果顶部提示条（.app-toast）
            if (vipToast != null)
              Positioned(
                top: topInset + 10,
                left: 12,
                right: 12,
                child: Material(
                  color: const Color(0xEB16161A),
                  elevation: 12,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: vipToast.level == ToastLevel.success
                            ? AppColors.successBright.withValues(alpha: 0.28)
                            : (vipToast.level == ToastLevel.warning
                                ? AppColors.errorText.withValues(alpha: 0.35)
                                : Colors.white.withValues(alpha: 0.12)),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            vipToast.text,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 12.5,
                              height: 1.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => context.read<VipProvider>().dismissToast(),
                          behavior: HitTestBehavior.opaque,
                          child: const SizedBox(
                            width: 24,
                            height: 24,
                            child: Icon(Icons.close_rounded, color: AppColors.text2, size: 15),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MobileTabBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelect;

  const _MobileTabBar({
    required this.currentIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (label: '首页', icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
      (label: '搜索', icon: Icons.search_rounded, activeIcon: Icons.search_rounded),
      (
        label: '会员',
        icon: Icons.workspace_premium_outlined,
        activeIcon: Icons.workspace_premium_rounded,
      ),
      (label: '我的', icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded),
    ];

    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: List.generate(items.length, (i) {
            final active = currentIndex == i;
            final item = items[i];
            final iconColor = active ? AppColors.accent : AppColors.text3;
            final labelColor = active ? AppColors.text : AppColors.text3;
            return Expanded(
              child: GestureDetector(
                onTap: () => onSelect(i),
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      active ? item.activeIcon : item.icon,
                      size: 21,
                      color: iconColor,
                    ),
                    const SizedBox(height: 2.5),
                    Text(
                      item.label,
                      style: TextStyle(
                        color: labelColor,
                        fontSize: 10,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _BootScreen extends StatefulWidget {
  const _BootScreen();

  @override
  State<_BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<_BootScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.2),
                  radius: 0.75,
                  colors: [
                    AppColors.accent.withValues(alpha: 0.1),
                    AppColors.accent.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x59000000),
                        blurRadius: 48,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset('assets/brand-mark.png', fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '音序',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Container(
                    width: 150,
                    height: 3,
                    color: Colors.white.withValues(alpha: 0.09),
                    child: AnimatedBuilder(
                      animation: _ctrl,
                      builder: (_, _) {
                        final t = Curves.easeInOut.transform(_ctrl.value);
                        final left = -57 + t * 214;
                        return Stack(
                          children: [
                            Positioned(
                              left: left,
                              top: 0,
                              bottom: 0,
                              width: 57,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
