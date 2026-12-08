// Widget tests for the iPad split view (two displays side by side with a draggable divider).
//
// Written from the feature spec only. Every expected number is derived by hand from the spec
// (arithmetic in the comments); nothing here calls the layout code to compute expectations.
//
// Canvas size in these tests: W x H = 1180 x 820 (iPad Air landscape, logical px).
// Safe-area padding and the soft keyboard are 0 here, so the code paths that subtract them are
// not exercised.

import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart' show RustdeskImpl;
import 'package:flutter_hbb/mobile/pages/remote_page.dart' show ImagePaint;
import 'package:flutter_hbb/mobile/widgets/multi_display.dart'
    show splitTouchListener, SplitDivider;
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const double kW = 1180;
const double kH = 820;
const double kDpr = 2;

const kOptSplit = 'ipad-split-view';
const kOptRatio = 'ipad-split-ratio';

class _Binding extends Fake implements RustdeskImpl {
  final Map<String, String> localOptions = {};
  final List<Map<String, dynamic>> mouseMsgs = [];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      localOptions[key] ?? '';

  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    localOptions[key] = value;
  }

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {}

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;

  @override
  bool isIncomingOnly({dynamic hint}) => false;

  @override
  bool isOutgoingOnly({dynamic hint}) => false;

  @override
  Future<String?> sessionGetViewStyle(
          {required SessionID sessionId, dynamic hint}) async =>
      kRemoteViewStyleAdaptive;

  @override
  Future<void> sessionSetViewStyle(
      {required SessionID sessionId,
      required String value,
      dynamic hint}) async {}

  @override
  Future<String?> sessionGetScrollStyle(
          {required SessionID sessionId, dynamic hint}) async =>
      null;

  @override
  Future<void> sessionSetSize(
      {required SessionID sessionId,
      required int display,
      required int width,
      required int height,
      dynamic hint}) async {}

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId,
      required String msg,
      dynamic hint}) async {
    mouseMsgs.add(Map<String, dynamic>.from(json.decode(msg)));
  }

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId,
      required String msg,
      dynamic hint}) async {}

  @override
  bool sessionGetToggleOptionSync(
          {required SessionID sessionId, required String arg, dynamic hint}) =>
      false;

  @override
  Future<bool?> sessionGetToggleOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      false;

  @override
  Future<String?> sessionGetOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      '';

  @override
  Future<String?> sessionGetFlutterOption(
          {required SessionID sessionId,
          required String k,
          dynamic hint}) async =>
      null;

  @override
  Future<void> sessionSetFlutterOption(
      {required SessionID sessionId,
      required String k,
      required String v,
      dynamic hint}) async {}

  @override
  String mainGetOptionSync({required String key, dynamic hint}) => '';

  @override
  Future<String> mainGetOption({required String key, dynamic hint}) async =>
      '';

  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';

  @override
  String mainGetUserDefaultOption({required String key, dynamic hint}) => '';

  @override
  String mainGetPeerFlutterOptionSync(
          {required String id, required String k, dynamic hint}) =>
      '';

  @override
  int peerGetSessionsCount(
          {required String id, required int connType, dynamic hint}) =>
      1;

  @override
  bool mainGetUseTextureRender({dynamic hint}) => false;

  @override
  Future<int?> sessionGetEdgeScrollEdgeThickness(
          {required SessionID sessionId, dynamic hint}) async =>
      null;

  @override
  Future<int?> sessionGetTrackpadSpeed(
          {required SessionID sessionId, dynamic hint}) async =>
      null;

  @override
  Future<void> setCurSessionId(
      {required SessionID sessionId, dynamic hint}) async {}
}

final _binding = _Binding();
final _boundaryKey = GlobalKey();

// Master frames; each test puts clones into the image model, so the model may dispose them.
late ui.Image _blue1920; // 1920x1080
late ui.Image _orange1920; // 1920x1080
late ui.Image _blue2560; // 2560x1440

