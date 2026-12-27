import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/env.dart';
import '../../data/models.dart';
import '../../ui/motion.dart';

/// How the plant feels, worked out from the latest reading.
enum PlantMood { happy, okay, thirsty, asleep }

/// Soil this many points above the watering threshold counts as comfortably watered.
const _comfortMargin = 10;

/// Soil reading for one plant: pot 1 or 2, or null for the driest pot.
int? soilFor(DeviceStatus? s, int? pot) => switch (pot) {
      1 => s?.soilPct,
      2 => s?.soil2Pct,
      _ => s?.driestSoilPct,
    };

/// [pot]: 1 or 2 for that plant on its own, null for the driest pot.
PlantMood moodFor(DeviceStatus? s, {required bool online, int? pot}) {
  final soil = soilFor(s, pot);
  if (s == null || soil == null) return PlantMood.asleep;
  if (soil < DeviceRules.soilStartPct) return PlantMood.thirsty;
  final hasIssue = !online || s.fault || s.waterOk == false;
  if (hasIssue || soil < DeviceRules.soilStartPct + _comfortMargin) return PlantMood.okay;
  return PlantMood.happy;
}

/// Plain-language headline and reason for each mood.
({String title, String reason}) moodText(PlantMood mood, DeviceStatus? s,
    {required bool online, int? pot}) {
  switch (mood) {
    case PlantMood.asleep:
      return (
        title: 'Waiting for your plant',
        reason: 'No reading yet. Turn on the ESP32 and check its Wi‑Fi.',
      );
    case PlantMood.thirsty:
      final soil = pot == null ? _drySoilName(s) : 'Soil is';
      return (
        title: "I'm thirsty",
        reason: s?.waterOk == false
            ? "$soil dry, and there's no water in the tank to give me."
            : s?.autoEnabled == true
                ? '$soil dry. Auto watering will kick in shortly.'
                : '$soil dry. Tap Water now to give me a drink.',
      );
    case PlantMood.okay:
      final String reason;
      if (!online) {
        reason = "Can't reach the device, so this reading may be old.";
      } else if (s?.fault ?? false) {
        reason = 'Watering stopped after a problem. See below.';
      } else if (s?.waterOk == false) {
        reason = 'Soil is fine, but the tank is low.';
      } else {
        reason = 'Soil is a little on the dry side, but fine for now.';
      }
      return (title: 'Doing okay', reason: reason);
    case PlantMood.happy:
      return (title: 'Feeling great', reason: 'Soil, water and sensors all look good.');
  }
}

/// "Soil is" with one pot; with two, names which pot(s) are dry.
String _drySoilName(DeviceStatus? s) {
  if (s == null || !s.hasSoil2) return 'Soil is';
  bool dry(int? p) => p != null && p < DeviceRules.soilStartPct;
  return switch ((dry(s.soilPct), dry(s.soil2Pct))) {
    (true, true) => 'Both pots are',
    (true, false) => 'Pot 1 is',
    (false, true) => 'Pot 2 is',
    _ => 'Soil is',
  };
}

/// Every drawable feature of the tree. Moods are presets; the widget lerps
/// between them so a mood change morphs instead of snapping.
class _Look {
  const _Look({
    required this.leaf,
    required this.droop,
    required this.smile,
    required this.mouthOpen,
    required this.eyeOpen,
    required this.lidTilt,
    required this.blush,
    required this.sweat,
    required this.sleep,
  });

  final Color leaf;
  final double droop; // 0 upright … 1 wilted
  final double smile; // -1 frown … 1 big smile
  final double mouthOpen; // 0 closed … 1 open grin
  final double eyeOpen; // 0 shut … 1 wide
  final double lidTilt; // tired, heavy eyelids
  final double blush;
  final double sweat;
  final double sleep; // floating z's

