import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plant_guard/data/models.dart';
import 'package:plant_guard/features/dashboard/plant_carousel.dart';

/// Runs [seconds] of animation frame by frame (pumpAndSettle never settles:
/// the plant sways forever).
Future<void> _frames(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('two plants: swipe and tap the tabs to move between them', (tester) async {
    tester.view.physicalSize = const Size(720, 1280); // the Small_Phone emulator
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final status = DeviceStatus(
      updatedAt: DateTime.now(),
      soilPct: 72,
      soil2Pct: 18,
      waterOk: true,
      autoEnabled: true,
    );
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: PlantCarousel(status: status, online: true),
          ),
        ),
      ),
    ));
    await _frames(tester, 3); // swipe hint plays and settles

    expect(find.text('Plant 1'), findsOneWidget);
    expect(find.text('Plant 2'), findsOneWidget);
    expect(find.text('72%'), findsWidgets);
    expect(find.text('Feeling great'), findsOneWidget);

    // Swipe left to plant 2.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await _frames(tester, 2);
    expect(find.text("I'm thirsty"), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap the Plant 1 tab to go back.
    await tester.tap(find.text('Plant 1'));
    await _frames(tester, 2);
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(pager.page, closeTo(0, 0.01));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox()); // dispose timers
  });
}
