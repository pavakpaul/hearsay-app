import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/help.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('fits on a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(const MaterialApp(home: HelpPage(canSave: true)));
    expect(find.text('Listen to a web page'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Keep the audio'), 300);
    await tester.scrollUntilVisible(find.text('What leaves your phone'), 300);
  });
}
