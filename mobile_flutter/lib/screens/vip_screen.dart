import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/vip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_primitives.dart';

class VipScreen extends StatefulWidget {
  const VipScreen({super.key});

  @override
  State<VipScreen> createState() => _VipScreenState();
}

class _VipScreenState extends State<VipScreen> {
  late final TextEditingController _receiveDayCtrl;

  @override
  void initState() {
    super.initState();
    final vip = context.read<VipProvider>();
    _receiveDayCtrl = TextEditingController(text: vip.receiveDay);
    if (vip.products.isEmpty && !vip.vipLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) vip.refreshVip();
      });
    }
  }

  @override
  void dispose() {
    _receiveDayCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vip = context.watch<VipProvider>();
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 18;

    return RefreshIndicator(
      color: AppColors.accent,
      backgroundColor: AppColors.surface2,
      edgeOffset: topInset,
      onRefresh: () => vip.refreshVip(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, bottomPad),
        children: [
          const Text(
            '会员',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 27,
              fontWeight: FontWeight.w700,
              height: 1.1,
              letterSpacing: -0.68,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            '领取酷狗概念版每日畅听会员，并升级概念会员时长。',
            style: TextStyle(
              color: AppColors.text2,
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 18),

          // 会员状态卡片（.vip-status-grid 单列堆叠）
          if (vip.products.isNotEmpty)
            ...List.generate(vip.products.length, (i) {
              final p = vip.products[i];
              return Padding(
                padding: EdgeInsets.only(bottom: i < vip.products.length - 1 ? 10 : 0),
                child: _VipStatusCard(
                  label: p.label,
                  state: p.active ? '生效中' : '未生效',
                  meta: p.active && p.endTime.isNotEmpty
                      ? '到期 ${p.endTime}'
                      : '完成领取后会显示到期时间',
                  active: p.active,
                ),
              );
            })
          else
            _VipStatusCard(
              label: '会员状态',
              state: vip.vipLoading ? '查询中' : vip.vipText,
              meta: '登录概念版账号后即可查询畅听与概念会员。',
              active: false,
            ),

          const SizedBox(height: 16),

          // 操作按钮行（.vip-toolbar）
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppButton(
                label: '刷新状态',
                icon: const Icon(Icons.refresh_rounded, size: 15),
                variant: AppBtnVariant.secondary,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 17),
                fontSize: 13,
                onPressed: vip.vipLoading ? null : () => vip.refreshVip(),
              ),
              AppButton(
                label: vip.claiming ? '执行中…' : '立即领取',
                icon: const Icon(Icons.workspace_premium_rounded, size: 15),
                variant: AppBtnVariant.primary,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 17),
                fontSize: 13,
                onPressed: vip.claiming ? null : () => vip.claimNow(),
              ),
            ],
          ),

          if (vip.progress.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              vip.progress,
              style: const TextStyle(color: AppColors.accent, fontSize: 12.5),
            ),
          ],

          // 统计框（.vip-panel）
          Container(
            margin: const EdgeInsets.only(top: 18),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.025),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '今日畅听已领：${vip.todayClaimed ? '是' : '否'}',
                  style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.6),
                ),
                Text(
                  '累计已领 ${vip.claimedCount} 天，已升级概念会员 ${vip.upgradedCount} 天',
                  style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.6),
                ),
                Text(
                  '今日广告时长：${vip.adDoneLabel}',
                  style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.6),
                ),
                if (vip.lastResult.isNotEmpty)
                  Text(
                    '最近结果：${vip.lastResult}',
                    style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.6),
                  ),
              ],
            ),
          ),

          // 自动领取设置（.section + .vip-rows）
          const SizedBox(height: 24),
          const Text(
            '自动领取',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.02),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Column(
              children: [
                _VipToggleRow(
                  title: '启动时自动领取',
                  desc: '登录后按下方延迟自动执行一轮领取',
                  value: vip.enabled,
                  onChanged: (v) => vip.patchSettings(enabled: v),
                ),
                _rowDivider(),
                _VipSliderRow(
                  title: '连续领取天数',
                  desc: '从今天起连续领取未来多天的畅听会员（0 为只领今天）',
                  valueLabel: '${vip.futureDays} 天',
                  value: vip.futureDays.toDouble(),
                  min: 0,
                  max: 31,
                  divisions: 31,
                  onChanged: (v) => vip.patchSettings(futureDays: v.round()),
                ),
                _rowDivider(),
                _VipSliderRow(
                  title: '每日广告领时长',
                  desc: '每次约 +3 小时概念会员，最多 8 次。间隔约 35 秒，全部完成大约 4 到 5 分钟（0 为关闭）',
                  valueLabel: '${vip.adHoursCount} 次',
                  value: vip.adHoursCount.toDouble(),
                  min: 0,
                  max: 8,
                  divisions: 8,
                  onChanged: (v) => vip.patchSettings(adHoursCount: v.round()),
                ),
                _rowDivider(),
                _VipToggleRow(
                  title: '每日升级概念会员',
                  desc: '每天自动升级 1 天概念会员，服务端限制每日一次',
                  value: vip.autoUpgrade,
                  onChanged: (v) => vip.patchSettings(autoUpgrade: v),
                ),
                _rowDivider(),
                _VipSliderRow(
                  title: '启动延迟',
                  desc: '登录完成后等待若干秒再开始自动领取',
                  valueLabel: '${vip.delaySeconds} 秒',
                  value: vip.delaySeconds.toDouble(),
                  min: 0,
                  max: 60,
                  divisions: 60,
                  onChanged: (v) => vip.patchSettings(delaySeconds: v.round()),
                ),
                _rowDivider(),
                _VipToggleRow(
                  title: '显示通知',
                  desc: '领取结果用顶部提示展示',
                  value: vip.notify,
                  onChanged: (v) => vip.patchSettings(notify: v),
                ),
                _rowDivider(),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '指定领取日期',
                              style: TextStyle(
                                color: AppColors.text,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              '留空 auto 按日期序列连续领取，也可填写如 2026-10-20',
                              style: TextStyle(
                                color: AppColors.text3,
                                fontSize: 12,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 132,
                        height: 34,
                        child: TextField(
                          controller: _receiveDayCtrl,
                          style: const TextStyle(color: AppColors.text, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'auto',
                            hintStyle: const TextStyle(color: AppColors.text3, fontSize: 13),
                            filled: true,
                            fillColor: Colors.black.withValues(alpha: 0.28),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide:
                                  BorderSide(color: AppColors.accent.withValues(alpha: 0.65)),
                            ),
                          ),
                          onSubmitted: (v) => vip.patchSettings(receiveDay: v),
                          onEditingComplete: () {
                            vip.patchSettings(receiveDay: _receiveDayCtrl.text);
                            FocusScope.of(context).unfocus();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 最近记录
          if (vip.history.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text(
              '最近记录',
              style: TextStyle(
                color: AppColors.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...vip.history.take(8).map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        entry.ok
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        size: 15,
                        color: entry.ok ? AppColors.successBright : AppColors.errorText,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.time,
                            style: const TextStyle(
                              color: AppColors.text3,
                              fontSize: 11.5,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entry.message,
                            style: const TextStyle(
                              color: AppColors.text2,
                              fontSize: 11.5,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // 说明（.legal）
          Container(
            margin: const EdgeInsets.only(top: 30),
            padding: const EdgeInsets.only(top: 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.hairline)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '说明',
                  style: TextStyle(
                    color: AppColors.text2,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '领取活动由酷狗服务器控制。日期早于今天会被拒绝；当天未满足听歌条件时服务端会拒绝。自动领取仅在本机执行，凭证不会上传。领取逻辑参考 echo-auto-vip，请遵守音乐平台用户协议，仅供学习研究使用。',
                  style: TextStyle(
                    color: AppColors.text3,
                    fontSize: 11,
                    height: 1.75,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rowDivider() => Container(
        height: 1,
        color: Colors.white.withValues(alpha: 0.05),
      );
}

class _VipStatusCard extends StatelessWidget {
  final String label;
  final String state;
  final String meta;
  final bool active;

  const _VipStatusCard({
    required this.label,
    required this.state,
    required this.meta,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.white.withValues(alpha: 0.03),
        gradient: active
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0.0, 0.58],
                colors: [
                  AppColors.accent.withValues(alpha: 0.16),
                  Colors.white.withValues(alpha: 0.03),
                ],
              )
            : null,
        border: Border.all(
          color: active
              ? AppColors.accent.withValues(alpha: 0.28)
              : AppColors.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.text3,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            state,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            meta,
            style: const TextStyle(
              color: AppColors.text2,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _VipToggleRow extends StatelessWidget {
  final String title;
  final String desc;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _VipToggleRow({
    required this.title,
    required this.desc,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: const TextStyle(
                    color: AppColors.text3,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AppSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _VipSliderRow extends StatelessWidget {
  final String title;
  final String desc;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _VipSliderRow({
    required this.title,
    required this.desc,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            desc,
            style: const TextStyle(
              color: AppColors.text3,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    activeTrackColor: Colors.white.withValues(alpha: 0.24),
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
                    thumbColor: Colors.white,
                    overlayColor: Colors.white.withValues(alpha: 0.1),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: SizedBox(
                    height: 24,
                    child: Slider(
                      value: value.clamp(min, max),
                      min: min,
                      max: max,
                      divisions: divisions,
                      onChanged: onChanged,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                child: Text(
                  valueLabel,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.text2,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
