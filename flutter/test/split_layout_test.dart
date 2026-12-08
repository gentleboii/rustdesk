import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_hbb/models/split_layout.dart';
import 'package:flutter_test/flutter_test.dart';

const double eps = 1e-9;

void expectOffset(Offset? actual, double x, double y) {
  expect(actual, isNotNull);
  expect(actual!.dx, closeTo(x, eps), reason: 'dx of $actual');
  expect(actual.dy, closeTo(y, eps), reason: 'dy of $actual');
}

void expectView(PaneView? actual, double scale, double dx, double dy) {
  expect(actual, isNotNull);
  expect(actual!.scale, closeTo(scale, eps), reason: 'scale');
  expect(actual.dx, closeTo(dx, eps), reason: 'dx');
  expect(actual.dy, closeTo(dy, eps), reason: 'dy');
}

void expectRect(Rect? actual, double l, double t, double r, double b) {
  expect(actual, isNotNull);
  expect(actual!.left, closeTo(l, eps), reason: 'left of $actual');
  expect(actual.top, closeTo(t, eps), reason: 'top of $actual');
  expect(actual.right, closeTo(r, eps), reason: 'right of $actual');
  expect(actual.bottom, closeTo(b, eps), reason: 'bottom of $actual');
}

/// Global CanvasModel mapping: screen = (remote - union.topLeft) * scale + origin.
Offset canvasMap(Offset remote, Rect union, Offset origin, double scale) =>
    Offset((remote.dx - union.left) * scale + origin.dx,
        (remote.dy - union.top) * scale + origin.dy);

