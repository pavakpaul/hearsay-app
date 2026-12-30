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

  test('finds words in any order and case', () {
    expect(isFound('The old Mill by the river', 'RIVER mill'), true);
    expect(isFound('The old Mill by the river', 'mil'), true);
    expect(isFound('The old Mill by the river', 'mill boat'), false);
    expect(isFound('今朝は天気がとても良かった', '天気'), true);
    expect(isFound('Anything', ''), true);
  });

  test('knows what comes next', () {
    final all = [
      for (final id in [9, 5, 2])
        (
          id: id,
          uri: '',
          title: '$id',
          saved: DateTime(2026),
          length: Duration.zero,
        ),
    ];
    expect(neighbour(all, 9, 1)?.id, 5);
    expect(neighbour(all, 2, -1)?.id, 5);
    expect(neighbour(all, 9, -1), null);
    expect(neighbour(all, 2, 1), null);
    expect(neighbour(all, 7, 1), null); // it was deleted
    List<int> ids(List<Recording> some) => [for (final one in some) one.id];
    expect(ids(shown(all)), [9, 5, 2]);
    expect(ids(shown(all, only: {2, 5})), [5, 2]);
    expect(ids(shown(all, only: {2, 5}, search: '2')), [2]);
    expect(ids(shown(all, only: {2}, keep: 9)), [9, 2]); // it plays
  });

  testWidgets('the page stays above the buttons of Android', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    const page = Key('page');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ListeningBar(Reader(), onTap: () {}),
          body: const SafeArea(child: SizedBox.expand(key: page)),
        ),
      ),
    );
    expect(
      tester.getBottomLeft(find.byKey(page)).dy,
      tester.view.physicalSize.height - 48,
    );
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
          if (call.method == 'rename') {
            final {'uri': uri, 'name': name} = call.arguments as Map;
            files.firstWhere((file) => file['uri'] == uri)['name'] =
                '$name.m4a';
            return '$name.m4a';
          }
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

    testWidgets('searches', (tester) async {
      files = [
        for (final (i, name) in ['A river.m4a', 'A mill.m4a'].indexed)
          {'id': i, 'uri': '$i', 'name': name, 'saved': 0, 'length': 9000},
      ];
      await open(tester);
      await tester.enterText(find.byType(TextField), 'mill');
      await tester.pumpAndSettle();
      expect(find.text('A mill'), findsOneWidget);
      expect(find.text('A river'), findsNothing);
      await tester.enterText(find.byType(TextField), 'boat');
      await tester.pumpAndSettle();
      expect(find.textContaining('No recording has "boat"'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear the search'));
      await tester.pumpAndSettle();
      expect(find.text('A river'), findsOneWidget);
    });

    testWidgets('shows only favorites', (tester) async {
      files = [
        for (final (i, name) in ['A river.m4a', 'A mill.m4a'].indexed)
          {'id': i, 'uri': '$i', 'name': name, 'saved': 0, 'length': 9000},
      ];
      await open(tester);
      Future<void> tap(Finder what) async {
        await tester.tap(what);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Show only favorites'));
      expect(find.textContaining('No favorites yet'), findsOneWidget);
      await tap(find.byTooltip('Show all recordings'));
      await tap(find.byTooltip('Add to favorites').first);
      await tap(find.byTooltip('Show only favorites'));
      expect(find.text('A river'), findsOneWidget);
      expect(find.text('A mill'), findsNothing);
      await tap(find.byTooltip('Remove from favorites'));
      expect(find.text('A river'), findsNothing);
      await tap(find.byTooltip('Show all recordings'));
      expect(find.text('A river'), findsOneWidget);
    });

    testWidgets('opens the menu with a long press', (tester) async {
      files = [
        {'id': 1, 'uri': '1', 'name': 'Old.m4a', 'saved': 0, 'length': 9000},
      ];
      await open(tester);
      await tester.longPress(find.text('Old'));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Add to favorites'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(await Recordings.favorites(), {1});
      await Recordings.setFavorite(1, false);
    });

    testWidgets('renames', (tester) async {
      files = [
        {'id': 1, 'uri': '1', 'name': 'Old.m4a', 'saved': 0, 'length': 9000},
      ];
      await open(tester);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      final box = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(box, 'New: name');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(files.single['name'], 'New name.m4a');
      expect(find.text('New name'), findsOneWidget);
    });

    testWidgets('deletes with a swipe, unless undone', (tester) async {
      files = [
        for (final (i, name) in ['A river.m4a', 'A mill.m4a'].indexed)
          {'id': i, 'uri': '$i', 'name': name, 'saved': 0, 'length': 9000},
      ];
      await open(tester);
      Future<void> settle() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }

      await tester.drag(find.text('A river'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('A river'), findsNothing);
      expect(files, hasLength(2));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await settle();
      expect(find.text('A river'), findsOneWidget);
      expect(files, hasLength(2));

      await tester.drag(find.text('A river'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      await settle();
      expect(files.single['name'], 'A mill.m4a');
      expect(Recordings.leaving, isEmpty);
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
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(files, hasLength(1));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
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
