import 'dart:io';
import 'dart:ui';
import 'package:flutter_motion_lab/measurement.dart';
import 'package:flutter_test/flutter_test.dart';

FrameTiming timing(int t) => FrameTiming(
  vsyncStart: t,
  buildStart: t + 1,
  buildFinish: t + 12001,
  rasterStart: t + 12002,
  rasterFinish: t + 13002,
  rasterFinishWallTime: 0,
);

void main() {
  test('Positions do not depend on previous frames', () {
    for (var lane = 0; lane < 3; lane++) {
      expect(topAt(50000, 828, lane) - topAt(0, 828, lane), closeTo(15, 1e-8));
      expect(topAt(3000000, 828, lane), closeTo(topAt(0, 828, lane), 1e-8));
    }
  });
  test('Inclusive tolerance and nearest rank', () {
    final s = Stats([7999, 8000, 12000, 12001], 100);
    expect(s.fields, [1, 1, 12001, 12001, 12001]);
    expect(Stats(List.generate(100, (i) => 100 - i), 60).p99, 99);
  });
  final run = Run(const [
    Sample(400, 10),
    Sample(10400, 7010),
    Sample(20400, 20010),
  ], 100);
  test('Two independent clocks and exact timing matches', () {
    expect(run.clockStats.short + run.clockStats.long, 0);
    expect(run.realStats.fields, [1, 1, 13000, 13000, 13000]);
    expect(run.fps, 100);
    final r = Report([run], {}, [timing(400), timing(10400), timing(20401)]);
    final row = r.summary().trim().split('\n').last.split(',');
    expect(row.length, 18);
    expect(row.sublist(15), ['1', '1', '0']);
    expect(r.detail().split('\n')[1], '1,0,0,0,,,,,12000,1000,13002,,,');
    expect(r.detail().trim().endsWith('"long",,,,,,'), isTrue);
  });
  test('Ambiguous timestamps are never assigned', () {
    final repeated = Run(const [
      Sample(1, 0),
      Sample(1, 100),
      Sample(2, 200),
    ], 60);
    final r = Report([repeated], {}, [timing(1), timing(2), timing(2)]);
    expect(r.matches, isEmpty);
    expect(r.summary().trim().endsWith(',0,,'), isTrue);
  });
  test('Results follow the executable, including spaces and Unicode', () async {
    final temp = await Directory.systemTemp.createTemp();
    addTearDown(() => temp.delete(recursive: true));
    final kit = Directory.fromUri(temp.uri.resolve('Motion Lab Ω %231/'));
    final exe = File.fromUri(kit.uri.resolve('flutter_motion_lab.exe'));
    final parent = resultsDirectory(exe.path);
    final folder = await Report([run], {}, []).export(parent);
    expect(
      folder.parent.parent.path,
      kit.path.replaceFirst(RegExp(r'[\\/]+$'), ''),
    );
    expect(
      folder.parent.uri.pathSegments.where((s) => s.isNotEmpty).last,
      'Results',
    );
    expect(
      await File.fromUri(folder.uri.resolve('summary.csv')).exists(),
      isTrue,
    );
  });
  test('Separate exports, safe text fields and write failure', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final r = Report([run], {'adapter': '=A,"B"\n'}, []);
    final a = await r.export(dir), b = await r.export(dir);
    expect(a.path, isNot(b.path));
    expect(
      await File('${a.path}/environment.csv').readAsString(),
      contains("'=A,\"\"B\"\" "),
    );
    final summary = File('${a.path}/summary.csv');
    expect(await summary.readAsString(), r.summary());
    expect(await File('${a.path}/frames.csv').readAsString(), r.detail());
    await expectLater(
      r.export(Directory(summary.path)),
      throwsA(isA<FileSystemException>()),
    );
  });
}
