import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/src/core/models/user.dart';
import 'package:mobile/src/core/models/branch.dart';
import 'package:mobile/src/core/state/user_scope.dart';
import 'package:mobile/src/features/attendance/adjustment.dart';
import 'package:mobile/src/features/approvals/approval_repository.dart';
import 'package:mobile/src/features/notifications/request_detail.dart';
import 'package:mobile/src/features/attendance/attendance_repository.dart';
import 'package:mobile/src/features/schedule/shift_detail.dart';
import 'package:mobile/src/features/home/home.dart';
import 'package:mobile/src/features/leave_request/leave_repository.dart';
import 'package:mobile/src/features/schedule/shift_form.dart';
import 'package:mobile/src/features/schedule/schedule_service.dart';
import 'package:mobile/src/features/schedule/shift_repository.dart';
import 'repositories/mock_api_client.dart';

const user = UserModel(
    id: 'account-id',
    employeeId: 'employee-id',
    name: 'Test',
    email: 'test@test.local',
    role: 'manager');
const shift = ShiftDetail(
    id: 'source-shift',
    shiftName: 'Ca sáng',
    startTime: '07:00',
    endTime: '15:00',
    hours: 8,
    branch: 'HN',
    role: 'Nhân viên',
    status: 'upcoming');

Future<void> host(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = ValueNotifier<UserModel?>(user);
  addTearDown(notifier.dispose);
  await tester.pumpWidget(
      MaterialApp(home: UserScope(notifier: notifier, child: screen)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Nghỉ ca gửi ngày nghỉ, employeeId và ca cần khóa',
      (tester) async {
    final api = MockApiClient()..postJsonResponse = {'id': 'request'};
    await host(
        tester,
        ShiftActionFormScreen(
            shift: shift,
            date: '01/01/2099',
            dayOfWeek: 'T2',
            actionType: ShiftActionType.leave,
            leaveRepository: LeaveRepository(api: api)));
    await tester.enterText(find.byType(TextFormField), 'Có việc gia đình');
    await tester.tap(find.text('Gửi'));
    await tester.pumpAndSettle();
    final body = api.requests.single.payload!;
    expect(body['employeeId'], 'employee-id');
    expect(body['leaveStartDate'], '2099-01-01');
    expect(body['leaveEndDate'], '2099-01-01');
    expect(body['sourceShiftId'], shift.id);
    expect(body.containsKey('notification'), false);
  });

  for (final action in [ShiftActionType.cover, ShiftActionType.swap]) {
    testWidgets('${action.name} hiển thị tên chi nhánh và bỏ khung lưu ý',
        (tester) async {
      final previousBranches = branches;
      addTearDown(() => updateBranchCache(previousBranches));
      const branch = Branch(
        id: 'branch-id',
        branchCode: 'CN-01',
        name: 'Chi nhánh Hà Nội',
        address: '',
      );
      updateBranchCache([branch]);
      final api = MockApiClient()
        ..getJsonHandler = (path, _) => path == '/api/requests/shift-options'
            ? {'employees': [], 'shifts': []}
            : [];
      await host(
        tester,
        ShiftActionFormScreen(
          shift: shift.copyWith(branch: '', branchId: branch.id),
          date: '01/01/2099',
          dayOfWeek: 'T2',
          actionType: action,
          leaveRepository: LeaveRepository(api: api),
          shiftRepository: ShiftRepository(api: api),
        ),
      );

      expect(find.text(branch.name), findsOneWidget);
      expect(find.textContaining('Chỉ đổi được ca chưa tới giờ'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final legacy in [false, true]) {
    testWidgets('Chi tiết đổi ca hiển thị cả hai ca, không hiện mã ($legacy)',
        (tester) async {
      const id = '01a2bfa7-25fe-7673-ae52-44373c183d74';
      final api = MockApiClient()
        ..getJsonResponse = {
          'type': 'shift_swap',
          'targetShiftId': 'target-shift',
          'targetEmployeeId': user.employeeId,
          'senderName': 'Đỗ Hoàng Nam',
          'recipientName': 'Trần Đức Huy',
          'shiftSwapMode': 'manager_approval',
          'content': legacy
              ? 'Xin đổi ca với Trần Đức Huy (mã $id).\n'
                  'Ca của tôi: Ca Sáng (08:00 - 12:00) ngày 03/01/2027 tại .\n'
                  'Ca muốn nhận: Ca Chiều (13:00 - 17:00) ngày 03/01/2027.\n'
                  'Lý do: Vướng lịch học'
              : 'Vướng lịch học',
          if (!legacy) ...{
            'sourceShift': {
              'name': 'Ca Sáng',
              'date': '2027-01-03',
              'start': '08:00',
              'end': '12:00'
            },
            'targetShift': {
              'name': 'Ca Chiều',
              'date': '2027-01-03',
              'start': '13:00',
              'end': '17:00'
            },
          },
        };
      await host(
        tester,
        ShiftRequestDetailScreen(
          requestId: 'request-id',
          title: 'Đổi ca',
          senderName: '—',
          senderRole: '',
          requestType: 'swap',
          shiftName: '—',
          shiftTime: '—',
          shiftDate: '—',
          branch: 'Chi nhánh Hà Nội',
          reason: '',
          repository: ApprovalRepository(api: api),
        ),
      );

      expect(find.text('Ca Sáng'), findsOneWidget);
      expect(find.text('Ca Chiều'), findsOneWidget);
      expect(find.text('03/01/2027'), findsNWidgets(2));
      expect(find.text('08:00 - 12:00'), findsOneWidget);
      expect(find.text('13:00 - 17:00'), findsOneWidget);
      expect(find.text('Chi nhánh Hà Nội'), findsNWidgets(2));
      expect(find.text('Vướng lịch học'), findsOneWidget);
      expect(find.textContaining(id), findsNothing);
      expect(find.text('Chấp nhận'), findsNothing);
      if (!legacy) {
        (api.getJsonResponse as Map<String, dynamic>)['shiftSwapMode'] =
            'mutual_acceptance';
        tester.view.physicalSize = const Size(400, 850);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, 320));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Chấp nhận'), 200);
        expect(find.text('Chấp nhận'), findsOneWidget);
      }
    });
  }

  for (final kind in ['leave', 'cover', 'incoming swap']) {
    testWidgets('Ca đang chờ chỉ cho hủy yêu cầu ($kind)', (tester) async {
      final api = MockApiClient();
      var pending = true;
      api.getJsonHandler = (path, _) => path == '/api/requests' && pending
          ? [
              {
                'id': 'pending-request',
                'type': kind == 'leave' ? 'leave' : 'shift_swap',
                'status': 'pending',
                'employeeId': kind == 'incoming swap' ? 'colleague' : user.employeeId,
                'sourceShiftId': kind == 'incoming swap' ? 'colleague-shift' : shift.id,
                if (kind == 'incoming swap') ...{
                  'targetEmployeeId': user.employeeId,
                  'targetShiftId': shift.id,
                },
              }
            ]
          : [];
      api.deleteHandler = (_) => pending = false;

      await host(
        tester,
        ShiftDetailScreen(
          shift: shift,
          date: '03/01/2027',
          dayOfWeek: 'CN',
          attendanceRepository: AttendanceRepository(api: api),
          leaveRepository: LeaveRepository(api: api),
        ),
      );
      expect(api.requests.any((request) => request.path == '/api/requests' &&
          request.query?['shiftId'] == shift.id), isTrue);
      expect(find.text('Đổi ca làm việc'), findsNothing);
      expect(find.text('Xin nghỉ ca'), findsNothing);
      expect(find.text('Nhờ làm thay'), findsNothing);
      await tester.tap(find.text('Hủy yêu cầu'));
      await tester.pumpAndSettle();
      expect(api.requests.any((request) => request.method == 'DELETE' &&
          request.path == '/api/requests/pending-request'), isTrue);
      expect(find.text('Đổi ca làm việc'), findsOneWidget);
    });
  }

  testWidgets('Nhờ làm thay lấy danh bạ theo ca và để backend gửi thông báo',
      (tester) async {
    final api = MockApiClient()..postJsonResponse = {'id': 'request'};
    api.getJsonHandler = (path, query) => path == '/api/requests/shift-options'
        ? {
            'employees': [
              {'id': 'target-id', 'name': 'Đồng nghiệp'}
            ],
            'shifts': []
          }
        : [];
    await host(
        tester,
        ShiftActionFormScreen(
            shift: shift,
            date: '01/01/2099',
            dayOfWeek: 'T2',
            actionType: ShiftActionType.cover,
            leaveRepository: LeaveRepository(api: api),
            shiftRepository: ShiftRepository(api: api)));
    expect(api.requests.first.query, {'sourceShiftId': 'source-shift'});
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đồng nghiệp').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi'));
    await tester.pumpAndSettle();
    final body = api.requests.last.payload!;
    expect(body['employeeId'], 'employee-id');
    expect(body['sourceShiftId'], 'source-shift');
    expect(body['targetEmployeeId'], 'target-id');
    expect(body.containsKey('notification'), false);
  });

  testWidgets(
      'Chi tiết ca tải công theo employeeId và tính giờ qua đêm từ timestamp',
      (tester) async {
    final api = MockApiClient()
      ..getJsonResponse = [
        {
          'id': 'att',
          'shiftId': 'source-shift',
          'employeeId': 'employee-id',
          'workDate': '2020-01-01',
          'checkIn': DateTime(2020, 1, 1, 22).toUtc().toIso8601String(),
          'checkOut': DateTime(2020, 1, 2, 6).toUtc().toIso8601String(),
          'status': 'present',
        }
      ];
    await host(
        tester,
        ShiftDetailScreen(
            shift: shift,
            date: '01/01/2020',
            dayOfWeek: 'T2',
            attendanceRepository: AttendanceRepository(api: api)));
    expect(api.requests.single.query, {'employeeId': 'employee-id'});
    expect(find.text('22:00'), findsOneWidget);
    expect(find.text('06:00'), findsOneWidget);
    expect(find.text('8.0 giờ'), findsOneWidget);
  });

  testWidgets('Trang chủ khôi phục ca đang làm từ API khi mở ứng dụng',
      (tester) async {
    final api = MockApiClient();
    api.getJsonHandler = (path, query) => path == '/api/shifts'
        ? [
            {
              'id': 'active-shift',
              'employeeId': 'employee-id',
              'workDate': '2020-01-01',
              'templateId': 'template',
              'scheduledStart': '22:00',
              'scheduledEnd': '06:00',
              'attendanceState': 'working',
              'canCheckout': true,
              'attendance': {
                'id': 'att',
                'shiftId': 'active-shift',
                'checkIn': DateTime(2020, 1, 1, 22).toUtc().toIso8601String()
              },
            }
          ]
        : [
            {'id': 'template', 'name': 'Ca đêm'}
          ];
    await host(
        tester,
        HomeScreen(
            currentUser: user, shiftRepository: ShiftRepository(api: api)));
    expect(find.text('Chấm công ra ca'), findsOneWidget);
    expect(api.requests.first.query, {'employeeId': 'employee-id'});
  });

  testWidgets('Tiêu đề bổ sung công dài không đẩy trạng thái ra ngoài thẻ',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const title = 'Bổ sung chấm công: 29/12/2026 (13:00 - 17:00)';
    final api = MockApiClient()
      ..getJsonHandler = (path, _) => path == '/api/requests'
          ? [
              {
                'id': 'request',
                'type': 'work_supplement',
                'title': title,
                'status': 'pending',
              }
            ]
          : [];
    await host(
        tester,
        AttendanceAdjustmentScreen(
            leaveRepository: LeaveRepository(api: api),
            shiftRepository: ShiftRepository(api: api)));

    expect(tester.takeException(), isNull);
    expect(find.text(title), findsOneWidget);
    expect(find.text('Chờ duyệt'), findsOneWidget);
    expect(tester.getRect(find.text('Chờ duyệt')).right, lessThan(320));
  });

  for (final inTime in ['22:00', '00:10']) {
    testWidgets(
        'Bổ sung công qua đêm với giờ vào $inTime gửi timestamp có múi giờ',
        (tester) async {
      final api = MockApiClient()..postJsonResponse = {'id': 'request'};
      api.getJsonHandler = (path, query) => path == '/api/shifts'
          ? [
              {
                'id': 'real-shift',
                'employeeId': 'employee-id',
                'workDate': '2020-01-01',
                'templateId': 'template',
                'scheduledStart': '22:00',
                'scheduledEnd': '06:00',
              }
            ]
          : [];
      await host(
          tester,
          AttendanceAdjustmentScreen(
              leaveRepository: LeaveRepository(api: api),
              shiftRepository: ShiftRepository(api: api)));
      expect(api.requests.every((r) => r.query?['employeeId'] == 'employee-id'),
          true);
      await tester.tap(find.text('Tạo yêu cầu'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), inTime);
      await tester.enterText(find.byType(TextField).at(1), '06:00');
      await tester.enterText(find.byType(TextField).at(2), 'Quên chấm công');
      await tester.tap(find.text('Gửi yêu cầu bổ sung'));
      await tester.pumpAndSettle();
      final body = api.requests.firstWhere((r) => r.method == 'POST').payload!;
      expect(body['employeeId'], 'employee-id');
      expect(body['sourceShiftId'], 'real-shift');
      expect(
          DateTime.parse(body['requestedCheckIn']).toLocal(),
          inTime == '22:00'
              ? DateTime(2020, 1, 1, 22)
              : DateTime(2020, 1, 2, 0, 10));
      expect(DateTime.parse(body['requestedCheckOut']).toLocal(),
          DateTime(2020, 1, 2, 6));
    });
  }
}
