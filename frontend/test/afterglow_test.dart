import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:loan_inventory_app/core/motion/afterglow.dart';
import 'package:loan_inventory_app/core/motion/motion.dart';

/// What the rest of the app is allowed to rely on.
///
/// The light is decoration, so the contract is narrow and worth pinning down:
/// the update happens on the same frame the caller asked for (money is never
/// waiting on an animation), everything settles, a second play does not leave
/// the first caller waiting forever, and reduced motion is genuinely no motion
/// rather than a faster version of it.
Widget _host(Widget child, {bool reduce = false}) => MediaQuery(
      data: const MediaQueryData(size: Size(360, 640))
          .copyWith(disableAnimations: reduce),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(width: 300, child: child),
        ),
      ),
    );

Widget _card() => const SizedBox(
      key: ValueKey('card'),
      height: 120,
      child: ColoredBox(color: Color(0xFF101820)),
    );

void main() {
  tearDown(() {
    Motion.ambientEnabled = true;
  });

  testWidgets('the update runs at once and the light ends on its own',
      (tester) async {
    final handle = GlobalKey<AfterglowState>();
    var updated = false;

    await tester.pumpWidget(_host(
      Afterglow(key: handle, child: _card()),
    ));

    final light = handle.currentState!.play(() => updated = true);

    // No pump between the call and this line: the state change must not wait
    // for a single frame of animation, or a cashier's balance would lag the
    // receipt behind it.
    expect(updated, isTrue);
    expect(handle.currentState!.isPlaying, isTrue);

    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.pumpAndSettle();
    expect(handle.currentState!.isPlaying, isFalse);
    await light;
  });

  testWidgets('reduced motion changes the content and draws no light',
      (tester) async {
    final handle = GlobalKey<AfterglowState>();
    var updated = false;

    await tester.pumpWidget(_host(
      Afterglow(key: handle, child: _card()),
      reduce: true,
    ));

    await handle.currentState!.play(() => updated = true);

    expect(updated, isTrue);
    expect(handle.currentState!.isPlaying, isFalse);
    await tester.pump();
  });

  testWidgets('playing again ends the first light instead of queueing',
      (tester) async {
    final handle = GlobalKey<AfterglowState>();
    var finishes = 0;

    await tester.pumpWidget(_host(
      Afterglow(key: handle, child: _card(), onFinish: () => finishes++),
    ));

    final first = handle.currentState!.play();
    await tester.pump(const Duration(milliseconds: 80));
    final second = handle.currentState!.play();

    // The first caller is released at once; it must not be left awaiting a
    // light that will never complete.
    await first;
    expect(handle.currentState!.isPlaying, isTrue);
    expect(finishes, 1);

    await tester.pumpAndSettle();
    await second;
    expect(handle.currentState!.isPlaying, isFalse);
    expect(finishes, 2);
  });

  testWidgets('a glint outside a sweep is simply its child', (tester) async {
    await tester.pumpWidget(_host(
      const Glint(child: Text('TZS 120,000')),
    ));

    expect(find.text('TZS 120,000'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);

    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('a glint inside a sweep lights up, then puts the shader away',
      (tester) async {
    final handle = GlobalKey<AfterglowState>();

    await tester.pumpWidget(_host(
      Afterglow(
        key: handle,
        child: SizedBox(
          height: 120,
          child: const Glint(child: Text('TZS 120,000')),
        ),
      ),
    ));

    // Not awaited before the pump: `play` completes when the light ends, and
    // in a widget test nothing advances the clock while the test awaits. Hold
    // the future, pump, then await it at the end.
    final light = handle.currentState!.play();

    // Two pumps, not one: a ticker's first frame only fixes its start time and
    // reports zero elapsed, so the band is at the very edge until a second
    // frame arrives.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ShaderMask), findsOneWidget);

    await tester.pumpAndSettle();
    // Back to a plain Text: a shader left in the tree would cost a layer on
    // every frame for the rest of the screen's life.
    expect(find.byType(ShaderMask), findsNothing);
    await light;
  });
}
