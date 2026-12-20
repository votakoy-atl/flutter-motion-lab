import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming, FontFeature;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'measurement.dart';
import 'panel.dart';
import 'collector.dart';
import 'gpu.dart';
import 'presentation.dart';
import 'matrix.dart';

Matrix? matrix;

void main(List<String> args) {
  matrix = Matrix.fromArgs(args, resultsDirectory(Platform.resolvedExecutable));
  runApp(
    MotionLab(
      diagnostic: matrix != null || args.contains('--etw')
          ? Collector.new
          : null,
    ),
  );
}

class MotionLab extends StatelessWidget {
  const MotionLab({super.key, this.clock, this.destination, this.diagnostic});
  final Collector Function()? diagnostic;
  final int Function()? clock;
  final Future<Directory> Function(Report)? destination;
  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: background,
    title: 'Flutter Motion Lab',
    debugShowCheckedModeBanner: false,
    builder: (_, _) => DefaultTextStyle(
      style: const TextStyle(
        fontFamily: 'Segoe UI',
        color: ink,
        fontSize: 14,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      child: Bench(
        clock: clock,
        destination: destination,
        diagnostic: diagnostic,
      ),
    ),
  );
}

class Bench extends StatefulWidget {
  const Bench({
    super.key,
    this.clock,
    this.destination,
    required this.diagnostic,
  });
  final Collector Function()? diagnostic;
  final int Function()? clock;
  final Future<Directory> Function(Report)? destination;
  @override
  State<Bench> createState() => _BenchState();
}

