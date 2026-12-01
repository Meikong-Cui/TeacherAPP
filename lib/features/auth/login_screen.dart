import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:teacher_app/app/design_tokens.dart';
import 'package:teacher_app/core/api_client.dart';
import 'package:teacher_app/core/auth_store.dart';
import 'package:teacher_app/core/constants.dart';
import 'package:teacher_app/core/credential_store.dart';
import 'package:teacher_app/core/session_guard.dart';
import 'package:teacher_app/data/providers.dart';
import 'package:teacher_app/features/auth/data/auth_repository.dart';
import 'package:teacher_app/shared/ui.dart';

/// 卡片圆角（设计稿 28）。
const double _kGlassRadius = 28;

/// 毛玻璃模糊强度。换算关系：Flutter 的 sigma ≈ CSS `backdrop-filter: blur(px) / 2`，
/// 设计稿给的是 CSS 24px，所以这里取 12。
const double _kBlurSigma = 12;

/// 登录页（真实对接 OA 后台 /api/auth/login）。
///
/// 视觉方案取自设计预览页 `teacher_app/design_preview/login_glass.html`：
/// 全屏渐变光斑背景 + 居中毛玻璃卡片，参数为「品牌青底 / 轻盈细线标题 / 圆角 28」。
/// 玻璃明暗两套值随系统主题切换：
///   深色玻璃 底色 white 0.115 · 描边 white 0.26
///   浅色玻璃 底色 white 0.520 · 描边 white 0.85
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  // ⚠️ 这里**曾经**是 `kDebugMode ? 'teacher' : ''`：debug 包每次退出登录，
  // 登录页都只剩演示账号 teacher，老师得手动改成自己的用户名 —— 正是这次的反馈。
  // 现在改为「输入框先留空，再由 CredentialStore 异步回填上次登录的账号」，
  // 首次安装 / 从未登录过时依然是空的（release 包也不会带任何预置账号）。
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _pwdController = TextEditingController();
  bool _loading = false;
  bool _obscure = true;

  /// 「记住密码」勾选状态。默认勾选：教师端基本是个人设备，省一次输密码。
  /// 用户在共用设备上可手动取消，取消时会**删掉**已存密码（见 CredentialStore.save）。
  bool _rememberPassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restoreSavedCredential();
    _showExpiredNoticeIfAny();
  }

  /// 会话过期被自动弹回登录页时，给一句明确的原因 ——
  /// 否则用户只会感到"莫名其妙被踢出来"，还是会去设置页翻退出按钮。
  void _showExpiredNoticeIfAny() {
    if (!SessionGuard.expiredNotice) return;
    SessionGuard.consumeNotice();
    // 首帧之后再说：initState 里 setState 会报 "setState() called during build"。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _error = '登录已过期，请重新登录');
    });
  }

  @override
  void dispose() {
    _userController.dispose();
    _pwdController.dispose();
    super.dispose();
  }

  /// 回填上次登录记住的账号 / 密码。
  ///
  /// 两个必须遵守的约束：
  /// 1. 只能异步做（要读 SharedPreferences，密码还要读 Keychain / Keystore），
  ///    所以不能塞进 controller 的初始化表达式里。
  /// 2. **只在输入框为空时回填** —— 用户手快已经敲了字，不能被异步结果顶掉。
  Future<void> _restoreSavedCredential() async {
    try {
      final SavedCredential? cred = await CredentialStore.instance.load();
      if (!mounted || cred == null) return;
      setState(() {
        if (_userController.text.isEmpty && cred.username.isNotEmpty) {
          _userController.text = cred.username;
        }
        if (cred.rememberPassword &&
            cred.hasPassword &&
            _pwdController.text.isEmpty) {
          _pwdController.text = cred.password!;
        }
        _rememberPassword = cred.rememberPassword;
      });
    } catch (_) {
      // 凭据读取失败（安全存储不可用等）不该拦住登录：留空让用户自己输。
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final String user = _userController.text.trim();
      final String pwd = _pwdController.text;
      await const AuthRepository().login(user, pwd);

      // 登录成功后才记住凭据 —— 输错密码时绝不能把错的密码存下来，
      // 否则下次自动回填一个错误密码，用户会以为是"密码被改了"。
      try {
        await CredentialStore.instance.save(
          username: user,
          password: pwd,
          rememberPassword: _rememberPassword,
        );
      } catch (_) {
        // 凭据落盘失败不影响本次登录，只是下次要重输。
      }

      if (!mounted) return;
      // 拉取后端真实用户信息（/api/me）覆盖本地 demo 默认（林嘉怡）。
      try {
        final TeacherUser me = await const AuthRepository().fetchMe();
        ref.read(currentUserProvider.notifier).state =
            ref.read(currentUserProvider).copyWith(
                  name: me.name,
                  role: me.role,
                  center: me.center,
                  avatar: me.avatar,
                );
      } catch (_) {
        // 兜底：退回到 JWT 中的姓名声明。
        final String? name = AuthStore.instance.userName;
        if (name != null && name.isNotEmpty) {
          ref.read(currentUserProvider.notifier).state =
              ref.read(currentUserProvider).copyWith(name: name);
        }
      }
      if (!mounted) return;
      ref.read(authChangedProvider.notifier).state++;
      context.go('/');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '网络异常，请检查后端是否启动');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 后端暂无自助重置接口，给一个明确出口，而不是留一条点不动的死链。
  void _onForgotPassword() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('请联系园区管理员重置密码')),
    );
  }

  /// 「记住密码」自绘勾选框。
  ///
  /// 不用 Material 的 [Checkbox]：它自带 48dp 点击热区与主题色，塞进这张
  /// 毛玻璃卡片会把行高撑开、配色也不跟 skin 走。这里用 15dp 圆角方块 + 勾号，
  /// 视觉上与左侧「忘记密码？」同字号、同基线。
  Widget _buildRememberToggle(_GlassSkin skin) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _rememberPassword = !_rememberPassword),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 15,
              height: 15,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _rememberPassword ? AppPalette.brand : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color:
                      _rememberPassword ? AppPalette.brand : skin.inputBorder,
                  width: 1.2,
                ),
              ),
              child: _rememberPassword
                  ? const Icon(
                      Icons.check_rounded,
                      size: 11,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 7),
            Text(
              '记住密码',
              style: TextStyle(
                fontFamilyFallback: AppFontFamily.sansCjk,
                fontSize: 12,
                color: skin.fgMute,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final _GlassSkin skin = isDark ? _GlassSkin.dark : _GlassSkin.light;

    return Scaffold(
      backgroundColor: skin.base.first,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _buildBackground(skin),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Row(
                    children: <Widget>[
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          color: skin.chipFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: skin.chipBorder),
                        ),
                        child: ThemeToggleButton(
                          dense: true,
                          iconSize: 18,
                          color: skin.fg,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        child: ConstrainedBox(
                          // 空间富余时垂直居中，软键盘顶上来后自动变成可滚动。
                          constraints: BoxConstraints(
                            minHeight: (c.maxHeight - 32)
                                .clamp(0.0, double.infinity),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[_buildCard(skin)],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── 背景 ──────────────────────────────────────────────────────────────

  Widget _buildBackground(_GlassSkin skin) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: skin.base,
            ),
          ),
        ),
        _glow(skin.blobs[0], 330, const Alignment(-0.95, -0.90)),
        _glow(skin.blobs[1], 260, const Alignment(1.05, -0.40)),
        _glow(skin.blobs[2], 340, const Alignment(-0.80, 1.00)),
        _glow(skin.blobs[3], 200, const Alignment(0.85, 0.20)),
      ],
    );
  }

  /// 光斑：用径向渐变模拟 CSS 里 `filter: blur(46px)` 的色块。
  /// 走渐变而不是再叠一层 ImageFiltered —— 少一层离屏渲染，观感也更柔。
  Widget _glow(Color color, double size, Alignment at) {
    return Align(
      alignment: at,
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                color.withValues(alpha: 0.85),
                color.withValues(alpha: 0.38),
                color.withValues(alpha: 0),
              ],
              stops: const <double>[0, 0.5, 1],
            ),
          ),
        ),
      ),
    );
  }

  // ── 玻璃卡片 ──────────────────────────────────────────────────────────

  Widget _buildCard(_GlassSkin skin) {
    return Container(
      // 阴影必须放在 ClipRRect 外层：塞进被裁剪的子树里会被一起剪掉，等于没阴影。
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_kGlassRadius),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x80000000),
            blurRadius: 60,
            offset: Offset(0, 24),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_kGlassRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: _kBlurSigma, sigmaY: _kBlurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: skin.glassFill,
              borderRadius: BorderRadius.circular(_kGlassRadius),
              border: Border.all(color: skin.glassBorder, width: 1),
            ),
            child: Stack(
              children: <Widget>[
                // 斜向高光：毛玻璃「有厚度」的关键，缺了就像一块灰塑料。
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_kGlassRadius),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            skin.glassSheen,
                            skin.glassSheen.withValues(alpha: 0),
                          ],
                          stops: const <double>[0, 0.42],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
                  child: _buildForm(skin),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 表单 ──────────────────────────────────────────────────────────────

  Widget _buildForm(_GlassSkin skin) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildBrand(skin),
          const SizedBox(height: 20),
          Text(
            '教师端登录',
            style: TextStyle(
              // 「轻盈细线」：候选链整条都是黑体，三端都不会出现字体类别翻转。
              fontFamilyFallback: AppFontFamily.thinSansCjk,
              fontSize: 27,
              height: 1.24,
              // 0.12em ≈ 27 × 0.12：细体得靠字距撑开，否则显得松散。
              letterSpacing: 3,
              fontWeight: AppFontWeight.light,
              color: skin.fg,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '康复管理系统 · 教师工作台',
            style: TextStyle(
              fontFamilyFallback: AppFontFamily.sansCjk,
              fontSize: 12,
              letterSpacing: 0.8,
              color: skin.fgMute,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  skin.glassBorder,
                  skin.glassBorder.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _GlassField(
            // 只写「用户名」：后端 `UserDetailsServiceImpl` 只按 `sys_user.username`
            // 精确匹配，`phone` 字段既未参与登录查询、也没有唯一索引 ——
            // 原文案「工号 / 手机号」是在承诺一个不存在的登录方式（初始提交 99497e9 遗留）。
            // 用词与 OA 网页登录页（placeholder「用户名」）保持一致，三端同一个叫法。
            label: '用户名',
            controller: _userController,
            icon: Icons.person_outline_rounded,
            skin: skin,
            validator: (String? v) =>
                (v == null || v.isEmpty) ? '请输入用户名' : null,
          ),
          const SizedBox(height: 14),
          _GlassField(
            label: '密码',
            controller: _pwdController,
            icon: Icons.lock_outline_rounded,
            skin: skin,
            obscure: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            validator: (String? v) =>
                (v == null || v.isEmpty) ? '请输入密码' : null,
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              _buildRememberToggle(skin),
              const Spacer(),
              GestureDetector(
                onTap: _onForgotPassword,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Text(
                    '忘记密码？',
                    style: TextStyle(
                      fontFamilyFallback: AppFontFamily.sansCjk,
                      fontSize: 12,
                      color: skin.fgMute,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            _buildError(skin),
          ],
          const SizedBox(height: 18),
          _buildSubmitButton(),
        ],
      ),
    );
  }

  Widget _buildBrand(_GlassSkin skin) {
    return Row(
      children: <Widget>[
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[AppPalette.brandSoft, AppPalette.brand],
            ),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0xBF14B8A6),
                blurRadius: 16,
                spreadRadius: -6,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            Icons.auto_awesome_rounded,
            size: 19,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              AppConstants.brandLatin,
              style: TextStyle(
                fontSize: 9.5,
                height: 1.3,
                letterSpacing: 2.2,
                fontWeight: FontWeight.w600,
                color: skin.fgMute,
              ),
            ),
            Text(
              AppConstants.brandName,
              style: TextStyle(
                fontFamilyFallback: AppFontFamily.sansCjk,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: skin.fg,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildError(_GlassSkin skin) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: skin.errorFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: skin.errorBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.error_outline_rounded, size: 16, color: skin.errorText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                fontFamilyFallback: AppFontFamily.sansCjk,
                fontSize: 12.5,
                height: 1.4,
                color: skin.errorText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppPalette.brandSoft,
            AppPalette.brand,
            AppPalette.brandDark,
          ],
          stops: <double>[0, 0.62, 1],
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0xD914B8A6),
            blurRadius: 26,
            spreadRadius: -10,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: _loading ? null : _submit,
          borderRadius: BorderRadius.circular(14),
          child: Center(
            child: _loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF02211E),
                    ),
                  )
                : const Text(
                    '登录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 6,
                      color: Color(0xFF02211E),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// ── 玻璃主题色板 ────────────────────────────────────────────────────────
//
// 数值来自设计预览页。注释里的 white x.xxx 就是设计稿的写法，
// 这里写成 const ARGB 是为了保住 const 构造（alpha 与 withOpacity 完全等价）。
class _GlassSkin {
  const _GlassSkin({
    required this.base,
    required this.blobs,
    required this.fg,
    required this.fgMute,
    required this.glassFill,
    required this.glassBorder,
    required this.glassSheen,
    required this.inputFill,
    required this.inputBorder,
    required this.chipFill,
    required this.chipBorder,
    required this.errorFill,
    required this.errorBorder,
    required this.errorText,
  });

  final List<Color> base;
  final List<Color> blobs;
  final Color fg;
  final Color fgMute;
  final Color glassFill;
  final Color glassBorder;
  final Color glassSheen;
  final Color inputFill;
  final Color inputBorder;
  final Color chipFill;
  final Color chipBorder;
  final Color errorFill;
  final Color errorBorder;
  final Color errorText;

  /// 深色玻璃：底色 white 0.115 · 描边 white 0.26
  static const _GlassSkin dark = _GlassSkin(
    base: <Color>[Color(0xFF04211F), Color(0xFF062B28), Color(0xFF0A3A36)],
    blobs: <Color>[
      AppPalette.brand,
      Color(0xFF0EA5E9),
      AppPalette.brandSoft,
      Color(0xFF2DD4BF),
    ],
    fg: Color(0xFFEAF6F4),
    fgMute: Color(0x9EE2F2F0),
    glassFill: Color(0x1DFFFFFF), // white 0.115
    glassBorder: Color(0x42FFFFFF), // white 0.26
    glassSheen: Color(0x29FFFFFF), // white 0.16
    inputFill: Color(0x13FFFFFF), // white 0.075
    inputBorder: Color(0x29FFFFFF), // white 0.16
    chipFill: Color(0x1AFFFFFF), // white 0.10
    chipBorder: Color(0x33FFFFFF), // white 0.20
    errorFill: Color(0x33E2683B),
    errorBorder: Color(0x66E2683B),
    errorText: Color(0xFFFFB59A),
  );

  /// 浅色玻璃：底色 white 0.520 · 描边 white 0.85
  static const _GlassSkin light = _GlassSkin(
    base: <Color>[Color(0xFFEAFBF7), Color(0xFFDDF5F1), Color(0xFFCFEFEA)],
    blobs: <Color>[
      AppPalette.brandSoft,
      Color(0xFF7BB7FF),
      Color(0xFF99F6E4),
      Color(0xFFA7F3D0),
    ],
    fg: Color(0xFF0E2724),
    fgMute: Color(0x99102A27),
    glassFill: Color(0x85FFFFFF), // white 0.520
    glassBorder: Color(0xD9FFFFFF), // white 0.85
    glassSheen: Color(0x73FFFFFF), // white 0.45
    inputFill: Color(0x80FFFFFF), // white 0.50
    inputBorder: Color(0xD9FFFFFF), // white 0.85
    chipFill: Color(0x8CFFFFFF), // white 0.55
    chipBorder: Color(0xD9FFFFFF), // white 0.85
    errorFill: Color(0x1FE2683B),
    errorBorder: Color(0x59E2683B),
    errorText: Color(0xFF8A2C12),
  );
}

/// 玻璃输入框：外置标签（宽字距小字）+ 半透明输入区 + 聚焦青色描边。
class _GlassField extends StatelessWidget {
  const _GlassField({
    required this.label,
    required this.controller,
    required this.icon,
    required this.skin,
    required this.validator,
    this.obscure = false,
    this.onToggleObscure,
  });

  final String label;
  final TextEditingController controller;
  final IconData icon;
  final _GlassSkin skin;
  final FormFieldValidator<String> validator;
  final bool obscure;
  final VoidCallback? onToggleObscure;

  @override
  Widget build(BuildContext context) {
    final OutlineInputBorder base = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: skin.inputBorder, width: 1),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontFamilyFallback: AppFontFamily.sansCjk,
            fontSize: 11,
            letterSpacing: 1.6,
            fontWeight: FontWeight.w500,
            color: skin.fgMute,
          ),
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          obscureText: obscure,
          validator: validator,
          cursorColor: AppPalette.brandSoft,
          style: TextStyle(
            fontFamilyFallback: AppFontFamily.sansCjk,
            fontSize: 14.5,
            letterSpacing: 0.2,
            color: skin.fg,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: skin.inputFill,
            isDense: true,
            // left 交给 prefixIcon 占位，避免图标把文字推得过右。
            contentPadding: const EdgeInsets.only(
              left: 0,
              right: 14,
              top: 15,
              bottom: 15,
            ),
            prefixIcon: Icon(icon, size: 18, color: skin.fgMute),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            suffixIcon: onToggleObscure == null
                ? null
                : IconButton(
                    onPressed: onToggleObscure,
                    iconSize: 18,
                    color: skin.fgMute,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    icon: Icon(
                      obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
            border: base,
            enabledBorder: base,
            disabledBorder: base,
            focusedBorder: base.copyWith(
              borderSide:
                  const BorderSide(color: Color(0xBF5EEAD4), width: 1.2),
            ),
            errorBorder: base.copyWith(
              borderSide: BorderSide(color: skin.errorBorder, width: 1),
            ),
            focusedErrorBorder: base.copyWith(
              borderSide: BorderSide(color: skin.errorBorder, width: 1.2),
            ),
            errorStyle: TextStyle(
              fontFamilyFallback: AppFontFamily.sansCjk,
              fontSize: 11.5,
              height: 1.4,
              color: skin.errorText,
            ),
            hintStyle: TextStyle(
              fontFamilyFallback: AppFontFamily.sansCjk,
              fontSize: 14,
              color: skin.fgMute,
            ),
          ),
        ),
      ],
    );
  }
}
