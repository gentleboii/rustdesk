import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../common.dart';
import '../../common/shared_state.dart';
import '../../consts.dart';
import '../../models/mobile_split_model.dart';
import '../../models/model.dart';
import '../../models/split_layout.dart';

/// Draws every display's latest frame at its place in the union of all displays,
/// under the same canvas transform the single-display painter uses.
class MultiDisplayImagePainter extends CustomPainter {
  MultiDisplayImagePainter({
    required this.images,
    required this.displays,
    required this.isPeerLinux,
    required this.origin,
    required this.x,
    required this.y,
    required this.scale,
  });

  final Map<int, ui.Image> images;
  final List<Display> displays;
  final bool isPeerLinux;
  final Offset origin;
  final double x;
  final double y;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    if (x.isNaN || y.isNaN) return;
    canvas.scale(scale, scale);
    final paint = Paint();
    if ((scale - 1.0).abs() > 0.001) {
      paint.filterQuality =
          scale > 10.0 ? FilterQuality.high : FilterQuality.medium;
    }
    images.forEach((index, image) {
      if (index < 0 || index >= displays.length) return;
      final r = displayRect(displays[index], isPeerLinux);
      final dst = Rect.fromLTWH(
        (x + r.left - origin.dx).toInt().toDouble(),
        (y + r.top - origin.dy).toInt().toDouble(),
        r.width,
        r.height,
      );
      final src = Rect.fromLTWH(
          0, 0, image.width.toDouble(), image.height.toDouble());
      canvas.drawImageRect(image, src, dst, paint);
    });
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => oldDelegate != this;
}

/// Draws each split pane's display, clipped to its pane, in screen coordinates.
class SplitDisplayImagePainter extends CustomPainter {
  SplitDisplayImagePainter({
    required this.images,
    required this.displays,
    required this.isPeerLinux,
    required this.union,
    required this.panes,
    required this.adjustY,
  });

  final Map<int, ui.Image> images;
  final List<Display> displays;
  final bool isPeerLinux;
  final Rect union;
  final List<SplitPanePaint> panes;
  final double adjustY;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in panes) {
      final image = images[p.display];
      if (image == null || p.display >= displays.length) continue;
      if (p.origin.dx.isNaN || p.origin.dy.isNaN || p.scale <= 0) continue;
      final r = displayRect(displays[p.display], isPeerLinux);
      final dst = Rect.fromLTWH(
        p.origin.dx + (r.left - union.left) * p.scale,
        p.origin.dy + adjustY + (r.top - union.top) * p.scale,
        r.width * p.scale,
        r.height * p.scale,
      );
      final paint = Paint();
      if ((dst.width - image.width).abs() > 0.5) {
        paint.filterQuality =
            p.scale > 10.0 ? FilterQuality.high : FilterQuality.medium;
      }
      canvas.save();
      canvas.clipRect(p.pane.shift(Offset(0, adjustY)));
      canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          dst,
          paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => oldDelegate != this;
}

/// Lets the first finger on the canvas pick the split pane before the gesture code maps it.
Widget splitTouchListener(FFI ffi, Widget child) {
  return Listener(
    onPointerDown: (e) {
      if (e.kind == ui.PointerDeviceKind.mouse) return;
      ffi.splitModel.touchDown(e.pointer,
          e.localPosition - Offset(0, ffi.canvasModel.getAdjustY()));
    },
    onPointerUp: (e) => ffi.splitModel.touchUp(e.pointer),
    onPointerCancel: (e) => ffi.splitModel.touchUp(e.pointer),
    child: child,
  );
}

/// The draggable divider between the split panes. Drag it to resize, past an edge to hide a
/// pane, double-tap it to split evenly.
class SplitDivider extends StatefulWidget {
  const SplitDivider({super.key, required this.ffi});
  final FFI ffi;

  @override
  State<SplitDivider> createState() => _SplitDividerState();
}

class _SplitDividerState extends State<SplitDivider> {
  double _startRatio = 0.5;
  double _dragDx = 0;
  double _width = 0;

  MobileSplitModel get _split => widget.ffi.splitModel;

  void _release() {
    // The trackpad's pointer-up reaches the remote page's listener after this callback in the
    // same dispatch; keep blocking it until that dispatch is over.
    scheduleMicrotask(() => _split.draggingDivider = false);
  }

