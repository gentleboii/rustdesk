// Pure geometry for the mobile split view: two displays side by side, each in its own pane
// with its own zoom and pan. Only dart:ui and dart:math, so it is unit-testable.
//
// Coordinates:
// - screen: the remote canvas area of the page, the same space CanvasModel.x/y live in.
// - remote: the peer's desktop coordinates; display rects and the union rect are in this space.
import 'dart:math';
import 'dart:ui';

/// A divider dragged this close to an edge (as a fraction of the width) collapses that pane.
const double kSplitSnap = 0.08;

/// How one display is shown in its pane: the display's top-left corner sits at
/// (pane.left + dx, pane.top + dy) on screen, at [scale] screen pixels per remote pixel.
class PaneView {
  const PaneView(this.scale, this.dx, this.dy);
  final double scale;
  final double dx;
  final double dy;

  @override
  bool operator ==(Object other) =>
      other is PaneView &&
      other.scale == scale &&
      other.dx == dx &&
      other.dy == dy;

  @override
  int get hashCode => Object.hash(scale, dx, dy);

  @override
  String toString() => 'PaneView($scale, $dx, $dy)';
}

/// The result of moving the remote cursor by a relative amount.
class CursorMove {
  const CursorMove(this.pos, this.display);
  final Offset pos;
  final int display;
}

bool _contains(Rect r, Offset p) =>
    r.width > 0 &&
    r.height > 0 &&
    p.dx >= r.left &&
    p.dx < r.right &&
    p.dy >= r.top &&
    p.dy < r.bottom;

/// Clamps a divider position to [0, 1] and snaps it to an edge when it is within [kSplitSnap].
double snapSplitRatio(double r) {
  if (r.isNaN) return 0.5;
  if (r <= kSplitSnap) return 0;
  if (r >= 1 - kSplitSnap) return 1;
  return r;
}

/// The left and right pane rects of a view of [size] split at [ratio] (clamped to [0, 1]).
List<Rect> splitPaneRects(Size size, double ratio) {
  final r = ratio.isNaN ? 0.5 : ratio.clamp(0.0, 1.0);
  final split = size.width * r;
  return [
    Rect.fromLTWH(0, 0, split, size.height),
    Rect.fromLTWH(split, 0, size.width - split, size.height),
  ];
}

/// Display indices in pane order: left to right, then top to bottom, then by index.
List<int> paneDisplayOrder(List<Rect> displays) {
  final order = List<int>.generate(displays.length, (i) => i);
  order.sort((a, b) {
    final c = displays[a].left.compareTo(displays[b].left);
    if (c != 0) return c;
    final d = displays[a].top.compareTo(displays[b].top);
    if (d != 0) return d;
    return a.compareTo(b);
  });
  return order;
}

/// Fits [display] into [pane], centered. Null when either has no area.
PaneView? fitPane(Rect pane, Rect display) {
  if (pane.width <= 0 ||
      pane.height <= 0 ||
      display.width <= 0 ||
      display.height <= 0) {
    return null;
  }
  final s = min(pane.width / display.width, pane.height / display.height);
  return PaneView(s, (pane.width - display.width * s) / 2,
      (pane.height - display.height * s) / 2);
}

/// Scale bounds while zooming a pane. Null when either rect has no area.
double? splitMinScale(Rect pane, Rect display) {
  final fit = fitPane(pane, display);
  return fit == null ? null : fit.scale / 1.5;
}

double? splitMaxScale(Rect pane, Rect display) {
  if (pane.width <= 0 ||
      pane.height <= 0 ||
      display.width <= 0 ||
      display.height <= 0) {
    return null;
  }
  return max(1.5,
      max(pane.width / display.width, pane.height / display.height));
}

Offset remoteToScreen(Offset remote, Rect pane, Rect display, PaneView v) =>
    Offset(pane.left + v.dx + (remote.dx - display.left) * v.scale,
        pane.top + v.dy + (remote.dy - display.top) * v.scale);

