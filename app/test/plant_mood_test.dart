import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plant_guard/data/models.dart';
import 'package:plant_guard/features/dashboard/plant_buddy.dart';

DeviceStatus _s({int? soil, bool waterOk = true, bool fault = false}) => DeviceStatus(
      updatedAt: DateTime.now(),
      soilPct: soil,
      waterOk: waterOk,
      fault: fault,
      autoEnabled: true,
    );

void main() {
  group('moodFor', () {
    test('no data means asleep', () {
      expect(moodFor(null, online: false), PlantMood.asleep);
      expect(moodFor(_s(soil: null), online: true), PlantMood.asleep);
    });

    test('dry soil means thirsty, whatever else is going on', () {
      expect(moodFor(_s(soil: 20), online: true), PlantMood.thirsty);
      expect(moodFor(_s(soil: 34, waterOk: false), online: false), PlantMood.thirsty);
    });

    test('well watered with no issues is happy', () {
      expect(moodFor(_s(soil: 50), online: true), PlantMood.happy);
      expect(moodFor(_s(soil: 80), online: true), PlantMood.happy);
    });

    test('just above the threshold is okay', () {
      expect(moodFor(_s(soil: 36), online: true), PlantMood.okay);
    });

    test('any issue drops a good plant to okay', () {
      expect(moodFor(_s(soil: 50), online: false), PlantMood.okay);
      expect(moodFor(_s(soil: 50, waterOk: false), online: true), PlantMood.okay);
      expect(moodFor(_s(soil: 50, fault: true), online: true), PlantMood.okay);
    });

    test('reason text names the real cause', () {
      expect(moodText(PlantMood.okay, _s(soil: 50, waterOk: false), online: true).reason,
          contains('tank'));
      expect(moodText(PlantMood.okay, _s(soil: 50), online: false).reason,
          contains("Can't reach"));
    });
  });

  testWidgets('PlantBuddy renders every mood without errors', (tester) async {
    for (final mood in PlantMood.values) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: PlantBuddy(mood: mood, watering: true))),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox()); // dispose timers
  });
}
