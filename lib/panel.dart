import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'measurement.dart';

typedef Motion = ({int us, int? id});

const background = Color(0xff0a1018),
    surface = Color(0xff111c28),
    line = Color(0xff273442),
    ink = Color(0xffedf5fa),
    muted = Color(0xffa4b7c8),
    mint = Color(0xff5fe2bc),
    blue = Color(0xff75b9ff),
    peach = Color(0xffffaf80);

class Intro extends StatelessWidget {
  const Intro({
    super.key,
    required this.onStart,
    required this.gpu,
    required this.series,
    required this.etw,
  });
  final VoidCallback onStart;
  final String gpu;
  final bool series, etw;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Container(
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Logo(),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Flutter Motion Lab',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                const Text(
                  'How smooth is motion?',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  series
                      ? 'Three rectangles fall at a constant speed. We compare four Flutter engines to see how frame scheduling and Windows presentation affect visible stutter.'
                      : 'Three rectangles fall at a constant speed. We measure how evenly Flutter updates their position.',
                  style: const TextStyle(fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 16),
                Text(
                  series
                      ? '4 engines  ·  12 runs  ·  About 5 minutes'
                      : '3 runs  ·  About 75 seconds',
                  style: const TextStyle(
                    color: mint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Render GPU   /   $gpu',
                  style: const TextStyle(color: blue),
                ),
                const SizedBox(height: 16),
                Text(
                  series
                      ? 'Keep the test in focus. The window reopens automatically for each engine. GPU and frame timings stay in Results.'
                      : etw
                      ? 'Keep the test in focus. Flutter and Windows timings stay in Results.'
                      : 'Keep the test in focus. Flutter timings stay in Results.',
                  style: const TextStyle(height: 1.4, color: muted),
                ),
                const SizedBox(height: 24),
                ActionButton('Start', onStart, primary: true),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    this.engine,
    required this.fieldKey,
    required this.time,
    required this.phase,
    required this.seconds,
    required this.hz,
    required this.assumed,
    required this.runs,
    required this.adapter,
    required this.renderAdapter,
    required this.etw,
    required this.etwProblem,
    required this.saved,
    required this.notice,
    required this.saving,
    required this.onStart,
    required this.onStop,
    required this.onExport,
  });
  final GlobalKey fieldKey;
  final String? engine;
  final ValueNotifier<Motion> time;
  final String? etw;
  final bool etwProblem;
  final Phase phase;
  final int seconds;
  final double hz;
  final bool assumed, saving;
  final List<Run> runs;
  final String adapter, renderAdapter, notice;
  final String? saved;
  final VoidCallback? onStart, onStop, onExport;
  bool get done => phase == Phase.complete;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, c) {
          final compact = c.maxWidth < 820;
          final heading = Row(
            children: [
              const Logo(),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  engine ?? 'Flutter Motion Lab',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.6,
                  ),
                ),
              ),
              if (!compact) ...[
                Text(
                  '${hz.toStringAsFixed(2)} Hz${assumed ? ' (assumed)' : ''}   /   ${(1000 / hz).toStringAsFixed(2)} ms per frame',
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(width: 24),
              ],
              if (onStop != null) ActionButton('Stop', onStop!),
              if (onStart != null) ...[
                const SizedBox(width: 8),
                ActionButton(done ? 'Run again' : 'Restart', onStart!),
              ],
            ],
          );
          final scene = ClipRect(
            child: ColoredBox(
              color: const Color(0xff0c1520),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const RepaintBoundary(child: CustomPaint(painter: Guides())),
                  RepaintBoundary(
                    key: fieldKey,
                    child: CustomPaint(painter: Bars(time)),
                  ),
                ],
              ),
            ),
          );
          final panel = ColoredBox(
            color: surface,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
              child: content(),
            ),
          );
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 24,
                  vertical: 14,
                ),
                child: heading,
              ),
              Expanded(
                child: compact
                    ? Column(
                        children: [
                          Expanded(flex: 5, child: scene),
                          Expanded(flex: 6, child: panel),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: scene),
                          SizedBox(width: 334, child: panel),
                        ],
                      ),
              ),
              if (c.maxHeight > 460)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          kReleaseMode
                              ? 'Release build   /   Flutter Motion Lab'
                              : '${kDebugMode ? "Debug" : "Profile"} build   /   Use Release for comparison',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      if (!compact)
                        const Text(
                          'R   Restart      Esc   Stop',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );

  Widget content() {
    final running = phase == Phase.running, warm = phase == Phase.warmup;
    final limit = (warm ? warmupUs : sampleUs) ~/ 1000000;
    final status = switch (phase) {
      Phase.preparing => 'Waiting for window',
      Phase.warmup => 'Warming up',
      Phase.running => 'Measuring',
      Phase.finishing => 'Collecting timings',
      Phase.complete => saving ? 'Saving results' : 'Test complete',
      Phase.interrupted => 'Test interrupted',
    };
    final last = runs.lastOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'FRAME PACING     /     ${hz.toStringAsFixed(2)} HZ${assumed ? "*" : ""}',
          style: const TextStyle(
            color: mint,
            fontWeight: FontWeight.w600,
            fontSize: 11,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                status,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  letterSpacing: -.5,
                ),
              ),
            ),
            if (running || warm)
              Text(
                '${limit - seconds} s',
                style: const TextStyle(color: mint, fontSize: 19),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (int i = 0; i < rounds; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ColoredBox(
                    color: line,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: i < runs.length
                            ? 1
                            : i == runs.length && running
                            ? seconds / limit
                            : 0,
                        child: const ColoredBox(
                          color: mint,
                          child: SizedBox(height: 4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          running || warm
              ? 'Run ${runs.length + 1} of $rounds   ·   Keep this window in focus'
              : '${runs.length} of $rounds runs completed',
          style: const TextStyle(color: muted),
        ),
        if (phase != Phase.preparing) ...[
          const SizedBox(height: 12),
          Text(
            'Render GPU   /   $renderAdapter',
            style: const TextStyle(color: ink, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Display GPU   /   $adapter',
            style: const TextStyle(color: muted),
          ),
        ],
        if (etw != null) ...[
          const SizedBox(height: 10),
          Text(
            etw!,
            style: TextStyle(
              color: etwProblem ? peach : mint,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (notice.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(notice, style: const TextStyle(color: peach)),
        ],
        if (done && onExport != null) ...[
          const SizedBox(height: 14),
          ActionButton(
            saved == null ? 'Retry export' : 'Open results folder',
            onExport!,
            primary: true,
          ),
          if (saved != null) ...[
            const SizedBox(height: 8),
            Text(saved!, style: const TextStyle(color: muted, fontSize: 12)),
            const SizedBox(height: 8),
            ActionButton(
              'Copy folder path',
              () => Clipboard.setData(ClipboardData(text: saved!)),
            ),
          ],
        ],
        const SizedBox(height: 22),
        const Text(
          'Callback intervals',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          'Short and long counts use a ±20% window around the display period.',
          style: TextStyle(fontSize: 13, color: muted),
        ),
        const SizedBox(height: 12),
        tableRow(['Run', 'FPS', 'Short', 'Long', 'Max ms'], color: muted),
        for (int i = 0; i < rounds; i++) ...[
          const ColoredBox(color: line, child: SizedBox(height: 1)),
          tableRow(
            i < runs.length
                ? [
                    '0${i + 1}',
                    runs[i].fps.toStringAsFixed(1),
                    '${runs[i].realStats.short}',
                    '${runs[i].realStats.long}',
                    (runs[i].realStats.max / 1000).toStringAsFixed(1),
                  ]
                : ['0${i + 1}', '—', '—', '—', '—'],
            color: i < runs.length ? ink : muted,
          ),
        ],
        const SizedBox(height: 16),
        if (last != null) ...[
          Text(
            'RUN 0${runs.length}   /   CALLBACK TIME',
            style: const TextStyle(
              color: muted,
              fontSize: 11,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: CustomPaint(painter: IntervalChart(last)),
          ),
          const SizedBox(height: 6),
          Text(
            'p95  ${(last.realStats.p95 / 1000).toStringAsFixed(2)} ms      p99  ${(last.realStats.p99 / 1000).toStringAsFixed(2)} ms',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 18),
        ],
        const Text(
          '3 rectangles   ·   300 logical px/s',
          style: TextStyle(color: ink, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Text(
          done && saved != null
              ? 'CSV files saved in Results next to the app. Nothing was uploaded.'
              : '3 s warm-up + 20 s measurement per run. CSV files are saved after all three runs.',
          style: const TextStyle(color: muted, height: 1.35, fontSize: 13),
        ),
        const SizedBox(height: 10),
        const Text(
          'Flutter callbacks do not confirm which frames appeared on the monitor.',
          style: TextStyle(color: muted, fontSize: 13, height: 1.35),
        ),
        if (assumed)
          const Text(
            '* Refresh rate unavailable. Assuming 60 Hz.',
            style: TextStyle(color: peach),
          ),
      ],
    );
  }

  Widget tableRow(List<String> cells, {required Color color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        for (final (i, s) in cells.indexed)
          Expanded(
            flex: i == 0
                ? 6
                : i == 4
                ? 12
                : 9,
            child: Text(
              s,
              maxLines: 1,
              textAlign: i == 0 ? TextAlign.left : TextAlign.right,
              style: TextStyle(color: color, fontSize: 13),
            ),
          ),
      ],
    ),
  );
}

class Logo extends StatelessWidget {
  const Logo({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 28,
    width: 30,
    child: Stack(
      children: [
        for (int i = 0; i < 3; i++)
          Positioned(
            top: i * 6,
            left: i * 10,
            child: ColoredBox(
              color: const [mint, blue, peach][i],
              child: const SizedBox(width: 7, height: 16),
            ),
          ),
      ],
    ),
  );
}

class ActionButton extends StatelessWidget {
  const ActionButton(
    this.label,
    this.action, {
    this.primary = false,
    super.key,
  });
  final String label;
  final VoidCallback action;
  final bool primary;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: action,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
          decoration: BoxDecoration(
            color: primary ? mint : line,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: primary ? background : ink,
            ),
          ),
        ),
      ),
    ),
  );
}

class Guides extends CustomPainter {
  const Guides();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = const Color(0xff172332);
    for (final x in [.25, .5, .75]) {
      canvas.drawLine(
        Offset(size.width * x, 0),
        Offset(size.width * x, size.height),
        pen,
      );
    }
    for (int i = 1; i < 20; i++) {
      final y = size.height * i / 20;
      final w = i % 5 == 0 ? 24.0 : 10.0;
      pen.color = i % 5 == 0 ? muted : line;
      canvas.drawLine(Offset(0, y), Offset(w, y), pen);
      canvas.drawLine(Offset(size.width - w, y), Offset(size.width, y), pen);
    }
  }

  @override
  bool shouldRepaint(Guides oldDelegate) => false;
}

class Bars extends CustomPainter {
  Bars(this.time) : super(repaint: time);
  final ValueNotifier<Motion> time;
  final pen = Paint();
  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(108.0, size.width * .16);
    for (int i = 0; i < 3; i++) {
      pen.color = const [mint, blue, peach][i];
      canvas.drawRect(
        Rect.fromLTWH(
          size.width * (i + 1) / 4 - w / 2,
          topAt(time.value.us, size.height, i),
          w,
          barHeight,
        ),
        pen,
      );
    }
    final id = time.value.id;
    if (id == null) return;
    final cell = math.min(8.0, size.width / 24);
    pen.color = const Color(0xff000000);
    canvas.drawRect(Rect.fromLTWH(0, 0, 24 * cell, 3 * cell), pen);
    pen.color = const Color(0xffffffff);
    // One white reference cell on either side of the 20-bit sample ID.
    final bits = (1 << 21) | ((id & 0xfffff) << 1) | 1;
    for (int i = 0; i < 22; i++) {
      if (bits & (1 << (21 - i)) != 0) {
        canvas.drawRect(Rect.fromLTWH((i + 1) * cell, cell, cell, cell), pen);
      }
    }
  }

  @override
  bool shouldRepaint(Bars oldDelegate) => time != oldDelegate.time;
}

class IntervalChart extends CustomPainter {
  IntervalChart(this.run);
  final Run run;
  @override
  void paint(Canvas canvas, Size size) {
    final budget = 1e6 / run.hz;
    final scale =
        size.height / math.max(2 * budget, run.realStats.max.toDouble());
    final pen = Paint()..color = background;
    canvas.drawRect(Offset.zero & size, pen);
    pen.color = line;
    final target = size.height - budget * scale;
    canvas.drawLine(Offset(0, target), Offset(size.width, target), pen);
    for (final (i, dt) in run.callback.indexed) {
      final x = size.width * i / run.callback.length;
      pen.color = switch (band(dt, run.hz)) {
        Band.normal => mint,
        Band.long => peach,
        Band.short => blue,
      };
      canvas.drawLine(
        Offset(x, target),
        Offset(x, size.height - dt * scale),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(IntervalChart oldDelegate) => oldDelegate.run != run;
}
