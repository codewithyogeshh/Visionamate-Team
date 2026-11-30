// Generates a clean, professional VisionMate app icon (no text).
// Run with: dart run tool/generate_icon.dart
import 'dart:io';

import 'package:image/image.dart' as img;

const int _renderSize = 2048; // supersampled for anti-aliasing
const int _finalSize = 1024;

void main() {
  Directory('assets/images').createSync(recursive: true);

  // 1) Full icon with gradient background (iOS + legacy Android)
  final full = img.Image(width: _renderSize, height: _renderSize);
  _drawGradientBackground(full);
  _drawSymbol(full, scale: 1.0, offsetX: 0, offsetY: 0);
  final fullResized = img.copyResize(
    full,
    width: _finalSize,
    height: _finalSize,
    interpolation: img.Interpolation.average,
  );
  File('assets/images/app_icon.png')
      .writeAsBytesSync(img.encodePng(fullResized));

  // 2) Adaptive foreground (transparent bg, symbol inside safe zone)
  final fg = img.Image(width: _renderSize, height: _renderSize, numChannels: 4);
  _drawSymbol(
    fg,
    scale: 0.60,
    offsetX: _renderSize * 0.20,
    offsetY: _renderSize * 0.20,
  );
  final fgResized = img.copyResize(
    fg,
    width: _finalSize,
    height: _finalSize,
    interpolation: img.Interpolation.average,
  );
  File('assets/images/app_icon_foreground.png')
      .writeAsBytesSync(img.encodePng(fgResized));

  stdout.writeln('Generated assets/images/app_icon.png');
  stdout.writeln('Generated assets/images/app_icon_foreground.png');
}

void _drawGradientBackground(img.Image image) {
  // Deep navy -> vivid blue vertical gradient
  const top = [10, 14, 39]; // #0A0E27
  const bottom = [30, 58, 138]; // #1E3A8A
  for (int y = 0; y < image.height; y++) {
    final t = y / (image.height - 1);
    final r = (top[0] + (bottom[0] - top[0]) * t).round();
    final g = (top[1] + (bottom[1] - top[1]) * t).round();
    final b = (top[2] + (bottom[2] - top[2]) * t).round();
    img.drawLine(
      image,
      x1: 0,
      y1: y,
      x2: image.width - 1,
      y2: y,
      color: img.ColorRgb8(r, g, b),
    );
  }
}

void _drawSymbol(
  img.Image image, {
  required double scale,
  required double offsetX,
  required double offsetY,
}) {
  // Base design coordinates are in a 1024 reference space.
  final k = (_renderSize / 1024.0) * scale;
  int tx(double x) => (x * k + offsetX).round();
  int ty(double y) => (y * k + offsetY).round();
  int ts(double v) => (v * k).round();

  const eyeCx = 512.0;
  const eyeCy = 560.0;
  const halfW = 300.0;
  const halfH = 150.0;

  // --- Eye almond (white) ---
  final pts = <img.Point>[];
  for (int i = 0; i <= 140; i++) {
    final xn = -1 + 2 * i / 140;
    pts.add(
      img.Point(tx(eyeCx + xn * halfW), ty(eyeCy - halfH * (1 - xn * xn))),
    );
  }
  for (int i = 140; i >= 0; i--) {
    final xn = -1 + 2 * i / 140;
    pts.add(
      img.Point(
        tx(eyeCx + xn * halfW),
        ty(eyeCy + halfH * 0.85 * (1 - xn * xn)),
      ),
    );
  }
  img.fillPolygon(image, vertices: pts, color: img.ColorRgb8(255, 255, 255));

  // --- Iris (cyan) ---
  img.fillCircle(
    image,
    x: tx(eyeCx),
    y: ty(eyeCy),
    radius: ts(95),
    color: img.ColorRgb8(0, 200, 255),
  );
  // --- Pupil (deep navy) ---
  img.fillCircle(
    image,
    x: tx(eyeCx),
    y: ty(eyeCy),
    radius: ts(48),
    color: img.ColorRgb8(10, 14, 39),
  );
  // --- Highlight (white) ---
  img.fillCircle(
    image,
    x: tx(eyeCx - 32),
    y: ty(eyeCy - 32),
    radius: ts(22),
    color: img.ColorRgb8(255, 255, 255),
  );

  // --- Location pin (cyan) ---
  const pinX = 760.0;
  const pinY = 300.0;
  const pinR = 70.0;
  // Teardrop body
  img.fillPolygon(
    image,
    vertices: [
      img.Point(tx(pinX - 52), ty(pinY + 30)),
      img.Point(tx(pinX + 52), ty(pinY + 30)),
      img.Point(tx(pinX), ty(pinY + 150)),
    ],
    color: img.ColorRgb8(0, 200, 255),
  );
  // Pin head
  img.fillCircle(
    image,
    x: tx(pinX),
    y: ty(pinY),
    radius: ts(pinR),
    color: img.ColorRgb8(0, 200, 255),
  );
  // Pin hole
  img.fillCircle(
    image,
    x: tx(pinX),
    y: ty(pinY),
    radius: ts(30),
    color: img.ColorRgb8(10, 14, 39),
  );
}
