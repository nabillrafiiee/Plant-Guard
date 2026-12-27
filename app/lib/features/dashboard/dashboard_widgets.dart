import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/env.dart';
import '../../data/models.dart';
import '../../providers.dart';
import '../../ui/event_style.dart';
import '../../ui/format.dart';
import '../../ui/motion.dart';
import '../../ui/widgets.dart';
import 'plant_buddy.dart';
import 'plant_carousel.dart' show pageOffset;

// ---------------------------------------------------------------------------
// Hero: the plant character, how it feels and why, and the moisture meter.
// With two soil sensors there is one card per plant.

class PlantHeroCard extends ConsumerStatefulWidget {
  const PlantHeroCard({
    super.key,
    required this.status,
    required this.online,
    this.pot,
    this.plantSize = 190,
    this.pager,
    this.pageIndex = 0,
    this.poke = 0,
  });

  final DeviceStatus? status;
  final bool online;

  /// 1 or 2 = that plant's own sensor, shown as "Plant 1"/"Plant 2".
  /// Null = the only plant (pot 1).
  final int? pot;
  final double plantSize;

  /// In the plant carousel: the pager and this card's page, so the plant can
  /// lean and lag behind while it is being swiped.
  final PageController? pager;
  final int pageIndex;

  /// Bumped by the carousel when this card lands, so the plant bounces.
  final int poke;

  @override
  ConsumerState<PlantHeroCard> createState() => _PlantHeroCardState();
}

class _PlantHeroCardState extends ConsumerState<PlantHeroCard> {
  /// Debug builds only: long-press the plant to preview each mood.
  PlantMood? _preview;

  void _cyclePreview() {
    if (!kDebugMode) return;
    HapticFeedback.mediumImpact();
    setState(() {
      const order = PlantMood.values;
      _preview = _preview == null
          ? order.first
          : (_preview!.index + 1 < order.length ? order[_preview!.index + 1] : null);
    });
  }

