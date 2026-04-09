import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:scan_app/main.dart';

void main() {
  testWidgets('Home screen shows empty state and Scanner button',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ScanApp());

    expect(find.text('Mes scans'), findsOneWidget);
    expect(find.text('Aucun document'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, 'Scanner'), findsOneWidget);
  });
}
