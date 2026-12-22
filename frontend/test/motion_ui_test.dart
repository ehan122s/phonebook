import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/widgets/motion_ui.dart';

void main() {
  testWidgets('MotionPressable triggers onTap and settles cleanly', (
    tester,
  ) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MotionPressable(
              onTap: () => tapped = true,
              child: const SizedBox(
                width: 120,
                height: 44,
                child: Text('Tekan'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tekan'));
    await tester.pumpAndSettle();

    expect(tapped, isTrue);
  });

  testWidgets('MotionFadeSlideIn completes entrance animation', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MotionFadeSlideIn(
            index: 1,
            child: Text('Kartu Laporan'),
          ),
        ),
      ),
    );

    // Wait past 50ms stagger + 250ms duration.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Kartu Laporan'), findsOneWidget);
  });

  testWidgets('MotionFadeSlideIn respects reduced motion', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: MotionFadeSlideIn(
              index: 2,
              child: Text('Reduced Motion'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Reduced Motion'), findsOneWidget);
  });

  testWidgets('showMotionDialog opens and dismisses cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showMotionDialog<void>(
                  context: context,
                  originContext: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Dialog Motion'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Tutup'),
                      ),
                    ],
                  ),
                );
              },
              child: const Text('Buka Dialog'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Dialog Motion'), findsOneWidget);

    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('Dialog Motion'), findsNothing);
  });

  testWidgets('MotionSkeletonList animates shimmer and respects reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MotionSkeletonList(itemCount: 3),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MotionSkeletonCard), findsNWidgets(3));

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: MotionSkeletonList(itemCount: 2, compact: true),
          ),
        ),
      ),
    );
    expect(find.byType(MotionSkeletonCard), findsNWidgets(2));
  });
}