  static const happy = _Look(
    leaf: Color(0xFF4F9A58), droop: 0, smile: 1, mouthOpen: 1,
    eyeOpen: 1, lidTilt: 0, blush: 1, sweat: 0, sleep: 0,
  );
  static const okay = _Look(
    leaf: Color(0xFF7BA05B), droop: 0.15, smile: 0.35, mouthOpen: 0,
    eyeOpen: 1, lidTilt: 0, blush: 0.25, sweat: 0, sleep: 0,
  );
  static const thirsty = _Look(
    leaf: Color(0xFFB3A55A), droop: 1, smile: -0.7, mouthOpen: 0,
    eyeOpen: 0.55, lidTilt: 1, blush: 0, sweat: 1, sleep: 0,
  );
  static const asleep = _Look(
    leaf: Color(0xFF8FA38D), droop: 0.35, smile: 0.1, mouthOpen: 0,
    eyeOpen: 0, lidTilt: 0, blush: 0, sweat: 0, sleep: 1,
  );

  static _Look of(PlantMood m) => switch (m) {
        PlantMood.happy => happy,
        PlantMood.okay => okay,
        PlantMood.thirsty => thirsty,
        PlantMood.asleep => asleep,
      };

  static _Look lerp(_Look a, _Look b, double t) => _Look(
        leaf: Color.lerp(a.leaf, b.leaf, t)!,
        droop: lerpDouble(a.droop, b.droop, t)!,
        smile: lerpDouble(a.smile, b.smile, t)!,
        mouthOpen: lerpDouble(a.mouthOpen, b.mouthOpen, t)!,
        eyeOpen: lerpDouble(a.eyeOpen, b.eyeOpen, t)!,
        lidTilt: lerpDouble(a.lidTilt, b.lidTilt, t)!,
        blush: lerpDouble(a.blush, b.blush, t)!,
        sweat: lerpDouble(a.sweat, b.sweat, t)!,
        sleep: lerpDouble(a.sleep, b.sleep, t)!,
      );
}

class _LookTween extends Tween<_Look> {
  _LookTween({super.end});

  @override
  _Look lerp(double t) => _Look.lerp(begin!, end!, t);
}

/// The animated tree. It sways, blinks, bounces when tapped and shows
/// falling drops while [watering] is true.
class PlantBuddy extends StatefulWidget {
  const PlantBuddy({
    super.key,
    required this.mood,
    this.watering = false,
    this.size = 200,
    this.onLongPress,
    this.poke = 0,
  });

  final PlantMood mood;
  final bool watering;
  final double size;
  final VoidCallback? onLongPress;

  /// Change this number to make the plant do its little bounce (no haptic),
  /// e.g. when it swipes into view.
  final int poke;

  @override
  State<PlantBuddy> createState() => _PlantBuddyState();
}

