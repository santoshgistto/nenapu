import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'colors.dart';

/// What Napi is doing. Each has its moment in the app.
enum NapiPose {
  /// Waving: signing in, setting up, an empty library.
  welcome,

  /// Looking through a glass: searching.
  search,

  /// Hugging a photo: favorites.
  favorite,

  /// Peeling back the night from a sunset: older photos.
  flashback,

  /// Balancing three dots: something is on its way.
  loading,

  /// Jumping with a check mark: something is done and safe.
  saved,
}

/// One movement from the character sheet, in the coordinates of the
/// drawing.
class _Move {
  const _Move(
    this.ms,
    this.keys, {
    this.times = 1,
    this.delayMs = 0,
    this.around = Offset.zero,
  });

  /// How long one round takes.
  final int ms;

  /// The rounds, or null for no end.
  final int? times;
  final int delayMs;

  /// What it turns and grows around.
  final Offset around;

  /// When in a round (0 to 1), and how far from rest.
  final List<(double, _Pose)> keys;

  _Pose at(Duration elapsed) {
    final passed = elapsed.inMicroseconds / 1000 - delayMs;
    final rounds = times;
    if (passed <= 0 || (rounds != null && passed >= ms * rounds)) {
      return const _Pose();
    }
    final now = passed % ms / ms;
    var (from, before) = (0.0, const _Pose());
    for (final (point, pose) in [...keys, (1.0, const _Pose())]) {
      if (now < point) {
        final part = Curves.easeInOut.transform((now - from) / (point - from));
        return before.towards(pose, part);
      }
      (from, before) = (point, pose);
    }
    return before;
  }
}

class _Pose {
  const _Pose({this.x = 0, this.y = 0, this.degrees = 0, this.scale = 1});

  final double x;
  final double y;
  final double degrees;
  final double scale;

  _Pose towards(_Pose other, double part) => _Pose(
    x: ui.lerpDouble(x, other.x, part)!,
    y: ui.lerpDouble(y, other.y, part)!,
    degrees: ui.lerpDouble(degrees, other.degrees, part)!,
    scale: ui.lerpDouble(scale, other.scale, part)!,
  );

  Matrix4 matrix(Offset around) => Matrix4.identity()
    ..translateByDouble(around.dx + x, around.dy + y, 0, 1)
    ..rotateZ(degrees * math.pi / 180)
    ..scaleByDouble(scale, scale, 1, 1)
    ..translateByDouble(-around.dx, -around.dy, 0, 1);
}

/// A layer of the drawing: `assets/napi/<pose>_<index>.svg`.
class _Layer {
  const _Layer([this.moves = const [], this.lean]) : outlined = true;

  /// A dot, bright enough by itself on any background.
  const _Layer.dot(this.moves) : lean = null, outlined = false;

  final bool outlined;

  /// Outermost first.
  final List<_Move> moves;

  /// How the group around a moving layer is turned: by what, around what.
  final (double, Offset)? lean;
}

const _wave = _Move(2900, [
  (0.12, _Pose(degrees: 22)),
  (0.24, _Pose(degrees: -8)),
  (0.36, _Pose(degrees: 22)),
  (0.48, _Pose(degrees: -8)),
  (0.60, _Pose(degrees: 22)),
  (0.72, _Pose(degrees: -8)),
], around: Offset(96, 121));
const _swing = _Move(
  1400,
  [(0.5, _Pose(degrees: 14))],
  times: 2,
  around: Offset(121, 178),
);
const _scan = _Move(2400, [
  (0.3, _Pose(x: -6, y: 3)),
  (0.7, _Pose(x: 6, y: -4)),
], times: 2);
const _hug = _Move(
  2000,
  [(0.45, _Pose(y: -6, degrees: 3)), (0.60, _Pose(y: -6, degrees: 3))],
  times: 2,
  around: Offset(156, 156),
);
const _peel = _Move(
  2300,
  [(0.45, _Pose(degrees: 7)), (0.65, _Pose(degrees: 7))],
  times: 2,
  around: Offset(14, 187),
);
const _bounce = [(0.28, _Pose(y: -18)), (0.55, _Pose())];
const _jump = _Move(1550, [
  (0.12, _Pose(y: 7)),
  (0.37, _Pose(y: -12)),
  (0.65, _Pose()),
], times: 2);
const _pop = _Move(
  1550,
  [(0.37, _Pose(scale: 1.15))],
  times: 2,
  around: Offset(252, 48),
);

/// As cut by tool/split_napi.py, bottom layer first.
const _layers = <NapiPose, List<_Layer>>{
  NapiPose.welcome: [
    _Layer([_wave]),
    _Layer(),
    _Layer([_swing]),
    _Layer(),
  ],
  NapiPose.search: [
    _Layer(),
    _Layer([_scan], (6, Offset(143, 168))),
  ],
  NapiPose.favorite: [
    _Layer(),
    _Layer([_hug], (-10, Offset(146, 153))),
    _Layer(),
  ],
  NapiPose.flashback: [
    _Layer(),
    _Layer([_peel], (-7, Offset(90, 176))),
    _Layer(),
  ],
  NapiPose.loading: [
    _Layer(),
    _Layer.dot([_Move(1250, _bounce, times: null)]),
    _Layer.dot([_Move(1250, _bounce, times: null, delayMs: 140)]),
    _Layer.dot([_Move(1250, _bounce, times: null, delayMs: 280)]),
  ],
  NapiPose.saved: [
    _Layer(),
    _Layer([_jump]),
    _Layer([_jump, _pop]),
    _Layer([_jump]),
  ],
};

