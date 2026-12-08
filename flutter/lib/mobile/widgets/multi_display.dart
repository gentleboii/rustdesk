import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../common.dart';
import '../../common/shared_state.dart';
import '../../consts.dart';
import '../../models/model.dart';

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
  return Wrap(alignment: WrapAlignment.center, spacing: 4, children: buttons);
}
