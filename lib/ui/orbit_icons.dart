import 'package:flutter/material.dart';

/// Original Orbit outline glyphs on a 24-unit grid. No font or SVG runtime.
enum OrbitGlyph {
  more,
  globe,
  external,
  camera,
  menu,
  compose,
  plus,
  minus,
  close,
  check,
  checkCircle,
  back,
  forward,
  down,
  next,
  up,
  search,
  database,
  table,
  column,
  row,
  key,
  requiredValue,
  unique,
  link,
  edit,
  copy,
  run,
  stop,
  undo,
  redo,
  fit,
  expand,
  document,
  code,
  chat,
  help,
  alert,
  trash,
  archive,
  person,
  settings,
  privacy,
  calendar,
  photo,
  info,
  history,
  move,
  grip,
  moon,
  sun,
}

class OrbitIcon extends StatelessWidget {
  const OrbitIcon(this.glyph, {super.key, this.size, this.color, this.label});
  final OrbitGlyph glyph;
  final double? size;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final icon = CustomPaint(
      size: Size.square(size ?? theme.size ?? 22),
      painter: _OrbitPainter(
        glyph,
        color ?? theme.color ?? Theme.of(context).colorScheme.onSurface,
      ),
    );
    if (label == null) return icon;
    return Semantics(image: true, label: label, child: icon);
  }
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter(this.glyph, this.color);
  final OrbitGlyph glyph;
  final Color color;

  // Paths are built once for each visible symbol and never transformed in place.
  static final _paths = <OrbitGlyph, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final extent = size.shortestSide;
    if (extent <= 0) return;
    final path = _paths.putIfAbsent(glyph, () => _pathFor(glyph));
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = glyph == OrbitGlyph.grip ? 2.8 : 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate((size.width - extent) / 2, (size.height - extent) / 2);
    canvas.scale(extent / 24);
    if (glyph == OrbitGlyph.run || glyph == OrbitGlyph.stop) {
      ink.style = PaintingStyle.fill;
    }
    canvas.drawPath(path, ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) =>
      glyph != oldDelegate.glyph || color != oldDelegate.color;
}

