import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordlink/campaign_progress.dart';
import 'package:wordlink/inference_catalog.dart';
import 'package:wordlink/inference_screen.dart';

void main() {
  testWidgets('guesses use attempts without creating a recipe record', (
    tester,
  ) async {
    final catalog = (await tester.runAsync(InferenceCatalog.load))!;
    final container = ProviderContainer(
      overrides: [inferenceCatalogProvider.overrideWith((ref) => catalog)],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await catalog.next(0);
      await container.read(progressProvider.future);
      await container.read(inferenceCatalogProvider.future);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: InferenceScreen()),
      ),
    );
    for (
      var i = 0;
      i < 30 && find.text('Guess answer').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('Guess answer'), findsOneWidget);
    await tester.pumpAndSettle();

    Future<void> submit(String button, String word) async {
      final trigger = find.text(button);
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), word);
      await tester.tap(find.text('Submit'));
      if (button == 'Set a word for a friend') {
        await tester.pump(const Duration(milliseconds: 300));
        for (
          var i = 0;
          i < 30 && find.text('Attempts 0 / 6').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.text('Attempts 0 / 6'), findsOneWidget);
      }
      await tester.pumpAndSettle();
    }

    await submit('Set a word for a friend', 'Brush');
    await submit('Guess answer', 'zzzz');
    expect(find.text('Attempts 1 / 6'), findsOneWidget);
    await submit('Guess answer', 'Glass');
    expect(find.text('Attempts 2 / 6'), findsOneWidget);
    await submit('Guess answer', 'Brush');
    expect(find.text('Attempts 3 / 6'), findsOneWidget);
    expect(find.text('Solved by guessing'), findsOneWidget);
    expect(
      container.read(progressProvider).requireValue.inferenceRecords,
      isEmpty,
    );

    await tester.ensureVisible(find.text('Retry for 3 stars'));
    await tester.tap(find.text('Retry for 3 stars'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await submit('Guess answer', 'Glass');
    }
    expect(find.text('No attempts left'), findsOneWidget);
    await tester.tap(find.text('Try again!'));
    await tester.pumpAndSettle();
    expect(find.text('Attempts 0 / 6'), findsOneWidget);
  });
}
