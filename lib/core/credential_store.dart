import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上次登录成功后记住的凭据。
@immutable
class SavedCredential {
  const SavedCredential({
    required this.username,
    this.password,
    this.rememberPassword = false,
  });

  /// 用户名（后端 `sys_user.username`，OA 网页登录页同此叫法）。
  final String username;

  /// 密码。仅在用户勾选「记住密码」且安全存储可读时才有值。
  final String? password;

  /// 用户是否勾选了「记住密码」（用于回填复选框状态）。
  final bool rememberPassword;

  bool get hasPassword => password != null && password!.isNotEmpty;
}

/// 登录凭据的本地记忆 —— 解决「退出登录 / 登录过期后，登录页只剩写死的演示账号
/// teacher，老师每次都要重输自己的账号」。
///
/// ## 与 [AuthStore] 的分工（这里最容易搞混）
///
/// - `AuthStore` 存的是**登录态**：token + JWT 声明。退出登录必须清空，
///   否则下次启动会被路由判定成"已登录"。
/// - 本类存的是**下次登录要用的凭据**：账号 +（可选）密码。
///   **退出登录不清空** —— 这正是"退出后不用重输账号"的关键。
///   只有用户主动取消「记住密码」或显式调用 [clear] 才会清。
///
/// ## 存储分层（有意为之，不是偷懒）
///
/// | 数据 | 介质 | 理由 |
/// |---|---|---|
/// | 账号 | SharedPreferences 明文 | 账号不是秘密；更关键的是它充当**降级路径** |
/// | 密码 | flutter_secure_storage | Android=Keystore 加密，iOS=Keychain |
///
/// 密码绝不明文落 SharedPreferences：Android 上那是
/// `/data/data/<pkg>/shared_prefs/*.xml` 里的明文 XML，root 或整机备份可直接读；
/// iOS 的 NSUserDefaults 同样不加密。教育类 App 接触未成年人信息，
/// 明文存密码在合规上站不住。
///
/// ## 降级策略（必须记住的坑）
///
/// Android 换机恢复备份、iOS 从备份还原、系统升级后 Keystore/Keychain 密钥都会
/// 失效，`read()` 会抛 `PlatformException`。**不能让它冒到 UI**，否则登录页直接崩。
/// 这里统一 catch 后降级为「只填账号」——用户输一次密码即可，比白屏好得多。
class CredentialStore {
  CredentialStore._();

  static final CredentialStore instance = CredentialStore._();

  static const String _lastUserKey = 'teacher_app_login_last_username';
  static const String _rememberKey = 'teacher_app_login_remember_password';
  static const String _secureUserKey = 'teacher_app_login_cred_username';
  static const String _securePwdKey = 'teacher_app_login_cred_password';

  /// Android 侧保持 v9 的默认实现（自定义 AES + AndroidKeyStore，
  /// 兼容 API 18+）。**不要**打开 `encryptedSharedPreferences: true`：
  /// 那走 androidx.security 的 EncryptedSharedPreferences，要求 API 23，
  /// 而本项目 `minSdk = 21`，打开会让 21/22 的老设备直接崩在启动。
  static const AndroidOptions _androidOptions = AndroidOptions();

  /// iOS 侧限定 `first_unlock_this_device`：
  /// - `first_unlock` 保证锁屏状态下后台任务也能读（否则通知类后台逻辑会读空）；
  /// - `this_device` 让密文**不随 iCloud 备份迁移到别的设备**，
  ///   避免教师换机后旧密码被静默带过去。
  static const IOSOptions _iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  static const FlutterSecureStorage _secure = FlutterSecureStorage(
    aOptions: _androidOptions,
    iOptions: _iosOptions,
  );

  /// 读取上次记住的凭据；从未登录过则返回 null。
  Future<SavedCredential?> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    String username = prefs.getString(_lastUserKey) ?? '';
    bool remember = prefs.getBool(_rememberKey) ?? false;
    String? password;

    try {
      final String? secureUser = await _secure.read(key: _secureUserKey);
      final String? securePwd = await _secure.read(key: _securePwdKey);
      if (secureUser != null && secureUser.isNotEmpty) {
        // 账号以 prefs 为准，但 prefs 为空（例如被系统清理过）时用 secure 那份补上。
        if (username.isEmpty) username = secureUser;
        // **只有当密码所属账号与当前账号一致时才回填密码**：
        // 否则 A 退出后 B 登录，会把 A 的密码填进 B 的账号框，
        // 表现为「输对了账号却提示密码错」，极难排查。
        if (securePwd != null &&
            securePwd.isNotEmpty &&
            secureUser == username) {
          password = securePwd;
          remember = true;
        }
      }
    } catch (e) {
      // Keychain / Keystore 不可用：降级为只记住账号，绝不把异常抛给 UI。
      debugPrint('CredentialStore: 安全存储读取失败，降级为只回填账号 —— $e');
      remember = false;
    }

    if (username.isEmpty && password == null) return null;
    return SavedCredential(
      username: username,
      password: password,
      rememberPassword: remember,
    );
  }

  /// 登录成功后记住凭据。
  ///
  /// [rememberPassword] 为 false 时**主动删掉**已存的密码（不是"不写"），
  /// 否则用户取消勾选后旧密码仍留在 Keychain 里，下次又被填回来。
  Future<void> save({
    required String username,
    String? password,
    required bool rememberPassword,
  }) async {
    if (username.isEmpty) return;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastUserKey, username);
    await prefs.setBool(_rememberKey, rememberPassword);

    try {
      await _secure.write(key: _secureUserKey, value: username);
      if (rememberPassword && password != null && password.isNotEmpty) {
        await _secure.write(key: _securePwdKey, value: password);
      } else {
        await _secure.delete(key: _securePwdKey);
      }
    } catch (e) {
      // 写失败不影响本次登录，只是下次要重输密码。
      debugPrint('CredentialStore: 安全存储写入失败，仅记住账号 —— $e');
    }
  }

  /// 只记住账号（未勾选「记住密码」时用）。
  Future<void> rememberUsername(String username) =>
      save(username: username, password: null, rememberPassword: false);

  /// 彻底忘记（账号 + 密码）。一般只在"切换账号、不保留任何痕迹"时调用；
  /// 普通退出登录**不要**调它。
  Future<void> clear() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastUserKey);
    await prefs.remove(_rememberKey);
    try {
      await _secure.delete(key: _secureUserKey);
      await _secure.delete(key: _securePwdKey);
    } catch (e) {
      debugPrint('CredentialStore: 安全存储清理失败 —— $e');
    }
  }
}
