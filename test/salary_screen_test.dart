import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/src/core/models/user.dart';
import 'package:mobile/src/core/state/user_scope.dart';
import 'package:mobile/src/features/salary/salary.dart';

import 'repositories/mock_api_client.dart';

void main() {
  testWidgets('shows attendance earnings before payroll issues a payslip',
      (tester) async {
    final today = DateTime.now().toIso8601String().split('T').first;
    final user = ValueNotifier<UserModel?>(const UserModel(
      id: 'account',
      employeeId: 'employee',
      name: 'Nhân viên',
      email: 'staff@example.com',
      role: 'staff',
    ));
    addTearDown(user.dispose);
    final api = MockApiClient()
      ..getJsonHandler = (path, _) => path == '/api/attendance'
          ? [
              {
                'workDate': today,
                'checkIn': '${today}T18:00:00+07:00',
                'checkOut': '${today}T22:00:00+07:00',
                'earnedSalary': '120000',
                'penaltyAmount': '10000',
                'workedSeconds': 14400,
              },
              {
                'workDate': today,
                'checkIn': '${today}T08:00:00+07:00',
                'earnedSalary': '0',
              },
            ]
          : [];
    await tester.pumpWidget(MaterialApp(
      home: UserScope(notifier: user, child: SalaryScreen(api: api)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Tạm tính theo chấm công'), findsOneWidget);
    expect(find.textContaining('110.000'), findsOneWidget);
    expect(find.text('1 ca'), findsOneWidget);
  });

  testWidgets('owner sends a complaint and confirms the selected payslip',
      (tester) async {
    final user = ValueNotifier<UserModel?>(const UserModel(
      id: 'account',
      employeeId: 'employee',
      name: 'Nhân viên',
      email: 'staff@example.com',
      role: 'staff',
    ));
    addTearDown(user.dispose);
    var status = 'pending_confirmation';
    Map<String, dynamic> payslip(String month) => {
          'id': 'slip',
          'employeeId': 'employee',
          'month': month,
          'status': status,
        };
    var month = '';
    final api = MockApiClient()
      ..getJsonHandler = (path, query) {
        if (path == '/api/payroll/payslips') {
          month = query!['month']!;
          return [payslip(month)];
        }
        if (path == '/api/payroll/payslips/slip') return payslip(month);
        return [];
      }
      ..postJsonHandler = (path, _) {
        if (path.endsWith('/confirm')) status = 'confirmed';
        return {};
      };
    await tester.pumpWidget(MaterialApp(
      home: UserScope(notifier: user, child: SalaryScreen(api: api)),
    ));
    await tester.pumpAndSettle();
    final complaint = find.text('Khiếu nại phiếu lương');
    await tester.ensureVisible(complaint);
    await tester.pumpAndSettle();
    await tester.tap(complaint);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Kiểm tra tiền công');
    await tester.tap(find.widgetWithText(TextButton, 'Gửi'));
    await tester.pumpAndSettle();
    expect(
        api.requests.singleWhere((r) => r.path.endsWith('/complaints')).payload,
        {'message': 'Kiểm tra tiền công'});
    await tester.tap(find.text('Chốt phiếu lương'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Xác nhận'));
    await tester.pumpAndSettle();
    expect(
        api.requests.where((r) => r.path.endsWith('/confirm')), hasLength(1));
    expect(find.text('Chốt phiếu lương'), findsNothing);
    expect(find.text('Trạng thái: Đã chốt'), findsOneWidget);
  });
}
