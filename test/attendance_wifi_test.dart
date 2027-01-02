import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/src/core/network/api_client.dart';
import 'package:mobile/src/core/services/attendance_wifi.dart';
import 'package:mobile/src/features/attendance/attendance_repository.dart';
import 'repositories/mock_api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const network = MethodChannel('dev.fluttercommunity.plus/network_info');
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  String? bssid;
  bool granted = true;
  setUp(() {
    bssid = 'AA:BB:CC:DD:EE:FF';
    granted = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            permissions, (call) async => {5: granted ? 1 : 0});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(network,
            (call) async => call.method == 'wifiBSSID' ? bssid : '"Office"');
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(network, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissions, null);
  });

  test('Vào/ra ca đều đọc Wi-Fi hiện tại mỗi lần và gửi object wifi', () async {
    final api = MockApiClient()..postJsonResponse = <String, dynamic>{};
    final repo = AttendanceRepository(api: api);
    await repo.checkInWithDeviceWifi(employeeId: 'employee', shiftId: 'shift');
    expect(api.requests.last.payload!['wifi'],
        {'ssid': 'Office', 'bssid': 'aa:bb:cc:dd:ee:ff'});
    bssid = '11:22:33:44:55:66';
    await repo.checkOutWithDeviceWifi(employeeId: 'employee', shiftId: 'shift');
    expect(api.requests.last.path, '/api/attendance/checkout');
    expect(api.requests.last.payload!['wifi']['bssid'], bssid);
  });
  test('Không đọc được Wi-Fi thì không gửi request chấm công', () async {
    final api = MockApiClient();
    final repo = AttendanceRepository(api: api);
    for (final value in [null, '', '00:00:00:00:00:00', '02:00:00:00:00:00']) {
      bssid = value;
      await expectLater(
          repo.checkInWithDeviceWifi(employeeId: 'employee', shiftId: 'shift'),
          throwsA(isA<ApiException>()));
    }
    expect(api.requests.where((request) => request.method == 'POST'), isEmpty);
  });
  test('Từ chối quyền vị trí có thông báo rõ ràng', () async {
    granted = false;
    await expectLater(
        AttendanceWifi().read(),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'WIFI_PERMISSION')));
  });
  test('Wi-Fi disabled in backend config skips device read; enabling blocks missing Wi-Fi', () async {
    final api = MockApiClient()..getJsonResponse = {'requireWifi': false}..postJsonResponse = <String, dynamic>{};
    final wifi = AttendanceWifi(isIosSimulator: () async => false);
    bssid = null;
    final repo = AttendanceRepository(api: api, wifi: wifi);
    await repo.checkInWithDeviceWifi(employeeId: 'e', shiftId: 's');
    expect(api.requests.last.payload!['wifi'], isEmpty);
    api.getJsonResponse = {'requireWifi': true};
    await expectLater(repo.checkOutWithDeviceWifi(employeeId: 'e', shiftId: 's'), throwsA(isA<ApiException>()));
    expect(api.requests.where((request) => request.method == 'POST').length, 1);
  });

  group('iOS Simulator', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    test('reports simulator limitation clearly without sending attendance',
        () async {
      final api = MockApiClient();
      final wifi = AttendanceWifi(isIosSimulator: () async => true);
      await expectLater(
        AttendanceRepository(api: api, wifi: wifi)
            .checkInWithDeviceWifi(employeeId: 'e', shiftId: 's'),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'WIFI_SIMULATOR')),
      );
      expect(api.requests.where((request) => request.method == 'POST'), isEmpty);
    });

    test('explicit debug simulator data reaches the normal attendance API',
        () async {
      final api = MockApiClient()..postJsonResponse = <String, dynamic>{};
      final wifi = AttendanceWifi(
          isIosSimulator: () async => true,
          simulatorBssid: 'AA:BB:CC:DD:EE:FF',
          simulatorSsid: 'Office');
      await AttendanceRepository(api: api, wifi: wifi)
          .checkInWithDeviceWifi(employeeId: 'e', shiftId: 's');
      expect(api.requests.where((request) => request.method == 'POST').single.path, '/api/attendance/checkin');
      expect(api.requests.where((request) => request.method == 'POST').single.payload!['wifi'],
          {'ssid': 'Office', 'bssid': 'aa:bb:cc:dd:ee:ff'});
    });

    test('release and profile builds reject simulator data', () async {
      final wifi = AttendanceWifi(
          isIosSimulator: () async => true,
          debugBuild: false,
          simulatorBssid: 'aa:bb:cc:dd:ee:ff');
      await expectLater(
          wifi.read(),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'WIFI_SIMULATOR')));
    });

    test(
        'physical iPhones ignore simulator values and still require device Wi-Fi',
        () async {
      bssid = null;
      final wifi = AttendanceWifi(
          isIosSimulator: () async => false,
          simulatorBssid: 'aa:bb:cc:dd:ee:ff');
      await expectLater(
          wifi.read(),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'WIFI_UNAVAILABLE')));
    });

    test('invalid simulator BSSID is rejected', () async {
      final wifi = AttendanceWifi(
          isIosSimulator: () async => true,
          simulatorBssid: '02:00:00:00:00:00');
      await expectLater(
          wifi.read(),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'WIFI_SIMULATOR')));
    });
  });
}
