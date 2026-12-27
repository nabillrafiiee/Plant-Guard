import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../ui/motion.dart';
import 'dashboard_widgets.dart';
import 'plant_buddy.dart';

/// How far [page] is from the pager's current position: 0 = centred,
/// 1 = one page to the right of centre, -1 = one page to the left.
double pageOffset(PageController pager, int page) {
  if (!pager.hasClients || !pager.position.haveDimensions) return 0;
  return ((pager.page ?? 0) - page).clamp(-1.0, 1.0).toDouble();
}

/// One plant card per soil sensor, side by side: swipe left/right (or tap the
/// tabs) to move between them.
///
/// Micro-interactions:
/// - the next plant peeks in at the edge, and nudges once on first show
/// - cards shrink and fade a little as they slide away
/// - the plant trails behind its card and leans with the swipe
/// - landing on a plant gives a haptic tick and the plant bounces
/// - the tab of the current plant grows and takes the plant's mood colour
/// - the carousel height follows the card, so the page never jumps
class PlantCarousel extends StatefulWidget {
  const PlantCarousel({super.key, required this.status, required this.online});

  final DeviceStatus? status;
  final bool online;

  @override
  State<PlantCarousel> createState() => _PlantCarouselState();
}

class _PlantCarouselState extends State<PlantCarousel> {
  static const _pots = [1, 2];

  /// The swipe hint plays once per app run, not on every rebuild.
  static bool _hinted = false;

  final _pager = PageController(viewportFraction: 0.92);
  final _heights = <int, double>{};
  final _pokes = List.filled(_pots.length, 0);
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _hint());
  }

  Future<void> _hint() async {
    if (_hinted || !mounted || Motion.reduced(context)) return;
    _hinted = true;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted || !_pager.hasClients || _page != 0) return;
    final peek = _pager.position.viewportDimension * 0.14;
    await _pager.animateTo(peek, duration: const Duration(milliseconds: 380), curve: Curves.easeOut);
    if (!mounted || !_pager.hasClients) return;
    await _pager.animateTo(0, duration: const Duration(milliseconds: 650), curve: Curves.elasticOut);
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _onPage(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      _page = i;
      _pokes[i]++;
    });
  }

  void _goTo(int i) {
    if (i == _page) {
      setState(() => _pokes[i]++); // tapping the current tab just pokes the plant
      return;
    }
    _pager.animateToPage(i, duration: Motion.slow, curve: Curves.easeInOutCubic);
  }

  void _measured(int i, double h) {
    if (_heights[i] != h) setState(() => _heights[i] = h);
  }

  /// Height between the two cards' heights, following the swipe.
  double _height() {
    final p = _pager.hasClients && _pager.position.haveDimensions
        ? _pager.page ?? _page.toDouble()
        : _page.toDouble();
    final lo = p.floor().clamp(0, _pots.length - 1);
    final hi = p.ceil().clamp(0, _pots.length - 1);
    final hLo = _heights[lo] ?? _heights[hi] ?? 560;
    final hHi = _heights[hi] ?? hLo;
    return lerpDouble(hLo, hHi, p - p.floor())!;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    final reduced = Motion.reduced(context);

    final pages = PageView.builder(
      controller: _pager,
      itemCount: _pots.length,
      onPageChanged: _onPage,
      itemBuilder: (context, i) {
        final card = OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: _MeasureSize(
            onSize: (size) => _measured(i, size.height),
            child: PlantHeroCard(
              status: s,
              online: widget.online,
              pot: _pots[i],
              pager: _pager,
              pageIndex: i,
              poke: _pokes[i],
            ),
          ),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: reduced
              ? card
              : AnimatedBuilder(
                  animation: _pager,
                  child: card,
                  builder: (context, child) {
                    final d = pageOffset(_pager, i).abs();
                    return Opacity(
                      opacity: 1 - 0.35 * d,
                      child: Transform.scale(
                        scale: 1 - 0.06 * d,
                        alignment: Alignment.topCenter,
                        child: child,
                      ),
                    );
                  },
                ),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              for (final (i, pot) in _pots.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _PlantTab(
                    pot: pot,
                    pct: soilFor(s, pot),
                    mood: moodFor(s, online: widget.online, pot: pot),
                    pager: _pager,
                    index: i,
                    onTap: () => _goTo(i),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: _pager,
          child: pages,
          builder: (context, child) => SizedBox(height: _height(), child: child),
        ),
        const SizedBox(height: 6),
        Text(
          'Swipe to see your other plant',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

/// Tab above the carousel: plant name, a mood-coloured dot and its moisture.
/// It fills in, smoothly, as its plant slides into the middle.
class _PlantTab extends StatelessWidget {
  const _PlantTab({
    required this.pot,
    required this.pct,
    required this.mood,
    required this.pager,
    required this.index,
    required this.onTap,
  });

  final int pot;
  final int? pct;
  final PlantMood mood;
  final PageController pager;
  final int index;
  final VoidCallback onTap;

  static Color moodColor(PlantMood m, ColorScheme c) => switch (m) {
        PlantMood.happy => c.primary,
        PlantMood.okay => const Color(0xFF8A9A3B),
        PlantMood.thirsty => c.tertiary,
        PlantMood.asleep => c.outline,
      };

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = moodColor(mood, c);
    final label = 'Plant $pot';
    final value = pct == null ? '--' : '$pct%';

    return Semantics(
      button: true,
      label: '$label, soil $value',
      child: Pressable(
        onTap: onTap,
        haptic: false,
        child: AnimatedBuilder(
          animation: pager,
          builder: (context, _) {
            // 1 = this tab's plant is centred, 0 = it is a full page away.
            final active = 1 - pageOffset(pager, index).abs();
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Color.lerp(c.surface.withValues(alpha: 0), color.withValues(alpha: 0.14), active),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Color.lerp(c.outlineVariant, color, active)!,
                  width: 1 + active,
                ),
              ),
              child: Row(
                children: [
                  _MoodDot(color: color, size: 10 + 4 * active),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.lerp(FontWeight.w500, FontWeight.w700, active),
                      ),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                    child: Text(
                      value,
                      key: ValueKey(value),
                      style: text.titleSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Mood dot that changes colour smoothly when the mood changes.
class _MoodDot extends StatelessWidget {
  const _MoodDot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: color),
        duration: Motion.slow,
        builder: (context, c, _) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
      );
}

/// Reports its child's size after layout (used to size the carousel).
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureSize(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureSize renderObject) {
    renderObject.onSize = onSize;
  }
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    final s = size;
    if (s == _last) return;
    _last = s;
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(s));
  }
}
