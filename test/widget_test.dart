import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zeus_vpn/main.dart';

void main() {
  testWidgets('ZEUS app builds', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ZeusApp());
    await tester.pump(); // frame اول
    await tester.pump(const Duration(milliseconds: 400));
    // حداقل یک ویجت MaterialApp/Scaffold زنده باشد
    expect(find.byType(Directionality), findsWidgets);
  });
}