  static Color _tint(PlantMood m, bool dark) => switch ((m, dark)) {
        (PlantMood.happy, false) => const Color(0xFFE4EEDB),
        (PlantMood.okay, false) => const Color(0xFFECEEDD),
        (PlantMood.thirsty, false) => const Color(0xFFF5E5D3),
        (PlantMood.asleep, false) => const Color(0xFFE7E7E1),
        (PlantMood.happy, true) => const Color(0xFF1E2D21),
        (PlantMood.okay, true) => const Color(0xFF242A20),
        (PlantMood.thirsty, true) => const Color(0xFF33261C),
        (PlantMood.asleep, true) => const Color(0xFF212421),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final c = theme.colorScheme;
    final s = widget.status;
    final pot = widget.pot;
    final mood = _preview ?? moodFor(s, online: widget.online, pot: pot ?? 1);
    final words = moodText(mood, s, online: widget.online, pot: pot ?? 1);
    final watering = ref.watch(commandProvider) == Command.waterNow || (s?.pumpOn ?? false);

    return AnimatedContainer(
      duration: Motion.slow,
      curve: Motion.curve,
      decoration: BoxDecoration(
        color: _tint(mood, theme.brightness == Brightness.dark),
        borderRadius: BorderRadius.circular(28),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      child: Column(
        children: [
          _swipeLean(PlantBuddy(
            mood: mood,
            watering: watering,
            size: widget.plantSize,
            onLongPress: kDebugMode ? _cyclePreview : null,
            poke: widget.poke,
          )),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: Motion.medium,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                child: child,
              ),
            ),
            child: Column(
              key: ValueKey('${mood.name}-${words.reason}'),
              children: [
                Text(words.title, style: text.headlineSmall, textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(
                  words.reason,
                  style: text.bodyMedium?.copyWith(color: c.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          if (_preview != null) ...[
            const SizedBox(height: 6),
            Text('Preview: ${_preview!.name} (long-press to change)',
                style: text.labelSmall?.copyWith(color: c.onSurfaceVariant)),
          ],
          const SizedBox(height: 20),
          MoistureMeter(
            pct: _preview == null ? soilFor(s, pot ?? 1) : _previewPct(_preview!),
          ),
        ],
      ),
    );
  }

  /// While swiping, the plant trails behind its card and leans with the motion.
  Widget _swipeLean(Widget plant) {
    final pager = widget.pager;
    if (pager == null || Motion.reduced(context)) return plant;
    return AnimatedBuilder(
      animation: pager,
      child: plant,
      builder: (context, child) {
        final d = pageOffset(pager, widget.pageIndex);
        return Transform.translate(
          offset: Offset(d * 70, 0),
          child: Transform.rotate(angle: d * 0.18, alignment: Alignment.bottomCenter, child: child),
        );
      },
    );
  }

  static int? _previewPct(PlantMood m) => switch (m) {
        PlantMood.happy => 52,
        PlantMood.okay => 40,
        PlantMood.thirsty => 22,
        PlantMood.asleep => null,
      };
}

/// Horizontal soil-moisture bar with the "just right" band between the
/// watering start and stop thresholds.
class MoistureMeter extends StatelessWidget {
  const MoistureMeter({
    super.key,
    required this.pct,
    this.title = 'Soil moisture',
    this.showRule = true,
  });

  final int? pct;
  final String title;

  /// Show the "Waters below …" line under the bar.
  final bool showRule;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = pct;
    final (label, color) = switch (p) {
      null => ('No reading', c.outline),
      < DeviceRules.soilStartPct => ('Dry', c.tertiary),
      < DeviceRules.soilStopPct => ('Just right', c.primary),
      _ => ('Moist', const Color(0xFF3D7FB0)),
    };

    return Semantics(
      label: p == null ? '$title unknown' : '$title $p percent, $label',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(title, style: text.titleSmall, overflow: TextOverflow.ellipsis),
              ),
              AnimatedDefaultTextStyle(
                duration: Motion.medium,
                style: text.titleSmall!.copyWith(color: color, fontWeight: FontWeight.w700),
                child: Text(label),
              ),
              const SizedBox(width: 10),
              p == null
                  ? Text('--', style: text.headlineSmall)
                  : AnimatedNumber(value: p.toDouble(), suffix: '%', style: text.headlineSmall),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            const h = 12.0;
            double x(num pct) => w * pct / 100;
            return SizedBox(
              height: 22,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Track.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 5,
                    child: Container(
                      height: h,
                      decoration: BoxDecoration(
                        color: c.onSurface.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(h),
                      ),
                    ),
                  ),
                  // "Just right" band.
                  Positioned(
                    left: x(DeviceRules.soilStartPct),
                    width: x(DeviceRules.soilStopPct - DeviceRules.soilStartPct),
                    top: 5,
                    height: h,
                    child: Container(color: c.primary.withValues(alpha: 0.14)),
                  ),
                  // Fill.
                  Positioned(
                    left: 0,
                    top: 5,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: (p ?? 0).clamp(0, 100).toDouble()),
                      duration: Motion.slow,
                      curve: Motion.curve,
                      builder: (context, v, _) => AnimatedContainer(
                        duration: Motion.medium,
                        width: x(v),
                        height: h,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(h),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          if (showRule) ...[
            const SizedBox(height: 4),
            Text(
              'Waters below ${DeviceRules.soilStartPct}%, stops at ${DeviceRules.soilStopPct}%',
              style: text.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small tiles: tank, temperature, humidity, last watered. Tap to drill in.

class StatsGrid extends ConsumerWidget {
  const StatsGrid({super.key, required this.status});

  final DeviceStatus? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final s = status;
    final events = ref.watch(eventsProvider).value ?? const [];
    final lastShot = events.where((e) => e.isPumpShot).firstOrNull;
    final watering = ref.watch(commandProvider) == Command.waterNow;

    final tiles = [
      _StatTile(
        icon: s?.waterOk == false ? Icons.water_drop_outlined : Icons.water_drop,
        label: 'Tank',
        value: switch (s?.waterOk) { true => 'Full', false => 'Low', null => '--' },
        color: s?.waterOk == false ? c.error : const Color(0xFF3D7FB0),
        onTap: () => context.go('/events'),
      ),
      _StatTile(
        icon: Icons.thermostat,
        label: 'Temperature',
        number: s?.tempC,
        decimals: 1,
        suffix: ' °C',
        color: c.tertiary,
        onTap: () => context.go('/history'),
      ),
      _StatTile(
        icon: Icons.cloud_outlined,
        label: 'Humidity',
        number: s?.humidity,
        suffix: ' %',
        color: const Color(0xFF5E8C7E),
        onTap: () => context.go('/history'),
      ),
      _StatTile(
        icon: Icons.shower_outlined,
        label: 'Last watered',
        value: watering
            ? 'Now'
            : lastShot == null
                ? '--'
                : timeAgo(lastShot.createdAt),
        color: c.primary,
        onTap: () => context.go('/events'),
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 12.0;
      final perRow = constraints.maxWidth >= 560 ? 4 : 2;
      final width = (constraints.maxWidth - spacing * (perRow - 1)) / perRow;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [for (final t in tiles) SizedBox(width: width, child: t)],
      );
    });
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.color,
    this.value,
    this.number,
    this.decimals = 0,
    this.suffix = '',
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final String? value;
  final double? number;
  final int decimals;
  final String suffix;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final valueStyle = text.titleLarge?.copyWith(fontWeight: FontWeight.w700);
    final Widget valueText = value != null
        ? AnimatedSwitcher(
            duration: Motion.medium,
            child: Text(
              value!,
              key: ValueKey(value),
              style: valueStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          )
        : number == null
            ? Text('--', style: valueStyle)
            : AnimatedNumber(value: number!, decimals: decimals, suffix: suffix, style: valueStyle);

    return Pressable(
      onTap: onTap,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const Spacer(),
                  Icon(Icons.chevron_right, size: 18, color: c.onSurfaceVariant.withValues(alpha: 0.6)),
                ],
              ),
              const SizedBox(height: 12),
              Text(label, style: text.bodySmall?.copyWith(color: c.onSurfaceVariant)),
              const SizedBox(height: 2),
              valueText,
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Controls: Auto switch, Water now, Reset fault.

class ControlsCard extends ConsumerStatefulWidget {
  const ControlsCard({super.key, required this.status, required this.online});

  final DeviceStatus? status;
  final bool online;

  @override
  ConsumerState<ControlsCard> createState() => _ControlsCardState();
}

class _ControlsCardState extends ConsumerState<ControlsCard> {
  bool? _pendingAuto; // shown straight away while saving

  Future<void> _setAuto(bool value) async {
    setState(() => _pendingAuto = value);
    try {
      await ref.read(repositoryProvider).setAuto(value);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pendingAuto = null);
      showResult(context, ok: false, message: "Couldn't change Auto: $e");
    }
  }

  Future<void> _waterNow() async {
    HapticFeedback.mediumImpact();
    final result = await ref.read(commandProvider.notifier).waterNow();
    if (mounted) showResult(context, ok: result.ok, message: result.message);
  }

  Future<void> _resetFault() async {
    final yes = await confirmDialog(
      context,
      title: 'Reset fault?',
      message: 'Only do this after checking that the soil sensor is in the pot '
          'and the tube is attached. Auto watering will start again.',
      confirmLabel: 'Reset',
    );
    if (!yes || !mounted) return;
    final result = await ref.read(commandProvider.notifier).resetFault();
    if (mounted) showResult(context, ok: result.ok, message: result.message);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(deviceSettingsProvider).value;
    final running = ref.watch(commandProvider);
    final status = widget.status;
    final online = widget.online;

    // Clear the optimistic value once the saved setting matches it.
    ref.listen(deviceSettingsProvider, (_, next) {
      if (next.value?.autoEnabled == _pendingAuto) setState(() => _pendingAuto = null);
    });

    final autoOn = _pendingAuto ?? settings?.autoEnabled ?? true;
    final autoHint = switch (status) {
      _ when _pendingAuto != null => 'Saving…',
      null => 'Saved. The device will use it when it connects.',
      _ when !online => 'Saved. The device will use it when it is back online.',
      DeviceStatus s when s.autoEnabled != autoOn => 'Waiting for the device…',
      _ when autoOn => 'Waters by itself below ${DeviceRules.soilStartPct}% soil moisture.',
      _ => 'Off: the plant is only watered when you tap Water now.',
    };

    final tankLow = status?.waterOk == false;
    final String? waterBlockedReason = !online
        ? 'The device is offline.'
        : tankLow
            ? 'The tank is low. Refill it first.'
            : null;
    final watering = running == Command.waterNow;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(Icons.tune, color: c.primary),
                  const SizedBox(width: 8),
                  Text('Controls', style: text.titleMedium),
                ],
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile.adaptive(
              value: autoOn,
              onChanged: settings == null || _pendingAuto != null ? null : _setAuto,
              title: const Text('Auto watering'),
              subtitle: Text(autoHint),
              secondary: const Icon(Icons.autorenew),
            ),
            TimerSection(status: status, autoOn: autoOn),
            const Divider(height: 28, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PressScale(
                    enabled: waterBlockedReason == null && running == null,
                    child: FilledButton.icon(
                      onPressed: waterBlockedReason == null && running == null ? _waterNow : null,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                      icon: AnimatedSwitcher(
                        duration: Motion.medium,
                        child: watering
                            ? const SizedBox.square(
                                key: ValueKey('busy'),
                                dimension: 20,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              )
                            : const Icon(Icons.water_drop, key: ValueKey('idle')),
                      ),
                      label: AnimatedSwitcher(
                        duration: Motion.medium,
                        child: Text(
                          watering ? 'Watering… waiting for the device' : 'Water now',
                          key: ValueKey(watering),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    waterBlockedReason ??
                        'One ${DeviceRules.shotSeconds} s shot. Reaches the device within about 5 s.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(
                      color: waterBlockedReason == null ? c.onSurfaceVariant : c.error,
                    ),
                  ),
                  if (status?.fault ?? false) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: online && running == null ? _resetFault : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: c.error,
                      ),
                      icon: running == Command.resetFault
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                            )
                          : const Icon(Icons.restart_alt),
                      label: const Text('Reset fault'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Last few events, with a link to the full list.

class RecentEventsCard extends ConsumerWidget {
  const RecentEventsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final events = ref.watch(eventsProvider);
    ref.watch(clockProvider); // keep "x min ago" fresh

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  Icon(Icons.notifications_outlined, color: c.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Recent events', style: text.titleMedium)),
                  TextButton(
                    onPressed: () => context.go('/events'),
                    child: const Text('See all'),
                  ),
                ],
              ),
            ),
            ...events.when(
              loading: () => const [
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                ),
              ],
              error: (e, _) => [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text("Couldn't load events.", style: text.bodySmall),
                ),
              ],
              data: (list) => list.isEmpty
                  ? [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text('No events yet.',
                            style: text.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
                      ),
                    ]
                  : [for (final e in list.take(4)) EventTile(event: e, dense: true)],
            ),
          ],
        ),
      ),
    );
  }
}

/// One event row, used here and on the Events screen.
class EventTile extends StatelessWidget {
  const EventTile({super.key, required this.event, this.dense = false, this.showDay = false});

