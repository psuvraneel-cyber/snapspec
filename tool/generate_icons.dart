// Generates the Android adaptive launcher icon and Play Store artwork from
// assets/icon/app_icon.png (1024x1024).
//   dart run tool/generate_icons.dart
import 'dart:io';

import 'package:image/image.dart' as img;

const res = 'android/app/src/main/res';

/// Fades the artwork's plain outer border (the outer ~8%) to transparent so
/// it melts into the background instead of showing a square seam.
img.Image feathered(img.Image art) {
  final out = img.Image.from(art);
  final w = out.width, h = out.height;
  final band = w * 0.085;
  for (final p in out) {
    final d =
        [p.x, p.y, w - 1 - p.x, h - 1 - p.y].reduce((a, b) => a < b ? a : b);
    final t = (d / band).clamp(0.0, 1.0);
    final a = t * t * (3 - 2 * t); // smoothstep
    p.a = (p.a * a).round();
  }
  return out;
}

void main() {
  final decoded =
      img.decodePng(File('assets/icon/app_icon.png').readAsBytesSync())!;
  final src =
      decoded.numChannels == 4 ? decoded : decoded.convert(numChannels: 4);

  // Background colour = average of the icon's corner pixels (its navy edge),
  // so the adaptive background blends seamlessly with the foreground.
  int r = 0, g = 0, b = 0, n = 0;
  for (final (x, y) in [
    (4, 4),
    (1019, 4),
    (4, 1019),
    (1019, 1019),
    (512, 4),
    (4, 512)
  ]) {
    final p = src.getPixel(x, y);
    r += p.r.toInt();
    g += p.g.toInt();
    b += p.b.toInt();
    n++;
  }
  final bg = img.ColorRgb8(r ~/ n, g ~/ n, b ~/ n);
  final hex = '#FF${[
    r ~/ n,
    g ~/ n,
    b ~/ n
  ].map((v) => v.toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';

  // Adaptive foreground: 108dp canvas; the icon art is drawn at 71% so the
  // document + tick stay inside the 66dp safe zone of every launcher mask.
  const densities = {
    'mdpi': 1.0,
    'hdpi': 1.5,
    'xhdpi': 2.0,
    'xxhdpi': 3.0,
    'xxxhdpi': 4.0
  };
  for (final e in densities.entries) {
    final canvasPx = (108 * e.value).round();
    final artPx = (canvasPx * 0.71).round();
    final art = feathered(img.copyResize(src,
        width: artPx, height: artPx, interpolation: img.Interpolation.average));
    final canvas = img.Image(width: canvasPx, height: canvasPx, numChannels: 4);
    img.fill(canvas,
        color: img.ColorRgba8(bg.r.toInt(), bg.g.toInt(), bg.b.toInt(), 255));
    img.compositeImage(canvas, art,
        dstX: (canvasPx - artPx) ~/ 2, dstY: (canvasPx - artPx) ~/ 2);
    File('$res/mipmap-${e.key}/ic_launcher_foreground.png')
        .writeAsBytesSync(img.encodePng(canvas));

    // Legacy (pre-Android 8) square icon at 48dp, from the full artwork.
    final legacyPx = (48 * e.value).round();
    File('$res/mipmap-${e.key}/ic_launcher.png').writeAsBytesSync(img.encodePng(
        img.copyResize(src,
            width: legacyPx,
            height: legacyPx,
            interpolation: img.Interpolation.average)));
  }

  Directory('$res/mipmap-anydpi-v26').createSync(recursive: true);
  File('$res/mipmap-anydpi-v26/ic_launcher.xml')
      .writeAsStringSync('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''');
  File('$res/values/ic_launcher_background.xml')
      .writeAsStringSync('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">$hex</color>
</resources>
''');

  // Play Store artwork.
  Directory('store_assets').createSync(recursive: true);
  File('store_assets/play_icon_512.png').writeAsBytesSync(img.encodePng(
      img.copyResize(src,
          width: 512, height: 512, interpolation: img.Interpolation.average)));

  final feature = img.Image(width: 1024, height: 500, numChannels: 3);
  img.fill(feature, color: bg);
  final art = feathered(img.copyResize(src,
      width: 380, height: 380, interpolation: img.Interpolation.average));
  img.compositeImage(feature, art, dstX: 70, dstY: 60);
  img.drawString(feature, 'SnapSpec',
      font: img.arial48, x: 500, y: 170, color: img.ColorRgb8(255, 255, 255));
  img.drawString(feature, 'Photo, signature & PDF',
      font: img.arial24, x: 502, y: 240, color: img.ColorRgb8(200, 215, 255));
  img.drawString(feature, 'resizer for exam forms',
      font: img.arial24, x: 502, y: 272, color: img.ColorRgb8(200, 215, 255));
  File('store_assets/feature_graphic_1024x500.png')
      .writeAsBytesSync(img.encodePng(feature));

  // Splash artwork (transparent background, feathered edges).
  // Android 12+ shows the splash icon in a 288dp box masked to a 192dp
  // circle, so the art is drawn at 150dp to stay inside the circle.
  for (final e in densities.entries) {
    final boxPx = (288 * e.value).round();
    final artPx = (150 * e.value).round();
    final art = feathered(img.copyResize(src,
        width: artPx, height: artPx, interpolation: img.Interpolation.average));
    final canvas = img.Image(width: boxPx, height: boxPx, numChannels: 4);
    img.compositeImage(canvas, art,
        dstX: (boxPx - artPx) ~/ 2, dstY: (boxPx - artPx) ~/ 2);
    Directory('$res/drawable-${e.key}').createSync(recursive: true);
    File('$res/drawable-${e.key}/splash_icon.png')
        .writeAsBytesSync(img.encodePng(canvas));
  }
  // Same art for the in-app boot screen.
  File('assets/icon/splash_art.png').writeAsBytesSync(img.encodePng(feathered(
      img.copyResize(src,
          width: 600, height: 600, interpolation: img.Interpolation.average))));

  stdout.writeln('Background colour: $hex');
}
