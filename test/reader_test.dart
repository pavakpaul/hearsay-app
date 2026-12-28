import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/reader.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  String page(String text) =>
      jsonEncode(jsonEncode({'sure': true, 'text': text}));

  test('takes the text that the script found', () {
    expect(pageText(page('Hello "you"\n')), (
      sure: true,
      text: 'Hello "you"\n',
    ));
    expect(pageText('null'), isNull);
    expect(pageText(page('\n' * 500000))?.text.length, 500000);
  });

  test('limits the text again, as a page can change the script', () {
    expect(pageText(page('a' * 600000))?.text.length, 500000);
    expect(() => pageText(page('a' * 5000000)), throwsA(isA<PageTooLong>()));
  });

  testWidgets('keeps the end of a long site name visible', (tester) async {
    Future<Rect> show(String host) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(appBar: AppBar(title: SiteName(host))),
        ),
      );
      return tester.getRect(find.text(host));
    }

    final bar = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final long = await show('www.bank.com.${'a' * 60}.evil.example');
    expect(long.right, lessThanOrEqualTo(bar));
    expect(long.left, lessThan(0));
    final short = await show('a.com');
    expect(short.left, inInclusiveRange(0, 100));
  });
}