  final PlantEvent event;
  final bool dense;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final style = EventStyle.of(event.type);
    return ListTile(
      dense: dense,
      leading: CircleAvatar(
        radius: dense ? 18 : 20,
        backgroundColor: style.background(c),
        child: Icon(style.icon, size: dense ? 18 : 20, color: style.color(c)),
      ),
      title: Text(style.label),
      subtitle: event.message == null
          ? null
          : Text(event.message!, maxLines: dense ? 1 : 3, overflow: TextOverflow.ellipsis),
      trailing: Text(
        showDay ? dayAndTime(event.createdAt) : timeAgo(event.createdAt),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Timed watering: interval chips + shots stepper + "next in" countdown.

class TimerSection extends ConsumerStatefulWidget {
  const TimerSection({super.key, required this.status, required this.autoOn});

  final DeviceStatus? status;
  final bool autoOn;

  static const intervals = [0, 2, 4, 6, 8, 12, 24, 48];

  @override
  ConsumerState<TimerSection> createState() => _TimerSectionState();
}

class _TimerSectionState extends ConsumerState<TimerSection> {
  // Shown straight away while saving, cleared when the saved row matches.
  int? _hours;
  int? _shots;

  Future<void> _save({int? hours, int? shots}) async {
    final saved = ref.read(deviceSettingsProvider).value;
    final h = hours ?? _hours ?? saved?.scheduleHours ?? 0;
    final s = shots ?? _shots ?? saved?.scheduleShots ?? 1;
    HapticFeedback.selectionClick();
    setState(() {
      _hours = h;
      _shots = s;
    });
    try {
      await ref.read(repositoryProvider).setSchedule(hours: h, shots: s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hours = null;
        _shots = null;
      });
      showResult(context, ok: false, message: "Couldn't save the timer: $e");
    }
  }

  String _nextText(int hours, DateTime now) {
    final s = widget.status;
    if (!widget.autoOn) return 'Paused while Auto watering is off.';
    if (s?.fault ?? false) return 'Paused until the fault is reset.';
    final left = s?.nextWaterInS;
    if (s == null || left == null) return 'Waiting for the device to pick it up…';
    final remaining = left - now.difference(s.updatedAt).inSeconds;
    if (remaining <= 60) return 'Next watering: any moment now';
    return 'Next watering in ${duration(remaining)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(deviceSettingsProvider).value;
    final now = ref.watch(clockProvider).value ?? DateTime.now();

    ref.listen(deviceSettingsProvider, (_, next) {
      final v = next.value;
      if (v == null) return;
      if (v.scheduleHours == _hours && v.scheduleShots == _shots) {
        setState(() {
          _hours = null;
          _shots = null;
        });
      }
    });

    final hours = _hours ?? settings?.scheduleHours ?? 0;
    final shots = _shots ?? settings?.scheduleShots ?? 1;
    final enabled = settings != null;
    final saving = _hours != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, color: c.onSurfaceVariant),
              const SizedBox(width: 16),
              Expanded(child: Text('Water on a timer', style: text.bodyLarge)),
              if (saving)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final h in TimerSection.intervals) ...[
                  ChoiceChip(
                    label: Text(h == 0 ? 'Off' : 'Every $h h'),
                    selected: hours == h,
                    showCheckmark: false,
                    onSelected: enabled ? (_) => _save(hours: h) : null,
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: hours == 0
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Water each time', style: text.bodyMedium),
                                  Text(
                                    '${shots * DeviceRules.shotSeconds} s of pumping',
                                    style: text.bodySmall?.copyWith(color: c.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Less water',
                              onPressed: enabled && shots > 1 ? () => _save(shots: shots - 1) : null,
                              icon: const Icon(Icons.remove),
                            ),
                            SizedBox(
                              width: 72,
                              child: AnimatedSwitcher(
                                duration: Motion.fast,
                                transitionBuilder: (child, a) =>
                                    ScaleTransition(scale: a, child: child),
                                child: Text(
                                  shots == 1 ? '1 shot' : '$shots shots',
                                  key: ValueKey(shots),
                                  textAlign: TextAlign.center,
                                  style: text.titleSmall,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'More water',
                              onPressed: enabled && shots < DeviceRules.maxShots
                                  ? () => _save(shots: shots + 1)
                                  : null,
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: c.primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.timer_outlined, size: 18, color: c.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${_nextText(hours, now)}\n'
                                  'Skipped if the soil is already at ${DeviceRules.soilStopPct}% or more.',
                                  style: text.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
