import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/kugou_api.dart';
import '../utils/format.dart';

class VipProductStatus {
  final String key;
  final String label;
  final bool active;
  final String endTime;

  const VipProductStatus({
    required this.key,
    required this.label,
    required this.active,
    required this.endTime,
  });
}

class ClaimHistoryEntry {
  final String time;
  final bool ok;
  final String message;

  const ClaimHistoryEntry({
    required this.time,
    required this.ok,
    required this.message,
  });

  Map<String, dynamic> toJson() => {'time': time, 'ok': ok, 'message': message};

  factory ClaimHistoryEntry.fromJson(Map<String, dynamic> json) => ClaimHistoryEntry(
        time: (json['time'] ?? '').toString(),
        ok: json['ok'] == true,
        message: (json['message'] ?? '').toString(),
      );
}

enum ToastLevel { success, warning, info }

class VipToast {
  final ToastLevel level;
  final String text;
  const VipToast(this.level, this.text);
}

class _ParsedBody {
  final bool ok;
  final int code;
  final int status;
  final String msg;
  final dynamic data;

  const _ParsedBody({
    required this.ok,
    required this.code,
    required this.status,
    required this.msg,
    this.data,
  });
}

class VipProvider extends ChangeNotifier {
  static const _settingsKey = 'kugou_vip_settings';
  static const _stateKey = 'kugou_vip_state';

  final KugouApi api;
  final SharedPreferences _prefs;

  // Settings
  bool enabled = true;
  bool autoUpgrade = true;
  int futureDays = 7;
  String receiveDay = 'auto';
  int delaySeconds = 8;
  bool notify = true;
  int adHoursCount = 8;

  // Persistent state
  String _userid = '';
  Map<String, Map<String, dynamic>> _claimedDates = {};
  String _lastUpgradeDate = '';
  int upgradedCount = 0;
  String _adLastDate = '';
  int _adDoneToday = 0;
  List<ClaimHistoryEntry> history = [];
  String lastResult = '';

  // Live UI state
  bool claiming = false;
  String progress = '';
  String vipText = '尚未查询';
  List<VipProductStatus> products = [];
  bool vipLoading = false;
  VipToast? toast;

  Timer? _claimTimer;
  Timer? _toastTimer;
  bool _aborted = false;

  VipProvider(this.api, this._prefs) {
    _loadSettings();
    _loadPersist();
  }

  String _todayStr() => formatDateIso(DateTime.now());

  bool get todayClaimed => _claimedDates[_todayStr()]?['ok'] == true;

  int get claimedCount => _claimedDates.values.where((v) => v['ok'] == true).length;

  String get adDoneLabel => _adLastDate == _todayStr() ? '$_adDoneToday 次' : '未进行';

