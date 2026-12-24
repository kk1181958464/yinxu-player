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
          children: [
            // 全局纯黑曜石底色
            const Positioned.fill(
              child: ColoredBox(color: AppColors.bgContent),
            ),

            Column(
              children: [
                // 固定顶部栏（MobileTopBar）
                MobileTopBar(
                  title: inPlaylist ? _openedPlaylist!.name : '音序',
                  showBack: inPlaylist,
                  onBack: () => setState(() => _openedPlaylist = null),
                  showSearch: inPlaylist || _tab != 1,
                  onSearch: () => _selectTab(1),
                  onAvatar: () => _selectTab(3),
                  avatarUrl: app.userPic,
                  displayName: app.displayName,
                ),

                // 主内容区（极轻柔同色淡出红晕，避免非预乘渐变产生脏红光环，且不串色到顶栏）
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 220,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(0.0, -1.2),
                                radius: 1.35,
                                colors: [
                                  AppColors.accent.withValues(alpha: 0.08),
                                  AppColors.accent.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      inPlaylist
                          ? PlaylistScreen(playlist: _openedPlaylist!)
                          : IndexedStack(
                              index: _tab,
                              children: [
                                const HomeScreen(),
                                const SearchScreen(),
                                const VipScreen(),
                                LibraryScreen(
                                  onOpenPlaylist: _openPlaylist,
                                  onOpenVip: () => _selectTab(2),
                                ),
                              ],
                            ),
                    ],
                  ),
                ),

                // 贴底停靠迷你播放器（.mobile-player）
                if (hasQueue) const MiniPlayerBar(),

                // 贴底导航栏（.mobile-tabbar）
                _MobileTabBar(
                  currentIndex: _tab,
                  onSelect: _selectTab,
                ),
              ],
            ),

            // VIP 领取结果顶部提示条（.app-toast）
            if (vipToast != null)
              Positioned(
                top: MediaQuery.of(context).padding.top + 58,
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

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bgTabBar,
        border: Border(top: BorderSide(color: AppColors.hairline, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: List.generate(items.length, (i) {
              final active = currentIndex == i;
              final item = items[i];
              final color = active ? AppColors.accent : AppColors.text3;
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
                        color: color,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.label,
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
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
