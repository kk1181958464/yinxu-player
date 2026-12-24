import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/user_profile.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/cover_art.dart';
import '../widgets/ui_primitives.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _mobileCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  List<String> _ambientCovers = const [];
  int _countdown = 0;
  Timer? _countdownTimer;
  bool _sendingCode = false;
  bool _busy = false;
  String _message = '';
  String _error = '';
  List<AccountCandidate> _candidates = const [];

  @override
  void initState() {
    super.initState();
    _loadAmbientCovers();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _mobileCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAmbientCovers() async {
    final app = context.read<AppProvider>();
    if (!app.apiReady) return;
    try {
      final res = await app.api.fetchTopSongsPage(page: 1, pagesize: 9);
      if (!mounted) return;
      final urls = res.songs.map((s) => s.cover).where((u) => u.isNotEmpty).take(9).toList();
      if (urls.isNotEmpty) {
        setState(() => _ambientCovers = urls);
      }
    } catch (_) {}
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _countdown <= 1) {
        t.cancel();
        if (mounted) setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _sendCaptcha() async {
    final mobile = _mobileCtrl.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(mobile)) {
      setState(() => _error = '请输入 11 位手机号');
      return;
    }
    setState(() {
      _sendingCode = true;
      _error = '';
      _message = '';
    });
    try {
      await context.read<AppProvider>().api.sendCaptcha(mobile);
      if (!mounted) return;
      _startCountdown();
      setState(() => _message = '验证码已发送，请查收短信');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sendingCode = false);
    }
  }

  Future<void> _submit({String? userid}) async {
    final mobile = _mobileCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(mobile)) {
      setState(() => _error = '请输入 11 位手机号');
      return;
    }
    if (code.length < 4) {
      setState(() => _error = '请输入短信验证码');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
      _message = '';
    });
    final app = context.read<AppProvider>();
    try {
      final res = await app.api.loginCellphone(mobile, code, userid: userid);
      if (!mounted) return;
      if (res.choose && res.candidates.isNotEmpty) {
        setState(() {
          _candidates = res.candidates;
          _busy = false;
        });
        return;
      }
      final fin = await app.api.finalizeCredentialLogin(res.data);
      if (!mounted) return;
      if (!fin.ok) {
        setState(() {
          _error = fin.warning ?? '登录失败';
          _busy = false;
        });
        return;
      }
      try {
        final detail = await app.api.fetchUserDetail();
        if (mounted && detail.isNew) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black.withValues(alpha: 0.72),
            builder: (_) => _ProfileCompleteDialog(initialDetail: detail),
          );
        }
      } catch (_) {}
      if (!mounted) return;
      await app.completeLogin();
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _busy = false;
      });
    }
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.text3, fontSize: 14),
      filled: true,
      fillColor: Colors.black.withValues(alpha: 0.28),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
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
        borderSide: BorderSide(color: AppColors.accent.withValues(alpha: 0.65), width: 1.2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFF070709),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 3x3 模糊封面氛围背景（与 Login.vue .login-art-grid 1:1）
          if (_ambientCovers.isNotEmpty)
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 54, sigmaY: 54),
                child: Opacity(
                  opacity: 0.55,
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                    ),
                    itemCount: 9,
                    itemBuilder: (_, i) => CachedNetworkImage(
                      imageUrl: _ambientCovers[i % _ambientCovers.length],
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),

          // 多层暗红氛围遮罩（与 .login-scrim 1:1）
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.65, -0.7),
                    radius: 1.15,
                    colors: [
                      AppColors.accent.withValues(alpha: 0.24),
                      AppColors.accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.55, 1.0],
                    colors: [
                      Color(0x73070709),
                      Color(0xCC070709),
                      Color(0xFF070709),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 主内容区
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 品牌区（左对齐，与 Login.vue + mobile.css 1:1）
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x59000000),
                              blurRadius: 24,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset('assets/brand-mark.png', fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '第三方音乐客户端',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '音乐，\n现在就开始。',
                      style: TextStyle(
                        color: AppColors.text,
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        height: 1.08,
                        letterSpacing: -0.9,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '登录后即可进入，并同步你的账号歌单。账号凭证只留在本机，随时可以退出。',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: 12.5,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 登录毛玻璃卡片（.login-panel）
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xA81A1A1E),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '登录音序',
                                style: TextStyle(
                                  color: AppColors.text,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                '手机号验证码登录 · 登录后同步歌单',
                                style: TextStyle(color: AppColors.text2, fontSize: 12.5),
                              ),

                              if (app.loginNotice.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                FormErrorBanner(message: app.loginNotice),
                              ],

                              const SizedBox(height: 16),

                              // 手机号
                              const Padding(
                                padding: EdgeInsets.only(left: 2, bottom: 6),
                                child: Text(
                                  '手机号',
                                  style: TextStyle(
                                    color: AppColors.text2,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 44,
                                child: TextField(
                                  controller: _mobileCtrl,
                                  enabled: !_busy,
                                  keyboardType: TextInputType.phone,
                                  maxLength: 11,
                                  style: const TextStyle(color: AppColors.text, fontSize: 14),
                                  decoration: _fieldDecoration('11 位手机号').copyWith(counterText: ''),
                                ),
                              ),

                              const SizedBox(height: 12),

                              // 短信验证码
                              const Padding(
                                padding: EdgeInsets.only(left: 2, bottom: 6),
                                child: Text(
                                  '短信验证码',
                                  style: TextStyle(
                                    color: AppColors.text2,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: TextField(
                                        controller: _codeCtrl,
                                        enabled: !_busy,
                                        keyboardType: TextInputType.number,
                                        maxLength: 8,
                                        style: const TextStyle(color: AppColors.text, fontSize: 14),
                                        decoration: _fieldDecoration('验证码').copyWith(counterText: ''),
                                        onSubmitted: (_) => _submit(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  AppButton(
                                    label: _countdown > 0
                                        ? '$_countdown 秒'
                                        : (_sendingCode ? '发送中' : '获取验证码'),
                                    variant: AppBtnVariant.secondary,
                                    height: 42,
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    fontSize: 12,
                                    onPressed:
                                        (_sendingCode || _countdown > 0 || _busy) ? null : _sendCaptcha,
                                  ),
                                ],
                              ),

                              const SizedBox(height: 15),

                              AppButton(
                                label: _busy ? '正在登录' : '登录',
                                icon: _busy
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : null,
                                variant: AppBtnVariant.primary,
                                block: true,
                                height: 44,
                                fontSize: 13.5,
                                onPressed: _busy ? null : () => _submit(),
                              ),

                              // 多账号选择
                              if (_candidates.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                const Text(
                                  '该手机号绑定了多个账号，请选择',
                                  style: TextStyle(color: AppColors.text2, fontSize: 11.5),
                                ),
                                const SizedBox(height: 6),
                                ..._candidates.map(
                                  (c) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Material(
                                      color: Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(9),
                                      child: InkWell(
                                        onTap: _busy ? null : () => _submit(userid: c.userid),
                                        borderRadius: BorderRadius.circular(9),
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(9),
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.07),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              CoverArt(
                                                url: c.pic,
                                                size: 30,
                                                circular: true,
                                                fallbackName: c.nickname,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      c.nickname,
                                                      style: const TextStyle(
                                                        color: AppColors.text,
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.w500,
                                                      ),
                                                    ),
                                                    Text(
                                                      'UID ${c.userid}',
                                                      style: const TextStyle(
                                                        color: AppColors.text3,
                                                        fontSize: 10.5,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (_message.isNotEmpty && _error.isEmpty) ...[
                                const SizedBox(height: 12),
                                Text(
                                  _message,
                                  style: const TextStyle(
                                    color: AppColors.text2,
                                    fontSize: 12,
                                    height: 1.6,
                                  ),
                                ),
                              ],

                              if (_error.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                FormErrorBanner(message: _error),
                              ],

                              const SizedBox(height: 14),
                              const Text(
                                '新用户直接使用手机号验证码登录，即自动注册。',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.text3,
                                  fontSize: 11.5,
                                  height: 1.6,
                                ),
                              ),

                              Container(
                                margin: const EdgeInsets.only(top: 14),
                                padding: const EdgeInsets.only(top: 12),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
                                  ),
                                ),
                                child: const Text(
                                  '登录即表示你同意遵守音乐平台用户协议与当地法律法规。本应用为非官方学习用途客户端，不会领取会员或刷取权益。',
                                  style: TextStyle(
                                    color: AppColors.text3,
                                    fontSize: 10,
                                    height: 1.65,
                                  ),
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
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileCompleteDialog extends StatefulWidget {
  final UserDetail initialDetail;
  const _ProfileCompleteDialog({required this.initialDetail});

  @override
  State<_ProfileCompleteDialog> createState() => _ProfileCompleteDialogState();
}

class _ProfileCompleteDialogState extends State<_ProfileCompleteDialog> {
  late final TextEditingController _nickCtrl;
  int _sex = 0;
  Uint8List? _avatarBytes;
  String? _avatarDataUrl;
  bool _saving = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _nickCtrl = TextEditingController(text: widget.initialDetail.nickname);
    _sex = widget.initialDetail.gender;
  }

  @override
  void dispose() {
    _nickCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final xfile = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 86,
      );
      if (xfile == null) return;
      final bytes = await xfile.readAsBytes();
      setState(() {
        _avatarBytes = bytes;
        _avatarDataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    final nick = _nickCtrl.text.trim();
    if (nick.isEmpty) {
      setState(() => _error = '请输入昵称');
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    final api = context.read<AppProvider>().api;
    try {
      if (_avatarDataUrl != null) {
        await api.updateUserAvatar(_avatarDataUrl!);
      }
      await api.updateUserProfile(nickname: nick, sex: _sex);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.dialogBg,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '完善资料',
                style: TextStyle(color: AppColors.text, fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              const Text(
                '首次登录，设置头像和昵称后即可开始使用。',
                style: TextStyle(color: AppColors.text2, fontSize: 12, height: 1.65),
              ),
              const SizedBox(height: 20),
              Center(
                child: GestureDetector(
                  onTap: _pickAvatar,
                  child: SizedBox(
                    width: 88,
                    height: 88,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                              width: 2,
                            ),
                          ),
                          child: ClipOval(
                            child: _avatarBytes != null
                                ? Image.memory(_avatarBytes!, fit: BoxFit.cover)
                                : CoverArt(
                                    url: widget.initialDetail.pic,
                                    size: 84,
                                    circular: true,
                                    fallbackName: widget.initialDetail.nickname,
                                  ),
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.dialogBg, width: 3),
                            ),
                            child: const Icon(Icons.camera_alt_rounded, size: 13, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text('昵称', style: TextStyle(color: AppColors.text3, fontSize: 11)),
              const SizedBox(height: 6),
              SizedBox(
                height: 38,
                child: TextField(
                  controller: _nickCtrl,
                  enabled: !_saving,
                  maxLength: 20,
                  style: const TextStyle(color: AppColors.text, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: '给自己起个昵称',
                    hintStyle: const TextStyle(color: AppColors.text3, fontSize: 12.5),
                    counterText: '',
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.04),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: AppColors.accent.withValues(alpha: 0.65)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('性别', style: TextStyle(color: AppColors.text3, fontSize: 11)),
              const SizedBox(height: 6),
              Row(
                children: [
                  _genderBtn('男', 1),
                  const SizedBox(width: 8),
                  _genderBtn('女', 2),
                  const SizedBox(width: 8),
                  _genderBtn('保密', 0),
                ],
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                FormErrorBanner(message: _error),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: _saving ? '保存中' : '完成并进入',
                      variant: AppBtnVariant.primary,
                      height: 36,
                      fontSize: 12.5,
                      onPressed: _saving ? null : _save,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      label: '跳过',
                      variant: AppBtnVariant.ghost,
                      height: 36,
                      fontSize: 12.5,
                      onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _genderBtn(String label, int val) {
    final active = _sex == val;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _sex = val),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? AppColors.accentSoft : Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? AppColors.accent.withValues(alpha: 0.38)
                  : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? AppColors.accent : AppColors.text2,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
