import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../common.dart';
import '../consts.dart';
import 'model.dart';
import 'platform_model.dart';
import 'split_layout.dart';

/// One pane as the painters need it: draw [display] clipped to [pane], with the CanvasModel-style
/// transform screen = (remote - union.topLeft) * scale + origin.
class SplitPanePaint {
  const SplitPanePaint(this.pane, this.display, this.origin, this.scale);
  final Rect pane;
  final int display;
  final Offset origin;
  final double scale;
}

class _Geo {
  _Geo(this.size, this.panes, this.displays, this.order, this.union);
  final Size size;
  final List<Rect> panes;
  final List<Rect> displays;

  /// Display index shown by each pane.
  final List<int> order;
  final Rect union;

  int paneOfDisplay(int display) => order.indexOf(display);
  bool paneVisible(int pane) => panes[pane].width > 0 && panes[pane].height > 0;
}

/// Mobile split view: with all displays shown and exactly two of them, each display gets its own
/// pane with its own zoom and pan, and a divider between them.
///
/// CanvasModel always holds the active pane's transform (in union coordinates), so the existing
/// input and gesture code maps points and zooms through it unchanged. The other pane's view is
/// stored here. Choosing the active pane is the only extra step: by screen position for touches
/// and the trackpad, by the cursor's display for relative (mouse mode) movement.
class MobileSplitModel with ChangeNotifier {
  MobileSplitModel(this.parent);
  final WeakReference<FFI> parent;

  static const String _kOptEnabled = 'ipad-split-view';
  static const String _kOptRatio = 'ipad-split-ratio';

  /// Half of the divider's touch area, in logical pixels.
  static const double kDividerHalfWidth = 14;

  bool? _enabled;
  double? _ratio;
  final List<PaneView?> _views = [null, null];
  int _active = 0;
  String _fitKey = '';
  bool _fitScheduled = false;
  bool draggingDivider = false;
  final Set<int> _touchPointers = {};

  bool get enabled =>
      _enabled ??= bind.mainGetLocalOption(key: _kOptEnabled) != 'N';

  double get ratio => _ratio ??= snapSplitRatio(
      double.tryParse(bind.mainGetLocalOption(key: _kOptRatio)) ?? 0.5);

  /// All displays are shown and there are exactly two: the split view can be offered.
  bool get isAvailable {
    final ffi = parent.target;
    if (!isMobile || ffi == null) return false;
    final pi = ffi.ffiModel.pi;
    return pi.currentDisplay == kAllDisplayValue && pi.displays.length == 2;
  }

  /// The split view is on screen.
  bool get isActive {
    final ffi = parent.target;
    if (!enabled || !isAvailable || ffi == null) return false;
    if (!ffi.imageModel.isMobileAllDisplays ||
        ffi.imageModel.displayImages.isEmpty) {
      return false;
    }
    final union = ffi.ffiModel.rect;
    return union != null && union.width > 0 && union.height > 0;
  }

  static Rect _displayRect(Display d, bool isPeerLinux) {
    // Linux reports physical sizes with logical origins.
    final s = isPeerLinux ? d.scale : 1.0;
    return Rect.fromLTWH(d.x, d.y, d.width / s, d.height / s);
  }

  _Geo? _geo() {
    if (!isActive) return null;
    final ffi = parent.target!;
    final size = ffi.canvasModel.getSize();
    if (size.width <= 0 || size.height <= 0) return null;
    final displays = ffi.ffiModel.pi.displays
        .map((d) => _displayRect(d, ffi.ffiModel.isPeerLinux))
        .toList();
    if (displays.any((d) => d.width <= 0 || d.height <= 0)) return null;
    return _Geo(size, splitPaneRects(size, ratio), displays,
        paneDisplayOrder(displays), ffi.ffiModel.rect!);
  }

  // Height is left out: the soft keyboard changes it, and the panes keep their views then.
  String _keyOf(_Geo g) =>
      '${g.size.width.round()}|${g.displays.join(',')}|${g.union}|${g.panes[0].width.round()}';

