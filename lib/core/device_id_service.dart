import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 打卡风控用的设备标识。
///
/// 设计取舍（与 `docs/打卡频次风控方案_2026-12-10.md` 一致）：
///
/// - 只在上报里带一个**随机 UUID**，不读 IMEI / IDFA / IDFV，
///   因此不需要向苹果或谷歌申请任何权限，也没有跨 App 追踪风险。
/// - 存进 `flutter_secure_storage`：iOS 落在 Keychain（卸载 App 仍在），
///   Android 落在 Keystore 加密存储（**清除 App 数据会重置**，按"不做万无一失"
///   的口径接受）。平台选项与 [CredentialStore] 保持一致：锁屏可读、
///   `this_device` 不随 iCloud 备份迁移到新机。
/// - 用独立 key，**不碰登录凭据的任何条目**。
///
/// 获取失败一律返回 null：后端收到空 deviceId 会跳过同设备拦截，
/// 但不能让老师因为设备号读不到就打不了卡。
class DeviceIdService {
  DeviceIdService._();

  static final DeviceIdService instance = DeviceIdService._();

  static const String _storageKey = 'teacher_app_clock_device_id';

  static const AndroidOptions _androidOptions = AndroidOptions();

  static const IOSOptions _iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  static const FlutterSecureStorage _secure = FlutterSecureStorage(
    aOptions: _androidOptions,
    iOptions: _iosOptions,
  );

  String? _cached;

  /// 读取本机打卡设备标识；首次调用生成并持久化。
  Future<String?> getOrCreateDeviceId() async {
    final String? cached = _cached;
    if (cached != null && cached.isNotEmpty) return cached;

    try {
      String? id = await _secure.read(key: _storageKey);
      if (id == null || id.isEmpty) {
        id = _newUuidV4();
        await _secure.write(key: _storageKey, value: id);
      }
      _cached = id;
      return id;
    } catch (e) {
      // Keystore / Keychain 不可用（系统升级、备份还原等）：静默降级。
      debugPrint('DeviceIdService: 设备标识不可用，本次跳过风控上报 —— $e');
      return null;
    }
  }

  /// UUID v4。用 `Random.secure()` 自行生成，避免为 16 个字节引入 uuid 依赖
  /// （动 pubspec 就要重跑 pub get，对这次改动没有必要）。
  static String _newUuidV4() {
    final Random rnd = Random.secure();
    final List<int> b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // version 4
    b[8] = (b[8] & 0x3f) | 0x80; // variant RFC 4122
    final String hex =
        b.map((int x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
