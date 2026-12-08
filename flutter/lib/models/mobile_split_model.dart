import 'dart:math';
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

  /// Half of the divider's width, in logical pixels. The panes leave this gap on each side of
  /// the split, so the divider never covers remote content.
  static const double kDividerHalfWidth = 14;

  /// Height of the divider's handle when a pane is collapsed and only the handle is shown.
  static const double kCollapsedHandleHeight = 80;

  bool? _enabled;
  double? _ratio;
  final List<PaneView?> _views = [null, null];
  int _active = 0;
  String _fitKey = '';
  bool _fitScheduled = false;
  bool _wasActive = false;
  bool draggingDivider = false;
  bool _mouseDownBlocked = false;
  final Map<int, Offset> _touchPointers = {};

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
    final active = _computeActive();
    if (active && !_wasActive) _resetSession();
    _wasActive = active;
    return active;
  }

  bool _computeActive() {
    final ffi = parent.target;
    if (!enabled || !isAvailable || ffi == null) return false;
    if (!ffi.imageModel.isMobileAllDisplays ||
        ffi.imageModel.displayImages.isEmpty) {
      return false;
    }
    final union = ffi.ffiModel.rect;
    return union != null && union.width > 0 && union.height > 0;
  }

  /// Every time the split view comes on screen (connect, reconnect, back to all displays), it
  /// starts from fitted panes: nothing of an earlier session or display layout carries over.
  void _resetSession() {
    _fitKey = '';
    _views[0] = null;
    _views[1] = null;
    _touchPointers.clear();
    draggingDivider = false;
    _mouseDownBlocked = false;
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
    final panes = splitPaneRects(size, ratio);
    if (panes[0].width > 0 && panes[1].width > 0) {
      // Leave the divider's gap between the panes.
      final l = panes[0];
      final r = panes[1];
      panes[0] = Rect.fromLTRB(
          l.left, l.top, max(l.left, l.right - kDividerHalfWidth), l.bottom);
      panes[1] = Rect.fromLTRB(
          min(r.right, r.left + kDividerHalfWidth), r.top, r.right, r.bottom);
    }
    return _Geo(
        size, panes, displays, paneDisplayOrder(displays), ffi.ffiModel.rect!);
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

  /// Makes the pane showing the cursor's display active, if it is shown.
  void _activateCursorPane(_Geo g) {
    final d = displayIndexAt(parent.target!.cursorModel.offset, g.displays);
    if (d != null) _activate(g, g.paneOfDisplay(d));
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

  /// The pane transform for drawing the cursor at [remote]. Null when that point is not on
  /// screen in its pane (collapsed pane, or panned out of view).
  SplitPanePaint? paintFor(Offset remote) {
    final g = _geo();
    if (g == null) return null;
    final d = displayIndexAt(remote, g.displays) ?? g.order[_active];
    final p = g.paneOfDisplay(d);
    if (!g.paneVisible(p)) return null;
    final v = _viewOf(g, p);
    if (v == null) return null;
    final s = remoteToScreen(remote, g.panes[p], g.displays[d], v);
    final pane = g.panes[p];
    if (s.dx < pane.left ||
        s.dx > pane.right ||
        s.dy < pane.top ||
        s.dy > pane.bottom) {
      return null;
    }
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

  /// A finger went down on the canvas ([screen] in canvas coordinates).
  /// Touch mode: the first finger picks the pane under it. Mouse mode: a one-finger drag moves
  /// the cursor, so its pane stays active; a second finger (pinch) picks the first finger's pane.
  void touchDown(int pointer, Offset screen) {
    _touchPointers[pointer] = screen;
    final g = _geo();
    if (g == null) return;
    final touchMode = parent.target!.ffiModel.touchMode;
    if (_touchPointers.length == 1) {
      if (touchMode) {
        selectPaneAt(screen);
      } else {
        _activateCursorPane(g);
      }
    } else if (_touchPointers.length == 2 && !touchMode) {
      selectPaneAt(_touchPointers.values.first);
    }
  }

  void touchUp(int pointer) => _touchPointers.remove(pointer);

  double? get viewWidth => _geo()?.size.width;

  /// The divider's touch area: the gap between the panes, or a handle at the edge when a pane
  /// is collapsed.
  Rect? get dividerRect {
    final g = _geo();
    if (g == null) return null;
    final w = g.size.width;
    final h = g.size.height;
    const dw = 2 * kDividerHalfWidth;
    if (g.paneVisible(0) && g.paneVisible(1)) {
      return Rect.fromLTRB(g.panes[0].right, 0, g.panes[1].left, h);
    }
    final left = g.paneVisible(0) ? max(0.0, w - dw) : 0.0;
    final hh = min(h, kCollapsedHandleHeight);
    return Rect.fromLTWH(left, (h - hh) / 2, min(dw, w), hh);
  }

  bool get isCollapsed {
    final g = _geo();
    return g != null && !(g.paneVisible(0) && g.paneVisible(1));
  }

  /// Whether [screen] is on the divider.
  bool blocksPointer(Offset screen) {
    final r = dividerRect;
    return r != null &&
        screen.dx >= r.left &&
        screen.dx <= r.right &&
        screen.dy >= r.top &&
        screen.dy <= r.bottom;
  }

  /// Trackpad / mouse point filter, [screen] in canvas coordinates. Returns the point to map
  /// through CanvasModel, or null to send nothing.
  /// - Hover and button-down pick the pane under the pointer; on the divider or in a pane's
  ///   empty margin they are dropped (and so is the rest of a press that started there).
  /// - A drag and its button-up stay with the pane where the press started, so a release
  ///   anywhere (even on the divider) is not dropped here, and a drag past the display's
  ///   edge continues onto the neighbouring display (moving a window across).
  Offset? filterMouse(Offset screen,
      {required bool hoverOrDown, required bool down, required bool up}) {
    final g = _geo();
    if (g == null) return screen;
    if (hoverOrDown) {
      final p = blocksPointer(screen) ? null : paneIndexAt(screen, g.panes);
      final v = p == null ? null : _viewOf(g, p);
      if (p == null ||
          v == null ||
          screenToRemote(screen, g.panes[p], g.displays[g.order[p]], v) ==
              null) {
        if (down) _mouseDownBlocked = true;
        return null;
      }
      _activate(g, p);
      if (down) _mouseDownBlocked = false;
      return screen;
    }
    if (_mouseDownBlocked || draggingDivider) {
      if (up) _mouseDownBlocked = false;
      return null;
    }
    return screen;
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
      _fitUnion();
    }
    notifyListeners();
  }

  /// Back to one canvas over all displays, fitted and centered.
  void _fitUnion() {
    final ffi = parent.target;
    final union = ffi?.ffiModel.rect;
    if (ffi == null || union == null || union.width <= 0 || union.height <= 0) {
      return;
    }
    final c = ffi.canvasModel;
    final size = c.getSize();
    if (size.width <= 0 || size.height <= 0) return;
    final s = min(size.width / union.width, size.height / union.height);
    c.isMobileCanvasChanged = false;
    c.update((size.width - union.width * s) / 2,
        (size.height - union.height * s) / 2, s);
  }

  /// Soft keyboard shown: pan the cursor's pane so the cursor stays above the keyboard.
  void focusCursor() {
    final g = _geo();
    if (g == null) return;
    _activateCursorPane(g);
    final cursor = parent.target!.cursorModel.offset;
    final d = g.order[_active];
    if (displayIndexAt(cursor, g.displays) != d) return;
    final v = _viewOf(g, _active);
    if (v == null) return;
    final nv = _keepVisible(g, _active, cursor, v);
    if (nv != v) _applyCanvas(g, _active, nv);
  }

  /// Soft keyboard hidden: an axis on which the active display fits its pane again is
  /// centered, undoing the pan [focusCursor] made to keep the cursor above the keyboard.
  void settleAfterKeyboard() {
    final g = _geo();
    if (g == null) return;
    final v = _viewOf(g, _active);
    if (v == null) return;
    final p = g.panes[_active];
    final d = g.displays[g.order[_active]];
    final w = d.width * v.scale;
    final h = d.height * v.scale;
    final dx = w <= p.width + 0.5 ? (p.width - w) / 2 : v.dx;
    final dy = h <= p.height + 0.5 ? (p.height - h) / 2 : v.dy;
    if (dx != v.dx || dy != v.dy) {
      _applyCanvas(g, _active, PaneView(v.scale, dx, dy));
    }
  }

  /// [keepVisible], but an axis on which the whole display is already inside the pane is left
  /// alone, so a fitted display never slides.
  PaneView _keepVisible(_Geo g, int pane, Offset remote, PaneView v) {
    final p = g.panes[pane];
    final d = g.displays[g.order[pane]];
    final nv = keepVisible(remote, p, d, v, margin: 24);
    const tol = 0.5;
    final insideX =
        v.dx >= -tol && v.dx + d.width * v.scale <= p.width + tol;
    final insideY =
        v.dy >= -tol && v.dy + d.height * v.scale <= p.height + tol;
    final dx = insideX ? v.dx : nv.dx;
    final dy = insideY ? v.dy : nv.dy;
    if (dx == v.dx && dy == v.dy) return v;
    return PaneView(v.scale, dx, dy);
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
      final nv = _keepVisible(g, pane, m.pos, v);
      if (nv != v) _applyCanvas(g, pane, nv);
    }
    return m.pos;
  }
}
