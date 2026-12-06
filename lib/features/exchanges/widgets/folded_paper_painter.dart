import 'package:material_ui/material_ui.dart';

import '../../../app/theme/toco_theme.dart';

class FoldedPaperPainter extends CustomPainter {
  const FoldedPaperPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final spread = Curves.easeInOutCubic.transform(progress);
    final lift = 1 - (2 * spread - 1).abs();
    final width = size.width * (.61 + .25 * spread);
    final height = size.height * (.47 + .32 * spread);
    final center = Offset(size.width / 2, size.height / 2 - 6 * lift);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-.045 * (1 - spread) - .05 * lift);
    final sheet = Rect.fromCenter(
      center: Offset.zero,
      width: width,
      height: height,
    );
    final body = Path()
      ..addRRect(RRect.fromRectAndRadius(sheet, const Radius.circular(7)));
    final layers = 1 - spread;
    final bottomSheet = RRect.fromRectAndRadius(
      sheet.shift(Offset(1.5 * layers, 4 * layers)),
      const Radius.circular(7),
    );
    canvas.drawShadow(
      Path()..addRRect(bottomSheet),
      TocoPalette.cherryDeep,
      5,
      false,
    );
    canvas.drawRRect(bottomSheet, Paint()..color = TocoPalette.goldSoft);
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [TocoPalette.white, TocoPalette.ivory, TocoPalette.goldSoft],
          stops: [0, .75, 1],
        ).createShader(sheet),
    );

    canvas.save();
    canvas.clipPath(body);
    final fold = (1 - (spread * 1.65).clamp(0.0, 1.0)) * height * .62;
    if (fold > 1) {
      final flap = Rect.fromLTWH(sheet.left, sheet.top, width, fold);
      canvas.drawRect(
        flap,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              TocoPalette.ivory,
              TocoPalette.goldSoft.withValues(alpha: .65),
            ],
          ).createShader(flap),
      );
      canvas.drawLine(
        Offset(sheet.left, flap.bottom),
        Offset(sheet.right, flap.bottom),
        Paint()..color = TocoPalette.gold.withValues(alpha: .35),
      );
    }
    if (layers > .04) {
      final seal = Offset(sheet.center.dx, sheet.top + fold);
      final radius = (size.width * .041).clamp(2.0, 10.5);
      canvas.drawCircle(
        seal.translate(0, .8),
        radius,
        Paint()..color = TocoPalette.goldInk.withValues(alpha: .45 * layers),
      );
      canvas.drawCircle(
        seal,
        radius,
        Paint()..color = TocoPalette.gold.withValues(alpha: layers),
      );
      canvas.drawCircle(
        seal,
        radius * .64,
        Paint()
          ..color = TocoPalette.ivory.withValues(alpha: .70 * layers)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .55,
      );
    }
    // Short, low-contrast fibres add texture without obscuring the fold.
    final fibre = Paint()
      ..color = TocoPalette.goldInk.withValues(alpha: .065)
      ..strokeWidth = .52;
    for (var index = 1; index <= 42 && width > 65; index++) {
      final x = sheet.left + ((index * 29) % 101) / 101 * width;
      final y = sheet.top + ((index * 53) % 103) / 103 * height;
      canvas.drawLine(Offset(x, y), Offset(x + 1.8, y - .25), fibre);
    }
    final lineY = sheet.bottom - height * .25;
    canvas.drawLine(
      Offset(sheet.left + width * .12, lineY),
      Offset(sheet.left + width * .30, lineY),
      Paint()
        ..color = TocoPalette.gold.withValues(alpha: .74)
        ..strokeWidth = 1.2,
    );
    if (spread > .45) {
      canvas.drawLine(
        Offset(sheet.left + 9, 0),
        Offset(sheet.right - 9, 0),
        Paint()..color = TocoPalette.gold.withValues(alpha: .3 * (1 - spread)),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(FoldedPaperPainter oldDelegate) =>
      progress != oldDelegate.progress;
}