void main() {
  group('PaneView', () {
    test('has value equality', () {
      // Built at runtime so const canonicalization cannot make identity pass.
      PaneView mk(double s, double x, double y) => PaneView(s, x, y);
      expect(identical(mk(1, 2, 3), const PaneView(1, 2, 3)), isFalse);
      expect(mk(1, 2, 3) == const PaneView(1, 2, 3), isTrue);
      expect(mk(1, 2, 3), equals(mk(1, 2, 3)));
      expect(mk(1, 2, 3).hashCode, equals(const PaneView(1, 2, 3).hashCode));
      expect(mk(1, 2, 3) == mk(1, 2, 4), isFalse);
      expect(mk(1, 2, 3) == mk(1, 5, 3), isFalse);
      expect(mk(1, 2, 3) == mk(2, 2, 3), isFalse);
    });
  });

  group('snapSplitRatio', () {
    test('snaps near the edges and keeps the middle', () {
      expect(snapSplitRatio(0.08), 0.0); // r <= kSplitSnap
      expect(snapSplitRatio(0.0800001), 0.0800001);
      expect(snapSplitRatio(0.92), 1.0); // 1 - 0.08 == 0.92 in IEEE doubles
      expect(snapSplitRatio(0.9199999), 0.9199999);
      expect(snapSplitRatio(0.5), 0.5);
      expect(snapSplitRatio(0.0), 0.0);
      expect(snapSplitRatio(1.0), 1.0);
    });

    test('NaN becomes 0.5, out-of-range values snap to the edges', () {
      expect(snapSplitRatio(double.nan), 0.5);
      expect(snapSplitRatio(-1), 0.0);
      expect(snapSplitRatio(2), 1.0);
    });
  });

  group('splitPaneRects', () {
    test('splits at width * ratio', () {
      final r = splitPaneRects(const Size(1180, 820), 0.5);
      expect(r, hasLength(2));
      expect(r[0], const Rect.fromLTWH(0, 0, 590, 820));
      expect(r[1], const Rect.fromLTWH(590, 0, 590, 820));
    });

    test('NaN is treated as 0.5, out-of-range ratios are clamped', () {
      expect(splitPaneRects(const Size(1180, 820), double.nan), const [
        Rect.fromLTWH(0, 0, 590, 820),
        Rect.fromLTWH(590, 0, 590, 820),
      ]);
      expect(splitPaneRects(const Size(1180, 820), -1), const [
        Rect.fromLTWH(0, 0, 0, 820),
        Rect.fromLTWH(0, 0, 1180, 820),
      ]);
      expect(splitPaneRects(const Size(1180, 820), 2), const [
        Rect.fromLTWH(0, 0, 1180, 820),
        Rect.fromLTWH(1180, 0, 0, 820),
      ]);
    });
  });

  group('paneDisplayOrder', () {
    test('sorts by left, then top, then index', () {
      // Primary at 0, a monitor left of it at -1920.
      expect(
          paneDisplayOrder(const [
            Rect.fromLTWH(0, 0, 1920, 1080),
            Rect.fromLTWH(-1920, 0, 1920, 1080),
          ]),
          [1, 0]);
      expect(
          paneDisplayOrder(const [
            Rect.fromLTWH(0, 500, 100, 100),
            Rect.fromLTWH(0, 0, 100, 100),
            Rect.fromLTWH(-100, 900, 100, 100),
          ]),
          [2, 1, 0]);
      expect(
          paneDisplayOrder(const [
            Rect.fromLTWH(10, 10, 100, 100),
            Rect.fromLTWH(10, 10, 100, 100),
            Rect.fromLTWH(10, 10, 100, 100),
          ]),
          [0, 1, 2]);
      expect(paneDisplayOrder(const []), isEmpty);
    });
  });

  group('paneIndexAt / displayIndexAt', () {
    test('exact split x belongs to the right pane', () {
      final panes = splitPaneRects(const Size(1180, 820), 0.5);
      expect(paneIndexAt(const Offset(590, 10), panes), 1);
      expect(paneIndexAt(const Offset(589.999, 10), panes), 0);
      expect(paneIndexAt(const Offset(0, 0), panes), 0);
      expect(paneIndexAt(const Offset(1179.999, 819.999), panes), 1);
      expect(paneIndexAt(const Offset(1180, 10), panes), isNull);
      expect(paneIndexAt(const Offset(10, 820), panes), isNull);
      expect(paneIndexAt(const Offset(-1, 10), panes), isNull);
    });

    test('a collapsed pane is never hit (ratio 0)', () {
      final panes = splitPaneRects(const Size(1180, 820), 0);
      expect(paneIndexAt(const Offset(0, 10), panes), 1);
      expect(paneIndexAt(const Offset(500, 10), panes), 1);
    });

    test('a collapsed pane is never hit (ratio 1)', () {
      final panes = splitPaneRects(const Size(1180, 820), 1);
      expect(paneIndexAt(const Offset(1179.5, 10), panes), 0);
      expect(paneIndexAt(const Offset(1180, 10), panes), isNull);
    });

    test('displayIndexAt uses the same inclusive/exclusive rule', () {
      const displays = [
        Rect.fromLTWH(-1920, 0, 1920, 1080),
        Rect.fromLTWH(0, 0, 1920, 1080),
      ];
      expect(displayIndexAt(const Offset(-1920, 0), displays), 0);
      expect(displayIndexAt(const Offset(-0.5, 1079.5), displays), 0);
      expect(displayIndexAt(const Offset(0, 0), displays), 1);
      expect(displayIndexAt(const Offset(1920, 0), displays), isNull);
      expect(displayIndexAt(const Offset(100, 1080), displays), isNull);
      expect(displayIndexAt(const Offset(-1921, 10), displays), isNull);
      // First match wins on overlap.
      expect(
          displayIndexAt(const Offset(50, 50), const [
            Rect.fromLTWH(0, 0, 100, 100),
            Rect.fromLTWH(0, 0, 200, 200),
          ]),
          0);
      // Zero-area display is never hit.
      expect(
          displayIndexAt(
              const Offset(5, 5), const [Rect.fromLTWH(5, 5, 0, 10)]),
          isNull);
    });
  });

  group('fitPane / splitMinScale / splitMaxScale', () {
    test('centers the display inside the pane (pane-local offsets)', () {
      // s = min(400/800, 400/600) = 0.5; dx = (400-400)/2 = 0; dy = (400-300)/2 = 50
      expectView(
          fitPane(const Rect.fromLTWH(10, 20, 400, 400),
              const Rect.fromLTWH(-800, 100, 800, 600)),
          0.5,
          0,
          50);
      // s = min(400/100, 400/200) = 2; dx = (400-200)/2 = 100; dy = 0
      expectView(
          fitPane(const Rect.fromLTWH(0, 0, 400, 400),
              const Rect.fromLTWH(0, 0, 100, 200)),
          2,
          100,
          0);
    });

    test('null when pane or display has no area', () {
      const zeroWidthPane = Rect.fromLTWH(0, 0, 0, 820);
      const display = Rect.fromLTWH(0, 0, 1920, 1080);
      expect(fitPane(zeroWidthPane, display), isNull);
      expect(splitMinScale(zeroWidthPane, display), isNull);
      expect(splitMaxScale(zeroWidthPane, display), isNull);

      const pane = Rect.fromLTWH(0, 0, 590, 820);
      const zeroHeightDisplay = Rect.fromLTWH(0, 0, 1920, 0);
      expect(fitPane(pane, zeroHeightDisplay), isNull);
      expect(splitMinScale(pane, zeroHeightDisplay), isNull);
      expect(splitMaxScale(pane, zeroHeightDisplay), isNull);

      expect(fitPane(const Rect.fromLTWH(0, 0, 590, 0), display), isNull);
      expect(fitPane(pane, const Rect.fromLTWH(0, 0, 0, 1080)), isNull);
    });

    test('min is fit/1.5, max is at least 1.5', () {
      const pane = Rect.fromLTWH(0, 0, 590, 820);
      const display = Rect.fromLTWH(-1920, 0, 1920, 1080);
      // fit = min(590/1920, 820/1080) = 590/1920
      expect(splitMinScale(pane, display), closeTo(590 / 1920 / 1.5, eps));
      // max(590/1920, 820/1080) < 1.5
      expect(splitMaxScale(pane, display), closeTo(1.5, eps));
      // max(1180/640, 820/480) = 1.84375
      expect(
          splitMaxScale(const Rect.fromLTWH(0, 0, 1180, 820),
              const Rect.fromLTWH(0, 0, 640, 480)),
          closeTo(1.84375, eps));
    });
  });

  group('two 1920x1080 monitors, left one at x = -1920', () {
    // displays[0] = primary, displays[1] = left of primary.
    const displays = [
      Rect.fromLTWH(0, 0, 1920, 1080),
      Rect.fromLTWH(-1920, 0, 1920, 1080),
    ];
    const union = Rect.fromLTRB(-1920, 0, 1920, 1080);
    const s = 590 / 1920;
    // dy = (820 - 1080 * s) / 2 = (820 - 331.875) / 2
    const dy = 244.0625;

    late List<Rect> panes;
    late List<int> order;
    late List<PaneView> views;

    setUp(() {
      panes = splitPaneRects(const Size(1180, 820), 0.5);
      order = paneDisplayOrder(displays);
      views = [
        for (var i = 0; i < 2; i++) fitPane(panes[i], displays[order[i]])!,
      ];
    });

    test('left pane shows the left monitor', () {
      expect(order, [1, 0]);
      expect(panes[0], const Rect.fromLTWH(0, 0, 590, 820));
      expect(panes[1], const Rect.fromLTWH(590, 0, 590, 820));
    });

    test('fit both monitors into the halves', () {
      expectView(views[0], s, 0, dy);
      expectView(views[1], s, 0, dy);
    });

    test('remoteToScreen', () {
      expectOffset(
          remoteToScreen(
              const Offset(-1920, 0), panes[0], displays[1], views[0]),
          0,
          dy);
      // (960 * s, dy + 540 * s) = (295, 244.0625 + 165.9375)
      expectOffset(
          remoteToScreen(
              const Offset(-960, 540), panes[0], displays[1], views[0]),
          295,
          410);
      expectOffset(
          remoteToScreen(const Offset(0, 0), panes[1], displays[0], views[1]),
          590,
          dy);
      expectOffset(
          remoteToScreen(
              const Offset(960, 540), panes[1], displays[0], views[1]),
          885,
          410);
    });

    test('screenToRemote hits the expected remote points', () {
      expectOffset(
          screenToRemote(
              const Offset(295, 410), panes[0], displays[1], views[0]),
          -960,
          540);
      expectOffset(
          screenToRemote(
              const Offset(885, 410), panes[1], displays[0], views[1]),
          960,
          540);
      // The split x belongs to the right pane and maps to remote x = 0.
      expectOffset(
          screenToRemote(
              const Offset(590, 410), panes[1], displays[0], views[1]),
          0,
          540);
    });

    test('remote -> screen -> remote round trip per pane', () {
      for (final r in const [
        Offset(-1920, 0),
        Offset(-960, 540),
        Offset(-10, 1070),
      ]) {
        final p = remoteToScreen(r, panes[0], displays[1], views[0]);
        expectOffset(
            screenToRemote(p, panes[0], displays[1], views[0]), r.dx, r.dy);
      }
      for (final r in const [
        Offset(0, 0),
        Offset(960, 540),
        Offset(1910, 1070),
      ]) {
        final p = remoteToScreen(r, panes[1], displays[0], views[1]);
        expectOffset(
            screenToRemote(p, panes[1], displays[0], views[1]), r.dx, r.dy);
      }
    });

    test('screen -> remote -> screen round trip per pane', () {
      for (final p in const [
        Offset(100, 300),
        Offset(295, 410),
        Offset(589, 575),
      ]) {
        final r = screenToRemote(p, panes[0], displays[1], views[0]);
        expect(r, isNotNull, reason: 'left pane $p');
        expectOffset(
            remoteToScreen(r!, panes[0], displays[1], views[0]), p.dx, p.dy);
      }
      for (final p in const [
        Offset(590, 300),
        Offset(885, 410),
        Offset(1179, 575),
      ]) {
        final r = screenToRemote(p, panes[1], displays[0], views[1]);
        expect(r, isNotNull, reason: 'right pane $p');
        expectOffset(
            remoteToScreen(r!, panes[1], displays[0], views[1]), p.dx, p.dy);
      }
    });

    test('letterbox gap and pane boundary give null, never a clamped point',
        () {
      // Above the content (content y range is [244.0625, 575.9375)).
      expect(
          screenToRemote(
              const Offset(295, 100), panes[0], displays[1], views[0]),
          isNull);
      // Below the content.
      expect(
          screenToRemote(
              const Offset(295, 700), panes[0], displays[1], views[0]),
          isNull);
      expect(
          screenToRemote(
              const Offset(885, 100), panes[1], displays[0], views[1]),
          isNull);
      // On the pane's right edge (exclusive) for the left pane.
      expect(
          screenToRemote(
              const Offset(590, 410), panes[0], displays[1], views[0]),
          isNull);
      // On the pane's bottom edge (exclusive).
      expect(
          screenToRemote(
              const Offset(295, 820), panes[0], displays[1], views[0]),
          isNull);
    });

    test('paneCanvasOrigin and paneViewFromCanvas round trip', () {
      final o0 = paneCanvasOrigin(panes[0], displays[1], union, views[0]);
      // (0 + 0 - (-1920 - -1920) * s, 0 + dy - 0)
      expectOffset(o0, 0, dy);
      final o1 = paneCanvasOrigin(panes[1], displays[0], union, views[1]);
      // (590 + 0 - (0 - -1920) * s, dy) = (590 - 590, dy)
      expectOffset(o1, 0, dy);

      expectView(paneViewFromCanvas(panes[0], displays[1], union, o0, s), s,
          0, dy);
      expectView(paneViewFromCanvas(panes[1], displays[0], union, o1, s), s,
          0, dy);
    });

    test('global canvas mapping from paneCanvasOrigin agrees with remoteToScreen',
        () {
      final o0 = paneCanvasOrigin(panes[0], displays[1], union, views[0]);
      final o1 = paneCanvasOrigin(panes[1], displays[0], union, views[1]);
      for (final r in const [
        Offset(-1920, 0),
        Offset(-960, 540),
        Offset(-1, 1079),
      ]) {
        final want = remoteToScreen(r, panes[0], displays[1], views[0]);
        final got = canvasMap(r, union, o0, views[0].scale);
        expectOffset(got, want.dx, want.dy);
      }
      for (final r in const [
        Offset(0, 0),
        Offset(960, 540),
        Offset(1919, 1079),
      ]) {
        final want = remoteToScreen(r, panes[1], displays[0], views[1]);
        final got = canvasMap(r, union, o1, views[1].scale);
        expectOffset(got, want.dx, want.dy);
      }
      // Hand-computed: (960 + 1920) * s + 0 = 885; 540 * s + dy = 410
      expectOffset(canvasMap(const Offset(960, 540), union, o1, s), 885, 410);
    });

    test('paneViewFromCanvas inverts paneCanvasOrigin for a zoomed view', () {
      const v = PaneView(1.7, -123.4, 56.7);
      final o = paneCanvasOrigin(panes[1], displays[0], union, v);
      expectView(paneViewFromCanvas(panes[1], displays[0], union, o, v.scale),
          v.scale, v.dx, v.dy);
      final o2 = paneCanvasOrigin(panes[0], displays[1], union, v);
      expectView(paneViewFromCanvas(panes[0], displays[1], union, o2, v.scale),
          v.scale, v.dx, v.dy);
    });
  });

  group('different resolutions with a y offset', () {
    const displays = [
      Rect.fromLTWH(0, 0, 2560, 1440),
      Rect.fromLTWH(2560, 200, 1920, 1080),
    ];
    const union = Rect.fromLTRB(0, 0, 4480, 1440);
    const s0 = 590 / 2560; // = 0.23046875 exactly
    const s1 = 590 / 1920;
    // dy0 = (820 - 1440 * s0) / 2 = (820 - 331.875) / 2
    // dy1 = (820 - 1080 * s1) / 2 = (820 - 331.875) / 2
    const dy = 244.0625;

    late List<Rect> panes;
    late PaneView v0;
    late PaneView v1;

    setUp(() {
      panes = splitPaneRects(const Size(1180, 820), 0.5);
      expect(paneDisplayOrder(displays), [0, 1]);
      v0 = fitPane(panes[0], displays[0])!;
      v1 = fitPane(panes[1], displays[1])!;
    });

    test('fit', () {
      expectView(v0, s0, 0, dy);
      expectView(v1, s1, 0, dy);
    });

    test('remoteToScreen and screenToRemote', () {
      // (1280 * s0, dy + 720 * s0) = (295, 410)
      expectOffset(
          remoteToScreen(const Offset(1280, 720), panes[0], displays[0], v0),
          295,
          410);
      // (590 + 960 * s1, dy + 540 * s1) = (885, 410)
      expectOffset(
          remoteToScreen(const Offset(3520, 740), panes[1], displays[1], v1),
          885,
          410);
      expectOffset(
          screenToRemote(const Offset(885, 410), panes[1], displays[1], v1),
          3520,
          740);
      expectOffset(
          screenToRemote(const Offset(295, 410), panes[0], displays[0], v0),
          1280,
          720);
      // Left edge of display 1 is at screen x = 590.
      expectOffset(
          screenToRemote(const Offset(590, 410), panes[1], displays[1], v1),
          2560,
          740);
    });

    test('paneCanvasOrigin', () {
      final o0 = paneCanvasOrigin(panes[0], displays[0], union, v0);
      expectOffset(o0, 0, dy);
      final o1 = paneCanvasOrigin(panes[1], displays[1], union, v1);
      // x = 590 + 0 - (2560 - 0) * s1 = 590 - 786.666... = -196.666...
      // y = 0 + dy - (200 - 0) * s1 = 244.0625 - 61.458333...
      expectOffset(o1, 590 - 2560 * s1, dy - 200 * s1);

      expectView(paneViewFromCanvas(panes[0], displays[0], union, o0, s0), s0,
          0, dy);
      expectView(paneViewFromCanvas(panes[1], displays[1], union, o1, s1), s1,
          0, dy);
    });

    test('global canvas mapping agrees with remoteToScreen', () {
      final o0 = paneCanvasOrigin(panes[0], displays[0], union, v0);
      final o1 = paneCanvasOrigin(panes[1], displays[1], union, v1);
      for (final r in const [
        Offset(0, 0),
        Offset(1280, 720),
        Offset(2559, 1439),
      ]) {
        final want = remoteToScreen(r, panes[0], displays[0], v0);
        expectOffset(canvasMap(r, union, o0, s0), want.dx, want.dy);
      }
      for (final r in const [
        Offset(2560, 200),
        Offset(3520, 740),
        Offset(4479, 1279),
      ]) {
        final want = remoteToScreen(r, panes[1], displays[1], v1);
        expectOffset(canvasMap(r, union, o1, s1), want.dx, want.dy);
      }
      // 3520 * s1 - 196.666... = 885; 740 * s1 + 182.604166... = 410
      expectOffset(canvasMap(const Offset(3520, 740), union, o1, s1), 885, 410);
    });
  });

  group('screenToRemote edges', () {
    const pane = Rect.fromLTWH(0, 0, 1000, 1000);
    const display = Rect.fromLTWH(0, 0, 800, 600);
    const v = PaneView(1, 0, 0);

    test('display right/bottom edges are exclusive', () {
      expect(screenToRemote(const Offset(800, 100), pane, display, v), isNull);
      expectOffset(
          screenToRemote(const Offset(799.5, 100), pane, display, v),
          799.5,
          100);
      expect(screenToRemote(const Offset(100, 600), pane, display, v), isNull);
      expectOffset(
          screenToRemote(const Offset(0, 0), pane, display, v), 0, 0);
    });

    test('pane area outside the display gives null', () {
      expect(screenToRemote(const Offset(900, 100), pane, display, v), isNull);
      expect(screenToRemote(const Offset(100, 900), pane, display, v), isNull);
    });

    test('screen outside the pane gives null even if it maps into the display',
        () {
      const small = Rect.fromLTWH(0, 0, 400, 300);
      expect(screenToRemote(const Offset(500, 100), small, display, v), isNull);
      expect(screenToRemote(const Offset(100, 300), small, display, v), isNull);
      expect(screenToRemote(const Offset(-1, 100), small, display, v), isNull);
    });

    test('negative display origin: right edge maps to remote 0 and is excluded',
        () {
      const left = Rect.fromLTWH(-800, 0, 800, 600);
      expectOffset(
          screenToRemote(const Offset(0, 0), pane, left, v), -800, 0);
      expect(screenToRemote(const Offset(800, 0), pane, left, v), isNull);
    });

    test('non-positive scale gives null', () {
      expect(
          screenToRemote(
              const Offset(10, 10), pane, display, const PaneView(0, 0, 0)),
          isNull);
      expect(
          screenToRemote(
              const Offset(10, 10), pane, display, const PaneView(-1, 0, 0)),
          isNull);
    });
  });

  group('visibleRemoteRect', () {
    const pane = Rect.fromLTWH(0, 0, 400, 300);
    const display = Rect.fromLTWH(0, 0, 800, 600);

    test('zoomed in shows part of the display', () {
      // LTWH(0 + 100, 0 + 50, 400, 300)
      expectRect(visibleRemoteRect(pane, display, const PaneView(1, -100, -50)),
          100, 50, 500, 350);
      // LTWH(0 - 100/2, 0, 200, 150) clipped to the display
      expectRect(visibleRemoteRect(pane, display, const PaneView(2, 100, 0)),
          0, 0, 150, 150);
    });

    test('zoomed out shows the whole display', () {
      // LTWH(-400, -300, 1600, 1200) clipped to the display
      expectRect(
          visibleRemoteRect(pane, display, const PaneView(0.25, 100, 75)),
          0,
          0,
          800,
          600);
    });

    test('pane.left does not shift the visible remote rect', () {
      const left = Rect.fromLTWH(-1920, 0, 1920, 1080);
      expectRect(
          visibleRemoteRect(const Rect.fromLTWH(590, 0, 590, 820), left,
              const PaneView(1, 0, 0)),
          -1920,
          0,
          -1330,
          820);
    });

    test('panned fully away gives null', () {
      // LTWH(-900, 0, 400, 300)
      expect(visibleRemoteRect(pane, display, const PaneView(1, 900, 0)),
          isNull);
      // LTWH(-400, 0, 400, 300): touches the display edge, zero width
      expect(visibleRemoteRect(pane, display, const PaneView(1, 400, 0)),
          isNull);
      expect(visibleRemoteRect(pane, display, const PaneView(1, 0, -600)),
          isNull);
    });

    test('non-positive scale or empty pane gives null', () {
      expect(visibleRemoteRect(pane, display, const PaneView(0, 0, 0)), isNull);
      expect(
          visibleRemoteRect(const Rect.fromLTWH(0, 0, 0, 300), display,
              const PaneView(1, 0, 0)),
          isNull);
    });
  });

  group('keepVisible', () {
    // right = 500, bottom = 350
    const pane = Rect.fromLTWH(100, 50, 400, 300);
    const display = Rect.fromLTWH(0, 0, 800, 600);

    test('point already inside returns the same view', () {
      const v = PaneView(1, 0, 0);
      // screen (300, 150)
      expect(keepVisible(const Offset(200, 100), pane, display, v), v);
      // screen (100, 50): exactly on left/top edge, not < left
      expect(keepVisible(const Offset(0, 0), pane, display, v), v);
      expect(
          keepVisible(const Offset(0, 0), pane, display, v, margin: -50), v);
    });

    test('point off the left', () {
      const v = PaneView(1, -300, 0);
      // p.x = 100 - 300 + 100 = -100 < 100 -> dx += 200
      expectView(
          keepVisible(const Offset(100, 100), pane, display, v), 1, -100, 0);
      // with margin 20: dx += 220
      expectView(
          keepVisible(const Offset(100, 100), pane, display, v, margin: 20),
          1,
          -80,
          0);
    });

    test('point off the bottom', () {
      const v = PaneView(1, 0, 0);
      // p.y = 50 + 500 = 550 > 350 -> dy -= 200
      expectView(
          keepVisible(const Offset(100, 500), pane, display, v), 1, 0, -200);
    });

    test('point off the right keeps the scale', () {
      const v = PaneView(2, 0, 0);
      // p.x = 100 + 300 * 2 = 700 > 500 -> dx -= 200
      expectView(
          keepVisible(const Offset(300, 10), pane, display, v), 2, -200, 0);
    });

    test('margin larger than half the pane centers the point', () {
      const v = PaneView(1, 0, 0);
      // mx = min(1000, 200) = 200, my = min(1000, 150) = 150
      // p = (150, 300); x: 150 < 300 -> dx += 150; y: 300 > 200 -> dy -= 100
      expectView(
          keepVisible(const Offset(50, 250), pane, display, v, margin: 1000),
          1,
          150,
          -100);
      // p = (300, 150); x == 300 unchanged; y: 150 < 200 -> dy += 50
      expectView(
          keepVisible(const Offset(200, 100), pane, display, v, margin: 1000),
          1,
          0,
          50);
    });
  });

  group('clampIntoRect', () {
    test('clamps to the last pixel inside the rect', () {
      const r = Rect.fromLTWH(0, 0, 1920, 1080);
      expectOffset(clampIntoRect(const Offset(2000, -5), r), 1919, 0);
      expectOffset(clampIntoRect(const Offset(-5, 5000), r), 0, 1079);
      expectOffset(clampIntoRect(const Offset(10, 20), r), 10, 20);
      expectOffset(
          clampIntoRect(
              const Offset(5, 5), const Rect.fromLTWH(-1920, 0, 1920, 1080)),
          -1,
          5);
    });

    test('tiny or empty rects clamp to their top-left', () {
      expectOffset(
          clampIntoRect(
              const Offset(100, 100), const Rect.fromLTWH(10, 10, 0, 0)),
          10,
          10);
      expectOffset(
          clampIntoRect(
              const Offset(100, 100), const Rect.fromLTWH(10, 10, 0.5, 0.5)),
          10,
          10);
    });
  });

  group('moveCursorAcross', () {
    const displays = [
      Rect.fromLTWH(-1920, 0, 1920, 1080),
      Rect.fromLTWH(0, 0, 2560, 1440),
    ];
    bool all(int _) => true;

    test('crosses from the left display into the right display', () {
      final m = moveCursorAcross(
          const Offset(-20, 500), const Offset(40, 10), displays, 0, all);
      expectOffset(m.pos, 20, 510);
      expect(m.display, 1);
    });

    test('moves within the same display', () {
      final m = moveCursorAcross(
          const Offset(100, 100), const Offset(5, 5), displays, 1, all);
      expectOffset(m.pos, 105, 105);
      expect(m.display, 1);
    });

    test('landing in the gap below a shorter display stays in current', () {
      // target (-100, 1400): below display 0 (bottom 1080), left of display 1
      final m = moveCursorAcross(
          const Offset(100, 1400), const Offset(-200, 0), displays, 1, all);
      expectOffset(m.pos, 0, 1400);
      expect(m.display, 1);
    });

    test('crossing blocked by allowed stays clamped in current', () {
      final m = moveCursorAcross(const Offset(-20, 500), const Offset(40, 10),
          displays, 0, (i) => i == 0);
      // x clamped to [-1920, -1]
      expectOffset(m.pos, -1, 510);
      expect(m.display, 0);
    });

    test('clamping at the right edge gives right - 1', () {
      final m = moveCursorAcross(
          const Offset(2550, 100), const Offset(50, 0), displays, 1, all);
      expectOffset(m.pos, 2559, 100);
      expect(m.display, 1);
    });
  });
}