/// Where a layer of [pose] is, [elapsed] into its movement.
@visibleForTesting
Matrix4 napiMovement(NapiPose pose, int layer, Duration elapsed) {
  final _Layer(:moves, :lean) = _layers[pose]![layer];
  final matrix = lean == null
      ? Matrix4.identity()
      : _Pose(degrees: lean.$1).matrix(lean.$2);
  for (final move in moves) {
    matrix.multiply(move.at(elapsed).matrix(move.around));
  }
  return matrix;
}

/// Drawings already read, kept because there are few and they are small.
final _drawings = <NapiPose, List<ui.Picture>>{};

/// Reads the drawing of [pose].
@visibleForTesting
Future<List<ui.Picture>> loadNapi(NapiPose pose) async => _drawings[pose] ??= [
  for (final info in await Future.wait([
    for (var i = 0; i < _layers[pose]!.length; i++)
      vg.loadPicture(
        SvgAssetLoader(
          'assets/napi/${pose.name}_$i.svg',
          packageName: 'nenapu_ui',
        ),
        null,
      ),
  ]))
    info.picture,
];

/// Napi, the Nenapu character. Moves for a moment when it appears, and
/// not at all when the device asks for less motion. Decoration only: say
/// what it means next to it.
class Napi extends StatefulWidget {
  const Napi(this.pose, {super.key, this.width = 220});

  final NapiPose pose;
  final double width;

  @override
  State<Napi> createState() => _NapiState();
}

class _NapiState extends State<Napi> with SingleTickerProviderStateMixin {
  late final _movement = AnimationController.unbounded(vsync: this);
  List<ui.Picture>? _drawing;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _move();
  }

  @override
  void didUpdateWidget(Napi old) {
    super.didUpdateWidget(old);
    if (old.pose == widget.pose) return;
    unawaited(_load());
    _movement.value = 0;
    _move();
  }

  Future<void> _load() async {
    final pose = widget.pose;
    _drawing = _drawings[pose];
    if (_drawing != null) return;
    final drawing = await loadNapi(pose);
    if (mounted && pose == widget.pose) setState(() => _drawing = drawing);
  }

  /// The controller counts milliseconds.
  void _move() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _movement
        ..stop()
        ..value = 0;
      return;
    }
    if (_movement.isAnimating || _movement.value > 0) return;
    var end = 0;
    for (final layer in _layers[widget.pose]!) {
      for (final move in layer.moves) {
        final times = move.times;
        if (times == null) {
          _movement.animateWith(_Clock());
          return;
        }
        end = math.max(end, move.delayMs + move.ms * times);
      }
    }
    _movement.animateTo(end.toDouble(), duration: Duration(milliseconds: end));
  }

  @override
  void dispose() {
    _movement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawing = _drawing;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        child: AspectRatio(
          aspectRatio: _NapiPainter.size.aspectRatio,
          child: drawing == null
              ? null
              : RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('napi drawing'),
                    painter: _NapiPainter(
                      pose: widget.pose,
                      drawing: drawing,
                      movement: _movement,
                      // Its arms and legs are too dark for the dark theme.
                      outline: Theme.of(context).brightness == Brightness.dark
                          ? napiOutline
                          : null,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Milliseconds since it started, without end.
class _Clock extends Simulation {
  @override
  double x(double time) => time * 1000;

  @override
  double dx(double time) => 1000;

  @override
  bool isDone(double time) => false;
}

class _NapiPainter extends CustomPainter {
  _NapiPainter({
    required this.pose,
    required this.drawing,
    required this.movement,
    required this.outline,
  }) : super(repaint: movement);

  static const size = Size(300, 260);

  final NapiPose pose;
  final List<ui.Picture> drawing;
  final Animation<double> movement;
  final Color? outline;

  @override
  void paint(Canvas canvas, Size room) {
    canvas.scale(room.width / size.width);
    if (outline case final color?) {
      // All of it once in one colour and a little larger, underneath.
      canvas.saveLayer(
        (Offset.zero & size).inflate(24),
        Paint()
          ..imageFilter = ui.ImageFilter.dilate(radiusX: 3, radiusY: 3)
          ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
      );
      _paintLayers(canvas, outlinedOnly: true);
      canvas.restore();
    }
    _paintLayers(canvas);
  }

  void _paintLayers(Canvas canvas, {bool outlinedOnly = false}) {
    final elapsed = Duration(microseconds: (movement.value * 1000).round());
    for (final (index, layer) in drawing.indexed) {
      if (outlinedOnly && !_layers[pose]![index].outlined) continue;
      canvas
        ..save()
        ..transform(napiMovement(pose, index, elapsed).storage)
        ..drawPicture(layer)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_NapiPainter old) =>
      old.pose != pose || old.drawing != drawing || old.outline != outline;
}

/// Napi with its three dots, for a page that is on its way. Appears only
/// when the wait is long enough to notice.
class NapiLoading extends StatefulWidget {
  const NapiLoading({super.key});

  @override
  State<NapiLoading> createState() => _NapiLoadingState();
}

class _NapiLoadingState extends State<NapiLoading>
    with SingleTickerProviderStateMixin {
  late final _appearing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();
  late final _opacity = CurvedAnimation(
    parent: _appearing,
    curve: const Interval(0.6, 1),
  );

  @override
  void dispose() {
    _opacity.dispose();
    _appearing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: 'Loading',
      child: FadeTransition(
        opacity: _opacity,
        alwaysIncludeSemantics: true,
        child: const Napi(NapiPose.loading, width: 180),
      ),
    ),
  );
}
