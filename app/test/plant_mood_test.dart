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

    test('with two pots, the driest one decides the overall mood', () {
      DeviceStatus two(int a, int b) => DeviceStatus(
          updatedAt: DateTime.now(), soilPct: a, soil2Pct: b, waterOk: true, autoEnabled: true);
      expect(moodFor(two(80, 20), online: true), PlantMood.thirsty);
      expect(moodFor(two(80, 70), online: true), PlantMood.happy);
      expect(moodText(PlantMood.thirsty, two(80, 20), online: true).reason, startsWith('Pot 2 is dry'));
      expect(moodText(PlantMood.thirsty, two(20, 20), online: true).reason, startsWith('Both pots are dry'));
    });

    test('each plant can have its own mood', () {
      final s = DeviceStatus(
          updatedAt: DateTime.now(), soilPct: 80, soil2Pct: 20, waterOk: true, autoEnabled: true);
      expect(moodFor(s, online: true, pot: 1), PlantMood.happy);
      expect(moodFor(s, online: true, pot: 2), PlantMood.thirsty);
      expect(moodText(PlantMood.thirsty, s, online: true, pot: 2).reason, startsWith('Soil is dry'));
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
