import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'controls.dart';

/// Warm the first image alongside storage setup. Avoid deferring the widget
/// tree's frames or semantics while a new view is being attached.
Future<void> prepareLaunchRing() async {
  final stream = const AssetImage(
    'assets/identity/ring.png',
  ).resolve(ImageConfiguration.empty);
  final ready = Completer<void>();
  final listener = ImageStreamListener(
    (image, _) {
      image.dispose();
      if (!ready.isCompleted) ready.complete();
    },
    onError: (Object error, StackTrace? stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    await ready.future;
  } finally {
    stream.removeListener(listener);
  }
}

/// A single route-independent launch. Paint the workspace underneath immediately.
/// The native window and the first Flutter frame share the same faint ring.
class OpeningOrbit extends StatefulWidget {
  const OpeningOrbit(this.child, {super.key});
  final Widget child;
  @override
  State<OpeningOrbit> createState() => _OpeningOrbitState();
}

class _OpeningOrbitState extends State<OpeningOrbit>
    with SingleTickerProviderStateMixin {
  late final progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );
  bool started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (still(context)) {
      started = true;
      progress.value = 1;
    }
    if (!started) {
      started = true;
      start();
    }
  }

  Future<void> start() async {
    await Future.wait([
      for (final layer in ['ring', 'slash'])
        precacheImage(AssetImage('assets/identity/$layer.png'), context),
    ]);
    if (!mounted || progress.isCompleted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && !progress.isCompleted) progress.forward();
  }

  @override
  void dispose() {
    progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: progress,
            builder: (_, _) {
              final t = progress.value;
              if (t == 1) return const SizedBox.shrink();
              return Opacity(
                opacity: ((1 - t) / .17).clamp(0, 1),
                child: LaunchMark(position: math.min(1.1, t * 1.32)),
              );
            },
          ),
        ),
      ),
    ],
  );
}

class LaunchMark extends StatelessWidget {
  const LaunchMark({super.key, this.position});
  final double? position;
  @override
  Widget build(BuildContext context) {
    final night = dark(context);
    final ink = night ? Colors.white : const Color(0xff091729);
    final sky = night ? const Color(0xff55c3f7) : const Color(0xff0095d0);
    return ColoredBox(
      color: night ? const Color(0xff060c14) : const Color(0xfff6f9ff),
      child: Center(
        child: Semantics(
          label: 'Opening Orbit',
          child: SizedBox.square(
            dimension: 192,
            child: still(context)
                ? const OrbitMark(size: 192)
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: position ?? 0, end: position ?? 1.1),
                    duration: position == null
                        ? const Duration(milliseconds: 540)
                        : Duration.zero,
                    builder: (context, t, _) {
                      double ease(double a, double b) {
                        final w = ((t - a) / (b - a)).clamp(0.0, 1.0);
                        return w * w * (3 - 2 * w);
                      }

                      final progress = ease(.14, 1.1),
                          distance = progress * _arc.length;
                      final point = _arc
                          .getTangentForOffset(distance)!
                          .position;
                      final radius =
                          9 + 24 * ease(.124, .3) + 13 * ease(.765, 1.1);
                      Widget part(String layer) => Image.asset(
                        'assets/identity/$layer.png',
                        // Scale the 640 px assets into the same 1254-unit
                        // coordinate system as the traced path and satellite.
                        fit: BoxFit.contain,
                        color: ink,
                        excludeFromSemantics: true,
                      );
                      return FittedBox(
                        child: SizedBox.square(
                          dimension: 1254,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Opacity(
                                opacity: .055 + .945 * ease(-.02, .295),
                                child: part('ring'),
                              ),
                              ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) {
                                  final direction = _arc
                                      .getTangentForOffset(distance)!
                                      .vector;
                                  return ui.Gradient.linear(
                                    point + direction * 26,
                                    point + direction * 35,
                                    const [Colors.white, Colors.transparent],
                                  );
                                },
                                child: ClipPath(
                                  clipper: _Trace(distance),
                                  child: part('slash'),
                                ),
                              ),
                              Positioned(
                                left: point.dx - radius,
                                top: point.dy - radius,
                                width: radius * 2,
                                height: radius * 2,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: sky.withValues(
                                      alpha: ease(.114, .235),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

final _arc = _path().computeMetrics().single;
Path _path() {
  const p = <Offset>[
    Offset(264, 772),
    Offset(241, 796),
    Offset(223.5, 820),
    Offset(212.3, 844),
    Offset(208.5, 864),
    Offset(211.5, 880),
    Offset(221.8, 893.4),
    Offset(239.7, 901.6),
    Offset(259.3, 903.8),
    Offset(280.5, 902.9),
    Offset(310.5, 897.7),
    Offset(350.5, 884.6),
    Offset(400.5, 864.3),
    Offset(500.5, 812),
    Offset(600.5, 749),
    Offset(700.5, 678),
    Offset(800.5, 594),
    Offset(850.5, 545),
    Offset(900.5, 486.6),
    Offset(920.5, 458.1),
    Offset(940.5, 425.2),
    Offset(950.5, 405.6),
    Offset(960.5, 383.3),
    Offset(969, 360.5),
    Offset(979, 329),
    Offset(985.75, 301.05),
  ];
  final path = Path()..moveTo(p.first.dx, p.first.dy);
  for (int i = 0; i < p.length - 1; i++) {
    final a = p[math.max(i - 1, 0)],
        b = p[i],
        c = p[i + 1],
        d = p[math.min(i + 2, p.length - 1)];
    final len = (c - b).distance;
    final u = b + (c - a) * (len / (3 * ((b - a).distance + len)));
    final v = c - (d - b) * (len / (3 * (len + (c - d).distance)));
    path.cubicTo(u.dx, u.dy, v.dx, v.dy, c.dx, c.dy);
  }
  return path;
}

class _Trace extends CustomClipper<Path> {
  const _Trace(this.distance);
  final double distance;
  @override
  Path getClip(Size size) {
    final path = Path();
    for (double d = 0; d < distance; d += 7) {
      path.addOval(
        Rect.fromCircle(
          center: _arc.getTangentForOffset(d)!.position,
          radius: 38,
        ),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_Trace old) => distance != old.distance;
}
