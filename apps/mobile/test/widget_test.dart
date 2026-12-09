import 'package:flutter_test/flutter_test.dart';
import 'package:malix_remote/main.dart';

void main() {
  testWidgets('MALIX REMOTE app launches and shows welcome screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MalixRemoteApp());
    await tester.pump();

    expect(find.text('Welcome to MALIX REMOTE'), findsOneWidget);
    expect(find.text('CONNECT SERVER'), findsOneWidget);
  });
}