  @override
  void dispose() {
    _split.draggingDivider = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _split,
        widget.ffi.canvasModel,
        widget.ffi.imageModel,
      ]),
      builder: (context, _) {
        final rect = _split.isActive ? _split.dividerRect : null;
        final width = _split.viewWidth;
        if (rect == null || width == null || width <= 0) {
          return const Offstage();
        }
        final collapsed = _split.isCollapsed;
        return Positioned.fromRect(
          rect: rect.shift(Offset(0, widget.ffi.canvasModel.getAdjustY())),
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {
                _split.draggingDivider = true;
                _startRatio = _split.ratio;
                _dragDx = 0;
                _width = width;
              },
              onHorizontalDragUpdate: (d) {
                _dragDx += d.delta.dx;
                _split.setRatio(_startRatio + _dragDx / _width);
              },
              onHorizontalDragEnd: (_) {
                _split.setRatio(_startRatio + _dragDx / _width,
                    persist: true);
                _release();
              },
              onHorizontalDragCancel: _release,
              onDoubleTap: () => _split.setRatio(0.5, persist: true),
              child: Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!collapsed)
                      Container(width: 2, color: Colors.white38),
                    Container(
                      width: 6,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.9),
                        borderRadius: BorderRadius.circular(3),
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 3),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A display's rect in the union's coordinates (Linux reports physical sizes, logical origins).
Rect displayRect(Display d, bool isPeerLinux) {
  final s = isPeerLinux ? d.scale : 1.0;
  return Rect.fromLTWH(d.x, d.y, d.width / s, d.height / s);
}

/// Switches to all displays on the first image, unless the user picked a display.
void autoShowAllDisplays(FFI ffi, String id) {
  final pi = ffi.ffiModel.pi;
  if (ffi.ffiModel.lastUserDisplay != null) return;
  if (!pi.isSupportMultiUiSession) return;
  if (pi.displays.length <= 1 || pi.currentDisplay == kAllDisplayValue) return;
  if (PrivacyModeState.find(id).value.isNotEmpty) return;
  openMonitorInTheSameTab(kAllDisplayValue, ffi, pi,
      recordSelection: false, updateCursorPos: false);
}

/// Pans and zooms the canvas so that [target] (in remote coordinates) fills the view.
void zoomCanvasToRect(FFI ffi, Rect target) {
  final union = ffi.ffiModel.rect;
  if (union == null || target.width <= 0 || target.height <= 0) return;
  final c = ffi.canvasModel;
  final size = c.getSize();
  if (size.width <= 0 || size.height <= 0) return;
  final s = min(size.width / target.width, size.height / target.height);
  final x =
      (size.width - target.width * s) / 2 - (target.left - union.left) * s;
  final y =
      (size.height - target.height * s) / 2 - (target.top - union.top) * s;
  c.update(x, y, s);
  c.isMobileCanvasChanged = true;
}

Widget buildAllDisplaysButton(BuildContext context, FFI ffi,
    {required bool selected,
    required Color selectedBg,
    required Color selectedFg,
    required Color unselectedFg}) {
  return InkWell(
      onTap: () {
        if (selected) return;
        openMonitorInTheSameTab(kAllDisplayValue, ffi, ffi.ffiModel.pi);
        ffi.dialogManager.dismissAll();
      },
      child: Ink(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).hintColor),
              borderRadius: BorderRadius.circular(2),
              color: selected ? selectedBg : null),
          child: Center(
              child: Text(translate('All monitors'),
                  style: TextStyle(
                      color: selected ? selectedFg : unselectedFg,
                      fontWeight: FontWeight.bold)))));
}

/// Zoom presets shown while all displays are on screen: fit all, or fill with one display.
Widget buildDisplayZoomRow(BuildContext context, FFI ffi) {
  final pi = ffi.ffiModel.pi;
  Widget button(IconData icon, String label, VoidCallback onTap) {
    return TextButton.icon(
      onPressed: () {
        onTap();
        ffi.dialogManager.dismissAll();
      },
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }

  final split = ffi.splitModel;
  if (split.isAvailable && split.enabled) {
    final rects = pi.displays
        .map((d) => displayRect(d, ffi.ffiModel.isPeerLinux))
        .toList();
    final leftDisplay = paneDisplayOrder(rects).first;
    final splitButtons = <Widget>[
      button(Icons.vertical_split, translate('Equal split'),
          () => split.setRatio(0.5, persist: true)),
    ];
    for (var i = 0; i < pi.displays.length; ++i) {
      splitButtons.add(button(
          Icons.crop_square,
          '${translate('Only')} ${i + 1}',
          () => split.setRatio(i == leftDisplay ? 1 : 0, persist: true)));
    }
    splitButtons.add(button(Icons.fit_screen, translate('Fit'), split.fitAll));
    splitButtons.add(button(Icons.view_carousel, translate('One canvas'),
        () => split.setEnabled(false)));
    return Wrap(
        alignment: WrapAlignment.center, spacing: 4, children: splitButtons);
  }

  final buttons = <Widget>[
    button(Icons.fit_screen, translate('Fit'), () {
      final union = ffi.ffiModel.rect;
      if (union != null) zoomCanvasToRect(ffi, union);
    }),
  ];
  for (var i = 0; i < pi.displays.length; ++i) {
    final d = pi.displays[i];
    buttons.add(button(Icons.zoom_in, '${i + 1}', () {
      zoomCanvasToRect(ffi, displayRect(d, ffi.ffiModel.isPeerLinux));
    }));
  }
  if (split.isAvailable) {
    buttons.add(button(Icons.vertical_split, translate('Split view'),
        () => split.setEnabled(true)));
  }
  return Wrap(alignment: WrapAlignment.center, spacing: 4, children: buttons);
}
