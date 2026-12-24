import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/update_provider.dart';
import '../theme/app_theme.dart';
import 'ui_primitives.dart';

Future<void> showUpdateDialog(BuildContext context) async {
  final upd = context.read<UpdateProvider>();
  upd.initVersion();
  if (upd.phase == UpdatePhase.idle || upd.phase == UpdatePhase.error) {
    upd.check();
  }

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => const _UpdateDialog(),
  );
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog();

  String _phaseLabel(UpdatePhase p) {
    switch (p) {
      case UpdatePhase.checking:
        return '正在检查';
      case UpdatePhase.available:
        return '发现新版本';
      case UpdatePhase.downloading:
        return '正在下载';
      case UpdatePhase.downloaded:
        return '下载完成';
      case UpdatePhase.latest:
        return '已是最新版本';
      case UpdatePhase.error:
        return '更新失败';
      case UpdatePhase.idle:
        return '检查更新';
    }
  }

  @override
  Widget build(BuildContext context) {
    final upd = context.watch<UpdateProvider>();
    final busy = upd.phase == UpdatePhase.checking || upd.phase == UpdatePhase.downloading;
    final label = _phaseLabel(upd.phase);

    final statusColor = upd.phase == UpdatePhase.latest
        ? AppColors.success
        : (upd.phase == UpdatePhase.error ? const Color(0xFFFF8C9C) : AppColors.text2);

    return Dialog(
      backgroundColor: AppColors.dialogBg,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.download_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '在线更新',
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          '从 GitHub 获取最新安装包',
                          style: TextStyle(color: AppColors.text3, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(Icons.close_rounded, color: AppColors.text2, size: 17),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 版本条
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: '当前版本 ',
                        style: const TextStyle(color: AppColors.text2, fontSize: 12),
                        children: [
                          TextSpan(
                            text: 'v${upd.currentVersion.isEmpty ? '2.0.0' : upd.currentVersion}',
                            style: const TextStyle(
                              color: AppColors.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (upd.latestVersion.isNotEmpty)
                      Text.rich(
                        TextSpan(
                          text: '最新 ',
                          style: const TextStyle(color: AppColors.text3, fontSize: 12),
                          children: [
                            TextSpan(
                              text: 'v${upd.latestVersion}',
                              style: const TextStyle(
                                color: AppColors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 状态行
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        upd.phase == UpdatePhase.latest
                            ? Icons.check_circle_outline_rounded
                            : (upd.phase == UpdatePhase.error
                                ? Icons.error_outline_rounded
                                : Icons.download_rounded),
                        size: 18,
                        color: statusColor,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        label,
                        style: TextStyle(color: statusColor, fontSize: 12.5),
                      ),
                    ],
                  ),
                  if (upd.message.isNotEmpty && upd.message != label) ...[
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 25),
                      child: Text(
                        upd.message,
                        style: const TextStyle(color: AppColors.text3, fontSize: 11.5),
                      ),
                    ),
                  ],
                ],
              ),

              if (upd.phase == UpdatePhase.downloading) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: upd.progress > 0 ? upd.progress / 100 : null,
                    minHeight: 5,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    color: AppColors.accent,
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // 按钮行
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (upd.phase == UpdatePhase.downloaded)
                    AppButton(
                      label: '知道了',
                      variant: AppBtnVariant.primary,
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      fontSize: 13,
                      onPressed: () => Navigator.of(context).pop(),
                    )
                  else
                    AppButton(
                      label: upd.phase == UpdatePhase.available
                          ? '下载更新'
                          : (upd.phase == UpdatePhase.checking
                              ? '检查中…'
                              : (upd.phase == UpdatePhase.downloading ? '下载中…' : '检查更新')),
                      icon: Icon(
                        upd.phase == UpdatePhase.checking
                            ? Icons.refresh_rounded
                            : Icons.download_rounded,
                        size: 15,
                      ),
                      variant: AppBtnVariant.primary,
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      fontSize: 13,
                      onPressed: busy
                          ? null
                          : () {
                              if (upd.phase == UpdatePhase.available) {
                                upd.download();
                              } else {
                                upd.check();
                              }
                            },
                    ),
                  const SizedBox(width: 8),
                  AppButton(
                    label: '关闭',
                    variant: AppBtnVariant.ghost,
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    fontSize: 13,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
