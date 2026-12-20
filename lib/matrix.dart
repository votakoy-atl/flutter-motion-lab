import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'measurement.dart';
import 'presentation.dart';

const _channel = MethodChannel('motion_lab/display');

class Sensor {
  Sensor(this.ticks, this.source, this.mhz, this.loads);
  final int ticks;
  final String source;
  final double? mhz;
  final Map<String, double> loads;

  double? busiest(String type) {
    final list = loads.entries
        .where((e) => e.key.toLowerCase().contains('_engtype_$type'))
        .map((e) => e.value);
    return list.isEmpty ? null : list.reduce((a, b) => a > b ? a : b);
  }

  static List<Sensor> parse(String text) {
    final out = <Sensor>[];
    for (final line in const LineSplitter().convert(text)) {
      final cells = line.split(',');
      if (cells.length < 3) continue;
      final tick = int.tryParse(cells[0]);
      if (tick == null || tick <= 0) continue;
      final clock = double.tryParse(cells[2]);
      final loads = <String, double>{};
      for (final cell in cells.skip(3)) {
        final parts = cell.split('=');
        if (parts.length != 2 ||
            !RegExp(r'^\d+_engtype_[a-zA-Z0-9_]+$').hasMatch(parts[0])) {
          continue;
        }
        final v = double.tryParse(parts[1]);
        if (v != null && v.isFinite && v >= 0) loads[parts[0]] = v;
      }
      out.add(
        Sensor(
          tick,
          cells[1],
          clock != null && clock.isFinite && clock > 0 ? clock : null,
          loads,
        ),
      );
    }
    return out;
  }
}

class Matrix {
  Matrix(this.engine, this.root);
  final String engine;
  final Directory root;
  Directory get folder => Directory.fromUri(root.uri.resolve(engine));
  String get label => 'Engine $engine   /   ${'ABCD'.indexOf(engine) + 1} of 4';
  List<Sensor> samples = [];

  static Matrix? fromArgs(List<String> args, Directory results) {
    final flags = args.where((v) => v.startsWith('--matrix='));
    if (flags.isEmpty) return null;
    final engine = flags.single.substring(9);
    final id = args.singleWhere((s) => s.startsWith('--series=')).substring(9);
    if (!RegExp(r'^[A-D]$').hasMatch(engine) ||
        !RegExp(r'^matrix-\d+-\d+$').hasMatch(id)) {
      throw const FormatException('Invalid matrix arguments');
    }
    return Matrix(engine, Directory.fromUri(results.uri.resolve(id)));
  }

  Future<void> start() async {
    samples = [];
    try {
      await _channel.invokeMethod<void>('monitorStart');
    } on PlatformException {
      /* Optional telemetry. */
    }
  }

  Future<void> stop() async {
    try {
      samples = Sensor.parse(
        await _channel.invokeMethod<String>('monitorStop') ?? '',
      );
    } on PlatformException {
      samples = [];
    }
  }

  Future<Directory> save(
    Report report,
    Presentation delivery,
    int frequency,
  ) async {
    final path = await report.export(folder);
    final nodes = samples.expand((s) => s.loads.keys).toSet().toList()..sort();
    final trace = StringBuffer(
      'run,qpc_offset_ticks,elapsed_ms,clock_source,clock_mhz${nodes.map((n) => ',engine_${n}_pct').join()}\n',
    );
    final summary = StringBuffer(
      'engine,run,phase_preserved,expected_sync,render_adapter,gpu_status,hz,width_px,height_px,callback_fps,short_steps,long_steps,raster_p50_ms,timings_matched,etw_status,sync,presents,display_fps,dropped,display_gaps,latency_p50_ms,present_p50_ms,present_p95_ms,present_max_ms,samples,clock_samples,clock_p50_mhz,load_samples,busiest_3d_p50_pct,busiest_copy_p50_pct,check\n',
    );
    for (final (i, run) in report.runs.indexed) {
      final start = run.samples.first.qpc!, end = run.samples.last.qpc!;
      final window = samples
          .where((s) => s.ticks >= start && s.ticks < end)
          .toList();
      for (final s in window) {
        trace.writeln(
          csvRow([
            i + 1,
            s.ticks - start,
            (s.ticks - start) * 1000 / frequency,
            s.source,
            s.mhz,
            for (final n in nodes) s.loads[n],
          ]),
        );
      }
      final clocks = window.map((s) => s.mhz).whereType<double>().toList();
      final loadCount = window.where((s) => s.loads.isNotEmpty).length;
      final metrics = delivery.metrics.length == report.runs.length
          ? delivery.metrics[i]
          : [delivery.status, ...List.filled(9, null)];
      final expected = 'CD'.contains(engine) ? 1 : 0;
      final gpu = report.info['render_adapter_status'];
      final flags = [
        if (metrics.first != 'ok')
          'etw'
        else if (metrics[1] != '$expected')
          'sync',
        if (gpu != 'consistent') 'adapter',
        if (clocks.isEmpty) 'no_clock',
        if (loadCount == 0) 'no_load',
        if (window.length < 30 ||
            (clocks.isNotEmpty && clocks.length < 30) ||
            (loadCount > 0 && loadCount < 30))
          'sparse_sensors',
      ];
      final raster = run.samples
          .skip(1)
          .map((s) => report.matches[s.frameUs]?.rasterDuration.inMicroseconds)
          .whereType<int>()
          .map((v) => v / 1000)
          .toList();
      summary.writeln(
        csvRow([
          engine,
          i + 1,
          'BD'.contains(engine) ? 1 : 0,
          expected,
          report.info['render_adapter'],
          gpu,
          run.hz,
          report.info['window_width_px'],
          report.info['window_height_px'],
          run.fps.toStringAsFixed(3),
          run.clockStats.short,
          run.clockStats.long,
          median(raster),
          raster.length,
          ...metrics,
          window.length,
          clocks.length,
          median(clocks),
          loadCount,
          for (final name in ['3d', 'copy'])
            median(window.map((s) => s.busiest(name)).whereType<double>()),
          flags.isEmpty ? 'ok' : flags.join('+'),
        ]),
      );
    }
    await File.fromUri(
      path.uri.resolve('gpu.csv'),
    ).writeAsString(trace.toString(), flush: true);
    // Rebuild from complete blocks on retry, never append the same run twice.
    final previous = StringBuffer();
    for (final v in 'ABCD'.substring(0, 'ABCD'.indexOf(engine)).split('')) {
      final file = File.fromUri(root.uri.resolve('$v/metrics.csv'));
      previous.write(await file.readAsString());
    }
    final content = summary.toString();
    final header = content.substring(0, content.indexOf('\n') + 1);
    final rows = content.substring(header.length);
    await File.fromUri(
      root.uri.resolve('matrix.csv'),
    ).writeAsString('$header$previous$rows', flush: true);
    await File.fromUri(
      folder.uri.resolve('metrics.csv'),
    ).writeAsString(rows, flush: true);
    return path;
  }
}