class _PlantBuddyState extends State<PlantBuddy> with TickerProviderStateMixin {
  // One slow loop drives sway, sweat, z's and drops.
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(seconds: 4));
  late final AnimationController _blink =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 140));
  late final AnimationController _bounce =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  Timer? _blinkTimer;
  final _rng = math.Random();
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = Motion.reduced(context);
    if (_reduced) {
      _loop.stop();
      _blinkTimer?.cancel();
    } else {
      if (!_loop.isAnimating) _loop.repeat();
      _blinkTimer ??= _scheduleBlink();
    }
  }

  Timer _scheduleBlink() => Timer(Duration(milliseconds: 2200 + _rng.nextInt(2800)), () async {
        if (!mounted) return;
        await _blink.forward();
        if (!mounted) return;
        await _blink.reverse();
        if (mounted) _blinkTimer = _scheduleBlink();
      });

  void _poke() {
    HapticFeedback.lightImpact();
    if (!_reduced) _bounce.forward(from: 0);
  }

  @override
  void didUpdateWidget(PlantBuddy old) {
    super.didUpdateWidget(old);
    if (widget.poke != old.poke && !_reduced) _bounce.forward(from: 0);
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _loop.dispose();
    _blink.dispose();
    _bounce.dispose();
    super.dispose();
  }

  String get _semantics => switch (widget.mood) {
        PlantMood.happy => 'Happy plant',
        PlantMood.okay => 'Calm plant',
        PlantMood.thirsty => 'Tired, thirsty plant',
        PlantMood.asleep => 'Sleeping plant, no data yet',
      };

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      label: _semantics,
      button: true,
      child: GestureDetector(
        onTap: _poke,
        onLongPress: widget.onLongPress,
        child: TweenAnimationBuilder<_Look>(
          tween: _LookTween(end: _Look.of(widget.mood)),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeInOutCubic,
          builder: (context, look, _) => AnimatedBuilder(
            animation: Listenable.merge([_loop, _blink, _bounce]),
            builder: (context, _) => CustomPaint(
              size: Size(widget.size, widget.size * 1.05),
              painter: _PlantPainter(
                look: look,
                t: _loop.value,
                blink: _blink.value,
                bounce: _bounce.isAnimating ? _bounce.value : 0,
                watering: widget.watering,
                ink: ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlantPainter extends CustomPainter {
  _PlantPainter({
    required this.look,
    required this.t,
    required this.blink,
    required this.bounce,
    required this.watering,
    required this.ink,
  });

  final _Look look;
  final double t; // 0..1 loop
  final double blink; // 0 open … 1 shut
  final double bounce; // 0..1 progress of the tap bounce
  final bool watering;
  final Color ink;

  static const _pot = Color(0xFFC4673F);
  static const _potRim = Color(0xFFD9805A);
  static const _trunk = Color(0xFF7A5536);
  static const _water = Color(0xFF4A90C2);

  @override
  void paint(Canvas canvas, Size size) {
    // Draw in a 220 x 230 design space, scaled to fit.
    final k = size.width / 220;
    canvas.save();
    canvas.scale(k);

    final wave = math.sin(t * 2 * math.pi);
    // Thirsty plants sway less and lower; happy ones a bit more.
    final sway = wave * (3.5 - 2 * look.droop);
    // Tap bounce: quick squash then springy stretch.
    final b = bounce == 0 ? 0.0 : math.sin(bounce * math.pi * 3) * (1 - bounce) * 0.09;

    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(110, 222), width: 120 - b * 80, height: 10),
      Paint()..color = ink.withValues(alpha: 0.08),
    );

    // Trunk bends with the sway and with droop.
    final trunkTop = Offset(110 + sway * 0.6 + look.droop * 6, 128 + look.droop * 10);
    final trunk = Path()
      ..moveTo(110, 176)
      ..quadraticBezierTo(108 - look.droop * 4, 150, trunkTop.dx, trunkTop.dy);
    canvas.drawPath(
      trunk,
      Paint()
        ..color = _trunk
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round,
    );

    // Pot.
    final body = Path()
      ..moveTo(72, 182)
      ..lineTo(148, 182)
      ..lineTo(139, 218)
      ..quadraticBezierTo(138, 222, 133, 222)
      ..lineTo(87, 222)
      ..quadraticBezierTo(82, 222, 81, 218)
      ..close();
    canvas.drawPath(body, Paint()..color = _pot);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(64, 170, 92, 16), const Radius.circular(5)),
      Paint()..color = _potRim,
    );

    // Canopy, pivoting from the trunk top.
    canvas.save();
    canvas.translate(trunkTop.dx, trunkTop.dy);
    canvas.rotate((sway * 0.012) + look.droop * 0.08);
    canvas.scale(1 - b * 0.6, (1 - 0.1 * look.droop) * (1 + b));
    canvas.translate(0, -40 + look.droop * 8);
    _canopy(canvas);
    _face(canvas);
    canvas.restore();

    if (look.sweat > 0.02) _sweatDrop(canvas, trunkTop);
    if (look.sleep > 0.02) _zzz(canvas);
    if (watering) _drops(canvas);

    canvas.restore();
  }

  void _canopy(Canvas canvas) {
    const blobs = [
      (Offset(-36, 6), 32.0),
      (Offset(36, 6), 32.0),
      (Offset(-18, -22), 34.0),
      (Offset(20, -24), 32.0),
      (Offset(0, 10), 42.0),
    ];
    final shade = Color.lerp(look.leaf, const Color(0xFF16301E), 0.28)!;
    final light = Color.lerp(look.leaf, Colors.white, 0.18)!;
    for (final (c, r) in blobs) {
      canvas.drawCircle(c + const Offset(0, 6), r, Paint()..color = shade);
    }
    for (final (c, r) in blobs) {
      canvas.drawCircle(c, r, Paint()..color = look.leaf);
    }
    // A couple of soft highlights so it doesn't read as a flat blob.
    final hi = Paint()..color = light.withValues(alpha: 0.55);
    canvas.drawCircle(const Offset(-26, -34), 9, hi);
    canvas.drawCircle(const Offset(-12, -42), 5, hi);
  }

  void _face(Canvas canvas) {
    final faceInk = Paint()
      ..color = const Color(0xFF1E2E22)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = const Color(0xFF1E2E22);

    // Blush.
    if (look.blush > 0.01) {
      final p = Paint()..color = const Color(0xFFE88A7A).withValues(alpha: 0.55 * look.blush);
      canvas.drawOval(Rect.fromCenter(center: const Offset(-27, 14), width: 14, height: 8), p);
      canvas.drawOval(Rect.fromCenter(center: const Offset(27, 14), width: 14, height: 8), p);
    }

    // Eyes.
    final open = look.eyeOpen * (1 - blink);
    for (final side in [-1.0, 1.0]) {
      final c = Offset(15 * side, 0);
      if (open < 0.18) {
        // Closed: a soft downward curve.
        final p = Path()
          ..moveTo(c.dx - 6, c.dy)
          ..quadraticBezierTo(c.dx, c.dy + 5, c.dx + 6, c.dy);
        canvas.drawPath(p, faceInk);
      } else {
        canvas.drawOval(Rect.fromCenter(center: c, width: 8, height: 11 * open), fill);
        // Sparkle.
        if (open > 0.7) {
          canvas.drawCircle(c + const Offset(1.6, -2.2), 1.5, Paint()..color = Colors.white);
        }
        // Heavy eyelid, sloping down to the outside.
        if (look.lidTilt > 0.02) {
          final y = c.dy - 5.5 * open;
          final lid = Path()
            ..moveTo(c.dx - 7 * side, y - 1.5 * look.lidTilt)
            ..lineTo(c.dx + 7 * side, y + 3.5 * look.lidTilt);
          canvas.drawPath(lid, faceInk..strokeWidth = 2.6);
          faceInk.strokeWidth = 3.2;
        }
      }
    }

    // Mouth.
    const y = 17.0;
    const w = 10.0;
    if (look.mouthOpen > 0.02) {
      final grin = Path()
        ..moveTo(-w, y)
        ..quadraticBezierTo(0, y + 18 * look.mouthOpen, w, y)
        ..close();
      canvas.drawPath(grin, fill);
      // Tongue.
      canvas.save();
      canvas.clipPath(grin);
      canvas.drawCircle(Offset(0, y + 10 * look.mouthOpen), 5 * look.mouthOpen,
          Paint()..color = const Color(0xFFE07A6E));
      canvas.restore();
    }
    final curve = Path()
      ..moveTo(-w, y)
      ..quadraticBezierTo(0, y + 12 * look.smile, w, y);
    canvas.drawPath(curve, faceInk);
  }

  void _sweatDrop(Canvas canvas, Offset trunkTop) {
    final phase = (t * 2) % 1; // twice per loop
    final o = trunkTop + Offset(40, -62 + phase * 18);
    final a = look.sweat * (1 - phase) * 0.9;
    final p = Path()
      ..moveTo(o.dx, o.dy - 7)
      ..quadraticBezierTo(o.dx + 5, o.dy, o.dx, o.dy + 3.5)
      ..quadraticBezierTo(o.dx - 5, o.dy, o.dx, o.dy - 7);
    canvas.drawPath(p, Paint()..color = _water.withValues(alpha: a));
  }

  void _zzz(Canvas canvas) {
    for (var i = 0; i < 3; i++) {
      final phase = (t + i / 3) % 1;
      final tp = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
            fontSize: 12 + phase * 10,
            fontWeight: FontWeight.w700,
            color: ink.withValues(alpha: look.sleep * math.sin(phase * math.pi) * 0.6),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(150 + phase * 22, 60 - phase * 44));
    }
  }

  void _drops(Canvas canvas) {
    final p = Paint()..color = _water.withValues(alpha: 0.85);
    for (var i = 0; i < 5; i++) {
      final phase = (t * 3 + i / 5) % 1;
      final x = 72 + i * 19.0;
      final y = -6 + phase * 60;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 3.5, 10), const Radius.circular(2)),
        p..color = _water.withValues(alpha: 0.85 * (1 - phase)),
      );
    }
  }

  @override
  bool shouldRepaint(_PlantPainter old) => true; // driven by animation every frame
}
