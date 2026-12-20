import 'dart:io';
import 'package:flutter_motion_lab/measurement.dart';
import 'package:flutter_motion_lab/presentation.dart';
import 'package:flutter_test/flutter_test.dart';

const header =
    'ProcessID,SwapChainAddress,Runtime,SyncInterval,PresentMode,Dropped,msUntilDisplayed,QPCTime,msInPresentAPI\n';
String row(int q, {String chain = '0xABC', int drop = 0, double latency = 1}) =>
    '55,$chain,DXGI,0,Composed: Flip,$drop,$latency,$q,0.125\n';

void main() {
  final run = Run(const [
    Sample(15, 100, marker: 7, qpc: 2000000, motionUs: 3000000),
    Sample(1000015, 1000100, marker: 8, qpc: 12000000, motionUs: 4000000),
  ], 60);
  final middle = [for (int i = 4; i <= 10; i += 2) row(i * 1000000)].join();
  final csv =
      header +
      row(1999999) +
      row(2000000) +
      row(2166667, drop: 1) +
      row(2333333) +
      middle +
      row(11999000) +
      row(12000000);
  final parsed = parsePresents(csv, 55);
  test('Half-open range, display times, dropped events and privacy', () async {
    final result = analyzePresents([run], parsed, 10000000);
    expect(result.status, 'ok');
    expect(result.dropped, 1);
    expect(result.metrics.single.last, 0.125);
    expect(result.events, contains('present_api_ms'));
    expect(result.gaps, 6);
    expect(result.events!.trim().split('\n').length, 9);
    expect(result.events, isNot(contains('0xABC')));
    expect(
      result.events,
      contains('1,1,0,1,"DXGI","0","Composed: Flip",0,"1.00000",1.0'),
    );
    final report = Report(
      [run],
      {},
      [],
      events: result.events,
      presentation: result.summary,
    );
    expect(report.detail(), contains(',7,3000000,0\n'));
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final folder = await report.export(dir);
    expect(folder.listSync(), hasLength(5));
    expect(
      await File('${folder.path}/presentation.csv').readAsString(),
      result.summary,
    );
    expect(
      await File('${folder.path}/presents.csv').readAsString(),
      result.events,
    );
  });
  test(
    'Ambiguous chains, bad clocks and missing data do not report zero drops',
    () {
      for (final r in [
        analyzePresents(
          [run],
          parsePresents(csv + row(11999500, chain: '0x1234'), 55),
          10000000,
        ),
        analyzePresents([run], parsed, 20000000),
        analyzePresents([run], parsed.take(4).toList(), 10000000),
        analyzePresents([run], parsed, 10000000, warning: true),
        analyzePresents([run], [], 10000000),
      ]) {
        expect(r.status, isNot('ok'));
        expect(r.dropped, isNull);
        expect(r.gaps, isNull);
      }
    },
  );
  test('Reject foreign PID, non-integer counter or malformed events', () {
    expect(() => parsePresents(csv, 99), throwsFormatException);
    for (final bad in [
      csv.replaceFirst('1999999', '2.3'),
      csv + row(5555, drop: 2),
      csv + row(1111, latency: double.nan),
      '${csv}truncated',
    ]) {
      expect(() => parsePresents(bad, 55), throwsFormatException);
    }
  });
  test('A hole between apparently valid boundaries invalidates the run', () {
    final result = analyzePresents(
      [run],
      parsePresents(header + row(2000000) + row(11999000), 55),
      10000000,
    );
    expect(result.summary, contains('sparse'));
    expect(result.gaps, isNull);
  });
  test('Display time can coincide even when presents differ', () {
    final rows = parsePresents(
      header +
          row(2000000, latency: 11) +
          row(2100000) +
          middle +
          row(11999000),
      55,
    );
    final result = analyzePresents([run], rows, 10000000);
    expect(result.summary, contains('1,"ok",7,1,7,0,5,1,'));
  });
}