  PaneView? _fit(_Geo g, int pane) =>
      fitPane(g.panes[pane], g.displays[g.order[pane]]);

  /// The view of [pane]: the active one is whatever CanvasModel holds.
  PaneView? _viewOf(_Geo g, int pane) {
    if (_fitKey != _keyOf(g)) return _fit(g, pane);
    if (pane == _active) {
      final c = parent.target!.canvasModel;
      if (c.scale <= 0) return _fit(g, pane);
      return paneViewFromCanvas(g.panes[pane], g.displays[g.order[pane]],
          g.union, Offset(c.x, c.y), c.scale);
    }
    return _views[pane] ?? _fit(g, pane);
  }

  void _applyCanvas(_Geo g, int pane, PaneView v) {
    final o = paneCanvasOrigin(
        g.panes[pane], g.displays[g.order[pane]], g.union, v);
    final c = parent.target!.canvasModel;
    c.isMobileCanvasChanged = true;
    c.update(o.dx, o.dy, v.scale);
  }

  void _fitAll(_Geo g) {
    _fitKey = _keyOf(g);
    for (var p = 0; p < 2; ++p) {
      _views[p] = _fit(g, p);
    }
    // Prefer the pane showing the cursor.
    final cursor = parent.target!.cursorModel.offset;
    final d = displayIndexAt(cursor, g.displays);
    if (d != null && g.paneVisible(g.paneOfDisplay(d))) {
      _active = g.paneOfDisplay(d);
    }
    if (!g.paneVisible(_active)) _active = 1 - _active;
    final v = _views[_active];
    if (v != null) _applyCanvas(g, _active, v);
    notifyListeners();
  }

  /// Fits both displays into their panes.
  void fitAll() {
    final g = _geo();
    if (g != null) _fitAll(g);
  }

  void _ensureFitted(_Geo g) {
    if (_fitKey != _keyOf(g)) _fitAll(g);
  }

  void _activate(_Geo g, int pane) {
    _ensureFitted(g);
    if (pane == _active || !g.paneVisible(pane)) return;
    _views[_active] = _viewOf(g, _active);
    _active = pane;
    final v = _views[pane] ?? _fit(g, pane);
    if (v != null) _applyCanvas(g, pane, v);
    notifyListeners();
  }