/// The remote point under [screen], or null when it is outside the pane or the display.
Offset? screenToRemote(Offset screen, Rect pane, Rect display, PaneView v) {
  if (v.scale <= 0 || !_contains(pane, screen)) return null;
  final remote = Offset(display.left + (screen.dx - pane.left - v.dx) / v.scale,
      display.top + (screen.dy - pane.top - v.dy) / v.scale);
  return _contains(display, remote) ? remote : null;
}

/// The pane under [screen]. Panes without area are never hit.
int? paneIndexAt(Offset screen, List<Rect> panes) {
  for (var i = 0; i < panes.length; ++i) {
    if (_contains(panes[i], screen)) return i;
  }
  return null;
}

/// The display containing [remote].
int? displayIndexAt(Offset remote, List<Rect> displays) {
  for (var i = 0; i < displays.length; ++i) {
    if (_contains(displays[i], remote)) return i;
  }
  return null;
}

/// The CanvasModel origin (x, y) that shows the pane's view, with CanvasModel.scale = v.scale.
/// CanvasModel maps: screen = (remote - union.topLeft) * scale + (x, y).
Offset paneCanvasOrigin(Rect pane, Rect display, Rect union, PaneView v) =>
    Offset(pane.left + v.dx - (display.left - union.left) * v.scale,
        pane.top + v.dy - (display.top - union.top) * v.scale);

/// Inverse of [paneCanvasOrigin].
PaneView paneViewFromCanvas(
        Rect pane, Rect display, Rect union, Offset origin, double scale) =>
    PaneView(
        scale,
        origin.dx - pane.left + (display.left - union.left) * scale,
        origin.dy - pane.top + (display.top - union.top) * scale);

/// The part of [display] visible in [pane], in remote coordinates. Null when none is.
Rect? visibleRemoteRect(Rect pane, Rect display, PaneView v) {
  if (v.scale <= 0 || pane.width <= 0 || pane.height <= 0) return null;
  final shown = Rect.fromLTWH(
      display.left + (-v.dx) / v.scale,
      display.top + (-v.dy) / v.scale,
      pane.width / v.scale,
      pane.height / v.scale);
  final r = shown.intersect(display);
  if (r.width <= 0 || r.height <= 0) return null;
  return r;
}

/// Pans the view the least so that [remote] is on screen inside [pane] shrunk by [margin]
/// (at most half the pane's size). The scale does not change.
PaneView keepVisible(Offset remote, Rect pane, Rect display, PaneView v,
    {double margin = 0}) {
  final mx = min(max(margin, 0.0), pane.width / 2);
  final my = min(max(margin, 0.0), pane.height / 2);
  final p = remoteToScreen(remote, pane, display, v);
  var dx = v.dx;
  var dy = v.dy;
  if (p.dx < pane.left + mx) {
    dx += pane.left + mx - p.dx;
  } else if (p.dx > pane.right - mx) {
    dx -= p.dx - (pane.right - mx);
  }
  if (p.dy < pane.top + my) {
    dy += pane.top + my - p.dy;
  } else if (p.dy > pane.bottom - my) {
    dy -= p.dy - (pane.bottom - my);
  }
  if (dx == v.dx && dy == v.dy) return v;
  return PaneView(v.scale, dx, dy);
}

/// Clamps [p] to the pixels of [r]: x in [left, right - 1], y in [top, bottom - 1].
Offset clampIntoRect(Offset p, Rect r) => Offset(
    p.dx.clamp(r.left, max(r.left, r.right - 1)).toDouble(),
    p.dy.clamp(r.top, max(r.top, r.bottom - 1)).toDouble());

/// Moves the cursor by [delta] (remote pixels). It crosses into another display only when it
/// lands inside one that [allowed] accepts; otherwise it stays clamped in [current].
CursorMove moveCursorAcross(Offset cursor, Offset delta, List<Rect> displays,
    int current, bool Function(int display) allowed) {
  final target = cursor + delta;
  final idx = displayIndexAt(target, displays);
  if (idx != null && allowed(idx)) return CursorMove(target, idx);
  return CursorMove(clampIntoRect(target, displays[current]), current);
}
