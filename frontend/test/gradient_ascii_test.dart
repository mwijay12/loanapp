import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:loan_inventory_app/core/motion/gradient_ascii.dart';
import 'package:loan_inventory_app/core/motion/motion.dart';

/// The light is decoration, so the contract is narrow and worth pinning down:
/// the arch really does part light from shadow, the field is a pure function of
/// its inputs, reduced motion is one still frame rather than a slow one, and the
/// drift stops instead of redrawing behind a login form forever.
Widget _host(Widget child) => MediaQuery(
      data: const MediaQueryData(size: Size(360, 640)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: SizedBox(width: 320, height: 200, child: child)),
      ),
    );

void main() {
  tearDown(() {
    Motion.ambientEnabled = true;
  });

  test('light peaks above the arch, calms at the top, dies in the shadow', () {
    const light = HorizonLight(aspect: 1.6, time: 0);
    final mid = light.valueAt(0.5, 0.30);
    final top = light.valueAt(0.5, 0.02);
    final shadow = light.valueAt(0.5, 0.95);

    // The band sits above the curve and fades upward, so the headline at the
    // top of the hero has a calm field under it rather than a wall of glyphs.
    expect(mid, greaterThan(top));
    expect(top, greaterThan(shadow));
    expect(mid, greaterThan(0.2));
    expect(shadow, lessThan(0.05));
  });

  test('every sample is inside 0..1 and does not depend on when it is read', () {
    const light = HorizonLight(aspect: 0.45, time: 3.5);
    expect(light.valueAt(0.3, 0.4), light.valueAt(0.3, 0.4));
    for (var i = 0; i <= 20; i++) {
      for (var j = 0; j <= 20; j++) {
        expect(light.valueAt(i / 20, j / 20), inInclusiveRange(0, 1));
      }
    }
  });

  test('the horizon curve stays near the lower half of the frame', () {
    const light = HorizonLight(aspect: 1.6, time: 0);
    expect(light.horizonV(0.5), inInclusiveRange(0.55, 0.80));
  });

  test('the veil is brightest at the top and gone before the content', () {
    const veil = VeilLight(time: 0);
    final top = veil.valueAt(0.5, 0.0);
    final bloom = veil.valueAt(0.5, 0.16);
    expect(bloom, greaterThan(top));
    expect(top, greaterThan(0.2));
    expect(veil.valueAt(0.5, 0.30), lessThan(top));
    // By the time the headline starts there is almost nothing left.
    expect(veil.valueAt(0.5, 0.40), lessThan(0.03));
    expect(veil.valueAt(0.5, 0.95), lessThan(0.02));
    // Corners stay out of the light, or it reads as a rectangle.
    expect(veil.valueAt(0.0, 0.10), lessThan(veil.valueAt(0.5, 0.10) / 2));
  });

  testWidgets('with motion off it is one still frame', (tester) async {
    Motion.ambientEnabled = false;
    await tester.pumpWidget(_host(const GradientAscii()));

    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('it drifts, then rests instead of redrawing forever',
      (tester) async {
    await tester.pumpWidget(
      _host(const GradientAscii(drift: Duration(milliseconds: 300))),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);

    // Intro (2.4s) plus the drift, and then the last frame stays put.
    await tester.pump(const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isFalse);
  });
}
