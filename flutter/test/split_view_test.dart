// Widget tests for the iPad split view (two displays side by side with a draggable divider).
//
// Written from the feature spec only. Every expected number is derived by hand from the spec
// (arithmetic in the comments); nothing here calls the layout code to compute expectations.
//
// Canvas size in these tests: W x H = 800 x 600. CanvasModel.getSize() reads the engine window
// (ui.window), which flutter test fixes at 800x600 logical; tester.view cannot change it, so the
// view is sized to match. The intended iPad Air size (1180x820) cannot be used without a lib
// change. Safe-area padding and the soft keyboard are 0 here, so the code paths that subtract
// them are not exercised.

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

const double kW = 800;
const double kH = 600;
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
  _up(lCentre);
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

const kBlue = Color(0xFF1565C0); // base of _blue1920
const kOrange = Color(0xFFEF6C00); // base of _orange1920
const kTeal = Color(0xFF00838F); // base of _blue2560

/// Saves the harness as a PNG, then checks that each probe point (logical px) shows the
/// expected frame base colour. Probes sit at remote offsets clear of grid lines, borders,
/// corner squares and the centre marker.
Future<void> _shot(WidgetTester tester, String name,
    {Map<Offset, Color> probes = const {}}) async {
  await tester.pump();
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundaryKey));
  int written = 0;
  final got = <Offset, Color>{};
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: kDpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = image.width;
    image.dispose();
    final file = File('build/split_screenshots/$name.png');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    written = file.lengthSync();
    for (final p in probes.keys) {
      final i = ((p.dy * kDpr).round() * w + (p.dx * kDpr).round()) * 4;
      got[p] = Color.fromARGB(raw!.getUint8(i + 3), raw.getUint8(i),
          raw.getUint8(i + 1), raw.getUint8(i + 2));
    }
  });
  expect(written, greaterThan(0));
  probes.forEach((p, want) {
    final c = got[p]!;
    final ok = (c.red - want.red).abs() <= 24 &&
        (c.green - want.green).abs() <= 24 &&
        (c.blue - want.blue).abs() <= 24;
    expect(ok, isTrue,
        reason: '$name: pixel at $p is $c, expected about $want');
  });
}

// ---------------------------------------------------------------------------------------------
// Hand-computed geometry, config A (two 1920x1080, left one at x=-1920), W=800, H=600, r=0.5:
//   split x = 800*0.5 = 400; gap = [386, 414].
//   left pane  = [0, 386]   x [0, 600] -> pw=386, ph=600
//   right pane = [414, 800] x [0, 600] -> pw=386, ph=600
//   s = min(386/1920, 600/1080) = min(0.2010417, 0.5555556) = 386/1920
//   display on screen = 386 x 1080*386/1920 = 386 x 217.125
//   top = (600-217.125)/2 = 191.4375; left display at (0,191.4375), right display at (414,191.4375)
//   left  mapping: remote = (-1920,0) + (P - (0,191.4375))/s
//   right mapping: remote = (0,0)     + (P - (414,191.4375))/s
// So a remote offset (dx,dy) inside a display sits at screen origin + (dx*s, dy*s).
// ---------------------------------------------------------------------------------------------
const kS = 386 / 1920; // fit scale of each pane at r = 0.5
const kTop = 191.4375; // (600 - 1080*kS) / 2
Offset _lAt(double dx, double dy) => Offset(dx * kS, kTop + dy * kS);
Offset _rAt(double dx, double dy) => Offset(414 + dx * kS, kTop + dy * kS);