class _BenchState extends State<Bench>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final watch = Stopwatch()..start();
  final time = ValueNotifier<Motion>((us: 0, id: null));
  Collector? collector;
  Presentation? result;
  int marker = 0;
  final timings = <FrameTiming>[];
  final runs = <Run>[];
  final field = GlobalKey();
  late final Ticker ticker;
  int get now => widget.clock?.call() ?? watch.elapsedMicroseconds;
  Phase phase = Phase.preparing;
  int attempt = 0, seconds = 0;
  Timer? settle;
  int? origin;
  double hz = 60;
  int? displayId;
  Size viewSize = Size.zero;
  Size fieldSize = Size.zero;
  double ratio = 1;
  bool assumed = false;
  bool get active => phase == Phase.warmup || phase == Phase.running;
  String adapter = 'Unknown', notice = '';
  String renderAdapter = 'Unknown';
  final gpuChecks = <Future<RenderGpu?>>[];
  Directory? saved;
  Report? report;
  bool saving = false;
  List<Sample> samples = [];

  @override
  void initState() {
    super.initState();
    ticker = createTicker(onTick);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addTimingsCallback(onTimings);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || attempt != 0) return;
      if (matrix != null && matrix!.engine != 'A') {
        start();
        return;
      }
      final preview = await readRenderGpu();
      if (mounted && attempt == 0) {
        setState(() {
          renderAdapter = preview?.name ?? 'Unknown';
        });
      }
    });
  }

  void onTimings(List<FrameTiming> batch) {
    if (active || phase == Phase.finishing) timings.addAll(batch);
  }

  @override
  void dispose() {
    attempt++;
    settle?.cancel();
    unawaited(collector?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.removeTimingsCallback(onTimings);
    ticker.dispose();
    time.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (attempt != 0 &&
        (active || phase == Phase.preparing) &&
        displayChanged()) {
      conditionsChanged('Window or display changed.');
    }
  }

  bool displayChanged() {
    final view = View.of(context);
    final rate = view.display.refreshRate;
    final fallback = !rate.isFinite || rate <= 0;
    return view.physicalSize != viewSize ||
        view.devicePixelRatio != ratio ||
        view.display.id != displayId ||
        fallback != assumed ||
        (!fallback && (rate - hz).abs() > .01);
  }

  bool get focused {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  void conditionsChanged(String reason) {
    // Nothing has been sampled yet. Let Windows finish maximizing the
    // window, applying DPI changes and transferring focus from the launcher.
    if (phase == Phase.preparing || (phase == Phase.warmup && runs.isEmpty)) {
      start();
    } else {
      interrupt(reason);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (attempt == 0) return;
    if (phase == Phase.preparing ||
        (active && state != AppLifecycleState.resumed)) {
      conditionsChanged('Window lost focus.');
    }
  }

  void interrupt(String reason) {
    if (!active) return;
    attempt++;
    unawaited(matrix?.stop());
    unawaited(collector?.cancel());
    collector = null;
    ticker.stop();
    setState(() {
      notice = reason;
      phase = Phase.interrupted;
    });
  }

  void start() {
    if (saving || phase == Phase.finishing) return;
    if (attempt != 0) unawaited(matrix?.stop());
    final token = ++attempt;
    settle?.cancel();
    unawaited(collector?.cancel());
    collector = null;
    result = null;
    marker = 0;
    if (ticker.isActive) ticker.stop();
    setState(() {
      report = null;
      saved = null;
      notice = '';
      phase = Phase.preparing;
      gpuChecks.clear();
      adapter = 'Unknown';
      renderAdapter = 'Unknown';
      runs.clear();
      timings.clear();
      samples = [];
      seconds = 0;
    });
    final view = View.of(context);
    assumed =
        !view.display.refreshRate.isFinite || view.display.refreshRate <= 0;
    hz = assumed ? 60 : view.display.refreshRate;
    ratio = view.devicePixelRatio;
    viewSize = view.physicalSize;
    displayId = view.display.id;
    if (!focused || viewSize.isEmpty) return;
    settle = Timer(const Duration(milliseconds: 600), () => beginWarmup(token));
  }

  Future<void> beginWarmup(int token) async {
    if (!mounted || token != attempt) return;
    if (!focused || displayChanged()) return start();
    String model;
    try {
      model =
          await const MethodChannel('motion_lab/display')
              .invokeMethod<String>('adapter')
              .timeout(const Duration(seconds: 2)) ??
          'Unknown';
    } on Exception {
      model = 'Unknown';
    }
    if (!mounted || token != attempt) return;
    final gpu = await readRenderGpu();
    if (!mounted || token != attempt) return;
    if (!focused || displayChanged()) return start();
    adapter = model;
    gpuChecks.add(Future.value(gpu));
    renderAdapter = gpu?.name ?? 'Unknown';
    if (matrix != null) {
      await matrix!.start();
      if (!mounted || token != attempt) return;
      if (!focused || displayChanged()) return start();
    }
    collector = widget.diagnostic?.call();
    collector?.start();
    setState(() {
      phase = Phase.warmup;
      origin = null;
    });
    ticker.start();
  }

  void onTick(Duration elapsed) {
    final wall = now;
    final qpc = collector?.ticks();
    final frame =
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    final id = widget.diagnostic != null ? ++marker : null;
    time.value = (us: elapsed.inMicroseconds, id: id);
    origin ??= wall;
    final passed = wall - origin!;
    final next = passed ~/ 1000000;
    if (next != seconds && displayChanged()) {
      conditionsChanged('Window or display changed.');
      return;
    }
    if (phase == Phase.warmup && passed >= warmupUs) {
      fieldSize = field.currentContext!.size!;
      origin = wall;
      samples = [
        Sample(
          frame,
          wall,
          marker: id,
          qpc: qpc,
          motionUs: elapsed.inMicroseconds,
        ),
      ];
      setState(() {
        phase = Phase.running;
        seconds = 0;
      });
      return;
    }
    if (phase == Phase.running) {
      samples.add(
        Sample(
          frame,
          wall,
          marker: id,
          qpc: qpc,
          motionUs: elapsed.inMicroseconds,
        ),
      );
      if (passed >= sampleUs) {
        // Keep sorting and panel updates out of the last measured build.
        final token = attempt;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || token != attempt) return;
          runs.add(Run(samples, hz));
          gpuChecks.add(readRenderGpu());
          if (runs.length == rounds) {
            ticker.stop();
            setState(() {
              phase = Phase.finishing;
              seconds = 0;
            });
            unawaited(finish(attempt));
          } else {
            setState(() {
              phase = Phase.warmup;
              seconds = 0;
              origin = null;
            });
          }
        });
        return;
      }
    }
    if (seconds != next) {
      setState(() {
        seconds = next;
      });
    }
  }

  Future<void> finish(int token) async {
    final sensors = matrix?.stop();
    // Release builds may deliver FrameTiming in batches.
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    if (!mounted || attempt != token) return;
    result = await collector?.finish(runs);
    await sensors;
    if (!mounted || attempt != token) return;
    final gpuInfo = gpuFields(await Future.wait(gpuChecks));
    if (!mounted || attempt != token) return;
    renderAdapter = gpuInfo['render_adapter'] as String;
    final os = RegExp(
      r'\b(?:Windows \d+|\d+\.\d+\.\d+|Build \d+)\b',
      caseSensitive: false,
    ).allMatches(Platform.operatingSystemVersion).map((m) => m[0]).join(' ');
    report = Report(
      List.of(runs),
      {
        'schema': 3,
        'app_version': '0.3.0',
        if (matrix != null) ...{
          'engine_variant': matrix!.engine,
          'phase_preserved': 'BD'.contains(matrix!.engine),
          'expected_sync': 'CD'.contains(matrix!.engine) ? 1 : 0,
          'gpu_poll_ms': 500,
        },
        'etw_status': result?.status ?? 'off',
        if (collector != null) ...{
          'collector': collectorName,
          'qpc_frequency': collector!.frequency,
          'marker_bits': 20,
        },
        'build': kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
        'flutter': const String.fromEnvironment(
          'FLUTTER_VERSION',
          defaultValue: 'unknown',
        ),
        'engine': const String.fromEnvironment(
          'FLUTTER_ENGINE_REVISION',
          defaultValue: 'unknown',
        ),
        'os': Platform.operatingSystem,
        'os_version': os,
        'display_adapter': adapter,
        ...gpuInfo,
        'refresh_hz': hz,
        'refresh_fallback': assumed,
        'device_pixel_ratio': ratio,
        'window_width_px': viewSize.width,
        'window_height_px': viewSize.height,
        'field_width_px': (fieldSize.width * ratio).round(),
        'field_height_px': (fieldSize.height * ratio).round(),
        'speed_logical_px_s': speed,
        'runs': rounds,
        'warmup_us': warmupUs,
        'target_us': sampleUs,
        'tolerance_percent': 20,
      },
      timings,
      presentation: result?.summary,
      events: result?.events,
    );
    phase = Phase.complete;
    await save();
  }

  Future<void> save() async {
    if (saving || report == null) return;
    setState(() {
      saving = true;
      notice = '';
    });
    try {
      if (matrix != null) {
        saved = await matrix!.save(report!, result!, collector!.frequency);
        await const MethodChannel(
          'motion_lab/display',
        ).invokeMethod<void>('matrixDone');
      } else {
        saved =
            await (widget.destination?.call(report!) ??
                report!.export(resultsDirectory(Platform.resolvedExecutable)));
      }
    } on FileSystemException {
      notice =
          'Cannot save to Results next to the app. Check free space and write access, then retry.';
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
        });
      }
    }
  }

  Future<void> open() async {
    final folder = saved;
    if (folder == null) return;
    try {
      await const MethodChannel(
        'motion_lab/display',
      ).invokeMethod<void>('openResults', folder.path);
      if (mounted && saved == folder && notice.isNotEmpty) {
        setState(() {
          notice = '';
        });
      }
    } on Exception {
      if (mounted && saved == folder) {
        setState(() {
          notice = 'Could not open folder. Copy its path below.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (attempt == 0 && (matrix == null || matrix!.engine == 'A')) {
      return Intro(
        onStart: start,
        gpu: renderAdapter,
        series: matrix != null,
        etw: widget.diagnostic != null,
      );
    }
    final busy = phase == Phase.preparing || phase == Phase.finishing || saving;
    return CallbackShortcuts(
      bindings: {
        if (!busy) const SingleActivator(LogicalKeyboardKey.keyR): start,
        if (active)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              interrupt('Test stopped.'),
      },
      child: Focus(
        autofocus: true,
        child: Dashboard(
          engine: matrix?.label,
          fieldKey: field,
          time: time,
          phase: phase,
          seconds: seconds,
          hz: hz,
          assumed: assumed,
          runs: runs,
          adapter: adapter,
          renderAdapter: renderAdapter,
          etw: widget.diagnostic == null
              ? null
              : result?.label ??
                    (collector?.failure == null
                        ? 'ETW   /   Frame markers enabled'
                        : Presentation(collector!.failure!).label),
          etwProblem: result != null
              ? result!.status != 'ok'
              : collector?.failure != null,
          saved: saved?.path,
          notice: notice,
          saving: saving,
          onStart: busy ? null : start,
          onStop: active ? () => interrupt('Test stopped.') : null,
          onExport: phase != Phase.complete || saving
              ? null
              : saved == null
              ? save
              : open,
        ),
      ),
    );
  }
}
