import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/src/app.dart';
import 'package:mobile/src/features/auth/login.dart';
import 'package:mobile/src/core/theme/theme.dart';

void main() {
  testWidgets('App starts with HRM splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(const HRMApp());
    expect(find.text('HRM Enterprise'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
  });

  testWidgets('Tapping the login field borders opens text input',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const LoginScreen(),
    ));
    final fields = find.byType(TextField);

    for (final index in [0, 1]) {
      final field = fields.at(index);
      final bounds = tester.getRect(field);
      await tester.tapAt(Offset(bounds.left + 20, bounds.top + 5));
      await tester.pump();

      final editable =
          find.descendant(of: field, matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    }

    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(1)).obscureText, isFalse);
  });
}
