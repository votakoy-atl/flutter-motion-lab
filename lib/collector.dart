import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'measurement.dart';
import 'presentation.dart';

const collectorName = 'PresentMon-2.6.1-x64.exe';

class Collector {
  final String _path = File(
    Platform.resolvedExecutable,
  ).parent.uri.resolve(collectorName).toFilePath();
  final String _session = 'MotionLab-$pid-${Random.secure().nextInt(1 << 32)}';
  final int Function() ticks = DynamicLibrary.executable()
      .lookupFunction<Int64 Function(), int Function()>(
        'MotionLabQpc',
        isLeaf: true,
      );
  final frequency = DynamicLibrary.executable()
      .lookupFunction<Int64 Function(), int Function()>(
        'MotionLabFrequency',
        isLeaf: true,
      )();
  Future<ProcessResult?>? _pending;
  bool _ended = false;
  String? failure;

  void start() {
    if (!File(_path).existsSync()) {
      failure = 'missing';
      return;
    }
    _pending = _run();
  }

  Future<ProcessResult?> _run() async {
    try {
      final result = await Process.run(
        _path,
        [
          '--process_id',
          '$pid',
          '--session_name',
          _session,
          '--output_stdout',
          '--no_console_stats',
          '--no_track_input',
          '--v1_metrics',
          '--qpc_time',
          '--timed',
          '75',
          '--terminate_after_timed',
          '--terminate_on_proc_exit',
        ],
        stdoutEncoding: null,
        stderrEncoding: null,
      );
      if (result.exitCode != 0 || (result.stdout as List<int>).isEmpty) {
        failure = 'unavailable';
      }
      return result;
    } on ProcessException {
      failure = 'unavailable';
      return null;
    } finally {
      _ended = true;
    }
  }

  // Never terminate another session or change machine-wide privileges.
  Future<void> cancel() async {
    if (_pending == null || _ended) return;
    try {
      await Process.run(
        _path,
        ['--session_name', _session, '--terminate_existing_session'],
        stdoutEncoding: null,
        stderrEncoding: null,
      ).timeout(const Duration(seconds: 5));
    } on Exception {
      // The original trace is also bounded by --timed and process exit.
    }
  }

  Future<Presentation> finish(List<Run> runs) async {
    try {
      final result = await _pending?.timeout(const Duration(seconds: 12));
      if (result == null || failure != null) {
        return Presentation(failure ?? 'unavailable');
      }
      final raw = latin1.decode(result.stdout as List<int>);
      final warnings = latin1
          .decode(result.stderr as List<int>)
          .replaceAll('\u0000', '');
      return analyzePresents(
        runs,
        parsePresents(raw, pid),
        frequency,
        warning: RegExp(
          r'lost|failed|error|denied',
          caseSensitive: false,
        ).hasMatch(warnings),
      );
    } on TimeoutException {
      unawaited(cancel());
      return Presentation('timeout');
    } on FormatException {
      return Presentation('invalid');
    }
  }
}