  /// What to paint for each visible pane. Pure: safe to call during build. Schedules the
  /// first fit (or a refit after a layout change) for after the frame.
  List<SplitPanePaint> paintLayout() {
    final g = _geo();
    if (g == null) return const [];
    if (_fitKey != _keyOf(g) && !_fitScheduled) {
      _fitScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _fitScheduled = false;
        final g2 = _geo();
        if (g2 != null) _ensureFitted(g2);
      });
    }
    final out = <SplitPanePaint>[];
    for (var p = 0; p < 2; ++p) {
      if (!g.paneVisible(p)) continue;
      final v = _viewOf(g, p);
      if (v == null) continue;
      final d = g.order[p];
      out.add(SplitPanePaint(g.panes[p], d,
          paneCanvasOrigin(g.panes[p], g.displays[d], g.union, v), v.scale));
    }
    return out;
  }

  /// The pane transform for drawing something at [remote] (the cursor). Null when its display
  /// is in a collapsed pane.
  SplitPanePaint? paintFor(Offset remote) {
    final g = _geo();
    if (g == null) return null;
    final d = displayIndexAt(remote, g.displays) ?? g.order[_active];
    final p = g.paneOfDisplay(d);
    if (!g.paneVisible(p)) return null;
    final v = _viewOf(g, p);
    if (v == null) return null;
    return SplitPanePaint(g.panes[p], d,
        paneCanvasOrigin(g.panes[p], g.displays[d], g.union, v), v.scale);
  }

  /// Makes the pane under [screen] active. Returns whether a pane is there.
  bool selectPaneAt(Offset screen) {
    final g = _geo();
    if (g == null) return false;
    final p = paneIndexAt(screen, g.panes);
    if (p == null) return false;
    _activate(g, p);
    return true;
  }

  /// A finger went down on the canvas: the first one picks the pane.
  void touchDown(int pointer, Offset screen) {
    final first = _touchPointers.isEmpty;
    _touchPointers.add(pointer);
    if (first) selectPaneAt(screen);
  }

  void touchUp(int pointer) => _touchPointers.remove(pointer);

  double? get viewWidth => _geo()?.size.width;

  /// Left edge of the divider's touch area, kept on screen when a pane is collapsed.
  double? get dividerLeft {
    final g = _geo();
    if (g == null) return null;
    final w = g.size.width;
    final left = g.panes[0].right - kDividerHalfWidth;
    if (w <= 2 * kDividerHalfWidth) return 0;
    return left.clamp(0.0, w - 2 * kDividerHalfWidth).toDouble();
  }

  /// The divider's area (or a drag on it) must not reach the remote as mouse input.
  bool blocksPointer(Offset screen) {
    if (draggingDivider) return true;
    final left = dividerLeft;
    if (left == null) return false;
    return screen.dx >= left && screen.dx <= left + 2 * kDividerHalfWidth;
  }

  void setRatio(double r, {bool persist = false}) {
    final v = snapSplitRatio(r);
    if (v != _ratio) {
      _ratio = v;
      fitAll();
      notifyListeners();
    }
    if (persist) {
      bind.mainSetLocalOption(key: _kOptRatio, value: v.toString());
    }
  }

  void setEnabled(bool v) {
    if (_enabled == v) return;
    _enabled = v;
    bind.mainSetLocalOption(key: _kOptEnabled, value: v ? 'Y' : 'N');
    _fitKey = '';
    if (v) {
      fitAll();
    } else {
      // Back to one canvas over all displays.
      parent.target?.canvasModel.isMobileCanvasChanged = false;
      parent.target?.canvasModel.updateViewStyle();
    }
    notifyListeners();
  }

  /// Scale bounds while zooming the active pane.
  double? get activeMinScale {
    final g = _geo();
    if (g == null) return null;
    return splitMinScale(g.panes[_active], g.displays[g.order[_active]]);
  }

  double? get activeMaxScale {
    final g = _geo();
    if (g == null) return null;
    return splitMaxScale(g.panes[_active], g.displays[g.order[_active]]);
  }

  /// The part of the active pane's display that is on screen, in remote coordinates.
  Rect? get activeVisibleRemoteRect {
    final g = _geo();
    if (g == null) return null;
    final v = _viewOf(g, _active);
    if (v == null) return null;
    return visibleRemoteRect(g.panes[_active], g.displays[g.order[_active]], v);
  }

  /// Moves the cursor by [screenDelta] (mouse mode). It may cross into the other display, which
  /// then becomes the active pane, and the pane pans to keep it in view. Null when not active.
  Offset? moveCursorBy(Offset cursor, Offset screenDelta) {
    final g = _geo();
    if (g == null) return null;
    _ensureFitted(g);
    var cur = displayIndexAt(cursor, g.displays);
    if (cur == null || !g.paneVisible(g.paneOfDisplay(cur))) {
      // Off every display, or on a collapsed one: continue from the shown display.
      cur = g.order[g.paneVisible(_active) ? _active : 1 - _active];
      cursor = clampIntoRect(cursor, g.displays[cur]);
    }
    _activate(g, g.paneOfDisplay(cur));
    final scale = parent.target!.canvasModel.scale;
    if (scale <= 0) return null;
    final m = moveCursorAcross(cursor, screenDelta / scale, g.displays, cur,
        (d) => g.paneVisible(g.paneOfDisplay(d)));
    final pane = g.paneOfDisplay(m.display);
    _activate(g, pane);
    final v = _viewOf(g, pane);
    if (v != null) {
      final nv = keepVisible(m.pos, g.panes[pane], g.displays[m.display], v,
          margin: 24);
      if (nv != v) _applyCanvas(g, pane, nv);
    }
    return m.pos;
  }
}
