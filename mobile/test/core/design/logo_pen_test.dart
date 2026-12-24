import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

/// How many pixels of the logo, painted at [time], have [color].
Future<int> _count(LogoPenColors colors, Duration time, Color color) async {
  final recorder = ui.PictureRecorder();
  LogoPenPainter(time: ValueNotifier(time), colors: colors)
      .paint(Canvas(recorder), const Size.square(128));
  final image = await recorder.endRecording().toImage(128, 128);
  final bytes = (await image.toByteData())!.buffer.asUint32List();
  final argb = color.toARGB32();
  // rawRgba, read as a little-endian number, is ABGR.
  final abgr =
      (argb & 0xFF00FF00) | ((argb & 0xFF) << 16) | ((argb >> 16) & 0xFF);
  return bytes.where((pixel) => pixel == abgr).length;
}

void main() {
  final colors = LogoPenColors.page(halaqatyLightTheme());

  test('the pen covers more of the logo until it is complete', () async {
    final inked = [
      for (final ms in [-1, 200, 600, 1000, 1350])
        await _count(colors, Duration(milliseconds: ms), colors.mark),
    ];

    expect(inked.first, 0);
    for (var i = 1; i < inked.length; i++) {
      expect(inked[i], greaterThan(inked[i - 1]));
    }
  });

  test('the resting logo keeps its green while a gold point swells', () async {
    const rest = logoDrawingTime;
    final middleOfTurn = rest + const Duration(milliseconds: 600);

    expect(await _count(colors, middleOfTurn, colors.gold),
        greaterThan(await _count(colors, rest, colors.gold)));
    // The swelling point covers only a sliver of the green beside it.
    expect(await _count(colors, middleOfTurn, colors.mark),
        greaterThan(await _count(colors, rest, colors.mark) * 0.97));
  });

  for (final (folder, theme) in [
    ('values', halaqatyLightTheme()),
    ('values-night', halaqatyDarkTheme()),
  ]) {
    test('Android launches with the colours of the first frame ($folder)', () {
      final xml = File('android/app/src/main/res/$folder/colors.xml')
          .readAsStringSync();
      String? colorOf(String name) =>
          RegExp('<color name="$name">#(\\w+)</color>').firstMatch(xml)?[1];
      String hex(Color color) => (color.toARGB32() & 0xFFFFFF)
          .toRadixString(16)
          .padLeft(6, '0')
          .toUpperCase();
      final pale = LogoPenColors.page(theme);

      expect(colorOf('launch_background'), hex(theme.scaffoldBackgroundColor));
      expect(colorOf('launch_mark'), hex(pale.paleMark));
      expect(colorOf('launch_accent'), hex(pale.paleGold));
    });
  }

  test('Android draws the same shapes as the logo file', () {
    List<String> shapes(String path, String attribute) => [
          for (final match in RegExp('$attribute="(M[^"]+)"')
              .allMatches(File(path).readAsStringSync()))
            match[1]!,
        ];
    final logo = shapes('assets/brand/logo.svg', ' d');
    const drawables = 'android/app/src/main/res';

    expect(logo, isNotEmpty);
    expect(shapes('$drawables/drawable/launch_mark.xml', 'pathData'), logo);
    expect(shapes('$drawables/drawable-v31/launch_icon.xml', 'pathData'), logo);
  });
}
