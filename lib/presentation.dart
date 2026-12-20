import 'dart:convert';
import 'measurement.dart';

class Present {
  const Present(
    this.ticks,
    this.chain,
    this.api,
    this.sync,
    this.mode,
    this.latency,
    this.presentMs,
  );
  final double presentMs;
  final int ticks;
  final String chain, api, sync, mode;
  // Null indicates Dropped=1 in PresentMon's v1 output.
  final double? latency;
}

// Fixed PresentMon 2.6.1 v1 layout, with --qpc_time. Reject incompatible
// records instead of guessing units, PID, or whether the frame was shown.
List<Present> parsePresents(String csv, int processId) {
  final lines = const LineSplitter().convert(csv.replaceAll('\u0000', ''));
  if (lines.isEmpty) return [];
  final header = lines.first.split(',');
  final rows = <Present>[];
  for (final line in lines.skip(1)) {
    if (line.isEmpty) continue;
    final values = line.split(',');
    if (values.length != header.length) throw const FormatException('columns');
    String get(String key) {
      final i = header.indexOf(key);
      if (i < 0) throw FormatException(key);
      return values[i].trim();
    }

    if (int.parse(get('ProcessID')) != processId) {
      throw const FormatException('PID');
    }
    final qpc = int.parse(get('QPCTime'));
    final dropped = get('Dropped');
    final apiMs = double.parse(get('msInPresentAPI'));
    if (!apiMs.isFinite || apiMs < 0) {
      throw const FormatException('Present time');
    }
    final latency = dropped == '1'
        ? null
        : double.parse(get('msUntilDisplayed'));
    if (qpc <= 0 ||
        (dropped != '0' && dropped != '1') ||
        (latency != null && (!latency.isFinite || latency < 0))) {
      throw const FormatException('event');
    }
    rows.add(
      Present(
        qpc,
        get('SwapChainAddress'),
        get('Runtime'),
        get('SyncInterval'),
        get('PresentMode'),
        latency,
        apiMs,
      ),
    );
  }
  return rows..sort((a, b) => a.ticks.compareTo(b.ticks));
}

class Presentation {
  Presentation(
    this.status, [
    this.summary,
    this.events,
    this.gaps,
    this.dropped,
    this.metrics = const [],
  ]);
  final String status;
  final String? summary, events;
  final int? gaps, dropped;
  final List<List<Object?>> metrics;

  String get label => switch (status) {
    'ok' => 'ETW 3/3   /   $gaps long gaps   /   $dropped dropped',
    'missing' => 'PresentMon missing. Extract the entire ZIP.',
    'unavailable' =>
      'ETW unavailable. Try running the launcher as administrator.',
    'timeout' => 'PresentMon timed out. Flutter data only.',
    'invalid' => 'Invalid PresentMon data. Flutter data only.',
    _ => 'ETW incomplete. Check presentation.csv.',
  };
}

Presentation analyzePresents(
  List<Run> runs,
  List<Present> all,
  int frequency, {
  bool warning = false,
}) {
  if (frequency <= 0 || all.isEmpty) return Presentation('unavailable');
  final summary = StringBuffer(
    'run,status,presents,chains,shown,dropped,display_gaps,same_time,display_p99_ms,display_max_ms,span_ms\n',
  );
  final events = StringBuffer(
    'run,present,qpc_offset_ticks,chain,api,sync,mode,dropped,display_ms,latency_ms,present_api_ms\n',
  );
  final metrics = <List<Object?>>[];
  var valid = true, totalGaps = 0, totalDropped = 0;
  for (final (i, run) in runs.indexed) {
    final start = run.samples.first.qpc!, end = run.samples.last.qpc!;
    if (start <= 0 || end <= start) return Presentation('invalid');
    double ms(int ticks) => ticks * 1000 / frequency;
    final rows = all.where((e) => e.ticks >= start && e.ticks < end).toList();
    final ids = <String, int>{};
    final shown = <double>[];
    for (final (index, e) in rows.indexed) {
      final id = ids.putIfAbsent('${e.api}/${e.chain}', () => ids.length + 1);
      final display = e.latency == null
          ? null
          : ms(e.ticks - start) + e.latency!;
      if (display != null) shown.add(display);
      events.writeln(
        csvRow([
          i + 1,
          index + 1,
          e.ticks - start,
          id,
          e.api,
          e.sync,
          e.mode,
          display == null ? 1 : 0,
          display?.toStringAsFixed(5),
          e.latency,
          e.presentMs,
        ]),
      );
    }
    final span = rows.isEmpty ? 0.0 : ms(rows.last.ticks - rows.first.ticks);
    // A genuine stall and a hole in the trace can look identical.
    final sparse = Iterable<int>.generate(
      rows.length,
    ).skip(1).any((j) => ms(rows[j].ticks - rows[j - 1].ticks) > 250);
    final flags = [
      if (sparse) 'sparse',
      if (warning) 'collector_warning',
      if (ids.length != 1 ||
          rows.any((e) => e.chain.isEmpty || e.api != 'DXGI'))
        'chain',
      if (shown.length < 2 || span < ms(end - start) - 250) 'coverage',
      if ((ms(end - start) -
                  (run.samples.last.callbackUs - run.samples.first.callbackUs) /
                      1000)
              .abs() >
          10)
        'clock',
    ];
    if (flags.isNotEmpty) {
      valid = false;
      metrics.add([flags.join('+'), ...List.filled(9, null)]);
      summary.writeln(
        csvRow([
          i + 1,
          flags.join('+'),
          rows.length,
          ids.length,
          null,
          null,
          null,
          null,
          null,
          null,
          span,
        ]),
      );
      continue;
    }
    shown.sort();
    final steps = [
      for (int j = 1; j < shown.length; j++) shown[j] - shown[j - 1],
    ]..sort();
    final gaps = steps.where((v) => v > 1500 / run.hz).length;
    final dropped = rows.length - shown.length;
    totalGaps += gaps;
    totalDropped += dropped;
    final durations = rows.map((e) => e.presentMs).toList()..sort();
    final latencies = rows.map((e) => e.latency).whereType<double>().toList()
      ..sort();
    metrics.add([
      'ok',
      rows.map((e) => e.sync).toSet().join('/'),
      rows.length,
      shown.last > shown.first
          ? (steps.length * 1000 / (shown.last - shown.first)).toStringAsFixed(
              3,
            )
          : null,
      dropped,
      gaps,
      median(latencies),
      median(durations),
      durations[(durations.length * .95).ceil() - 1],
      durations.last,
    ]);
    summary.writeln(
      csvRow([
        i + 1,
        'ok',
        rows.length,
        ids.length,
        shown.length,
        dropped,
        gaps,
        steps.where((v) => v < .01).length,
        steps[(steps.length * .99).ceil() - 1].toStringAsFixed(4),
        steps.last.toStringAsFixed(4),
        span.toStringAsFixed(4),
      ]),
    );
  }
  return Presentation(
    valid ? 'ok' : 'partial',
    summary.toString(),
    events.toString(),
    valid ? totalGaps : null,
    valid ? totalDropped : null,
    metrics,
  );
}
