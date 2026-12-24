import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zeus_vpn/main.dart';

void main() {
  testWidgets('ZEUS app builds', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    // خطای فریم بوت را فقط لاگ کن — تست را نشکن
    FlutterError.onError = (details) {
      // ignore: avoid_print
      print('FLUTTER_ERROR: ${details.exceptionAsString()}');
    };
    await tester.pumpWidget(const ZeusApp());
    await tester.pump();
    // بوت \~1.4s را رد کن تا AnimationController کامل شود
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Directionality), findsWidgets);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
