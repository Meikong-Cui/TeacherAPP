import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teacher_app/core/credential_store.dart';

/// 「记住账号 / 记住密码」的存储契约。
///
/// 这层是整个登录体验修复的地基：登录页只负责**展示**它返回的东西，
/// 存储若把密码漏到明文层、或在 Keychain/Keystore 不可用时抛异常，
/// 上层做得再漂亮也没用。所以这里的断言盯三件事：
///
/// 1. 账号一定能记住（这是用户最痛的点：每次都要把 teacher 改成自己的用户名）。
/// 2. **密码绝不出现在 SharedPreferences 明文层**（Android 上是
///    /data/data/<pkg>/shared_prefs/*.xml，root 或整机备份可直接读）。
/// 3. 安全存储不可用时**降级而不是崩溃**（换机恢复备份后 Keystore 密钥失效
///    是真实会发生的场景，Flutter 测试环境没有平台通道，天然复现这一路径）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String pwd = 'S3cret!Pass';

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('账号记忆（SharedPreferences 层，永远可用）', () {
    test('从未登录过 → load 返回 null', () async {
      expect(await CredentialStore.instance.load(), isNull);
    });

    test('只记账号：save(rememberPassword: false) 后能读回账号且无密码', () async {
      await CredentialStore.instance.save(
        username: 'li_lm',
        password: pwd,
        rememberPassword: false,
      );

      final SavedCredential? cred = await CredentialStore.instance.load();
      expect(cred, isNotNull);
      expect(cred!.username, 'li_lm');
      expect(cred.password, isNull);
      expect(cred.rememberPassword, isFalse);
    });

    test('退出登录不清凭据（这是「不用重输账号」的关键）', () async {
      await CredentialStore.instance.save(
        username: 'wang_tt',
        password: null,
        rememberPassword: false,
      );
      // AuthStore.clear() 只管 token，本类不受影响 —— 这里直接复读一次验证语义。
      final SavedCredential? cred = await CredentialStore.instance.load();
      expect(cred?.username, 'wang_tt');
    });

    test('clear() 后彻底忘记', () async {
      await CredentialStore.instance.save(
        username: 'zhao_qq',
        password: null,
        rememberPassword: false,
      );
      await CredentialStore.instance.clear();
      expect(await CredentialStore.instance.load(), isNull);
    });

    test('空账号不写入（避免把空白账号当成"上次登录"）', () async {
      await CredentialStore.instance.save(
        username: '',
        password: pwd,
        rememberPassword: true,
      );
      expect(await CredentialStore.instance.load(), isNull);
    });
  });

  group('安全边界', () {
    test('密码绝不写入 SharedPreferences 明文层', () async {
      await CredentialStore.instance.save(
        username: 'li_lm',
        password: pwd,
        rememberPassword: true,
      );

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String key in prefs.getKeys()) {
        final Object? v = prefs.get(key);
        expect(
          '$v'.contains(pwd),
          isFalse,
          reason: 'SharedPreferences[$key] 里出现了明文密码 —— 这层是不加密的',
        );
      }
      // 账号本身允许明文，确认它确实写进去了（否则上面的遍历是空转）。
      expect(prefs.getString('teacher_app_login_last_username'), 'li_lm');
    });

    test('安全存储不可用时降级为只回填账号，且不抛异常', () async {
      // 测试环境没有 Keychain/Keystore 平台通道，read() 会抛 MissingPluginException，
      // 与「换机恢复备份后密钥失效」是同一类故障。这里断言它被吞掉并降级。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'teacher_app_login_last_username': 'zhang_san',
        'teacher_app_login_remember_password': true,
      });

      final SavedCredential? cred = await CredentialStore.instance.load();
      expect(cred, isNotNull);
      expect(cred!.username, 'zhang_san');
      // 关键：读不到密码就返回 null，而不是抛异常或返回空串。
      expect(cred.password, isNull);
      expect(cred.rememberPassword, isFalse);
    });

    test('save 在安全存储不可用时也不抛异常（登录流程不能被它拦住）', () async {
      await expectLater(
        CredentialStore.instance.save(
          username: 'li_lm',
          password: pwd,
          rememberPassword: true,
        ),
        completes,
      );
      // 账号层仍然生效 —— 这就是降级的意义。
      expect(
        (await CredentialStore.instance.load())?.username,
        'li_lm',
      );
    });
  });
}