const lCentre = Offset(193, 300); // _lAt(960,540) = (193, 191.4375+108.5625) -> (-960, 540)
const rCentre = Offset(607, 300); // _rAt(960,540) = (414+193, 300)        -> (960, 540)
const gapPt = Offset(400, 300); // inside [386,414]
const lMargin = Offset(193, 100); // y=100 < 191.4375: letterbox above the left display
const rMargin = Offset(607, 500); // y=500 > 191.4375+217.125=408.5625: below the right display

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
    // CanvasModel.getSize() reads the engine window (800x600 under flutter test), not
    // tester.view, so the view is sized to match it.
    expect(size, const Size(kW, kH));
    expect(size, tester.view.physicalSize / tester.view.devicePixelRatio);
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
    // divider = the 28px gap [386,414] x [0,600]
    final d = split.dividerRect;
    expect(d, isNotNull);
    expect(d!.left, closeTo(386, 1e-6), reason: 'divider $d');
    expect(d.right, closeTo(414, 1e-6), reason: 'divider $d');
    expect(d.top, closeTo(0, 1e-6), reason: 'divider $d');
    expect(d.bottom, closeTo(600, 1e-6), reason: 'divider $d');
    expect(split.isCollapsed, isFalse);

    // Left pane shows the display at x=-1920 (index 1).
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left centre');
    // _lAt(10,10) -> (-1920+10, 10)
    _expectNear(_touchMap(_lAt(10, 10)), const Offset(-1910, 10),
        what: 'left near top-left');
    // _lAt(1910,1070) -> (-1920+1910, 1070) = (-10, 1070)
    _expectNear(_touchMap(_lAt(1910, 1070)), const Offset(-10, 1070),
        what: 'left near bottom-right');

    // Right pane shows the display at x=0 (index 0).
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre');
    _expectNear(_touchMap(_rAt(10, 10)), const Offset(10, 10),
        what: 'right near top-left');
    _expectNear(_touchMap(_rAt(1910, 1070)), const Offset(1910, 1070),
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
    _expectNear(gFFI.cursorModel.getRemotePosInRect(_rAt(320, 180)),
        const Offset(320, 180),
        what: 'right pane via listener');
    await g1.up();
    await tester.pump();
    final g2 = await tester.startGesture(lCentre, pointer: 8);
    await tester.pump();
    // _lAt(320,180) -> (-1920+320, 180)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(_lAt(320, 180)),
        const Offset(-1600, 180),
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
    // Left pane (2560x1440 at (0,0)): s0 = min(386/2560, 600/1440) = min(0.150781, 0.416667)
    //   = 0.15078125; on screen 386 x 217.125, top = 191.4375 -> origin (0, 191.4375)
    // Right pane (1920x1080 at (2560,200)): s1 = 386/1920 = kS; origin (414, 191.4375)
    const s0 = 386 / 2560;
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    // (193,300) -> (193/s0, 108.5625/s0) = (1280, 720)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(lCentre),
        const Offset(1280, 720),
        what: 'left centre');
    split.touchUp(1);

    // Select the (inactive) right pane and map through it.
    split.selectPaneAt(rCentre);
    // (607,300) -> (2560 + 193/kS, 200 + 108.5625/kS) = (2560+960, 200+540) = (3520, 740)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(rCentre),
        const Offset(3520, 740),
        what: 'right centre after selectPaneAt');
    // _rAt(320,180) -> (2560+320, 200+180) = (2880, 380)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(_rAt(320, 180)),
        const Offset(2880, 380),
        what: 'right point after selectPaneAt');

    // Same through a finger down.
    _expectNear(_touchMap(lCentre), const Offset(1280, 720),
        what: 'left centre again');
    // (400*s0, 191.4375 + 240*s0) -> (400, 240)
    _expectNear(_touchMap(const Offset(400 * s0, kTop + 240 * s0)),
        const Offset(400, 240),
        what: 'left point');
    _expectNear(_touchMap(_rAt(320, 180)), const Offset(2880, 380),
        what: 'right point via touchDown');
    await _finish(tester);
  });

  testWidgets('trackpad: hover, divider, margin, and press ownership',
      (tester) async {
    await _prepare(tester);
    _expectPoint(_hover(lCentre), const Offset(-960, 540), what: 'hover left');
    _expectPoint(_hover(rCentre), const Offset(960, 540), what: 'hover right');
    _expectPoint(_hover(_lAt(320, 180)), const Offset(-1600, 180),
        what: 'hover left point');
    _expectPoint(_hover(_rAt(320, 180)), const Offset(320, 180),
        what: 'hover right point');
    expect(_hover(gapPt), isNull, reason: 'hover on divider');
    expect(_hover(lMargin), isNull, reason: 'hover in left margin');
    expect(_hover(rMargin), isNull, reason: 'hover in right margin');

    // Press on content in the left pane, drag over the gap, release over the gap.
    _expectPoint(_down(lCentre), const Offset(-960, 540), what: 'down left');
    expect(_drag(const Offset(300, 300)), isNotNull, reason: 'drag in left');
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

    // Left pane scale kS: +100*kS screen px -> +100 remote px.
    await gFFI.cursorModel.updatePan(const Offset(100 * kS, 0), lCentre, false);
    _expectNear(gFFI.cursorModel.offset, const Offset(-860, 540),
        what: 'pan x +100 remote');
    await gFFI.cursorModel.updatePan(const Offset(0, 100 * kS), lCentre, false);
    _expectNear(gFFI.cursorModel.offset, const Offset(-860, 640),
        what: 'pan y +100 remote');
    // +1000*kS screen px -> +1000 remote px: -860 + 1000 = 140, past the left display's right
    // edge (x=0). The spec only requires x >= the right display's left (0).
    await gFFI.cursorModel
        .updatePan(const Offset(1000 * kS, 0), lCentre, false);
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
    // r = 1: right pane hidden, left pane = full view [0,800] x [0,600].
    split.setRatio(1.0);
    split.fitAll();
    await tester.pump();
    expect(split.ratio, 1.0);
    // s = min(800/1920, 600/1080) = min(0.416667, 0.555556) = 0.416667
    // on screen 800 x 450, top = (600-450)/2 = 75
    // (400,300) -> (-1920 + 400/0.416667, (300-75)/0.416667) = (-1920+960, 540) = (-960, 540)
    split.touchDown(1, const Offset(400, 300));
    await gFFI.cursorModel.move(400, 300);
    split.touchUp(1);
    _expectNear(gFFI.cursorModel.offset, const Offset(-960, 540),
        what: 'cursor placed');
    gFFI.ffiModel.toggleTouchMode();
    // A pan inside the display moves the cursor: +100*800/1920 screen px -> +100 remote px.
    await gFFI.cursorModel
        .updatePan(const Offset(100 * 800 / 1920, 0), lCentre, false);
    _expectNear(gFFI.cursorModel.offset, const Offset(-860, 540),
        what: 'pan inside the left display at r=1');
    // +700 screen px -> +1680 remote px: -860 + 1680 = 820, in the hidden right display.
    await gFFI.cursorModel.updatePan(const Offset(700, 0), lCentre, false);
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
    // Drag the divider: first 40 px clear any touch slop, then +120 px must add exactly
    // 120/800 = 0.15 to the ratio. Total finger travel 160 px: 0.5 + 160/800 = 0.7.
    final g = await tester.startGesture(gapPt, pointer: 11);
    await tester.pump();
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    final r1 = split.ratio;
    await g.moveBy(const Offset(120, 0));
    await tester.pump();
    final r2 = split.ratio;
    await g.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(r2 - r1, closeTo(120 / 800, 1e-6),
        reason: 'ratio change for a 120 px drag ($r1 -> $r2)');
    final r = split.ratio;
    expect(r, closeTo(r2, 1e-9), reason: 'ratio after release');
    // About 0.7: slop may eat up to ~36 px (0.045).
    expect(r, closeTo(0.7, 0.05), reason: 'ratio after drag');
    final stored = double.tryParse(_binding.localOptions[kOptRatio] ?? '');
    expect(stored, isNotNull,
        reason: 'ratio persisted, options ${_binding.localOptions}');
    expect(stored!, closeTo(r, 1e-3));

    // Right pane refitted for the actual ratio r (spec formulas):
    //   right.left = 800 r + 14, pw = 800 - right.left, s = min(pw/1920, 600/1080)
    //   for r = 0.7: right.left = 574, pw = 226, s = 0.117708, h = 127.125, top = 236.4375
    final rl = kW * r + 14;
    final pw = kW - rl;
    final s = (pw / 1920) < (kH / 1080) ? pw / 1920 : kH / 1080;
    final top = (kH - 1080 * s) / 2;
    _expectNear(_touchMap(Offset(rl + pw / 2, kH / 2)), const Offset(960, 540),
        what: 'right centre after drag');
    // 10% in from the display's top-left -> (192, 108)
    _expectNear(_touchMap(Offset(rl + 0.1 * pw, top + 0.1 * 1080 * s)),
        const Offset(192, 108),
        tol: 0.05, what: 'right 10% point after drag');
    // Left pane: pw = 800 r - 14 (=546 at 0.7), s = 546/1920 -> centre ((800 r - 14)/2, 300)
    _expectNear(_touchMap(Offset((kW * r - 14) / 2, kH / 2)),
        const Offset(-960, 540),
        what: 'left centre after drag');

    // Double-tap the divider -> 0.5.
    final at = Offset(kW * r, kH / 2);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 500));
    expect(split.ratio, closeTo(0.5, 1e-9), reason: 'double-tap resets');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after reset');
    _expectNear(_touchMap(_rAt(10, 10)), const Offset(10, 10),
        what: 'right corner after reset');
    final stored2 = double.tryParse(_binding.localOptions[kOptRatio] ?? '');
    expect(stored2, isNotNull);
    expect(stored2!, closeTo(0.5, 1e-3), reason: 'reset ratio persisted');

    // Drag to the left edge: 0.5 - 398/800 = 0.0025 (<= 0.08) -> 0.
    await tester.dragFrom(gapPt, const Offset(-398, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(split.ratio, 0.0);
    expect(split.isCollapsed, isTrue);
    // Handle: 28 x 80 at the left edge, vertically centred: top = (600-80)/2 = 260.
    final h = split.dividerRect;
    expect(h, isNotNull);
    expect(h!.left, closeTo(0, 1e-6), reason: 'handle $h');
    expect(h.top, closeTo(260, 1e-6), reason: 'handle $h');
    expect(h.width, closeTo(28, 1e-6), reason: 'handle $h');
    expect(h.height, closeTo(80, 1e-6), reason: 'handle $h');
    // Right pane is the full view: s = 800/1920 = 0.416667, display 800 x 450 at (0, 75).
    // (400,300) -> (400/0.416667, 225/0.416667) = (960, 540)
    _expectNear(_touchMap(const Offset(400, 300)), const Offset(960, 540),
        what: 'right centre when collapsed');
    // (80, 120) -> (80/0.416667, 45/0.416667) = (192, 108)
    _expectNear(_touchMap(const Offset(80, 120)), const Offset(192, 108),
        tol: 0.05, what: 'right 10% point when collapsed');
    // Trackpad on the collapsed handle -> null.
    expect(_hover(const Offset(14, 300)), isNull, reason: 'hover on handle');
    await _finish(tester);
  });

  // Zoomed point: focal lCentre -> (-960,540); offset (100, 50) remote at scale 2*kS.
  const zoomPt = Offset(193 + 100 * 2 * kS, 300 + 50 * 2 * kS);
  // At fit (scale kS) the same screen point is 200 x 100 remote away: (-760, 640).

  testWidgets('pinch zoom changes only the active pane', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    split.touchDown(2, lCentre + const Offset(40, 0));
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(2);
    split.touchUp(1);
    await tester.pump();
    // Left scale 2*kS, focal (193,300) stays at (-960,540).
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left focal after zoom');
    // zoomPt -> (-960 + 100, 540 + 50) = (-860, 590); before zoom it was (-760, 640).
    _expectNear(_touchMap(zoomPt), const Offset(-860, 590),
        what: 'left point after zoom');
    // Right pane unchanged.
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after left zoom');
    _expectNear(_touchMap(_rAt(320, 180)), const Offset(320, 180),
        what: 'right point after left zoom');
    _expectNear(_touchMap(_rAt(10, 10)), const Offset(10, 10),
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
    // min = kS/1.5; focal (193,300) stays at (-960,540).
    // (193 + 100*kS/1.5, 300 + 50*kS/1.5) -> (-960 + 100, 540 + 50) = (-860, 590)
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left focal after zoom-out');
    _expectNear(
        _touchMap(const Offset(193 + 100 * kS / 1.5, 300 + 50 * kS / 1.5)),
        const Offset(-860, 590),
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
    // Right zoomed x2 about (607,300) -> (960,540):
    // (607 + 100*2kS, 300 + 50*2kS) -> (1060, 590)
    _expectNear(
        _touchMap(const Offset(607 + 100 * 2 * kS, 300 + 50 * 2 * kS)),
        const Offset(1060, 590),
        what: 'right point after pinch');
    // Left unchanged: zoomPt at fit -> (-760, 640)
    _expectNear(_touchMap(zoomPt), const Offset(-760, 640),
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
    _expectNear(_touchMap(zoomPt), const Offset(-860, 590),
        what: 'left zoomed');

    split.setEnabled(false);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isFalse);
    // union 3840 x 1080: s = min(800/3840, 600/1080) = min(0.208333, 0.555556) = 0.208333
    // on screen 800 x 225, origin ((800-800)/2, (600-225)/2) = (0, 187.5)
    // (200,300) -> (-1920 + 200/0.208333, 112.5/0.208333) = (-1920+960, 540) = (-960, 540)
    // (600,300) -> (-1920 + 2880, 540) = (960, 540)
    // (20.833333, 208.333333) -> (-1920 + 100, 100) = (-1820, 100)
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(200, 300)),
        const Offset(-960, 540),
        what: 'one canvas left centre');
    _expectNear(gFFI.cursorModel.getRemotePosInRect(const Offset(600, 300)),
        const Offset(960, 540),
        what: 'one canvas right centre');
    _expectNear(
        gFFI.cursorModel.getRemotePosInRect(
            const Offset(100 * 800 / 3840, 187.5 + 100 * 800 / 3840)),
        const Offset(-1820, 100),
        tol: 0.05,
        what: 'one canvas near top-left');

    split.setEnabled(true);
    await tester.pump();
    await tester.pump();
    expect(split.isActive, isTrue);
    // Refitted: zoomPt -> (-760, 640)
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'split again left centre');
    _expectNear(_touchMap(zoomPt), const Offset(-760, 640),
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
    _expectNear(_touchMap(zoomPt), const Offset(-860, 590),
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
    // Refitted: zoomPt -> (-760, 640) as at fit.
    _expectNear(_touchMap(lCentre), const Offset(-960, 540),
        what: 'left centre after return');
    _expectNear(_touchMap(zoomPt), const Offset(-760, 640),
        what: 'left point after return (refit)');
    _expectNear(_touchMap(rCentre), const Offset(960, 540),
        what: 'right centre after return');
    _expectNear(_touchMap(_rAt(10, 10)), const Offset(10, 10),
        what: 'right corner after return');
    await _finish(tester);
  });

  // ------------------------------- screenshots ----------------------------------------------

  testWidgets('screenshot 01_split_50', (tester) async {
    await _prepare(tester);
    // Remote offset (400,240): left (blue) _lAt = (80.42, 239.69); right (orange) _rAt = (494.42, 239.69)
    await _shot(tester, '01_split_50', probes: {
      _lAt(400, 240): kBlue,
      _rAt(400, 240): kOrange,
    });
    await _finish(tester);
  });

  testWidgets('screenshot 02_divider_70', (tester) async {
    await _prepare(tester);
    gFFI.splitModel.setRatio(0.7);
    gFFI.splitModel.fitAll();
    await tester.pump();
    // r=0.7: left pane pw=546, s=546/1920=0.284375, h=307.125, top=146.4375
    //   (400,240) -> (113.75, 146.4375+68.25) = (113.75, 214.6875)
    // right pane left=574, pw=226, s=226/1920=0.117708, h=127.125, top=236.4375
    //   (400,240) -> (574+47.0833, 236.4375+28.25) = (621.0833, 264.6875)
    await _shot(tester, '02_divider_70', probes: {
      const Offset(113.75, 214.6875): kBlue,
      const Offset(621.0833, 264.6875): kOrange,
    });
    await _finish(tester);
  });

  testWidgets('screenshot 03_left_zoomed', (tester) async {
    await _prepare(tester);
    final split = gFFI.splitModel;
    split.touchDown(1, lCentre);
    gFFI.canvasModel.updateScale(2.0, lCentre);
    split.touchUp(1);
    // Left at 2*kS about (193,300) = remote offset (960,540): offset (880,400) ->
    //   (193 - 80*2kS, 300 - 140*2kS) = (160.83, 243.71). Right unchanged: _rAt(400,240).
    await _shot(tester, '03_left_zoomed', probes: {
      const Offset(193 - 80 * 2 * kS, 300 - 140 * 2 * kS): kBlue,
      _rAt(400, 240): kOrange,
    });
    await _finish(tester);
  });

  testWidgets('screenshot 04_collapsed_left_only', (tester) async {
    await _prepare(tester);
    // 0.5 + 398/800 = 0.9975 (>= 0.92) -> 1: only the left display shows.
    await tester.dragFrom(gapPt, const Offset(398, 0));
    await tester.pump(const Duration(milliseconds: 500));
    // r=1: left full view, s=800/1920, top=75: (400,240) -> (166.67, 175)
    await _shot(tester, '04_collapsed_left_only', probes: {
      const Offset(400 * 800 / 1920, 75 + 240 * 800 / 1920): kBlue,
    });
    await _finish(tester);
  });

  testWidgets('screenshot 05_one_canvas', (tester) async {
    await _prepare(tester);
    gFFI.splitModel.setEnabled(false);
    await tester.pump();
    // Union s=800/3840, origin (0,187.5): left display offset (400,240) -> (83.33, 237.5);
    // right display (union x 1920+400) -> (483.33, 237.5)
    await _shot(tester, '05_one_canvas', probes: {
      const Offset(400 * 800 / 3840, 187.5 + 240 * 800 / 3840): kBlue,
      const Offset(2320 * 800 / 3840, 187.5 + 240 * 800 / 3840): kOrange,
    });
    gFFI.splitModel.setEnabled(true);
    await _finish(tester);
  });

  testWidgets('screenshot 06_mixed_resolutions', (tester) async {
    await _prepare(tester, displays: _configMixed(), frames: _framesMixed());
    // Left 2560x1440 (teal) s0=386/2560, origin (0,191.4375): (400,240) -> (60.31, 227.63)
    // Right 1920x1080 (orange) kS, origin (414,191.4375): _rAt(400,240)
    await _shot(tester, '06_mixed_resolutions', probes: {
      const Offset(400 * 386 / 2560, kTop + 240 * 386 / 2560): kTeal,
      _rAt(400, 240): kOrange,
    });
    await _finish(tester);
  });
}
