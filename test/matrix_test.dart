import 'dart:io';
import 'package:flutter_motion_lab/matrix.dart';
import 'package:flutter_motion_lab/measurement.dart';
import 'package:flutter_motion_lab/presentation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Only fixed engines and local series IDs are accepted', () {
    final parent = Directory('Results');
    expect(Matrix.fromArgs([], parent), isNull);
    for (final args in [
      ['--matrix=E', '--series=matrix-1-2'],
      ['--matrix=A', '--series=../../elsewhere'],
    ]) {
      expect(() => Matrix.fromArgs(args, parent), throwsFormatException);
    }
  });
  test(
    'Four engines, twelve windows, separate telemetry and ordered summary',
    () async {
      final tmp = await Directory.systemTemp.createTemp('lab matrix ');
      addTearDown(() => tmp.delete(recursive: true));
      final runs = [
        for (int i = 1; i <= 3; i++)
          Run([
            Sample(0, 0, qpc: i * 30000000),
            Sample(20000000, 20000000, qpc: i * 30000000 + 20000000),
          ], 60),
      ];
      final report = Report(runs, {
        'render_adapter': 'GPU',
        'render_adapter_status': 'consistent',
      }, []);
      for (final variant in 'ABCD'.split('')) {
        final m = Matrix.fromArgs([
          '--matrix=$variant',
          '--series=matrix-1-2',
        ], tmp)!;
        expect(m.engine, variant);
        final sync = 'CD'.contains(variant) ? '1' : '0';
        final delivery = analyzePresents(runs, [
          for (final r in runs)
            for (int j = 0; j < 1200; j++)
              Present(
                r.samples.first.qpc! + (j * 1000000 / 60).round(),
                'chain',
                'DXGI',
                sync,
                'mode',
                1,
                0.2,
              ),
        ], 1000000);
        final raw = StringBuffer();
        for (final r in runs) {
          final origin = r.samples.first.qpc!;
          raw.writeln('${origin - 1},nvml,800');
          for (int n = 0; n < 40; n++) {
            raw.writeln(
              '${origin + n * 500000},nvml,1100,0_engtype_3D=24,1_engtype_Copy=0',
            );
          }
          raw.writeln('${origin + 20000000},nvml,800');
        }
        m.samples = Sensor.parse(raw.toString());
        final path = await m.save(report, delivery, 1000000);
        final gpu = await File.fromUri(
          path.uri.resolve('gpu.csv'),
        ).readAsLines();
        expect(gpu.length, 121);
        expect(gpu.first, contains('engine_0_engtype_3D_pct'));
        expect(gpu.last, contains('19500.0'));
        final all = await File.fromUri(
          m.root.uri.resolve('matrix.csv'),
        ).readAsLines();
        expect(all.length, 1 + ('ABCD'.indexOf(variant) + 1) * 3);
        final headers = all.first.split(',');
        final last = all.last.replaceAll('"', '').split(',');
        expect(last.length, headers.length);
        final data = Map.fromIterables(headers, last);
        expect(data['engine'], variant);
        expect(data['phase_preserved'], 'BD'.contains(variant) ? '1' : '0');
        expect(data['sync'], sync);
        expect(data['check'], 'ok');
        expect(data['clock_p50_mhz'], '1100.0');
        expect(data['busiest_copy_p50_pct'], '0.0');
        expect(data['present_p95_ms'], '0.2');
        expect(data['display_gaps'], '0');
      }
    },
  );
  test('Missing counters are different from zeros', () async {
    final tmp = await Directory.systemTemp.createTemp();
    addTearDown(() => tmp.delete(recursive: true));
    final m = Matrix('A', tmp)..samples = Sensor.parse('101,unavailable,\n');
    final run = Run(const [
      Sample(1, 1, qpc: 100),
      Sample(1000, 1000, qpc: 1100),
    ], 60);
    await m.save(Report([run], {}, []), Presentation('unavailable'), 1000000);
    final line = (await File.fromUri(
      tmp.uri.resolve('matrix.csv'),
    ).readAsLines()).last;
    expect(line, contains('no_clock+no_load'));
    expect(line, contains('unavailable'));
  });
}
