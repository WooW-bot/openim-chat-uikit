import 'package:flutter_test/flutter_test.dart';
import 'package:openim_chat_uikit_example/main.dart';

void main() {
  testWidgets('renders login page', (WidgetTester tester) async {
    await tester.pumpWidget(const UIKitExampleApp());
    expect(find.text('登录 OpenIM'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
  });
}
