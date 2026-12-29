import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearsay/library.dart';
import 'package:hearsay/player.dart';
import 'package:hearsay/recordings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('shows times', () {
    expect(clock(Duration.zero), '0:00');
    expect(clock(const Duration(minutes: 4, seconds: 5)), '4:05');
    expect(clock(const Duration(hours: 1, minutes: 4, seconds: 5)), '1:04:05');
  });

  test('remembers a place, but not at the beginning or end', () {
    const length = Duration(minutes: 10);
    const middle = Duration(minutes: 4);
    expect(placeToKeep(middle, length), middle);
    expect(placeToKeep(const Duration(seconds: 1), length), null);
    expect(placeToKeep(const Duration(seconds: 598), length), null);
    expect(placeToKeep(length, length), null);
  });

  test('keeps places in a file', () {
    const places = {12: Duration(milliseconds: 1500), 7: Duration(hours: 2)};
    expect(decodePlaces(encodePlaces(places)), places);
  });

  group('the library', () {
    late List<Map<String, Object>> files;

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('hearsay/save'),
        (call) async {
          if (call.method == 'delete') {
            files.removeWhere(
              (file) => file['uri'] == (call.arguments as Map)['uri'],
            );
          }
          return call.method == 'list' ? files : null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '/nowhere',
      );
      await tester.pumpWidget(MaterialApp(home: LibraryPage(Reader())));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('says how to fill it', (tester) async {
      files = [];
      await open(tester);
      expect(find.textContaining('Nothing here yet'), findsOneWidget);
    });

    testWidgets('lists recordings and asks before deleting', (tester) async {
      files = [
        {
          'id': 1,
          'uri': 'content://1',
          'name': 'A long story about a river and a mill (1).m4a',
          'saved': 1798500000,
          'length': 3845000,
        },
      ];
      await open(tester);
      final title = find.text('A long story about a river and a mill (1)');
      expect(title, findsOneWidget);
      expect(find.textContaining('1:04:05'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(files, hasLength(1));
      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(files, isEmpty);
      expect(title, findsNothing);
    });
  });
}