ui.Image _makeFrame(int w, int h, Color base, Color grid, Color accent) {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = base);
  final gp = Paint()
    ..color = grid
    ..strokeWidth = 4;
  for (var x = 0; x <= w; x += 160) {
    c.drawLine(Offset(x.toDouble(), 0), Offset(x.toDouble(), h.toDouble()), gp);
  }
  for (var y = 0; y <= h; y += 160) {
    c.drawLine(Offset(0, y.toDouble()), Offset(w.toDouble(), y.toDouble()), gp);
  }
  // Thick border so the display edges are easy to see.
  c.drawRect(
      Rect.fromLTWH(6, 6, w - 12.0, h - 12.0),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12);
  // White corner squares.
  const sq = 120.0;
  final white = Paint()..color = Colors.white;
  c.drawRect(const Rect.fromLTWH(0, 0, sq, sq), white);
  c.drawRect(Rect.fromLTWH(w - sq, 0, sq, sq), white);
  c.drawRect(Rect.fromLTWH(0, h - sq, sq, sq), white);
  c.drawRect(Rect.fromLTWH(w - sq, h - sq, sq, sq), white);
  // Centre marker.
  c.drawCircle(Offset(w / 2, h / 2), 90, Paint()..color = accent);
  c.drawCircle(Offset(w / 2, h / 2), 30, white);
  final pic = rec.endRecording();
  final img = pic.toImageSync(w, h);
  pic.dispose();
  return img;
}

Display _display(double x, double y, int w, int h) => Display()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

// Config A: index 0 = 1920x1080 at (0,0), index 1 = 1920x1080 at (-1920,0).
// The left pane must show index 1 (smaller x) even though it is listed second.
List<Display> _configA() =>
    [_display(0, 0, 1920, 1080), _display(-1920, 0, 1920, 1080)];
Map<int, ui.Image> _framesA() => {0: _orange1920, 1: _blue1920};

// Mixed: index 0 = 2560x1440 at (0,0), index 1 = 1920x1080 at (2560,200).
List<Display> _configMixed() =>
    [_display(0, 0, 2560, 1440), _display(2560, 200, 1920, 1080)];
Map<int, ui.Image> _framesMixed() => {0: _blue2560, 1: _orange1920};

void _clearFrames() {
  final m = gFFI.imageModel.displayImages;
  final imgs = m.values.toList();
  m.clear();
  for (final i in imgs) {
    if (!i.debugDisposed) i.dispose();
  }
}

void _putFrames(Map<int, ui.Image> frames) {
  _clearFrames();
  final m = gFFI.imageModel.displayImages;
  frames.forEach((k, v) => m[k] = v.clone());
  // Stands in for a decoded frame arriving.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  gFFI.imageModel.notifyListeners();
}

Widget _harness() => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<ImageModel>.value(value: gFFI.imageModel),
          ChangeNotifierProvider<CanvasModel>.value(value: gFFI.canvasModel),
          ChangeNotifierProvider<CursorModel>.value(value: gFFI.cursorModel),
          ChangeNotifierProvider<FfiModel>.value(value: gFFI.ffiModel),
        ],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: ColoredBox(
            color: const Color(0xFF202124),
            child: SizedBox.expand(
              child: Stack(children: [
                Positioned.fill(
                    child: splitTouchListener(
                        gFFI, ImagePaint(ffiModel: gFFI.ffiModel))),
                SplitDivider(ffi: gFFI),
              ]),
            ),
          ),
        ),
      ),
    );

