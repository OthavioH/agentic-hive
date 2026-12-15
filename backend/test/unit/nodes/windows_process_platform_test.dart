@TestOn('windows')
library;

import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:test/test.dart';

void main() {
  group('WindowsProcessPlatform.terminateTree', () {
    test('falls back to SIGKILL when taskkill exits non-zero', () async {
      final process = await Process.start('cmd', const ['/c', 'exit', '0']);
      await process.exitCode;

      final wrapper = _RecordingProcess(process.pid);
      await const WindowsProcessPlatform().terminateTree(wrapper);

      expect(wrapper.killSignals, [ProcessSignal.sigkill]);
    });
  });
}

final class _RecordingProcess implements Process {
  new(this.pid);

  @override
  final int pid;

  final List<ProcessSignal> killSignals = [];

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killSignals.add(signal);
    return true;
  }

  @override
  Future<int> get exitCode => throw UnimplementedError();

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => throw UnimplementedError();

  @override
  Stream<List<int>> get stderr => throw UnimplementedError();
}
