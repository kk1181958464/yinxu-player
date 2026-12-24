import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/updater_service.dart';

enum UpdatePhase {
  idle,
  checking,
  latest,
  available,
  downloading,
  downloaded,
  error,
}

class UpdateProvider extends ChangeNotifier {
  final UpdaterService _service;

  String currentVersion = '';
  String latestVersion = '';
  String downloadUrl = '';
  UpdatePhase phase = UpdatePhase.idle;
  int progress = 0;
  String message = '';
  bool _checkedOnce = false;

  UpdateProvider(this._service);

  bool get hasUpdate =>
      phase == UpdatePhase.available ||
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.downloaded;

  Future<void> initVersion() async {
    if (currentVersion.isNotEmpty) return;
    try {
      final info = await PackageInfo.fromPlatform();
      currentVersion = info.version;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> autoCheck() async {
    if (_checkedOnce) return;
    _checkedOnce = true;
    await check();
  }

  Future<void> check() async {
    if (phase == UpdatePhase.checking || phase == UpdatePhase.downloading) return;
    phase = UpdatePhase.checking;
    progress = 0;
    message = '正在检查更新…';
    notifyListeners();

    try {
      await initVersion();
      final latest = await _service.checkLatest();
      latestVersion = latest.version;
      downloadUrl = latest.url;
      if (UpdaterService.compareVersions(latestVersion, currentVersion) > 0) {
        phase = UpdatePhase.available;
        message = '发现新版本 v$latestVersion';
      } else {
        phase = UpdatePhase.latest;
        message = '已是最新版本';
      }
    } catch (e) {
      phase = UpdatePhase.error;
      message = e.toString().replaceFirst('Exception: ', '');
      if (message.isEmpty) message = '检查更新失败';
    } finally {
      notifyListeners();
    }
  }

  Future<void> download() async {
    if (downloadUrl.isEmpty || phase == UpdatePhase.downloading) return;
    phase = UpdatePhase.downloading;
    progress = 0;
    message = '正在下载更新…';
    notifyListeners();

    try {
      await _service.downloadAndInstall(
        downloadUrl,
        onProgress: (pct) {
          if (pct != progress) {
            progress = pct;
            message = '正在下载 $pct%';
            notifyListeners();
          }
        },
      );
      phase = UpdatePhase.downloaded;
      message = '安装器已打开，请按系统提示完成安装';
    } catch (e) {
      phase = UpdatePhase.error;
      message = e.toString().replaceFirst('Exception: ', '');
      if (message.isEmpty) message = '下载更新失败';
    } finally {
      notifyListeners();
    }
  }
}
