import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_members_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

final output = Directory('../artifacts').createTempSync('role-controls-');

void main() {
  setUpAll(() async {
    Future<void> load(String family, String path) async {
      final bytes = await File(path).readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }

    for (final path in [
      'Poppins-Regular.ttf',
      'Poppins-SemiBold.ttf',
      'Poppins-Bold.ttf'
    ]) {
      await load('Poppins', 'assets/fonts/$path');
    }
    for (final path in ['Cairo-Regular.ttf', 'Cairo-Bold.ttf']) {
      await load('Cairo', 'assets/fonts/$path');
    }
    final root = Platform.environment['FLUTTER_ROOT']!;
    await load('MaterialIcons',
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    debugPrint('Captures: ${output.path}');
  });

  testWidgets('render role comparison and controls', (tester) async {
    tester.view.physicalSize = const Size(800, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final rtl in [true, false]) {
      for (final mode in ['head_roles', 'current', 'dark']) {
        final key = GlobalKey();
        var theme = mode == 'dark' ? halaqatyDarkTheme() : halaqatyLightTheme();
        if (mode == 'head_roles') {
          theme = theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(
            onPrimaryContainer: HalaqatyColors.primaryDark,
            onSecondary: Colors.white,
          ));
        }
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child:
                RepaintBoundary(key: key, child: _Sheet(rtl: rtl, mode: mode)),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byKey(const Key('target48'))).height,
            greaterThanOrEqualTo(48));
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${output.path}/${mode}_${rtl ? 'ar' : 'en'}.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
  testWidgets('actual circle members avatar in HEAD and current',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final rtl in [true, false]) {
      for (final head in [true, false]) {
        final key = GlobalKey();
        final base = halaqatyLightTheme();
        final theme = base.copyWith(
            colorScheme: base.colorScheme.copyWith(
          onPrimaryContainer: head
              ? HalaqatyColors.primaryDark
              : HalaqatyColors.onPrimaryContainerLight,
          onSecondary:
              head ? Colors.white : HalaqatyColors.onSecondaryContainerLight,
        ));
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [
            circleMembersProvider('circle-1').overrideWith((ref) async => [
                  CircleMember(
                      userId: 'u1',
                      displayName: rtl ? 'أحمد' : 'Ahmed',
                      role: CircleRole.student,
                      joinedAt: DateTime(2023))
                ]),
            circleDetailProvider('circle-1').overrideWith((ref) async =>
                CircleResponse(
                    id: 'circle-1',
                    name: 'Test Circle',
                    inviteCode: '12345',
                    inviteLink: 'link',
                    createdAt: DateTime(2023),
                    isArchived: false)),
          ],
          child: MaterialApp(
              theme: theme,
              home: Directionality(
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: RepaintBoundary(
                      key: key,
                      child: const CircleMembersScreen(circleId: 'circle-1')))),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(CircleAvatar), findsOneWidget);
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
                  '${output.path}/members_${head ? 'head' : 'current'}_${rtl ? 'ar' : 'en'}.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.rtl, required this.mode});
  final bool rtl;
  final String mode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = rtl ? 'حلقة القرآن الكريم' : 'Quran circle';
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$mode · ${rtl ? 'Arabic / RTL' : 'English / LTR'}',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          Text('primaryContainer / onPrimaryContainer'),
          Container(
              padding: const EdgeInsets.all(16),
              color: scheme.primaryContainer,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.person, color: scheme.onPrimaryContainer),
                const SizedBox(width: 12),
                Text(label, style: TextStyle(color: scheme.onPrimaryContainer))
              ])),
          const SizedBox(height: 16),
          const Text('secondary / onSecondary'),
          Container(
              padding: const EdgeInsets.all(16),
              color: scheme.secondary,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle, color: scheme.onSecondary),
                const SizedBox(width: 12),
                Text(label, style: TextStyle(color: scheme.onSecondary))
              ])),
          const SizedBox(height: 16),
          const Text(
              'secondaryContainer / onSecondaryContainer (unchanged in HEAD)'),
          Container(
              padding: const EdgeInsets.all(16),
              color: scheme.secondaryContainer,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.archive, color: scheme.onSecondaryContainer),
                const SizedBox(width: 12),
                Text(label,
                    style: TextStyle(color: scheme.onSecondaryContainer))
              ])),
          const SizedBox(height: 20),
          Wrap(spacing: 12, runSpacing: 12, children: [
            FilledButton(
                key: const Key('target48'),
                onPressed: () {},
                child: Text(rtl ? 'متابعة' : 'Continue')),
            FilledButton(
                onPressed: null, child: Text(rtl ? 'غير متاح' : 'Disabled')),
            FilledButton.tonal(
                autofocus: true,
                onPressed: () {},
                style: ButtonStyle(side: tonalButtonFocusSide(context)),
                child: Text(rtl ? 'تركيز' : 'Focused')),
            FilterChip(
                label: Text(rtl ? 'محدد' : 'Selected'),
                selected: true,
                onSelected: (_) {}),
            FilterChip(
                label: Text(rtl ? 'غير متاح' : 'Disabled'),
                selected: true,
                onSelected: null),
            SegmentedButton<int>(segments: [
              ButtonSegment(value: 1, label: Text(rtl ? 'اليوم' : 'Today')),
              ButtonSegment(value: 2, label: Text(rtl ? 'الأسبوع' : 'Week'))
            ], selected: const {
              1
            }, onSelectionChanged: (_) {}),
          ]),
          const SizedBox(height: 20),
          Text(
              'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ ۞ الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ',
              textDirection: TextDirection.rtl,
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          Row(children: [
            for (final size in [20.0, 24.0, 48.0, 96.0])
              Padding(
                  padding: const EdgeInsets.all(8),
                  child: HalaqatyLogo(size: size))
          ]),
          Row(children: [
            for (final size in [20.0, 24.0, 48.0, 96.0])
              Padding(
                  padding: const EdgeInsets.all(8),
                  child: HalaqatyLogo(size: size, monochrome: true))
          ]),
        ]),
      ),
    );
  }
}