Future<void> _prepare(WidgetTester tester,
    {List<Display>? displays,
    Map<int, ui.Image>? frames,
    bool touch = true}) async {
  tester.view.physicalSize = const Size(kW * kDpr, kH * kDpr);
  tester.view.devicePixelRatio = kDpr;
  addTearDown(tester.view.reset);

  // Drop any tree (and pointer) left from a previous test.
  await tester.pumpWidget(const SizedBox());

  final ffi = gFFI.ffiModel;
  final pi = ffi.pi;
  pi.platform = kPeerPlatformWindows;
  pi.displays
    ..clear()
    ..addAll(displays ?? _configA());
  pi.currentDisplay = kAllDisplayValue;
  _putFrames(frames ?? _framesA());
  await ffi.updateCurDisplay(gFFI.sessionId);
  if (ffi.touchMode != touch) ffi.toggleTouchMode();

  await tester.pumpWidget(_harness());
  await tester.pump();
  final split = gFFI.splitModel;
  split.setEnabled(true);
  split.setRatio(0.5);
  split.fitAll();
  await tester.pump();
  await tester.pump();
  // Clear finger / button state a failed earlier test may have left behind.
  for (final p in [1, 2, 7, 8]) {
    split.touchUp(p);
  }
  _up(const Offset(288, 410));
  _binding.mouseMsgs.clear();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// Touch mode: the first finger at [select] picks the pane, then [query] is mapped.
Offset? _touchMap(Offset query, {Offset? select}) {
  final split = gFFI.splitModel;
  split.touchDown(1, select ?? query);
  final r = gFFI.cursorModel.getRemotePosInRect(query);
  split.touchUp(1);
  return r;
}

Point? _pad(Offset p,
        {required bool isMove, required String type, int buttons = 0}) =>
    gFFI.inputModel.handlePointerDevicePos(
        kPointerEventKindMouse, p.dx, p.dy, isMove, type,
        buttons: buttons);

Point? _hover(Offset p) => _pad(p, isMove: true, type: kMouseEventTypeDefault);
Point? _down(Offset p) =>
    _pad(p, isMove: false, type: kMouseEventTypeDown, buttons: 1);
Point? _drag(Offset p) =>
    _pad(p, isMove: true, type: kMouseEventTypeDefault, buttons: 1);
Point? _up(Offset p) =>
    _pad(p, isMove: false, type: kMouseEventTypeUp, buttons: 1);

void _expectNear(Offset? actual, Offset expected,
    {double tol = 0.01, String what = ''}) {
  expect(actual, isNotNull, reason: '$what: expected $expected, got null');
  expect(actual!.dx, closeTo(expected.dx, tol),
      reason: '$what: x of $actual vs expected $expected');
  expect(actual.dy, closeTo(expected.dy, tol),
      reason: '$what: y of $actual vs expected $expected');
}

void _expectPoint(Point? actual, Offset expected, {String what = ''}) {
  expect(actual, isNotNull, reason: '$what: expected $expected, got null');
  // Rounding / clamping downstream: allow +-1 remote px.
  expect(actual!.x.toDouble(), closeTo(expected.dx, 1.0),
      reason: '$what: x of $actual vs expected $expected');
  expect(actual.y.toDouble(), closeTo(expected.dy, 1.0),
      reason: '$what: y of $actual vs expected $expected');
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump();
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundaryKey));
  int written = 0;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: kDpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('build/split_screenshots/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    written = file.lengthSync();
  });
  expect(written, greaterThan(0));
}

