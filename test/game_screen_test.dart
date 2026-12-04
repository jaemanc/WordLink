import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wordlink/craft_impact.dart';
import 'package:wordlink/game_controller.dart';
import 'package:wordlink/local_knowledge_service.dart';
import 'package:wordlink/main.dart';

void main() {
  testWidgets('consume and reset a Hard puzzle on mobile', (tester) async {
    const impactChannel = MethodChannel('wordlink/impact');
    final sounds = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(impactChannel, (call) async {
      sounds.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(impactChannel, null));

    const settingsChannel = MethodChannel('wordlink/settings');
    var savedLanguage = 'ko';
    messenger.setMockMethodCallHandler(settingsChannel, (call) async {
      if (call.method == 'getLanguage') return savedLanguage;
      if (call.method == 'setLanguage') {
        savedLanguage = call.arguments as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(settingsChannel, null),
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final service = await tester.runAsync(
      () => LocalKnowledgeService.load(
        (path) => rootBundle.loadString(path, cache: false),
      ),
    );
    final container = ProviderContainer(
      overrides: [knowledgeProvider.overrideWith((ref) async => service!)],
    );
    addTearDown(container.dispose);
    Future<void> settleStage() async {
      // The asset isolate runs on real time, while widget futures need pumps.
      for (
        var attempt = 0;
        attempt < 300 && container.read(gameProvider).isLoading;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(container.read(gameProvider).hasValue, isTrue);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const WordLinkApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(savedLanguage, 'en');
    await tester.tap(find.text('Card campaign'));
    await tester.pump();
    await settleStage();
    expect(find.text('TARGET WORD'), findsOneWidget);

    final starter = container.read(gameProvider).requireValue.inventory.first;
    final source = find.text(starter.label);
    final dropZone = find.byKey(const ValueKey('workbench-drop-zone'));
    await tester.ensureVisible(source);
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(tester.getCenter(source));
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(tester.getCenter(dropZone));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(container.read(gameProvider).requireValue.selected, [starter]);

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 350),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('HARD'));
    await settleStage();
    final stage = service!.stages.last;
    final controller = container.read(gameProvider.notifier);
    unawaited(controller.start(stage));
    await settleStage();

    final initial = container.read(gameProvider).requireValue;
    expect(initial.stage, stage);
    final round = initial.rounds.first;
    final ingredients = round.rule.ingredients;
    final wrong = initial.inventory.firstWhere(
      (item) => round.rule.slot(item) == null,
    );
    for (final item in [wrong, ...ingredients.skip(1)]) {
      controller.toggle(item);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Combine'));
    await tester.pumpAndSettle();
    final experiment = container.read(gameProvider).requireValue;
    expect(experiment.completedRounds, 0);
    expect(experiment.latest!.isRecipeMatch, isFalse);
    expect(experiment.inventory, contains(experiment.latest!.result));
    expect(experiment.inventory, isNot(contains(wrong)));
    expect(sounds, hasLength(1));

    final recipeCards = [
      for (var slot = 0; slot < round.rule.groups.length; slot++)
        experiment.inventory.firstWhere(
          (item) => round.rule.slot(item) == slot,
        ),
    ];
    for (final item in recipeCards) {
      controller.toggle(item);
    }
    await tester.pumpAndSettle();
    expect(find.text('4 / 4'), findsOneWidget);
    await tester.tap(find.text('Combine'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final approach = tester.widget<CraftImpact>(find.byType(CraftImpact));
    expect(approach.cards, hasLength(4));
    expect(approach.progress, lessThan(CraftImpact.collision));
    expect(sounds, hasLength(1));

    await tester.pump(const Duration(milliseconds: 90));
    await tester.pump();
    expect(sounds.last.method, 'play');
    expect(sounds.last.arguments, false);
    await tester.pumpAndSettle();
    expect(find.byType(CraftImpact), findsNothing);

    final crafted = container.read(gameProvider).requireValue;
    expect(crafted.completedRounds, 1);
    expect(crafted.inventory.first.recipeCard, round.rule.result);
    expect(recipeCards, contains(experiment.latest!.result));
    expect(crafted.inventory, isNot(contains(experiment.latest!.result)));
    expect(crafted.inventory.length, greaterThan(initial.inventory.length));
    expect(crafted.inventory.any(recipeCards.contains), isFalse);
    expect(crafted.inventory, containsAll(initial.rounds[1].stock));

    final resetButton = find.text('Reset puzzle');
    await tester.scrollUntilVisible(
      resetButton,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(resetButton);
    await tester.pumpAndSettle();
    final reset = container.read(gameProvider).requireValue;
    expect(reset.stage, stage);
    expect(reset.inventory, initial.inventory);
    expect(reset.moves, 0);
    expect(reset.completedRounds, 0);
  });
}