  void _loadSettings() {
    try {
      final raw = _prefs.getString(_settingsKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      enabled = m['enabled'] != false;
      autoUpgrade = m['autoUpgrade'] != false;
      futureDays = ((m['futureDays'] as num?)?.toInt() ?? 7).clamp(0, 31);
      receiveDay = (m['receiveDay']?.toString().trim() ?? '');
      if (receiveDay.isEmpty) receiveDay = 'auto';
      delaySeconds = ((m['delaySeconds'] as num?)?.toInt() ?? 8).clamp(0, 60);
      notify = m['notify'] != false;
      adHoursCount = ((m['adHoursCount'] as num?)?.toInt() ?? 8).clamp(0, 8);
    } catch (_) {}
  }

  void _saveSettings() {
    _prefs.setString(
      _settingsKey,
      jsonEncode({
        'enabled': enabled,
        'autoUpgrade': autoUpgrade,
        'futureDays': futureDays,
        'receiveDay': receiveDay,
        'delaySeconds': delaySeconds,
        'notify': notify,
        'adHoursCount': adHoursCount,
      }),
    );
  }

  void _loadPersist() {
    try {
      final raw = _prefs.getString(_stateKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _userid = (m['userid'] ?? '').toString();
      final cd = m['claimedDates'];
      if (cd is Map) {
        _claimedDates = cd.map(
          (k, v) => MapEntry(k.toString(), v is Map ? Map<String, dynamic>.from(v) : {}),
        );
      }
      _lastUpgradeDate = (m['lastUpgradeDate'] ?? '').toString();
      upgradedCount = (m['upgradedCount'] as num?)?.toInt() ?? 0;
      _adLastDate = (m['adLastDate'] ?? '').toString();
      _adDoneToday = (m['adDoneToday'] as num?)?.toInt() ?? 0;
      final hist = m['history'];
      if (hist is List) {
        history = hist
            .whereType<Map>()
            .map((e) => ClaimHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
            .take(12)
            .toList();
      }
      lastResult = (m['lastResult'] ?? '').toString();
    } catch (_) {}
  }

  void _savePersist() {
    _prefs.setString(
      _stateKey,
      jsonEncode({
        'userid': _userid,
        'claimedDates': _claimedDates,
        'lastUpgradeDate': _lastUpgradeDate,
        'upgradedCount': upgradedCount,
        'adLastDate': _adLastDate,
        'adDoneToday': _adDoneToday,
        'history': history.take(12).map((e) => e.toJson()).toList(),
        'lastResult': lastResult,
      }),
    );
  }

  void _bindUser() {
    final uid = api.getStoredUserid();
    if (uid.isNotEmpty && _userid.isNotEmpty && _userid != uid) {
      _userid = uid;
      _claimedDates = {};
      _lastUpgradeDate = '';
      upgradedCount = 0;
      _adLastDate = '';
      _adDoneToday = 0;
      history = [];
      lastResult = '';
      _savePersist();
      return;
    }
    if (uid.isNotEmpty && _userid.isEmpty) {
      _userid = uid;
      _savePersist();
    }
  }

  void _showToast(ToastLevel level, String text) {
    if (!notify) return;
    toast = VipToast(level, text);
    notifyListeners();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 5200), () {
      toast = null;
      notifyListeners();
    });
  }

  void dismissToast() {
    toast = null;
    _toastTimer?.cancel();
    _toastTimer = null;
    notifyListeners();
  }

  void patchSettings({
    bool? enabled,
    bool? autoUpgrade,
    int? futureDays,
    String? receiveDay,
    int? delaySeconds,
    bool? notify,
    int? adHoursCount,
  }) {
    final shouldReschedule = (enabled != null && enabled) || delaySeconds != null;
    if (enabled != null) this.enabled = enabled;
    if (autoUpgrade != null) this.autoUpgrade = autoUpgrade;
    if (futureDays != null) this.futureDays = futureDays.clamp(0, 31);
    if (receiveDay != null) {
      final t = receiveDay.trim();
      this.receiveDay = t.isEmpty ? 'auto' : t;
    }
    if (delaySeconds != null) this.delaySeconds = delaySeconds.clamp(0, 60);
    if (notify != null) this.notify = notify;
    if (adHoursCount != null) this.adHoursCount = adHoursCount.clamp(0, 8);
    _saveSettings();
    if (this.enabled && shouldReschedule) {
      scheduleAutoClaim();
    } else if (!this.enabled) {
      cancelSchedule();
    }
    notifyListeners();
  }

  void cancelSchedule() {
    _aborted = true;
    _claimTimer?.cancel();
    _claimTimer = null;
  }

  void scheduleAutoClaim() {
    cancelSchedule();
    _aborted = false;
    if (!enabled) return;
    _claimTimer = Timer(Duration(seconds: delaySeconds), () {
      _claimTimer = null;
      claimRun(force: false);
    });
  }

  void resetOnLogout() {
    cancelSchedule();
    claiming = false;
    progress = '';
    toast = null;
    products = [];
    vipText = '尚未查询';
    notifyListeners();
  }

  _ParsedBody _parseBody(Map<String, dynamic> rec) {
    if (rec.isEmpty) {
      return const _ParsedBody(ok: false, code: -1, status: 0, msg: '空响应');
    }
    final code = int.tryParse((rec['error_code'] ?? rec['errcode'])?.toString() ?? '') ?? 0;
    final status = int.tryParse(rec['status']?.toString() ?? '') ?? 1;
    final ok = code == 0 && status != 0;
    final rawMsg = (rec['error_msg'] ??
            rec['errmsg'] ??
            rec['msg'] ??
            rec['message'] ??
            rec['error'] ??
            '')
        .toString();
    return _ParsedBody(
      ok: ok,
      code: code,
      status: status,
      msg: rawMsg.isNotEmpty ? rawMsg : (ok ? '成功' : '错误码 ${code != 0 ? code : status}'),
      data: rec['data'],
    );
  }

  List<Map<String, dynamic>>? _extractBusiVip(dynamic body) {
    final stack = <dynamic>[body];
    final seen = <Object>{};
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      if (cur == null || cur is! Object) continue;
      if (cur is Map) {
        if (!seen.add(cur)) continue;
        for (final entry in cur.entries) {
          if (entry.key == 'busi_vip' && entry.value is List) {
            return (entry.value as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
          if (entry.value is Map || entry.value is List) stack.add(entry.value);
        }
      } else if (cur is List) {
        if (!seen.add(cur)) continue;
        stack.addAll(cur);
      }
    }
    return null;
  }

  String _productLabel(String type) {
    switch (type) {
      case 'tvip':
        return '畅听会员';
      case 'svip':
        return '概念会员';
      case 'dvip':
        return '豪华会员';
      case 'qvip':
        return '超级会员';
      default:
        return type.isEmpty ? '会员' : type;
    }
  }

  Future<void> refreshVip() async {
    vipLoading = true;
    vipText = '查询中…';
    notifyListeners();
    try {
      var body = await api.fetchUserVipDetail();
      var list = _extractBusiVip(body);
      if (list == null || list.isEmpty) {
        body = await api.fetchYouthUnionVip();
        list = _extractBusiVip(body);
      }
      if (list == null || list.isEmpty) {
        products = [];
        vipText = '未获取到会员信息';
        return;
      }
      final next = <VipProductStatus>[];
      for (final item in list) {
        final type = (item['product_type'] ?? '').toString();
        if (type != 'tvip' && type != 'svip') continue;
        final active = int.tryParse(item['is_vip']?.toString() ?? '') == 1;
        next.add(
          VipProductStatus(
            key: type,
            label: _productLabel(type),
            active: active,
            endTime: active ? formatEndTime(item['vip_end_time']) : '',
          ),
        );
      }
      products = next;
      vipText = next.isNotEmpty
          ? next
              .map((p) => p.active
                  ? '${p.label}生效中，到期 ${p.endTime.isNotEmpty ? p.endTime : '未知'}'
                  : '${p.label}未生效')
              .join('；')
          : '暂无畅听 / 概念会员记录';
    } catch (e) {
      products = [];
      final msg = e.toString().replaceFirst('Exception: ', '');
      vipText = msg.contains('20018') ? '未登录或登录已过期' : '查询失败：$msg';
    } finally {
      vipLoading = false;
      notifyListeners();
    }
  }

  String _friendlyClaimResult(_ParsedBody parsed) {
    final d = parsed.data is Map ? Map<String, dynamic>.from(parsed.data as Map) : {};
    final addDay = d['add_day'] ?? d['addDay'] ?? d['add_num'] ?? d['recharge_num'] ?? d['day'];
    final endTime = d['vip_end_time'] ?? d['vipEndTime'] ?? d['end_time'];
    var msg = parsed.msg == '成功' ? '领取成功' : parsed.msg;
    if (parsed.ok && addDay != null) msg = '领取成功 +$addDay 天';
    if (parsed.ok && endTime != null) msg += '，有效期至 ${formatEndTime(endTime)}';
    return msg;
  }

  Future<String> _ensureAdHours(bool force) async {
    final today = _todayStr();
    final target = adHoursCount;
    if (target <= 0) return '';
    if (!force && _adLastDate == today && _adDoneToday >= target) return '';

    var done = force ? 0 : (_adLastDate == today ? _adDoneToday : 0);
    var successes = 0;
    var awardPer = 0;
    var lastMsg = '';
    var first = true;

    for (var i = done; i < target; i++) {
      if (_aborted) break;
      if (!first) {
        progress = '广告时长间隔等待（${i + 1}/$target）';
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 35));
        if (_aborted) break;
      }
      first = false;
      progress = '正在领取广告时长 ${i + 1}/$target';
      notifyListeners();

      _ParsedBody parsed;
      try {
        parsed = _parseBody(await api.reportYouthAdPlay());
      } catch (e) {
        parsed = _ParsedBody(
          ok: false,
          code: -1,
          status: 0,
          msg: e.toString().replaceFirst('Exception: ', ''),
        );
      }
      if (parsed.ok) {
        successes++;
        final d = parsed.data is Map ? Map<String, dynamic>.from(parsed.data as Map) : {};
        done = int.tryParse(d['done']?.toString() ?? '') ?? (done + 1);
        awardPer = int.tryParse(d['award_vip_hour']?.toString() ?? '') ?? awardPer;
        _adLastDate = today;
        _adDoneToday = done;
        _savePersist();
        final remain = int.tryParse(d['remain']?.toString() ?? '') ?? 1;
        if (remain <= 0) {
          lastMsg = '已达每日上限（${d['done']}/${d['total']}）';
          break;
        }
      } else {
        lastMsg = parsed.msg;
        break;
      }
    }

    _adLastDate = today;
    _adDoneToday = done;
    _savePersist();

    if (successes > 0) {
      final hours = successes * (awardPer > 0 ? awardPer : 3);
      var text = '概念会员时长 +$hours 小时（今日累计 $done 次）';
      if (lastMsg.isNotEmpty) text += '，中断：$lastMsg';
      return text;
    }
    if (lastMsg.isNotEmpty) return '广告时长未成功：$lastMsg';
    return '';
  }

