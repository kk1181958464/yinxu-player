import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../services/kugou_api.dart';

class AppProvider extends ChangeNotifier {
  static const _profileKey = 'kugou_user_profile';

  final KugouApi api;
  final SharedPreferences _prefs;

  bool ready = false;
  bool apiReady = false;
  String bootError = '';
  bool loggedIn = false;

  String nickname = '';
  String userPic = '';
  String userid = '';

  List<PlaylistItem> playlists = const [];
  bool playlistsLoading = false;
  String playlistsError = '';
  bool authExpired = false;
  String loginNotice = '';
  int _playlistsEpoch = 0;

  VoidCallback? onLoggedIn;
  VoidCallback? onLoggedOut;

  AppProvider(this.api, this._prefs) {
    _loadCachedProfile();
  }

  String get displayName => nickname.isNotEmpty ? nickname : '音乐爱好者';

  void _loadCachedProfile() {
    try {
      final raw = _prefs.getString(_profileKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      nickname = (map['nickname'] ?? '').toString();
      userPic = (map['pic'] ?? '').toString();
      userid = (map['userid'] ?? '').toString();
    } catch (_) {}
  }

  void _saveCachedProfile() {
    _prefs.setString(
      _profileKey,
      jsonEncode({'nickname': nickname, 'pic': userPic, 'userid': userid}),
    );
  }

  void _resetProfile() {
    nickname = '';
    userPic = '';
    userid = '';
  }

  Future<void> bootstrap() async {
    bootError = '';
    try {
      Object? lastErr;
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          if (!api.readCookie().contains('dfid=')) {
            await api.registerDev();
          }
          apiReady = true;
          lastErr = null;
          break;
        } catch (e) {
          lastErr = e;
          apiReady = false;
          if (attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        }
      }
      if (!apiReady) {
        throw lastErr ?? Exception('API not ready');
      }

      loggedIn = api.hasLoginToken;
      if (loggedIn) {
        await refreshLogin();
        onLoggedIn?.call();
        // 不阻塞首屏进入
        loadPlaylists();
      } else {
        _resetProfile();
      }
    } catch (e) {
      apiReady = false;
      bootError = e.toString().replaceFirst('Exception: ', '');
      if (bootError.isEmpty) bootError = '无法连接音乐服务，请稍后重试';
    } finally {
      ready = true;
      notifyListeners();
    }
  }

  Future<void> retryBootstrap() async {
    ready = false;
    notifyListeners();
    await bootstrap();
  }

  Future<bool> refreshLogin() async {
    loggedIn = api.hasLoginToken;
    if (!loggedIn) {
      _resetProfile();
      await _prefs.remove(_profileKey);
      notifyListeners();
      return false;
    }
    try {
      final detail = await api.fetchUserDetail();
      if (!loggedIn) return false;
      nickname = detail.nickname.isNotEmpty
          ? detail.nickname
          : (nickname.isNotEmpty ? nickname : '已登录');
      userPic = detail.pic.isNotEmpty ? detail.pic : userPic;
      userid = detail.userid.isNotEmpty
          ? detail.userid
          : (api.getStoredUserid().isNotEmpty ? api.getStoredUserid() : userid);
      _saveCachedProfile();
    } catch (_) {
      if (!loggedIn) return false;
      final stored = api.getStoredUserid();
      if (stored.isNotEmpty) userid = stored;
      if (nickname.isEmpty) nickname = '已登录';
    }
    notifyListeners();
    return true;
  }

  Future<void> completeLogin() async {
    final ok = await refreshLogin();
    if (ok) {
      loginNotice = '';
      onLoggedIn?.call();
      await loadPlaylists();
    }
  }

  Future<void> loadPlaylists() async {
    if (!loggedIn) {
      playlists = const [];
      playlistsError = '';
      notifyListeners();
      return;
    }
    final epoch = ++_playlistsEpoch;
    playlistsLoading = true;
    playlistsError = '';
    authExpired = false;
    notifyListeners();

    try {
      final list = await api.fetchUserPlaylists(page: 1, pagesize: 30);
      if (epoch != _playlistsEpoch || !loggedIn) return;
      final sorted = List<PlaylistItem>.from(list)
        ..sort((a, b) => b.updateTime.compareTo(a.updateTime));
      playlists = sorted;
    } catch (e) {
      if (epoch != _playlistsEpoch || !loggedIn) return;
      playlists = const [];
      final msg = e.toString().replaceFirst('Exception: ', '');
      final expired = RegExp(r'2001[078]|登录|未登录|token', caseSensitive: false).hasMatch(msg);
      if (expired) {
        authExpired = true;
        await logout(notice: '登录已过期，请重新登录');
        return;
      }
      playlistsError = msg.isEmpty ? '歌单加载失败' : msg;
    } finally {
      if (epoch == _playlistsEpoch) {
        playlistsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> logout({String notice = ''}) async {
    _playlistsEpoch++;
    api.clearAuthCookies();
    await _prefs.remove(_profileKey);
    loggedIn = false;
    _resetProfile();
    playlists = const [];
    playlistsError = '';
    playlistsLoading = false;
    authExpired = false;
    loginNotice = notice;
    onLoggedOut?.call();
    notifyListeners();
  }
}
