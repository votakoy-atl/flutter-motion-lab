import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_motion_lab/main.dart';
import 'package:flutter_motion_lab/matrix.dart';
import 'package:flutter_motion_lab/collector.dart';
import 'package:flutter_motion_lab/presentation.dart';
import 'package:flutter_motion_lab/measurement.dart';
import 'package:flutter_test/flutter_test.dart';

class TestCollector implements Collector {
  TestCollector(this.ticks);
  @override
  final int Function() ticks;
  @override
  final frequency = 1000000;
  @override
  String? failure;
  @override
  void start() {}
  @override
  Future<void> cancel() async {}
  @override
  Future<Presentation> finish(List<Run> runs) async =>
      Presentation('unavailable');
}

void main() {
  testWidgets('Only A waits for Start and a focus reset stops sampling', (
    tester,
  ) async {
    addTearDown(() {
      matrix = null;
    });
    var started = 0, stopped = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('motion_lab/display'),
      (call) async {
        if (call.method == 'monitorStart') started++;
        if (call.method == 'monitorStop') stopped++;
        return null;
      },
    );
    for (final engine in 'ABCD'.split('')) {
      matrix = Matrix(engine, Directory('unused'));
      await tester.pumpWidget(
        MotionLab(
          key: ValueKey(engine),
          diagnostic: () => TestCollector(() => 1),
        ),
      );
      if (engine == 'A') {
        await tester.pump(const Duration(seconds: 3));
        expect(started, 0);
        expect(find.textContaining('12 runs'), findsOneWidget);
        await tester.ensureVisible(find.text('Start'));
        await tester.pump();
        await tester.tap(find.text('Start'));
      } else {
        expect(find.text('Start'), findsNothing);
      }
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('Warming up'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(stopped, started);
      await tester.pumpWidget(const SizedBox());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    expect(started, 4);
  });
  testWidgets('Late maximize, DPI and focus settle before sampling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('motion_lab/display'),
      (call) async => 'Test GPU',
    );
    var started = 0;
    var clock = 0;
    await tester.pumpWidget(
      MotionLab(
        clock: () => clock,
        diagnostic: () {
          started++;
          return TestCollector(() => clock + 100);
        },
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(started, 0);
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1600, 900);
    await tester.pump(const Duration(milliseconds: 500));
    expect(started, 0);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(started, 1);
    expect(find.text('Warming up'), findsOneWidget);
    tester.view.devicePixelRatio = 1.25;
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 2));
    expect(started, 1);
    expect(find.text('Waiting for window'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(started, 2);
    expect(find.text('Warming up'), findsOneWidget);
    clock = warmupUs;
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Measuring'), findsOneWidget);
    tester.binding.handleMetricsChanged();
    await tester.pump();
    expect(find.text('Measuring'), findsOneWidget);
    tester.view.physicalSize = const Size(1580, 900);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Window or display changed.'), findsOneWidget);
    expect(started, 2);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [
    const Size(1280, 720),
    const Size(800, 600),
    const Size(390, 700),
  ]) {
    testWidgets('Automatic series, export and restart at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final folder = Directory('Motion Lab Ω/Results/run-123').absolute;
      String? opened;
      var gpuReads = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('motion_lab/display'),
        (call) async {
          if (call.method == 'adapter') return 'Test GPU';
          if (call.method == 'renderAdapter') {
            gpuReads++;
            if (size.width == 390) throw PlatformException(code: 'unavailable');
            return {
              'name': 'Discrete GPU',
              'vendor': 4318,
              'device': 123,
              'high': 0,
              'low': size.width == 800 && gpuReads >= 3 ? 2 : 1,
            };
          }
          expect(call.method, 'openResults');
          opened = call.arguments as String;
          if (size.width == 800) throw PlatformException(code: 'open_failed');
          return null;
        },
      );
      int clock = 0;
      Report? saved;
      await tester.pumpWidget(
        MotionLab(
          clock: () => clock,
          diagnostic: size.width == 800
              ? () => TestCollector(() => clock + 100)
              : null,
          destination: (r) async {
            saved = r;
            return folder;
          },
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.ensureVisible(find.text('Start'));
      await tester.pump();
      expect(find.text('Measuring'), findsNothing);
      gpuReads = 0;
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      for (int i = 0; i < rounds; i++) {
        expect(find.text('Warming up'), findsOneWidget);
        await tester.pump();
        clock += warmupUs;
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Measuring'), findsOneWidget);
        clock += 16000;
        await tester.pump(const Duration(milliseconds: 16));
        clock += sampleUs - 16000;
        await tester.pump(const Duration(milliseconds: 19984));
        await tester.pump();
      }
      expect(saved, isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(saved!.runs.length, 3);
      expect(gpuReads, 4);
      expect(saved!.info['display_adapter'], 'Test GPU');
      expect(find.text('Display GPU   /   Test GPU'), findsOneWidget);
      if (size.width == 1280) {
        expect(saved!.info['render_adapter'], 'Discrete GPU');
        expect(saved!.info['render_vendor_id'], '0x10DE');
        expect(saved!.info['render_device_id'], '0x007B');
        expect(find.text('Render GPU   /   Discrete GPU'), findsOneWidget);
      } else if (size.width == 800) {
        expect(saved!.info['render_adapter_status'], 'changed');
        expect(saved!.info['render_adapter_run_2_status'], 'changed');
        expect(saved!.info['render_adapter_run_3_status'], 'consistent');
        expect(saved!.info.containsKey('render_vendor_id'), isFalse);
      } else {
        expect(saved!.info['render_adapter'], 'Unknown');
        expect(find.text('Render GPU   /   Unknown'), findsOneWidget);
      }
      expect(saved!.runs.last.callback, [16000, 19984000]);
      if (size.width == 800) {
        expect(saved!.info['etw_status'], 'unavailable');
        expect(find.textContaining('ETW unavailable'), findsOneWidget);
        final ids = saved!.runs
            .expand((run) => run.samples.map((s) => s.marker!))
            .toList();
        expect(ids, orderedEquals(ids.toSet().toList()..sort()));
        expect(
          saved!.runs.first.samples.last.qpc! -
              saved!.runs.first.samples.first.qpc!,
          sampleUs,
        );
      } else {
        expect(saved!.info['etw_status'], 'off');
        expect(saved!.runs.first.samples.first.marker, isNull);
      }
      expect(find.text('Open results folder'), findsOneWidget);
      expect(find.text(folder.path), findsOneWidget);
      if (size.width >= 800) {
        await tester.ensureVisible(find.text('Open results folder'));
        await tester.pump();
        await tester.tap(find.text('Open results folder'));
        await tester.pump();
        expect(opened, folder.path);
        expect(
          find.textContaining('Could not open folder'),
          size.width == 800 ? findsOneWidget : findsNothing,
        );
      }
      await tester.tap(find.text('Run again'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Test interrupted'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      clock += warmupUs;
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Measuring'), findsOneWidget);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text('Window lost focus.'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