  Future<String> _dailyUpgrade(bool force) async {
    final today = _todayStr();
    if (!force && _lastUpgradeDate == today) return '';
    progress = '正在升级概念会员';
    notifyListeners();
    _ParsedBody parsed;
    try {
      parsed = _parseBody(await api.upgradeDayVip());
    } catch (e) {
      parsed = _ParsedBody(
        ok: false,
        code: -1,
        status: 0,
        msg: e.toString().replaceFirst('Exception: ', ''),
      );
    }
    if (parsed.ok) {
      _lastUpgradeDate = today;
      upgradedCount += 1;
      _savePersist();
      return '概念会员 +1 天';
    }
    if (parsed.code == 297002 || parsed.msg.contains('已经领取过升级')) {
      _lastUpgradeDate = today;
      _savePersist();
      return '概念会员今日已升级过';
    }
    return '升级未成功：${parsed.msg}';
  }

  Future<void> claimNow() => claimRun(force: true);

  Future<void> claimRun({required bool force}) async {
    if (claiming) return;
    if (!force && !enabled) return;

    _bindUser();
    _aborted = false;

    final now = DateTime.now();
    final today = _todayStr();
    final targets = <String>[];
    for (var i = 0; i <= futureDays; i++) {
      final date = formatDateIso(DateTime(now.year, now.month, now.day + i));
      if (!force && _claimedDates[date]?['ok'] == true) continue;
      targets.add(date);
    }

    final manual = receiveDay.trim();
    final dateList =
        (manual.isNotEmpty && manual.toLowerCase() != 'auto') ? [manual] : targets;
    final adSkip = adHoursCount <= 0 ||
        (_adLastDate == today && _adDoneToday >= adHoursCount.clamp(0, 8));
    final upSkip = !autoUpgrade || _lastUpgradeDate == today;

    if (!force && dateList.isEmpty && adSkip && upSkip) return;

    claiming = true;
    progress = '开始领取…';
    notifyListeners();

    try {
      final claimedNew = <String>[];
      final alreadyKnown = <String>[];
      final failed = <String>[];
      var authExpired = false;
      var networkFailed = false;

      for (final date in dateList) {
        if (_aborted) break;
        progress = '正在领取畅听会员 $date';
        notifyListeners();
        _ParsedBody parsed;
        try {
          parsed = _parseBody(await api.claimDayVip(date));
        } catch (e) {
          parsed = _ParsedBody(
            ok: false,
            code: -1,
            status: 0,
            msg: e.toString().replaceFirst('Exception: ', ''),
          );
        }

        if (parsed.ok) {
          claimedNew.add(date);
          _claimedDates[date] = {'ok': true, 'time': DateTime.now().toIso8601String()};
        } else if (parsed.code == 20018) {
          authExpired = true;
          failed.add('$date: 登录已过期');
          break;
        } else if (parsed.code == 131001 ||
            RegExp(r'已领|已经领|重复领|领过').hasMatch(parsed.msg)) {
          alreadyKnown.add(date);
          _claimedDates[date] = {
            'ok': true,
            'already': true,
            'time': DateTime.now().toIso8601String(),
          };
        } else if (parsed.code == -1 ||
            RegExp(r'network|timeout|无法连接', caseSensitive: false).hasMatch(parsed.msg)) {
          networkFailed = true;
          failed.add('$date: ${parsed.msg}');
          break;
        } else {
          failed.add('$date: ${_friendlyClaimResult(parsed)}');
        }
      }

      if (dateList.isNotEmpty) _savePersist();

      var adText = '';
      if (!networkFailed && !authExpired && !_aborted) {
        try {
          adText = await _ensureAdHours(force);
        } catch (e) {
          adText = '广告时长未成功：${e.toString().replaceFirst('Exception: ', '')}';
        }
      }

      var upgradeText = '';
      if (!networkFailed && !authExpired && !_aborted && autoUpgrade) {
        try {
          upgradeText = await _dailyUpgrade(force);
        } catch (e) {
          upgradeText = '升级未成功：${e.toString().replaceFirst('Exception: ', '')}';
        }
      }

      final parts = <String>[];
      if (claimedNew.isNotEmpty) parts.add('新领取 ${claimedNew.length} 天');
      if (alreadyKnown.isNotEmpty) parts.add('${alreadyKnown.length} 天已领过');
      if (failed.isNotEmpty) parts.add('失败 ${failed.length} 天');
      if (parts.isEmpty && (adText.isNotEmpty || upgradeText.isNotEmpty)) {
        parts.add('畅听会员无变化');
      }
      var message = parts.isNotEmpty ? parts.join('，') : '今日任务已完成';
      if (claimedNew.isNotEmpty) {
        message += '（${claimedNew.first} ~ ${claimedNew.last}）';
      }
      if (adText.isNotEmpty) message += '；$adText';
      if (upgradeText.isNotEmpty) message += '；$upgradeText';
      if (authExpired) message = '酷狗登录已过期，请重新登录后再试';
      if (_aborted) message = '$message（已中止）';

      if (claimedNew.isNotEmpty ||
          upgradeText.contains('概念会员 +1') ||
          adText.contains('概念会员时长 +')) {
        _showToast(ToastLevel.success, '自动领会员：$message');
      } else if (authExpired || failed.isNotEmpty || message.contains('未成功')) {
        _showToast(ToastLevel.warning, '自动领会员：$message');
      } else {
        _showToast(ToastLevel.info, '自动领会员：$message');
      }

      history = [
        ClaimHistoryEntry(
          time: formatLocalTimestamp(),
          ok: !authExpired && failed.isEmpty && !networkFailed,
          message: message,
        ),
        ...history,
      ].take(12).toList();
      lastResult = message;
      _savePersist();
      refreshVip();
    } finally {
      claiming = false;
      progress = '';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    cancelSchedule();
    _toastTimer?.cancel();
    super.dispose();
  }
}