Path _pathFor(OrbitGlyph glyph) {
  switch (glyph) {
    case OrbitGlyph.requiredValue:
      return Path()
        ..moveTo(12, 4)
        ..lineTo(12, 20)
        ..moveTo(5, 8)
        ..lineTo(19, 16)
        ..moveTo(5, 16)
        ..lineTo(19, 8);
    case OrbitGlyph.unique:
      return Path()
        ..moveTo(12, 2)
        ..lineTo(22, 12)
        ..lineTo(12, 22)
        ..lineTo(2, 12)
        ..close()
        ..moveTo(10, 10)
        ..lineTo(12, 8)
        ..lineTo(12, 16);
    case OrbitGlyph.more:
      return Path()
        ..moveTo(5, 12)
        ..lineTo(5.4, 12)
        ..moveTo(12, 12)
        ..lineTo(12.4, 12)
        ..moveTo(19, 12)
        ..lineTo(19.4, 12);
    case OrbitGlyph.globe:
      return Path()
        ..addOval(const Rect.fromLTWH(2, 2, 20, 20))
        ..addOval(const Rect.fromLTWH(8, 2, 8, 20))
        ..moveTo(2, 12)
        ..lineTo(22, 12);
    case OrbitGlyph.external:
      return Path()
        ..moveTo(6, 18)
        ..lineTo(18, 6)
        ..moveTo(7, 6)
        ..lineTo(18, 6)
        ..lineTo(18, 17);
    case OrbitGlyph.camera:
      return Path()
        ..moveTo(5, 7)
        ..lineTo(8, 7)
        ..lineTo(10, 4)
        ..lineTo(14, 4)
        ..lineTo(16, 7)
        ..lineTo(19, 7)
        ..quadraticBezierTo(22, 7, 22, 10)
        ..lineTo(22, 17)
        ..quadraticBezierTo(22, 20, 19, 20)
        ..lineTo(5, 20)
        ..quadraticBezierTo(2, 20, 2, 17)
        ..lineTo(2, 10)
        ..quadraticBezierTo(2, 7, 5, 7)
        ..addOval(const Rect.fromLTWH(8, 9, 8, 8));
    case OrbitGlyph.menu:
      return Path()
        ..moveTo(3, 7)
        ..lineTo(21, 7)
        ..moveTo(3, 12)
        ..lineTo(16, 12)
        ..moveTo(3, 17)
        ..lineTo(19, 17);
    case OrbitGlyph.compose:
      return Path()
        ..moveTo(12, 4)
        ..lineTo(7, 4)
        ..quadraticBezierTo(3.5, 4, 3.5, 7.5)
        ..lineTo(3.5, 17)
        ..quadraticBezierTo(3.5, 20.5, 7, 20.5)
        ..lineTo(16.5, 20.5)
        ..quadraticBezierTo(20, 20.5, 20, 17)
        ..lineTo(20, 12)
        ..moveTo(9, 15)
        ..lineTo(10, 11)
        ..lineTo(18, 3)
        ..quadraticBezierTo(19.5, 1.5, 21, 3)
        ..quadraticBezierTo(22.5, 4.5, 21, 6)
        ..lineTo(13, 14)
        ..close()
        ..moveTo(16.5, 4.5)
        ..lineTo(19.5, 7.5);
    case OrbitGlyph.plus:
      return Path()
        ..moveTo(5, 12)
        ..lineTo(19, 12)
        ..moveTo(12, 5)
        ..lineTo(12, 19);
    case OrbitGlyph.minus:
      return Path()
        ..moveTo(5, 12)
        ..lineTo(19, 12);
    case OrbitGlyph.close:
      return Path()
        ..moveTo(5.5, 5.5)
        ..lineTo(18.5, 18.5)
        ..moveTo(18.5, 5.5)
        ..lineTo(5.5, 18.5);
    case OrbitGlyph.check:
      return Path()
        ..moveTo(4, 12)
        ..lineTo(9, 17)
        ..lineTo(20, 6);
    case OrbitGlyph.checkCircle:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(8, 12)
        ..lineTo(10.8, 14.8)
        ..lineTo(16.5, 9);
    case OrbitGlyph.back:
      return Path()
        ..moveTo(20, 12)
        ..lineTo(4, 12)
        ..moveTo(11, 5)
        ..lineTo(4, 12)
        ..lineTo(11, 19);
    case OrbitGlyph.forward:
      return Path()
        ..moveTo(4, 12)
        ..lineTo(20, 12)
        ..moveTo(13, 5)
        ..lineTo(20, 12)
        ..lineTo(13, 19);
    case OrbitGlyph.down:
      return Path()
        ..moveTo(6, 9)
        ..lineTo(12, 15)
        ..lineTo(18, 9);
    case OrbitGlyph.next:
      return Path()
        ..moveTo(9, 6)
        ..lineTo(15, 12)
        ..lineTo(9, 18);
    case OrbitGlyph.up:
      return Path()
        ..moveTo(6, 15)
        ..lineTo(12, 9)
        ..lineTo(18, 15);
    case OrbitGlyph.search:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(10.5, 10.5), radius: 7))
        ..moveTo(15.7, 15.7)
        ..lineTo(21, 21);
    case OrbitGlyph.database:
      return Path()
        ..moveTo(3, 11.7)
        ..lineTo(5.2, 6.3)
        ..quadraticBezierTo(5.9, 4.5, 7.7, 4.5)
        ..lineTo(16.3, 4.5)
        ..quadraticBezierTo(18.1, 4.5, 18.8, 6.3)
        ..lineTo(21, 11.7)
        ..lineTo(21, 16)
        ..quadraticBezierTo(21, 19.5, 17.5, 19.5)
        ..lineTo(6.5, 19.5)
        ..quadraticBezierTo(3, 19.5, 3, 16)
        ..close()
        ..moveTo(3.1, 11.6)
        ..lineTo(20.9, 11.6)
        ..moveTo(6.5, 15.5)
        ..lineTo(11.2, 15.5);
    case OrbitGlyph.table:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 4, 18, 16),
            const Radius.circular(3),
          ),
        )
        ..moveTo(3, 9)
        ..lineTo(21, 9)
        ..moveTo(3, 14.5)
        ..lineTo(21, 14.5)
        ..moveTo(9, 9)
        ..lineTo(9, 20);
    case OrbitGlyph.column:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 4, 11, 16),
            const Radius.circular(2.5),
          ),
        )
        ..moveTo(3, 9)
        ..lineTo(14, 9)
        ..moveTo(8.5, 9)
        ..lineTo(8.5, 20)
        ..moveTo(19, 9)
        ..lineTo(19, 15)
        ..moveTo(16, 12)
        ..lineTo(22, 12);
    case OrbitGlyph.row:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3, 18, 11),
            const Radius.circular(2.5),
          ),
        )
        ..moveTo(3, 8.5)
        ..lineTo(21, 8.5)
        ..moveTo(10, 3)
        ..lineTo(10, 14)
        ..moveTo(9, 19)
        ..lineTo(15, 19)
        ..moveTo(12, 16)
        ..lineTo(12, 22);
    case OrbitGlyph.key:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(8, 14), radius: 5))
        ..moveTo(11.6, 10.4)
        ..lineTo(19.5, 2.5)
        ..moveTo(16.2, 5.8)
        ..lineTo(19.2, 8.8)
        ..moveTo(18.7, 3.3)
        ..lineTo(21, 5.6)
        ..moveTo(6.8, 15.2)
        ..lineTo(6.9, 15.1);
    case OrbitGlyph.link:
      return Path()
        ..moveTo(10.5, 7.5)
        ..lineTo(13.2, 4.8)
        ..cubicTo(17.5, .5, 23.7, 6.8, 19.5, 11)
        ..lineTo(16.6, 13.9)
        ..moveTo(13.5, 16.5)
        ..lineTo(10.8, 19.2)
        ..cubicTo(6.5, 23.5, .3, 17.2, 4.5, 13)
        ..lineTo(7.4, 10.1)
        ..moveTo(8.5, 15.5)
        ..lineTo(15.5, 8.5);
    case OrbitGlyph.edit:
      return Path()
        ..moveTo(4, 15.5)
        ..lineTo(16, 3.5)
        ..quadraticBezierTo(17.5, 2, 19, 3.5)
        ..lineTo(20.5, 5)
        ..quadraticBezierTo(22, 6.5, 20.5, 8)
        ..lineTo(8.5, 20)
        ..lineTo(3, 21)
        ..close()
        ..moveTo(14.5, 5)
        ..lineTo(19, 9.5);
    case OrbitGlyph.copy:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8.5, 8.5, 12.5, 12.5),
            const Radius.circular(3),
          ),
        )
        ..moveTo(15.5, 5.5)
        ..quadraticBezierTo(15.5, 3, 13, 3)
        ..lineTo(6, 3)
        ..quadraticBezierTo(3, 3, 3, 6)
        ..lineTo(3, 13)
        ..quadraticBezierTo(3, 15.5, 5.5, 15.5);
    case OrbitGlyph.run:
      return Path()
        ..moveTo(7, 5.5)
        ..quadraticBezierTo(7, 3.5, 8.8, 4.5)
        ..lineTo(19, 10.8)
        ..quadraticBezierTo(21, 12, 19, 13.2)
        ..lineTo(8.8, 19.5)
        ..quadraticBezierTo(7, 20.5, 7, 18.5)
        ..close();
    case OrbitGlyph.stop:
      return Path()..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(5, 5, 14, 14),
          const Radius.circular(3.5),
        ),
      );
    case OrbitGlyph.undo:
      return Path()
        ..moveTo(9, 5)
        ..lineTo(3.5, 10.5)
        ..lineTo(9, 16)
        ..moveTo(4, 10.5)
        ..lineTo(14, 10.5)
        ..quadraticBezierTo(20.5, 10.5, 20.5, 17)
        ..lineTo(20.5, 19);
    case OrbitGlyph.redo:
      return Path()
        ..moveTo(15, 5)
        ..lineTo(20.5, 10.5)
        ..lineTo(15, 16)
        ..moveTo(20, 10.5)
        ..lineTo(10, 10.5)
        ..quadraticBezierTo(3.5, 10.5, 3.5, 17)
        ..lineTo(3.5, 19);
    case OrbitGlyph.fit:
      return Path()
        ..moveTo(3, 8)
        ..lineTo(3, 5)
        ..quadraticBezierTo(3, 3, 5, 3)
        ..lineTo(8, 3)
        ..moveTo(16, 3)
        ..lineTo(19, 3)
        ..quadraticBezierTo(21, 3, 21, 5)
        ..lineTo(21, 8)
        ..moveTo(21, 16)
        ..lineTo(21, 19)
        ..quadraticBezierTo(21, 21, 19, 21)
        ..lineTo(16, 21)
        ..moveTo(8, 21)
        ..lineTo(5, 21)
        ..quadraticBezierTo(3, 21, 3, 19)
        ..lineTo(3, 16)
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 8, 10, 8),
            const Radius.circular(1.5),
          ),
        );
    case OrbitGlyph.expand:
      return Path()
        ..moveTo(4, 9)
        ..lineTo(4, 4)
        ..lineTo(9, 4)
        ..moveTo(4, 4)
        ..lineTo(10, 10)
        ..moveTo(20, 15)
        ..lineTo(20, 20)
        ..lineTo(15, 20)
        ..moveTo(20, 20)
        ..lineTo(14, 14);
    case OrbitGlyph.document:
      return Path()
        ..moveTo(5, 2)
        ..lineTo(14, 2)
        ..lineTo(19, 7)
        ..lineTo(19, 22)
        ..lineTo(5, 22)
        ..close()
        ..moveTo(14, 2)
        ..lineTo(14, 7)
        ..lineTo(19, 7)
        ..moveTo(8, 12)
        ..lineTo(16, 12)
        ..moveTo(8, 16)
        ..lineTo(14, 16);
    case OrbitGlyph.code:
      return Path()
        ..moveTo(7, 7)
        ..lineTo(2.5, 12)
        ..lineTo(7, 17)
        ..moveTo(17, 7)
        ..lineTo(21.5, 12)
        ..lineTo(17, 17)
        ..moveTo(14, 4)
        ..lineTo(10, 20);
    case OrbitGlyph.chat:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3.5, 18, 14),
            const Radius.circular(4),
          ),
        )
        ..moveTo(8, 17.5)
        ..lineTo(6, 21)
        ..lineTo(12, 17.5)
        ..moveTo(12, 14)
        ..lineTo(12, 7)
        ..moveTo(9, 10)
        ..lineTo(12, 7)
        ..lineTo(15, 10);
    case OrbitGlyph.help:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(9, 9)
        ..quadraticBezierTo(9.6, 6.7, 12.4, 6.8)
        ..cubicTo(16, 6.9, 16, 10.5, 13.3, 11.8)
        ..quadraticBezierTo(12, 12.5, 12, 14)
        ..moveTo(12, 17)
        ..lineTo(12, 17.1);
    case OrbitGlyph.alert:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(12, 7.4)
        ..lineTo(12, 12.8)
        ..moveTo(12, 16.4)
        ..lineTo(12, 16.5);
    case OrbitGlyph.trash:
      return Path()
        ..moveTo(3, 6.5)
        ..lineTo(21, 6.5)
        ..moveTo(9, 6)
        ..lineTo(9, 4)
        ..quadraticBezierTo(9, 3, 10, 3)
        ..lineTo(14, 3)
        ..quadraticBezierTo(15, 3, 15, 4)
        ..lineTo(15, 6)
        ..moveTo(5.5, 6.5)
        ..lineTo(6.5, 19)
        ..quadraticBezierTo(6.6, 21, 8.5, 21)
        ..lineTo(15.5, 21)
        ..quadraticBezierTo(17.4, 21, 17.5, 19)
        ..lineTo(18.5, 6.5)
        ..moveTo(10, 10.5)
        ..lineTo(10.3, 17)
        ..moveTo(14, 10.5)
        ..lineTo(13.7, 17);
    case OrbitGlyph.archive:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.5, 3.5, 19, 5),
            const Radius.circular(1.5),
          ),
        )
        ..moveTo(4.5, 8.5)
        ..lineTo(4.5, 18)
        ..quadraticBezierTo(4.5, 20.5, 7, 20.5)
        ..lineTo(17, 20.5)
        ..quadraticBezierTo(19.5, 20.5, 19.5, 18)
        ..lineTo(19.5, 8.5)
        ..moveTo(10, 12.5)
        ..lineTo(14, 12.5);
    case OrbitGlyph.person:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 7.3), radius: 4))
        ..moveTo(4.5, 20)
        ..cubicTo(4.5, 13, 19.5, 13, 19.5, 20);
    case OrbitGlyph.settings:
      return Path()
        ..moveTo(3, 7)
        ..lineTo(6, 7)
        ..addOval(Rect.fromCircle(center: const Offset(9, 7), radius: 3))
        ..moveTo(12, 7)
        ..lineTo(21, 7)
        ..moveTo(3, 17)
        ..lineTo(12, 17)
        ..addOval(Rect.fromCircle(center: const Offset(15, 17), radius: 3))
        ..moveTo(18, 17)
        ..lineTo(21, 17);
    case OrbitGlyph.privacy:
      return Path()
        ..moveTo(12, 2.5)
        ..lineTo(20, 5.5)
        ..lineTo(20, 11)
        ..quadraticBezierTo(20, 17.5, 12, 21.5)
        ..quadraticBezierTo(4, 17.5, 4, 11)
        ..lineTo(4, 5.5)
        ..close()
        ..moveTo(8.5, 11.5)
        ..lineTo(11, 14)
        ..lineTo(15.5, 9.5);
    case OrbitGlyph.calendar:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 5, 18, 16),
            const Radius.circular(3),
          ),
        )
        ..moveTo(3, 10)
        ..lineTo(21, 10)
        ..moveTo(8, 3)
        ..lineTo(8, 7)
        ..moveTo(16, 3)
        ..lineTo(16, 7)
        ..moveTo(8, 14)
        ..lineTo(8, 14.1)
        ..moveTo(12, 14)
        ..lineTo(12, 14.1)
        ..moveTo(16, 14)
        ..lineTo(16, 14.1)
        ..moveTo(8, 17)
        ..lineTo(8, 17.1)
        ..moveTo(12, 17)
        ..lineTo(12, 17.1);
    case OrbitGlyph.photo:
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3, 18, 18),
            const Radius.circular(4),
          ),
        )
        ..addOval(Rect.fromCircle(center: const Offset(8.5, 8.5), radius: 2))
        ..moveTo(4, 18)
        ..lineTo(9, 13)
        ..lineTo(12, 16)
        ..lineTo(17, 10)
        ..lineTo(21, 14.5);
    case OrbitGlyph.info:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
        ..moveTo(11.9, 7.8)
        ..lineTo(12, 7.8)
        ..moveTo(11, 11.5)
        ..lineTo(12, 11.5)
        ..lineTo(12, 16.5)
        ..moveTo(10.5, 16.5)
        ..lineTo(13.5, 16.5);
    case OrbitGlyph.history:
      return Path()
        ..moveTo(3, 4)
        ..lineTo(3, 9)
        ..lineTo(8, 9)
        ..moveTo(3.5, 9)
        ..cubicTo(5.6, 1.6, 15, 1, 19, 6.5)
        ..cubicTo(24, 13, 18.5, 22, 11, 20.8)
        ..quadraticBezierTo(6.5, 20.6, 4, 16.5)
        ..moveTo(12, 7)
        ..lineTo(12, 12)
        ..lineTo(15.8, 14.3);
    case OrbitGlyph.move:
      return Path()
        ..moveTo(12, 2.5)
        ..lineTo(12, 21.5)
        ..moveTo(2.5, 12)
        ..lineTo(21.5, 12)
        ..moveTo(9, 5.5)
        ..lineTo(12, 2.5)
        ..lineTo(15, 5.5)
        ..moveTo(9, 18.5)
        ..lineTo(12, 21.5)
        ..lineTo(15, 18.5)
        ..moveTo(5.5, 9)
        ..lineTo(2.5, 12)
        ..lineTo(5.5, 15)
        ..moveTo(18.5, 9)
        ..lineTo(21.5, 12)
        ..lineTo(18.5, 15);
    case OrbitGlyph.grip:
      return Path()
        ..moveTo(9, 6)
        ..lineTo(9, 6.1)
        ..moveTo(15, 6)
        ..lineTo(15, 6.1)
        ..moveTo(9, 12)
        ..lineTo(9, 12.1)
        ..moveTo(15, 12)
        ..lineTo(15, 12.1)
        ..moveTo(9, 18)
        ..lineTo(9, 18.1)
        ..moveTo(15, 18)
        ..lineTo(15, 18.1);
    case OrbitGlyph.moon:
      return Path()
        ..moveTo(20.5, 14)
        ..quadraticBezierTo(17.6, 15.3, 14.3, 14)
        ..cubicTo(10.4, 12.5, 8.8, 6.9, 11, 3.5)
        ..cubicTo(5.4, 4.1, 1.7, 10, 4, 15.4)
        ..cubicTo(6.9, 22.8, 17.9, 22.5, 20.5, 14)
        ..close();
    case OrbitGlyph.sun:
      return Path()
        ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 4))
        ..moveTo(12, 2)
        ..lineTo(12, 4)
        ..moveTo(12, 20)
        ..lineTo(12, 22)
        ..moveTo(2, 12)
        ..lineTo(4, 12)
        ..moveTo(20, 12)
        ..lineTo(22, 12)
        ..moveTo(5, 5)
        ..lineTo(6.5, 6.5)
        ..moveTo(17.5, 17.5)
        ..lineTo(19, 19)
        ..moveTo(5, 19)
        ..lineTo(6.5, 17.5)
        ..moveTo(17.5, 6.5)
        ..lineTo(19, 5);
  }
}
