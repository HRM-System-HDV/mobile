import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/src/core/models/user.dart';
import 'package:mobile/src/core/network/api_client.dart';
import 'package:mobile/src/core/state/user_scope.dart';
import 'package:mobile/src/core/utils/date_format.dart';
import 'package:mobile/src/features/schedule/general.dart';
import 'package:mobile/src/features/schedule/schedule.dart';
import 'package:mobile/src/features/schedule/shift_repository.dart';

import 'repositories/mock_api_client.dart';

Widget signedIn(Widget screen) {
  return UserScope(
    notifier: ValueNotifier<UserModel?>(const UserModel(
      id: 'account-id',
      employeeId: 'employee-id',
      name: 'Nhân viên A',
      email: 'a@example.com',
      role: 'staff',
      assignedBranchId: 'branch-id',
    )),
    child: MaterialApp(home: screen),
  );
}

Map<String, dynamic> todayShift() => {
      'id': 'shift-id',
      'employeeId': 'employee-id',
      'templateId': 'template-id',
      'workDate': toIsoDate(vnDate(DateTime.now())),
      'scheduledStart': '08:00',
      'scheduledEnd': '12:00',
    };

void main() {
  testWidgets('personal schedule shows long template names on a narrow screen',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const templateName = 'Ca hành chính hỗ trợ vận hành tại chi nhánh Đà Nẵng';
    final api = MockApiClient()
      ..getJsonHandler = (path, _) => switch (path) {
            '/api/shifts' => [todayShift()],
            '/api/shift-templates' => [
                {'id': 'template-id', 'name': templateName},
              ],
            _ => [],
          };
    await tester.pumpWidget(
        signedIn(ScheduleScreen(repository: ShiftRepository(api: api))));
    await tester.pumpAndSettle();

    expect(
        api.requests
            .singleWhere((request) => request.path == '/api/shifts')
            .query,
        {'employeeId': 'employee-id'});
    expect(find.text(templateName), findsOneWidget);
    expect(find.text('08:00 - 12:00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('returning to the schedule refreshes and hides an approved leave shift', (tester) async {
    var shift = todayShift();
    final api = MockApiClient()
      ..getJsonHandler = (path, _) => switch (path) {
            '/api/shifts' => [shift],
            '/api/shift-templates' => [{'id': 'template-id', 'name': 'Ca cần nghỉ'}],
            _ => [],
          };
    await tester.pumpWidget(
        signedIn(ScheduleScreen(repository: ShiftRepository(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('Ca cần nghỉ'), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Chi tiết đơn'))));
    await tester.pumpAndSettle();
    shift = {...shift, 'status': 'đã hủy'};
    navigator.pop();
    await tester.pumpAndSettle();

    expect(find.text('Ca cần nghỉ'), findsNothing);
    expect(api.requests.where((request) => request.path == '/api/shifts'), hasLength(2));
  });

  testWidgets('personal schedule hides template IDs when the catalog fails',
      (tester) async {
    final api = MockApiClient()
      ..getJsonHandler = (path, _) {
        if (path == '/api/shifts') return [todayShift()];
        throw const ApiException('FORBIDDEN', '', 403);
      };
    await tester.pumpWidget(
        signedIn(ScheduleScreen(repository: ShiftRepository(api: api))));
    await tester.pumpAndSettle();

    expect(find.text('Ca làm việc'), findsOneWidget);
    expect(find.text('template-id'), findsNothing);
  });

  testWidgets('personal schedule shows a request failure instead of days off',
      (tester) async {
    final api = MockApiClient()
      ..getJsonHandler =
          (path, query) => throw const ApiException('FORBIDDEN', '', 403);
    await tester.pumpWidget(
        signedIn(ScheduleScreen(repository: ShiftRepository(api: api))));
    await tester.pumpAndSettle();

    expect(find.text('Không tải được lịch làm việc. Kéo xuống để thử lại.'),
        findsOneWidget);
    expect(find.text('Ngày nghỉ (OFF)'), findsNothing);
  });

  testWidgets(
      'general schedule shows coworkers and the headcount for the branch',
      (tester) async {
    final api = MockApiClient()
      ..getJsonHandler = (path, _) => switch (path) {
            '/api/shifts' => [todayShift()],
            '/api/shifts/summary' => [
                {
                  'templateId': 'template-id',
                  'workDate': todayShift()['workDate'],
                  'scheduledStart': '08:00',
                  'scheduledEnd': '12:00',
                  'staffCount': 2,
                  'staff': [
                    {'id': 'employee-id', 'name': 'Nhân viên A'},
                    {'id': 'coworker-id', 'name': 'Đồng nghiệp B'},
                  ],
                },
              ],
            '/api/shift-templates' => [
                {'id': 'another-template', 'name': 'Ca khác'}
              ],
            '/api/attendance/config' => <String, dynamic>{},
            _ => [],
          };
    await tester.pumpWidget(signedIn(GeneralScheduleScreen(api: api)));
    await tester.pumpAndSettle();

    expect(api.requests.where((request) => request.path == '/api/shifts'),
        hasLength(1));
    expect(
        api.requests.singleWhere((r) => r.path == '/api/shifts/summary').query,
        {'branchId': 'branch-id'});
    expect(find.text('08:00 - 12:00'), findsOneWidget);
    expect(find.text('2 NV'), findsOneWidget);
    await tester.tap(find.text('2 NV'));
    await tester.pumpAndSettle();
    expect(find.text('Nhân viên trong ca (2 người)'), findsOneWidget);
    expect(find.text('Nhân viên A'), findsOneWidget);
    expect(find.text('Đồng nghiệp B'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Đồng nghiệp B'),
        matching: find.byWidgetPredicate((w) => w is InkWell && w.onTap == null),
      ),
      findsOneWidget,
    );
  });
}
