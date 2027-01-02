import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../network/api_client.dart';

/// Real devices always read the connected network. Simulator test values are
/// opt-in dart-defines, accepted only by a debug build on an iOS simulator.
class AttendanceWifi {
  AttendanceWifi({
    Future<bool> Function()? isIosSimulator,
    bool debugBuild = kDebugMode,
    String simulatorBssid =
        const String.fromEnvironment('SIMULATOR_WIFI_BSSID'),
    String simulatorSsid = const String.fromEnvironment('SIMULATOR_WIFI_SSID'),
  })  : _isIosSimulator = isIosSimulator ?? _detectIosSimulator,
        _debugBuild = debugBuild,
        _simulatorBssid = simulatorBssid,
        _simulatorSsid = simulatorSsid;

  final Future<bool> Function() _isIosSimulator;
  final bool _debugBuild;
  final String _simulatorBssid;
  final String _simulatorSsid;

  static Future<bool> _detectIosSimulator() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return !(await DeviceInfoPlugin().iosInfo).isPhysicalDevice;
    } catch (_) {
      // Detection failure must not enable simulator test data.
      return false;
    }
  }

  static bool _validBssid(String? value) =>
      value != null &&
      RegExp(r'^(?:[0-9a-f]{2}:){5}[0-9a-f]{2}$').hasMatch(value) &&
      value != '00:00:00:00:00:00' &&
      value != '02:00:00:00:00:00';

  Future<bool> get isSimulatorTestMode async =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      _debugBuild &&
      _validBssid(_simulatorBssid.trim().toLowerCase()) &&
      await _isIosSimulator();

  Future<Map<String, String>> read() async {
    final simulator = !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        await _isIosSimulator();
    if (simulator) {
      final bssid = _simulatorBssid.trim().toLowerCase();
      if (_debugBuild && _validBssid(bssid)) {
        return {
          'bssid': bssid,
          if (_simulatorSsid.trim().isNotEmpty) 'ssid': _simulatorSsid.trim()
        };
      }
      throw const ApiException(
        'WIFI_SIMULATOR',
        'iPhone Simulator không đọc được Wi-Fi. Dùng iPhone thật để chấm công, hoặc cấu hình Wi-Fi kiểm thử cho bản debug trên Simulator.',
        400,
      );
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      final status = await Permission.locationWhenInUse.request();
      if (!status.isGranted) {
        throw const ApiException('WIFI_PERMISSION',
            'Vui lòng cấp quyền vị trí để xác minh Wi-Fi chấm công', 400);
      }
    }
    try {
      final info = NetworkInfo();
      final bssid = (await info.getWifiBSSID())?.trim().toLowerCase();
      final ssid = (await info.getWifiName())?.replaceAll('"', '').trim();
      if (!_validBssid(bssid)) {
        throw const ApiException(
            'WIFI_UNAVAILABLE',
            'Không đọc được Wi-Fi hiện tại. Hãy kết nối Wi-Fi chi nhánh, bật vị trí và thử lại',
            400);
      }
      return {
        'bssid': bssid!,
        if (ssid != null && ssid.isNotEmpty && ssid != '<unknown ssid>')
          'ssid': ssid
      };
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(
          'WIFI_UNAVAILABLE',
          'Không đọc được Wi-Fi hiện tại. Kiểm tra kết nối và quyền vị trí',
          400);
    }
  }
}
