import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

const rounds = 3;

enum Phase { preparing, warmup, running, finishing, complete, interrupted }

const warmupUs = 3000000;
const sampleUs = 20000000;
const speed = 300;
const phases = [0.20, 0.53, 0.84];
const barHeight = 72.0;

double? median(Iterable<num> values) {
  final sorted = values.toList()..sort();
  if (sorted.isEmpty) return null;
  return (sorted[(sorted.length - 1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2;
}

Directory resultsDirectory(String executable) =>
    Directory.fromUri(File(executable).absolute.parent.uri.resolve('Results'));

// Absolute time, never an accumulated or rounded per-frame displacement.
double topAt(int timeUs, double height, int lane) {
  final travel = height + barHeight;
  return (timeUs * speed / 1e6 + phases[lane] * travel) % travel - barHeight;
}

class Sample {
  const Sample(
    this.frameUs,
    this.callbackUs, {
    this.marker,
    this.qpc,
    this.motionUs,
  });
  final int? marker, qpc, motionUs;
  final int frameUs;
  final int callbackUs;
}

enum Band { short, normal, long }

Band band(int dt, double hz) {
  if (dt * hz < 800000) return Band.short;
  if (dt * hz > 1200000) return Band.long;
  return Band.normal;
}

class Stats {
  Stats(List<int> values, double hz) {
    final sorted = values.toList()..sort();
    count = sorted.length;
    if (count == 0) throw StateError('No intervals');
    short = sorted.where((d) => band(d, hz) == Band.short).length;
    long = sorted.where((d) => band(d, hz) == Band.long).length;
    p95 = sorted[(count * .95).ceil() - 1];
    p99 = sorted[(count * .99).ceil() - 1];
    max = sorted.last;
  }
  late final int count, short, long, p95, p99, max;
  List<int> get fields => [short, long, p95, p99, max];
}

class Run {
  Run(this.samples, this.hz) {
    for (var i = 1; i < samples.length; i++) {
      final a = samples[i - 1], b = samples[i];
      frame.add(b.frameUs - a.frameUs);
      callback.add(b.callbackUs - a.callbackUs);
    }
    clockStats = Stats(frame, hz);
    realStats = Stats(callback, hz);
  }
  final List<Sample> samples;
  final double hz;
  final frame = <int>[], callback = <int>[];
  late final Stats clockStats, realStats;
  double get fps =>
      callback.length *
      1e6 /
      (samples.last.callbackUs - samples.first.callbackUs);
}

String csvRow(List<Object?> values) => values
    .map((v) {
      if (v == null) return '';
      if (v is num) return v.toString();
      var s = v.toString().replaceAll(RegExp(r'[\r\n]'), ' ');
      if (RegExp(r'^[=+@-]').hasMatch(s.trimLeft())) s = "'$s";
      return '"${s.replaceAll('"', '""')}"';
    })
    .join(',');

class Report {
  Report(
    this.runs,
    this.info,
    List<FrameTiming> timings, {
    this.presentation,
    this.events,
  }) {
    final used = <int>{};
    final ambiguous = <int>{};
    for (final run in runs) {
      for (final s in run.samples) {
        if (!used.add(s.frameUs)) ambiguous.add(s.frameUs);
      }
    }
    for (final t in timings) {
      final key = t.timestampInMicroseconds(FramePhase.vsyncStart);
      if (!used.contains(key)) continue;
      if (matches.containsKey(key)) ambiguous.add(key);
      matches[key] = t;
    }
    for (final key in ambiguous) {
      matches.remove(key);
    }
  }
  final List<Run> runs;
  final Map<String, Object> info;
  final String? presentation, events;
  final matches = <int, FrameTiming>{};

  String summary() {
    final out = StringBuffer(
      'run,hz,intervals,elapsed_us,callback_fps,frame_short,frame_long,frame_p95_us,frame_p99_us,frame_max_us,callback_short,callback_long,callback_p95_us,callback_p99_us,callback_max_us,timings_matched,build_over_budget,raster_over_budget\n',
    );
    for (final (i, r) in runs.indexed) {
      final times = r.samples
          .skip(1)
          .map((s) => matches[s.frameUs])
          .whereType<FrameTiming>()
          .toList();
      out.writeln(
        csvRow([
          i + 1,
          r.hz,
          r.frame.length,
          r.samples.last.callbackUs - r.samples.first.callbackUs,
          r.fps.toStringAsFixed(3),
          ...r.clockStats.fields,
          ...r.realStats.fields,
          times.length,
          times.isEmpty
              ? null
              : times
                    .where((t) => t.buildDuration.inMicroseconds * r.hz > 1e6)
                    .length,
          times.isEmpty
              ? null
              : times
                    .where((t) => t.rasterDuration.inMicroseconds * r.hz > 1e6)
                    .length,
        ]),
      );
    }
    return out.toString();
  }

  String detail() {
    final out = StringBuffer(
      'run,sample,frame_us,callback_us,frame_delta_us,callback_delta_us,frame_band,callback_band,build_us,raster_us,total_span_us,marker_id,motion_us,qpc_offset_ticks\n',
    );
    for (final (i, r) in runs.indexed) {
      for (final (j, s) in r.samples.indexed) {
        final t = matches[s.frameUs];
        out.writeln(
          csvRow([
            i + 1,
            j,
            s.frameUs - r.samples.first.frameUs,
            s.callbackUs - r.samples.first.callbackUs,
            if (j > 0) ...[
              r.frame[j - 1],
              r.callback[j - 1],
              band(r.frame[j - 1], r.hz).name,
              band(r.callback[j - 1], r.hz).name,
            ] else ...[
              null,
              null,
              null,
              null,
            ],
            t?.buildDuration.inMicroseconds,
            t?.rasterDuration.inMicroseconds,
            t?.totalSpan.inMicroseconds,
            s.marker,
            s.motionUs,
            if (s.qpc != null) s.qpc! - r.samples.first.qpc! else null,
          ]),
        );
      }
    }
    return out.toString();
  }

  Future<Directory> export(Directory parent) async {
    await parent.create(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .substring(0, 19)
        .replaceAll('T', '_')
        .replaceAll(':', '-');
    final folder = await parent.createTemp('run-$stamp-');
    final meta = StringBuffer('field,value\n');
    for (final entry in info.entries) {
      meta.writeln(csvRow([entry.key, entry.value]));
    }
    await File(
      '${folder.path}/environment.csv',
    ).writeAsString(meta.toString(), flush: true);
    await File(
      '${folder.path}/frames.csv',
    ).writeAsString(detail(), flush: true);
    if (presentation != null) {
      await File(
        '${folder.path}/presentation.csv',
      ).writeAsString(presentation!, flush: true);
    }
    if (events != null) {
      await File(
        '${folder.path}/presents.csv',
      ).writeAsString(events!, flush: true);
    }
    // Write summary last so an interrupted export is easy to identify.
    await File(
      '${folder.path}/summary.csv',
    ).writeAsString(summary(), flush: true);
    return folder;
  }
}
