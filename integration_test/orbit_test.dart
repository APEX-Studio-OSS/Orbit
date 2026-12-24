import '../test/layout_storage_test.dart' as layout;
import '../test/support/settle.dart';
import '../test/review_contracts_test.dart' as manual_review;
import '../test/fix9_detached_test.dart' as detached;
import 'privacy.dart' as privacy;
import '../test/interface_activity_test.dart' as activity;
import '../test/history_ui_test.dart' as real_history;
import '../test/foundation_test.dart' as foundation;
import '../test/durable_design_test.dart' as durable;
import '../test/foundation_contracts_test.dart' as contracts;
import '../test/foundation_destination_test.dart' as destination;
import '../test/foundation_supplement_test.dart' as supplement;
import '../test/support/school.dart';
import '../test/support/fix1/query.dart';
import '../test/store_test.dart' as storage;
import '../test/setup_test.dart' as workspace;
import '../test/fix9_access_test.dart' as access;
import '../test/fix9_surfaces_test.dart' as surfaces;
import '../test/fix9_flows_test.dart' as flows;
import '../test/fix9_grid_regression_test.dart' as restored;
import '../test/fix9_grid_stress_test.dart' as grids;
import '../test/fix9_store_test.dart' as safety;
import '../test/fix9_designer_test.dart' as designer;
import '../test/chats_test.dart' as chats;
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;
import 'package:orbit/data/store.dart';
import 'package:orbit/data/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:orbit/engine/worker.dart';
import 'package:orbit/main.dart';
import '../test/fixtures_test.dart' as fixtures;
import '../test/interface_editor_test.dart' as interface_editor;
import 'capability.dart' as capability;
import '../test/reliability_test.dart' as reliability;

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // postTest clears the lifecycle. On a live binding the resumed native
  // activity does not emit a new event between consecutive widget tests.
  // Restore only that missing state. Preserve real pauses and interruptions.
  setUp(() {
    if (binding.lifecycleState == null) {
      debugPrint('ORBIT_TEST foreground after binding reset');
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
  });
  capability.main();
  group('Layout ownership', layout.main);
  group('Manual review overrides', manual_review.main);
  final frames = <FrameTiming>[];
  void collect(List<FrameTiming> batch) => frames.addAll(batch);
  binding.addTimingsCallback(collect);
  tearDownAll(() {
    binding.removeTimingsCallback(collect);
    final hz = binding.platformDispatcher.views.first.display.refreshRate;
    final budget = 1000000 / (hz > 0 ? hz : 60);
    for (final metric in ['build', 'raster', 'total']) {
      final values = [
        for (final f in frames)
          (switch (metric) {
            'build' => f.buildDuration,
            'raster' => f.rasterDuration,
            _ => f.totalSpan,
          }).inMicroseconds,
      ]..sort();
      if (values.isEmpty) continue;
      debugPrint(
        'ORBIT_FRAME $metric hz=$hz n=${values.length} p50us=${values[values.length ~/ 2]} p95us=${values[(values.length * .95).ceil() - 1]} maxUs=${values.last} missed=${values.where((v) => v > budget).length}',
      );
    }
  });

  group('Interface link editor', interface_editor.main);
  group('Activity calendar', activity.main);
  group('Android privacy', privacy.main);
  group('Detached recovery', detached.main);
  group('Original UI history', real_history.main);
  group('Foundation', foundation.main);
  group('Durable design', durable.main);
  group('Fix-9 retained contracts', contracts.main);
  group('Fix-9 retained UI', supplement.main);
  group('Destination fallback', destination.main);
  chats.registerChats();
  safety.registerSafety();
  designer.registerDesigner();
  grids.main();
  restored.main();
  // These journeys inject deterministic platform edits. The independent
  // signed-product lane exercises Android's actual keyboard and Back.
  group('Android student workflows', () {
    setUp(() async {
      // An earlier hardware input case can leave the native IME on screen.
      // Remove it before installing the simulated IME. Its physical insets
      // cannot be combined with the logical fixture dimensions.
      final view = binding.platformDispatcher.views.first;
      if (view.viewInsets.bottom > 0) {
        await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
        for (var i = 0; i < 50 && view.viewInsets.bottom > 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(view.viewInsets.bottom, 0, reason: 'Native IME still visible');
      }
      binding.testTextInput.register();
      addTearDown(binding.testTextInput.unregister);
    });
    group('Startup, keyboard and accessibility', workspace.main);
    group('Desktop input and drawer', access.main);
    group('Map, licenses, recovery and status', surfaces.main);
    group('Database ownership and durability', flows.main);
  });
  reliability.registerReliability();
  final seed = androidSeed();
  group('Android catalog and storage', () => storage.registerStorage(seed));
  const encoded = String.fromEnvironment('ORBIT_CASES');
  final cases =
      jsonDecode(utf8.decode(gzip.decode(base64Decode(encoded))))['cases']
          as List;
  fixtures.registerCases(seed, cases);
  testWidgets('School → Designer → generated inner join → SQL → draft restart', (
    tester,
  ) async {
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
    final dir = Directory.systemTemp.createTempSync();
    final repo = Repository(dir.path);
    final store = Store(dir.path);
    school(store, seed);
    final inner = (Query(store.home()['tables'])..mode = 'INNER').sql;
    expect(inner, contains('INNER JOIN'));
    store.close();
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(f, findsWidgets);
      await tester.settleOrbit();
    }

    await tester.pumpWidget(Orbit(repo));
    await waitFor(find.byTooltip('New Chat'));
    expect(find.text('4 rows'), findsNothing);
    await tester.enterText(find.byType(TextField), leftLesson);
    await tester.pump();
    await tester.tap(find.byTooltip('Run'));
    await waitFor(find.text('4 rows'));
    await tester.tap(find.text('Design'));
    await tester.settleOrbit();
    await waitFor(find.byTooltip('Fit All Tables'));
    expect(find.byTooltip('Move students'), findsWidgets);
    await tester.tap(find.text('SQL').first);
    await waitFor(find.byTooltip('Run'));
    await tester.enterText(find.byType(TextField), inner);
    await tester.pump();
    await tester.tap(find.byTooltip('Run'));
    await waitFor(find.text('3 rows'));
    await waitFor(find.byTooltip('Run'));
    const draft = 'SELECT id FROM students;';
    final field = find.byType(TextField).last;
    // Run unfocuses the composer. The live binding can retain the previous
    // EditableTextState even after the platform text connection is closed.
    // Re-establish focus by tapping before sending the next IME edit.
    await tester.tap(field);
    await tester.settleOrbit();
    final active = tester.widget<TextField>(field);
    expect(active.readOnly, isFalse);
    expect(active.focusNode!.hasFocus, isTrue);
    await tester.enterText(field, draft);
    await tester.settleOrbit();
    expect(tester.widget<TextField>(field).controller!.text, draft);
    // A sleep cannot establish a durability boundary on a loaded emulator.
    final reader = Store(dir.path);
    String? stored;
    try {
      for (var i = 0; i < 100 && stored != draft; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        final recent = reader.recent().single;
        reader.chatId = recent['id'];
        stored = reader.home(reopen: true)['state']['draft'];
      }
      expect(
        stored,
        draft,
        reason:
            'The active chat must acknowledge this exact draft before restart.',
      );
    } finally {
      reader.close();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(Orbit(repo));
    await waitFor(find.byTooltip('New Chat'));
    expect(find.text('3 rows'), findsNothing);
    await tester.tap(find.byTooltip('Menu'));
    await waitFor(find.text('Query In School'));
    await tester.tap(find.text('Query In School'));
    await waitFor(find.text('3 rows'));
    // History is virtualized. Reveal the older result on short displays
    // before asserting its exact count and the retained composer value.
    if (find.text('4 rows').evaluate().isEmpty) {
      final list = find.byWidgetPredicate((w) => w is ListView && w.reverse);
      expect(list, findsOneWidget);
      for (int i = 0; i < 8 && find.text('4 rows').evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, 150));
        await tester.settleOrbit();
      }
    }
    expect(find.text('4 rows'), findsOneWidget);
    await waitFor(find.text(draft));
    expect(find.text(draft), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      draft,
    );
    await tester.pumpWidget(const SizedBox());
    dir.deleteSync(recursive: true);
  });
}