// ---------------------------------------------------------------------------------------------
// Hand-computed geometry, config A (two 1920x1080, left one at x=-1920), W=1180, H=820, r=0.5:
//   split x = 1180*0.5 = 590; gap = [576, 604].
//   left pane  = [0, 576]   x [0, 820]  -> pw=576, ph=820
//   right pane = [604, 1180] x [0, 820] -> pw=576, ph=820
//   s = min(576/1920, 820/1080) = min(0.3, 0.7593) = 0.3
//   display on screen = 1920*0.3 x 1080*0.3 = 576 x 324
//   top = (820-324)/2 = 248; left pane display at (0,248), right pane display at (604,248)
//   left  mapping: remote = (-1920,0) + (P - (0,248))/0.3
//   right mapping: remote = (0,0)     + (P - (604,248))/0.3
// ---------------------------------------------------------------------------------------------
const lCentre = Offset(288, 410); // (0+288, 248+162) -> (-1920+960, 540) = (-960, 540)
const rCentre = Offset(892, 410); // (604+288, 410)  -> (960, 540)
const gapPt = Offset(590, 410); // inside [576,604]
const lMargin = Offset(288, 100); // y=100 < 248: letterbox above the left display
const rMargin = Offset(892, 700); // y=700 > 248+324=572: letterbox below the right display

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    isTest = true;
    platformFFI.setBindingForTesting(_binding);
    await initGlobalFFI();
    _blue1920 = _makeFrame(1920, 1080, const Color(0xFF1565C0),
        const Color(0xFF64B5F6), const Color(0xFF0D47A1));
    _orange1920 = _makeFrame(1920, 1080, const Color(0xFFEF6C00),
        const Color(0xFFFFB74D), const Color(0xFFBF360C));
    _blue2560 = _makeFrame(2560, 1440, const Color(0xFF00838F),
        const Color(0xFF80DEEA), const Color(0xFF004D40));
  });

  setUp(() {
    isMobile = true;
    // On the Linux test host isDesktop is true; zero the desktop window chrome so the canvas is
    // the whole view (fullscreen: no tab bar, no resize padding; no border).
    stateGlobal.fullscreen.value = true;
    stateGlobal.windowBorderWidth.value = 0;
    _binding.localOptions.clear();
    _binding.mouseMsgs.clear();
  });

  testWidgets('harness: canvas is the full view and split is active',
      (tester) async {
    await _prepare(tester);
    final size = gFFI.canvasModel.getSize();
    debugPrint('canvas size $size, window '
        '${ui.window.physicalSize / ui.window.devicePixelRatio}');
    expect(size, const Size(kW, kH));
    expect(CanvasModel.leftToEdge, 0);
    expect(CanvasModel.topToEdge, 0);
    final split = gFFI.splitModel;
    expect(split.isAvailable, isTrue);
    expect(split.enabled, isTrue);
    expect(split.isActive, isTrue);
    expect(split.ratio, 0.5);
    expect(gFFI.imageModel.isMobileAllDisplays, isTrue);
    // union = [-1920, 1920] x [0, 1080]
    expect(gFFI.ffiModel.rect, const Rect.fromLTRB(-1920, 0, 1920, 1080));
    await _finish(tester);
  });

  testWidgets('fit and touch mapping, left display at x=-1920', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    // divider = the 28px gap [576,604] x [0,820]
    final d = split.dividerRect;
    expect(d, isNotNull);
    expect(d!.left, closeTo(576, 1e-6));
    expect(d.right, closeTo(604, 1e-6));
    expect(d.top, closeTo(0, 1e-6));
    expect(d.bottom, closeTo(820, 1e-6));
    expect(split.isCollapsed, isFalse);

    // Left pane shows the display at x=-1920.
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left centre');
    // (3,251): (-1920 + 3/0.3, (251-248)/0.3) = (-1910, 10)
    _expectNear(_touchMap(const Offset(3, 251)), const Offset(-1910, 10),
        what: 'left near top-left');
    // (573,569): (-1920 + 573/0.3, (569-248)/0.3) = (-1920+1910, 1070) = (-10, 1070)
    _expectNear(_touchMap(const Offset(573, 569)), const Offset(-10, 1070),
        what: 'left near bottom-right');

    // Right pane shows the display at x=0.
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre');
    // (607,251): ((607-604)/0.3, (251-248)/0.3) = (10, 10)
    _expectNear(_touchMap(const Offset(607, 251)), const Offset(10, 10),
        what: 'right near top-left');
    // (1177,569): ((1177-604)/0.3, 321/0.3) = (1910, 1070)
    _expectNear(_touchMap(const Offset(1177, 569)), const Offset(1910, 1070),
        what: 'right near bottom-right');

    // Letterbox margins and the gap map to nothing.
    expect(_touchMap(lMargin), isNull, reason: 'left margin');
    expect(_touchMap(rMargin), isNull, reason: 'right margin');
    expect(_touchMap(gapPt), isNull, reason: 'gap, finger down on the gap');
    expect(_touchMap(gapPt, select: lCentre), isNull,
        reason: 'gap, left pane picked');
    expect(_touchMap(lMargin, select: lCentre), isNull,
        reason: 'left margin, left pane picked');
    await _finish(tester);
  });

  testWidgets('touch through splitTouchListener picks the pane under the finger',
      (tester) async {
    await _prepare(tester);
    final g1 = await tester.startGesture(rCentre, pointer: 7);
    await tester.pump();
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(700, 300)),
        // ((700-604)/0.3, (300-248)/0.3) = (320, 173.333)
        const Offset(320, 173.3333),
        what: 'right pane via listener');
    await g1.up();
    await tester.pump();
    final g2 = await tester.startGesture(lCentre, pointer: 8);
    await tester.pump();
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(100, 300)),
        // (-1920 + 100/0.3, 52/0.3) = (-1586.667, 173.333)
        const Offset(-1586.6667, 173.3333),
        what: 'left pane via listener');
    await g2.up();
    await tester.pump();
    await _finish(tester);
  });

  testWidgets('mixed resolutions: mapping in the inactive pane after selecting it',
      (tester) async {
    await _prepare(tester, displays: _configMixed(), frames: _framesMixed());
    // union = [0, 4480] x [0, 1440]
    expect(gFFI.ffiModel.rect, const Rect.fromLTRB(0, 0, 4480, 1440));
    // Left pane (2560x1440 at (0,0)): s = min(576/2560, 820/1440) = min(0.225, 0.5694) = 0.225
    //   on screen 576 x 324, top = (820-324)/2 = 248 -> origin (0,248)
    // Right pane (1920x1080 at (2560,200)): s = min(576/1920, 820/1080) = 0.3
    //   on screen 576 x 324, origin (604,248)
    final split = gFFI.splitModel;
    // Make the left pane active first.
    split.touchDown(1, lCentre);
    // (288,410) -> (288/0.225, 162/0.225) = (1280, 720)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(lCentre),
        const Offset(1280, 720),
        what: 'left centre');
    split.touchUp(1);

    // Select the (inactive) right pane and map through it.
    split.selectPaneAt(rCentre);
    // (892,410) -> (2560 + 288/0.3, 200 + 162/0.3) = (3520, 740)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(rCentre),
        const Offset(3520, 740),
        what: 'right centre after selectPaneAt');
    // (700,300) -> (2560 + 96/0.3, 200 + 52/0.3) = (2880, 373.333)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(700, 300)),
        const Offset(2880, 373.3333),
        what: 'right point after selectPaneAt');

    // Same through a finger down.
    _expectNear(_touchMap(lCentre), const Offset(1280, 720),
        what: 'left centre again');
    // (100,300) -> (100/0.225, 52/0.225) = (444.444, 231.111)
    _expectNear(_touchMap(const Offset(100, 300)),
        const Offset(444.4444, 231.1111),
        what: 'left point');
    _expectNear(_touchMap(const Offset(700, 300)), const Offset(2880, 373.3333),
        what: 'right point via touchDown');
    await _finish(tester);
  });

  testWidgets('trackpad: hover, divider, margin, and press ownership',
      (tester) async {
    await _prepare(tester);
    _expectPoint(_hover(lCentre), const Offset(-960, 540), what: 'hover left');
    _expectPoint(_hover(rCentre), const Offset(960, 540), what: 'hover right');
    // (100,300) -> (-1920 + 333.33, 173.33)
    _expectPoint(_hover(const Offset(100, 300)), const Offset(-1586.67, 173.33),
        what: 'hover left point');
    // (700,300) -> (320, 173.33)
    _expectPoint(_hover(const Offset(700, 300)), const Offset(320, 173.33),
        what: 'hover right point');
    expect(_hover(gapPt), isNull, reason: 'hover on divider');
    expect(_hover(lMargin), isNull, reason: 'hover in left margin');
    expect(_hover(rMargin), isNull, reason: 'hover in right margin');

    // Press on content in the left pane, drag over the gap, release over the gap.
    _expectPoint(_down(lCentre), const Offset(-960, 540), what: 'down left');
    expect(_drag(const Offset(450, 410)), isNotNull, reason: 'drag in left');
    expect(_drag(gapPt), isNotNull, reason: 'drag over gap keeps the pane');
    expect(_up(gapPt), isNotNull, reason: 'up over gap keeps the pane');

    // Press on the divider: the down, its moves and its up are all null.
    expect(_down(gapPt), isNull, reason: 'down on divider');
    expect(_drag(lCentre), isNull, reason: 'drag of a divider press');
    expect(_up(lCentre), isNull, reason: 'up of a divider press');

    // Press in a margin: same.
    expect(_down(lMargin), isNull, reason: 'down in margin');
    expect(_drag(lCentre), isNull, reason: 'drag of a margin press');
    expect(_up(lCentre), isNull, reason: 'up of a margin press');

    // Afterwards hover works again.
    _expectPoint(_hover(rCentre), const Offset(960, 540),
        what: 'hover right after');
    await _finish(tester);
  });

  testWidgets('mouse mode: cursor crosses from the left display into the right',
      (tester) async {
    await _prepare(tester);
    // Put the cursor at the left display centre with a touch-mode tap.
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    await gFFI.cursorModel.move(lCentre.dx, lCentre.dy);
    split.touchUp(1);
    _expectNear(gFFI.cursorModel.offset, const Offset(-960, 540),
        what: 'cursor placed');
    gFFI.ffiModel.toggleTouchMode();
    expect(gFFI.ffiModel.touchMode, isFalse);

    // Left pane scale 0.3: +30 screen px -> +100 remote px.
    await gFFI.cursorModel.updatePan(const Offset(30, 0), lCentre, false);
    _expectNear(gFFI.cursorModel.offset, const Offset(-860, 540),
        what: 'pan x +30');
    await gFFI.cursorModel.updatePan(const Offset(0, 30), lCentre, false);
    _expectNear(gFFI.cursorModel.offset, const Offset(-860, 640),
        what: 'pan y +30');
    // +300 screen px -> +1000 remote px: -860 + 1000 = 140, past the left display's right edge
    // (x=0). Spec only requires x >= right display's left (0).
    await gFFI.cursorModel.updatePan(const Offset(300, 0), lCentre, false);
    final c = gFFI.cursorModel.offset;
    debugPrint('cursor after crossing: $c (140 if carried linearly)');
    expect(c.dx, greaterThanOrEqualTo(0),
        reason: 'cursor should continue into the right display, got $c');
    expect(c.dx, lessThan(1920), reason: 'got $c');
    expect(c.dy, closeTo(640, 0.01), reason: 'got $c');
    gFFI.ffiModel.toggleTouchMode();
    await _finish(tester);
  });

  testWidgets('mouse mode: cursor cannot enter a hidden pane display',
      (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    // r = 1: right pane hidden, left pane = full view [0,1180] x [0,820].
    split.setRatio(1.0);
    split.fitAll();
    await tester.pump();
    expect(split.ratio, 1.0);
    // s = min(1180/1920, 820/1080) = min(0.614583, 0.759259) = 0.614583
    // on screen 1180 x 663.75, top = (820-663.75)/2 = 78.125
    // (590,410) -> (-1920 + 590/0.614583, (410-78.125)/0.614583) = (-1920+960, 540)
    split.touchDown(1, lCentre);
    await gFFI.cursorModel.move(590, 410);
    split.touchUp(1);
    _expectNear(gFFI.cursorModel.offset, const Offset(-960, 540),
        what: 'cursor placed');
    gFFI.ffiModel.toggleTouchMode();
    // +1000 screen px -> +1627 remote px; would land at x=667 in the hidden right display.
    await gFFI.cursorModel.updatePan(const Offset(1000, 0), lCentre, false);
    final c = gFFI.cursorModel.offset;
    expect(c.dx, lessThanOrEqualTo(0),
        reason: 'cursor must stay in the left display, got $c');
    expect(c.dx, greaterThanOrEqualTo(-1920), reason: 'got $c');
    gFFI.ffiModel.toggleTouchMode();
    await _finish(tester);
  });

  testWidgets('divider: drag to ~0.7, double-tap to 0.5, drag to the left edge',
      (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    // Drag the divider by +236 px: 0.5 + 236/1180 = 0.7.
    await tester.dragFrom(gapPt, const Offset(236, 0));
    await tester.pump(const Duration(milliseconds: 500));
    final r = split.ratio;
    // A gesture recogniser may eat ~18-20 px of slop: 20/1180 = 0.017.
    expect(r, closeTo(0.7, 0.02), reason: 'ratio after drag');
    final stored = double.tryParse(_binding.localOptions[kOptRatio] ?? '');
    expect(stored, isNotNull,
        reason: 'ratio persisted, options ${_binding.localOptions}');
    expect(stored!, closeTo(r, 1e-3));

    // Right pane refitted for the actual ratio r (spec formulas):
    //   right.left = 1180 r + 14, pw = 1180 - right.left, s = min(pw/1920, 820/1080)
    //   for r = 0.7: right.left = 840, pw = 340, s = 0.177083, h = 191.25, top = 314.375
    final rl = kW * r + 14;
    final pw = kW - rl;
    final s = (pw / 1920) < (kH / 1080) ? pw / 1920 : kH / 1080;
    final top = (kH - 1080 * s) / 2;
    _expectNear(_touchMap(Offset(rl + pw / 2, 410)), const Offset(960, 540),
        what: 'right centre after drag');
    // 10% in from the display's top-left -> (192, 108)
    _expectNear(_touchMap(Offset(rl + 0.1 * pw, top + 0.1 * 1080 * s)),
        const Offset(192, 108),
        tol: 0.05, what: 'right 10% point after drag');
    // Left pane: pw = 1180 r - 14 (=812 at 0.7), s = 812/1920 = 0.422917 -> centre (406,410)
    _expectNear(_touchMap(Offset((kW * r - 14) / 2, 410)),
        const Offset(-960, 540),
        what: 'left centre after drag');

    // Double-tap the divider -> 0.5.
    final at = Offset(kW * r, 410);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 500));
    expect(split.ratio, closeTo(0.5, 1e-9), reason: 'double-tap resets');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after reset');
    _expectNear(_touchMap(const Offset(607, 251)), const Offset(10, 10),
        what: 'right corner after reset');
    final stored2 = double.tryParse(_binding.localOptions[kOptRatio] ?? '');
    expect(stored2, isNotNull);
    expect(stored2!, closeTo(0.5, 1e-3), reason: 'reset ratio persisted');

    // Drag to the left edge: 0.5 - 588/1180 = 0.0017 (<= 0.08) -> 0.
    await tester.dragFrom(gapPt, const Offset(-588, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(split.ratio, 0.0);
    expect(split.isCollapsed, isTrue);
    // Handle: 28 x 80 at the left edge, vertically centred: top = (820-80)/2 = 370.
    final h = split.dividerRect;
    expect(h, isNotNull);
    expect(h!.left, closeTo(0, 1e-6), reason: 'handle $h');
    expect(h.top, closeTo(370, 1e-6), reason: 'handle $h');
    expect(h.width, closeTo(28, 1e-6), reason: 'handle $h');
    expect(h.height, closeTo(80, 1e-6), reason: 'handle $h');
    // Right pane is the full view: s = 0.614583, display 1180 x 663.75 at (0, 78.125).
    // (590,410) -> (590/0.614583, 331.875/0.614583) = (960, 540)
    _expectNear(_touchMap(const Offset(590, 410)), const Offset(960, 540),
        what: 'right centre when collapsed');
    // (118, 144.5) -> (118/0.614583, 66.375/0.614583) = (192, 108)
    _expectNear(_touchMap(const Offset(118, 144.5)), const Offset(192, 108),
        tol: 0.05, what: 'right 10% point when collapsed');
    // Trackpad on the collapsed handle -> null.
    expect(_hover(const Offset(14, 410)), isNull, reason: 'hover on handle');
    await _finish(tester);
  });

  testWidgets('pinch zoom changes only the active pane', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    split.touchDown(2, lCentre + const Offset(40, 0));
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(2);
    split.touchUp(1);
    await tester.pump();
    // Left scale 0.3*2 = 0.6, focal (288,410) stays at (-960,540).
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left focal after zoom');
    // (348,440) -> (-960 + 60/0.6, 540 + 30/0.6) = (-860, 590); before zoom it was (-760, 640).
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-860, 590),
        what: 'left point after zoom');
    // Right pane unchanged.
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after left zoom');
    _expectNear(_touchMap(const Offset(700, 300)), const Offset(320, 173.3333),
        what: 'right point after left zoom');
    _expectNear(_touchMap(const Offset(607, 251)), const Offset(10, 10),
        what: 'right corner after left zoom');
    await _finish(tester);
  });

  testWidgets('pinch zoom-out stops at fit/1.5', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    split.touchDown(2, lCentre + const Offset(40, 0));
    gFFI.canvasModel.updateScale(0.1, lCentre);
    split.touchUp(2);
    split.touchUp(1);
    await tester.pump();
    // min = 0.3/1.5 = 0.2; focal (288,410) stays at (-960,540).
    // (308,420) -> (-960 + 20/0.2, 540 + 10/0.2) = (-860, 590)
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left focal after zoom-out');
    _expectNear(_touchMap(const Offset(308, 420)), const Offset(-860, 590),
        what: 'left point at min scale');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre unchanged');
    await _finish(tester);
  });

  testWidgets('mouse mode: a second finger picks the pane under the first',
      (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    await gFFI.cursorModel.move(lCentre.dx, lCentre.dy);
    split.touchUp(1);
    gFFI.ffiModel.toggleTouchMode(); // mouse mode, cursor in the left display
    // Pinch with the first finger on the right pane.
    split.touchDown(1, rCentre);
    split.touchDown(2, rCentre + const Offset(40, 0));
    gFFI.canvasModel.updateScale(2.0, rCentre);
    split.touchUp(2);
    split.touchUp(1);
    gFFI.ffiModel.toggleTouchMode();
    await tester.pump();
    // Right zoomed x2 (s 0.6) about (892,410) -> (960,540):
    // (952,440) -> (960 + 60/0.6, 540 + 30/0.6) = (1060, 590)
    _expectNear(_touchMap(const Offset(952, 440)), const Offset(1060, 590),
        what: 'right point after pinch');
    // Left unchanged: (348,440) -> (-960 + 60/0.3, 540 + 30/0.3) = (-760, 640)
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-760, 640),
        what: 'left point unchanged');
    await _finish(tester);
  });

  testWidgets('one canvas: union fitted in the full view; back to split refits',
      (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    // Zoom the left pane first so the refit on return is visible.
    split.touchDown(1, lCentre);
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(1);
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-860, 590),
        what: 'left zoomed');

    split.setEnabled(false);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isFalse);
    // union 3840 x 1080: s = min(1180/3840, 820/1080) = min(0.307292, 0.759259) = 0.307292
    // on screen 1180 x 331.875, origin ((1180-1180)/2, (820-331.875)/2) = (0, 244.0625)
    // (295,410)  -> (-1920 + 295/0.307292, 165.9375/0.307292) = (-1920+960, 540) = (-960, 540)
    // (885,410)  -> (-1920 + 2880, 540) = (960, 540)
    // (30.729167, 274.791667) -> (-1920 + 100, 100) = (-1820, 100)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(295, 410)),
        const Offset(-960, 540),
        what: 'one canvas left centre');
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(885, 410)),
        const Offset(960, 540),
        what: 'one canvas right centre');
    _expectNear(
        gFFI.cursorModel
            .getRemotePosInRect(const Offset(30.729167, 274.791667)),
        const Offset(-1820, 100),
        tol: 0.05,
        what: 'one canvas near top-left');

    split.setEnabled(true);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isTrue);
    // Refitted: (348,440) -> (-960 + 60/0.3, 540 + 30/0.3) = (-760, 640)
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'split again left centre');
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-760, 640),
        what: 'split again left point (refit)');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'split again right centre');
    await _finish(tester);
  });

  testWidgets('all -> single -> all refits after a zoom', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(1);
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-860, 590),
        what: 'left zoomed');

    // Leave all-displays.
    final ffi = gFFI.ffiModel;
    ffi.pi.currentDisplay = 0;
    _clearFrames();
    await ffi.updateCurDisplay(gFFI.sessionId);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isFalse);

    // Back to all displays with frames.
    ffi.pi.currentDisplay = kAllDisplayValue;
    _putFrames(_framesA());
    await ffi.updateCurDisplay(gFFI.sessionId);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isTrue);
    // Refitted: (348,440) -> (-760, 640) as at fit.
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left centre after return');
    _expectNear(_touchMap(const Offset(348, 440)), const Offset(-760, 640),
        what: 'left point after return (refit)');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after return');
    _expectNear(_touchMap(const Offset(607, 251)), const Offset(10, 10),
        what: 'right corner after return');
    await _finish(tester);
  });

  // ------------------------------- screenshots ----------------------------------------------

  testWidgets('screenshot 01_split_50', (tester) async {
    await _prepare(tester);
    await _shot(tester, '01_split_50');
    await _finish(tester);
  });

  testWidgets('screenshot 02_divider_70', (tester) async {
    await _prepare(tester);
    await tester.dragFrom(gapPt, const Offset(236, 0));
    await tester.pump(const Duration(milliseconds: 500));
    await _shot(tester, '02_divider_70');
    await _finish(tester);
  });

  testWidgets('screenshot 03_left_zoomed', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(1);
    await _shot(tester, '03_left_zoomed');
    await _finish(tester);
  });

  testWidgets('screenshot 04_collapsed_left_only', (tester) async {
    await _prepare(tester);
    // 0.5 + 588/1180 = 0.998 (>= 0.92) -> 1: only the left display shows.
    await tester.dragFrom(gapPt, const Offset(588, 0));
    await tester.pump(const Duration(milliseconds: 500));
    await _shot(tester, '04_collapsed_left_only');
    await _finish(tester);
  });

  testWidgets('screenshot 05_one_canvas', (tester) async {
    await _prepare(tester);
    gFFI.splitModel.setEnabled(false);
    await tester.pump();
    await _shot(tester, '05_one_canvas');
    gFFI.splitModel.setEnabled(true);
    await _finish(tester);
  });

  testWidgets('screenshot 06_mixed_resolutions', (tester) async {
    await _prepare(tester, displays: _configMixed(), frames: _framesMixed());
    await _shot(tester, '06_mixed_resolutions');
    await _finish(tester);
  });
}
