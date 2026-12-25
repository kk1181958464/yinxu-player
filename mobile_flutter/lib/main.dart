import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/app_provider.dart';
import 'providers/player_provider.dart';
import 'providers/update_provider.dart';
import 'providers/vip_provider.dart';
import 'screens/app_shell.dart';
import 'services/audio_handler.dart';
import 'services/kugou_api.dart';
import 'services/updater_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.bgShell,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final prefs = await SharedPreferences.getInstance();
  final api = KugouApi(prefs);

  // 先于 AudioService / AudioPlayer 完成 AudioSession 配置，确保首个 AudioTrack 即使用 USAGE_MEDIA + MUSIC
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (_) {}

  final audioHandler = await AudioService.init(
    builder: () => YinxuAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.yunyin.player.playback',
      androidNotificationChannelName: '播放控制',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidShowNotificationBadge: false,
      notificationColor: AppColors.accent,
    ),
  );

  final appProvider = AppProvider(api, prefs);
  final playerProvider = PlayerProvider(
    api: api,
    audioHandler: audioHandler,
    prefs: prefs,
  );
  final vipProvider = VipProvider(api, prefs);
  final updateProvider = UpdateProvider(UpdaterService());

  appProvider.onLoggedIn = () {
    vipProvider.refreshVip();
    vipProvider.scheduleAutoClaim();
    updateProvider.autoCheck();
  };
  appProvider.onLoggedOut = () {
    playerProvider.stopAndReset();
    vipProvider.resetOnLogout();
  };

  updateProvider.initVersion();
  appProvider.bootstrap();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: appProvider),
        ChangeNotifierProvider.value(value: playerProvider),
        ChangeNotifierProvider.value(value: vipProvider),
        ChangeNotifierProvider.value(value: updateProvider),
      ],
      child: const YinxuApp(),
    ),
  );
}

class YinxuApp extends StatelessWidget {
  const YinxuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '音序',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const AppShell(),
    );
  }
}
