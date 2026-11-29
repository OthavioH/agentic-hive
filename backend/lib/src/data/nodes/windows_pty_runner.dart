import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/nodes/pty_session_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/pty_session.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

const int _procThreadAttributePseudoConsole = 0x00020016;
const int _extendedStartupInfoPresent = 0x00080000;
const int _createUnicodeEnvironment = 0x00000400;
const int _createSuspended = 0x00000004;
const int _startfUseStdHandles = 0x00000100;
const int _infinite = 0xFFFFFFFF;
const int _invalidHandleValue = -1;

final class _StartupInfoW extends Struct {
  @Uint32()
  external int cb;

  external Pointer<Utf16> lpReserved;
  external Pointer<Utf16> lpDesktop;
  external Pointer<Utf16> lpTitle;

  @Uint32()
  external int dwX;
  @Uint32()
  external int dwY;
  @Uint32()
  external int dwXSize;
  @Uint32()
  external int dwYSize;
  @Uint32()
  external int dwXCountChars;
  @Uint32()
  external int dwYCountChars;
  @Uint32()
  external int dwFillAttribute;
  @Uint32()
  external int dwFlags;

  @Uint16()
  external int wShowWindow;
  @Uint16()
  external int cbReserved2;

  external Pointer<Uint8> lpReserved2;

  @IntPtr()
  external int hStdInput;
  @IntPtr()
  external int hStdOutput;
  @IntPtr()
  external int hStdError;
}

final class _StartupInfoExW extends Struct {
  external _StartupInfoW startupInfo;
  external Pointer<Void> lpAttributeList;
}

final class _ProcessInformation extends Struct {
  @IntPtr()
  external int hProcess;
  @IntPtr()
  external int hThread;

  @Uint32()
  external int dwProcessId;
  @Uint32()
  external int dwThreadId;
}

typedef _CreatePipeNative = Int32 Function(
  Pointer<IntPtr> hReadPipe,
  Pointer<IntPtr> hWritePipe,
  Pointer<Void> lpPipeAttributes,
  Uint32 nSize,
);
typedef _CreatePipeDart = int Function(
  Pointer<IntPtr> hReadPipe,
  Pointer<IntPtr> hWritePipe,
  Pointer<Void> lpPipeAttributes,
  int nSize,
);

typedef _CreatePseudoConsoleNative = Int32 Function(
  Uint32 size,
  IntPtr hInput,
  IntPtr hOutput,
  Uint32 dwFlags,
  Pointer<IntPtr> phPC,
);
typedef _CreatePseudoConsoleDart = int Function(
  int size,
  int hInput,
  int hOutput,
  int dwFlags,
  Pointer<IntPtr> phPC,
);

typedef _ResizePseudoConsoleNative = Int32 Function(IntPtr hPC, Uint32 size);
typedef _ResizePseudoConsoleDart = int Function(int hPC, int size);

typedef _ClosePseudoConsoleNative = Void Function(IntPtr hPC);
typedef _ClosePseudoConsoleDart = void Function(int hPC);

typedef _InitProcThreadAttrListNative = Int32 Function(
  Pointer<Void> lpAttributeList,
  Uint32 dwAttributeCount,
  Uint32 dwFlags,
  Pointer<UintPtr> lpSize,
);
typedef _InitProcThreadAttrListDart = int Function(
  Pointer<Void> lpAttributeList,
  int dwAttributeCount,
  int dwFlags,
  Pointer<UintPtr> lpSize,
);

typedef _UpdateProcThreadAttrNative = Int32 Function(
  Pointer<Void> lpAttributeList,
  Uint32 dwFlags,
  UintPtr attribute,
  Pointer<Void> lpValue,
  UintPtr cbSize,
  Pointer<Void> lpPreviousValue,
  Pointer<UintPtr> lpReturnSize,
);
typedef _UpdateProcThreadAttrDart = int Function(
  Pointer<Void> lpAttributeList,
  int dwFlags,
  int attribute,
  Pointer<Void> lpValue,
  int cbSize,
  Pointer<Void> lpPreviousValue,
  Pointer<UintPtr> lpReturnSize,
);

typedef _DeleteProcThreadAttrListNative = Void Function(
  Pointer<Void> lpAttributeList,
);
typedef _DeleteProcThreadAttrListDart = void Function(
  Pointer<Void> lpAttributeList,
);

typedef _CreateProcessWNative = Int32 Function(
  Pointer<Utf16> lpApplicationName,
  Pointer<Utf16> lpCommandLine,
  Pointer<Void> lpProcessAttributes,
  Pointer<Void> lpThreadAttributes,
  Int32 bInheritHandles,
  Uint32 dwCreationFlags,
  Pointer<Void> lpEnvironment,
  Pointer<Utf16> lpCurrentDirectory,
  Pointer<_StartupInfoExW> lpStartupInfo,
  Pointer<_ProcessInformation> lpProcessInformation,
);
typedef _CreateProcessWDart = int Function(
  Pointer<Utf16> lpApplicationName,
  Pointer<Utf16> lpCommandLine,
  Pointer<Void> lpProcessAttributes,
  Pointer<Void> lpThreadAttributes,
  int bInheritHandles,
  int dwCreationFlags,
  Pointer<Void> lpEnvironment,
  Pointer<Utf16> lpCurrentDirectory,
  Pointer<_StartupInfoExW> lpStartupInfo,
  Pointer<_ProcessInformation> lpProcessInformation,
);

typedef _ResumeThreadNative = Uint32 Function(IntPtr hThread);
typedef _ResumeThreadDart = int Function(int hThread);

typedef _ReadFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);
typedef _ReadFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);

typedef _WriteFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);

typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

typedef _WaitForSingleObjectNative = Uint32 Function(
  IntPtr hHandle,
  Uint32 dwMilliseconds,
);
typedef _WaitForSingleObjectDart = int Function(
  int hHandle,
  int dwMilliseconds,
);

typedef _GetExitCodeProcessNative = Int32 Function(
  IntPtr hProcess,
  Pointer<Uint32> lpExitCode,
);
typedef _GetExitCodeProcessDart = int Function(
  int hProcess,
  Pointer<Uint32> lpExitCode,
);

typedef _TerminateProcessNative = Int32 Function(
  IntPtr hProcess,
  Uint32 uExitCode,
);
typedef _TerminateProcessDart = int Function(int hProcess, int uExitCode);

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

typedef _CancelIoExNative = Int32 Function(
  IntPtr hFile,
  Pointer<Void> lpOverlapped,
);
typedef _CancelIoExDart = int Function(int hFile, Pointer<Void> lpOverlapped);

final class _Kernel32 {
  new _() {
    final lib = DynamicLibrary.open('kernel32.dll');
    createPipe = lib.lookupFunction<_CreatePipeNative, _CreatePipeDart>(
      'CreatePipe',
    );
    createPseudoConsole = lib
        .lookupFunction<_CreatePseudoConsoleNative, _CreatePseudoConsoleDart>(
          'CreatePseudoConsole',
        );
    resizePseudoConsole = lib
        .lookupFunction<_ResizePseudoConsoleNative, _ResizePseudoConsoleDart>(
          'ResizePseudoConsole',
        );
    closePseudoConsole = lib
        .lookupFunction<_ClosePseudoConsoleNative, _ClosePseudoConsoleDart>(
          'ClosePseudoConsole',
        );
    initAttrList = lib
        .lookupFunction<
          _InitProcThreadAttrListNative,
          _InitProcThreadAttrListDart
        >('InitializeProcThreadAttributeList');
    updateAttrList = lib
        .lookupFunction<_UpdateProcThreadAttrNative, _UpdateProcThreadAttrDart>(
          'UpdateProcThreadAttribute',
        );
    deleteAttrList = lib
        .lookupFunction<
          _DeleteProcThreadAttrListNative,
          _DeleteProcThreadAttrListDart
        >('DeleteProcThreadAttributeList');
    createProcessW = lib
        .lookupFunction<_CreateProcessWNative, _CreateProcessWDart>(
          'CreateProcessW',
        );
    resumeThread = lib.lookupFunction<_ResumeThreadNative, _ResumeThreadDart>(
      'ResumeThread',
    );
    readFile = lib.lookupFunction<_ReadFileNative, _ReadFileDart>('ReadFile');
    writeFile = lib.lookupFunction<_WriteFileNative, _WriteFileDart>(
      'WriteFile',
    );
    closeHandle = lib.lookupFunction<_CloseHandleNative, _CloseHandleDart>(
      'CloseHandle',
    );
    waitForSingleObject = lib
        .lookupFunction<_WaitForSingleObjectNative, _WaitForSingleObjectDart>(
          'WaitForSingleObject',
        );
    getExitCodeProcess = lib
        .lookupFunction<_GetExitCodeProcessNative, _GetExitCodeProcessDart>(
          'GetExitCodeProcess',
        );
    terminateProcess = lib
        .lookupFunction<_TerminateProcessNative, _TerminateProcessDart>(
          'TerminateProcess',
        );
    getLastError = lib.lookupFunction<_GetLastErrorNative, _GetLastErrorDart>(
      'GetLastError',
    );
    cancelIoEx = lib.lookupFunction<_CancelIoExNative, _CancelIoExDart>(
      'CancelIoEx',
    );
  }

  static final _Kernel32 instance = ._();

  late final _CreatePipeDart createPipe;
  late final _CreatePseudoConsoleDart createPseudoConsole;
  late final _ResizePseudoConsoleDart resizePseudoConsole;
  late final _ClosePseudoConsoleDart closePseudoConsole;
  late final _InitProcThreadAttrListDart initAttrList;
  late final _UpdateProcThreadAttrDart updateAttrList;
  late final _DeleteProcThreadAttrListDart deleteAttrList;
  late final _CreateProcessWDart createProcessW;
  late final _ResumeThreadDart resumeThread;
  late final _ReadFileDart readFile;
  late final _WriteFileDart writeFile;
  late final _CloseHandleDart closeHandle;
  late final _WaitForSingleObjectDart waitForSingleObject;
  late final _GetExitCodeProcessDart getExitCodeProcess;
  late final _TerminateProcessDart terminateProcess;
  late final _GetLastErrorDart getLastError;
  late final _CancelIoExDart cancelIoEx;
}

int _packCoord(int cols, int rows) {
  final c = cols.clamp(1, 65535);
  final r = rows.clamp(1, 65535);
  return (r << 16) | (c & 0xFFFF);
}

void _pipeReaderIsolate(({int handle, SendPort port}) args) {
  final k32 = _Kernel32.instance;
  const bufSize = 4096;
  final buffer = calloc<Uint8>(bufSize);
  final bytesRead = calloc<Uint32>();
  args.port.send(true);
  try {
    while (true) {
      final ok = k32.readFile(args.handle, buffer, bufSize, bytesRead, nullptr);
      final count = bytesRead.value;
      if (ok == 0 || count == 0) {
        break;
      }
      args.port.send(Uint8List.fromList(buffer.asTypedList(count)));
    }
  } finally {
    calloc
      ..free(buffer)
      ..free(bytesRead);
    args.port.send(null);
  }
}

void _pipeWriterIsolate(({int handle, SendPort port}) args) {
  final k32 = _Kernel32.instance;
  final rx = ReceivePort();
  args.port.send(rx.sendPort);
  const chunkSize = 4096;
  final buf = calloc<Uint8>(chunkSize);
  final written = calloc<Uint32>();
  void cleanup() {
    calloc
      ..free(buf)
      ..free(written);
    args.port.send(null);
  }

  rx.listen((message) {
    if (message == null) {
      rx.close();
      return;
    }
    final bytes = message as Uint8List;
    var offset = 0;
    while (offset < bytes.length) {
      final len = (bytes.length - offset) > chunkSize
          ? chunkSize
          : (bytes.length - offset);
      buf.asTypedList(len).setRange(0, len, bytes, offset);
      var chunkOffset = 0;
      while (chunkOffset < len) {
        final ok = k32.writeFile(
          args.handle,
          buf + chunkOffset,
          len - chunkOffset,
          written,
          nullptr,
        );
        if (ok == 0 || written.value == 0) {
          rx.close();
          return;
        }
        chunkOffset += written.value;
      }
      offset += len;
    }
  }, onDone: cleanup);
}

int _waitForProcessExitIsolate(int processHandle) {
  final k32 = _Kernel32.instance;
  k32.waitForSingleObject(processHandle, _infinite);
  final codePtr = calloc<Uint32>();
  try {
    if (k32.getExitCodeProcess(processHandle, codePtr) != 0) {
      return codePtr.value;
    }
    return -1;
  } finally {
    calloc.free(codePtr);
  }
}

final class _WindowsPtyChild extends PtyChildSession {
  new({
    required super.key,
    required this.pid,
    required this._hPC,
    required this._hInputWrite,
    required this._hOutputRead,
    required this._hProcess,
    required this._hThread,
  });

  @override
  final int pid;
  int _hPC;
  int _hInputWrite;
  int _hOutputRead;
  int _hProcess;
  int _hThread;
  bool _resumed = false;

  @override
  bool get canWriteInput =>
      _hInputWrite != 0 && _hInputWrite != _invalidHandleValue;

  @override
  Future<int> runExitWaiter(PtyIsolateSpawner spawner) {
    final processHandle = _hProcess;
    return spawner.run(
      () => _waitForProcessExitIsolate(processHandle),
      role: PtyIsolateSpawner.waiter,
    );
  }

  @override
  Future<int?> reapWithoutWaiter(Duration timeout) async {
    if (_hProcess == 0 || _hProcess == _invalidHandleValue) return null;
    final k32 = _Kernel32.instance;
    final codePtr = calloc<Uint32>();
    final deadline = DateTime.now().add(timeout);
    try {
      while (true) {
        if (k32.waitForSingleObject(_hProcess, 0) == 0) {
          if (k32.getExitCodeProcess(_hProcess, codePtr) != 0) {
            return codePtr.value;
          }
          return -1;
        }
        if (DateTime.now().isAfter(deadline)) return null;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    } finally {
      calloc.free(codePtr);
    }
  }

  @override
  Future<Isolate> spawnReader(
    PtyIsolateSpawner spawner,
    SendPort dataPort, {
    required SendPort onError,
    required SendPort onExit,
  }) => spawner.spawn(
    _pipeReaderIsolate,
    (handle: _hOutputRead, port: dataPort),
    role: PtyIsolateSpawner.reader,
    onError: onError,
    onExit: onExit,
  );

  @override
  Future<Isolate> spawnWriter(
    PtyIsolateSpawner spawner,
    SendPort dataPort, {
    required SendPort onError,
    required SendPort onExit,
  }) => spawner.spawn(
    _pipeWriterIsolate,
    (handle: _hInputWrite, port: dataPort),
    role: PtyIsolateSpawner.writer,
    onError: onError,
    onExit: onExit,
  );

  @override
  void forceKill() {
    if (_hProcess != 0 && _hProcess != _invalidHandleValue) {
      _Kernel32.instance.terminateProcess(_hProcess, 1);
    }
  }

  @override
  void resumeChild() {
    if (_resumed) return;
    _resumed = true;
    if (_hThread != 0 && _hThread != _invalidHandleValue) {
      _Kernel32.instance
        ..resumeThread(_hThread)
        ..closeHandle(_hThread);
      _hThread = 0;
    }
  }

  @override
  Future<void> closeInput() async {
    final k32 = _Kernel32.instance;
    if (_hPC != 0) {
      k32.closePseudoConsole(_hPC);
      _hPC = 0;
    }
    await closeWriter();
    if (_hInputWrite != 0 && _hInputWrite != _invalidHandleValue) {
      k32.closeHandle(_hInputWrite);
      _hInputWrite = 0;
    }
  }

  @override
  void interruptReader() {
    if (_hOutputRead != 0 && _hOutputRead != _invalidHandleValue) {
      _Kernel32.instance.cancelIoEx(_hOutputRead, nullptr);
    }
  }

  void _closeProcessHandle() {
    if (_hProcess != 0 && _hProcess != _invalidHandleValue) {
      _Kernel32.instance.closeHandle(_hProcess);
      _hProcess = 0;
    }
  }

  @override
  void closeHandles({Future<Object?>? pendingWaiter}) {
    final k32 = _Kernel32.instance;
    if (!_resumed && _hThread != 0 && _hThread != _invalidHandleValue) {
      k32.closeHandle(_hThread);
      _hThread = 0;
    }
    if (_hOutputRead != 0 && _hOutputRead != _invalidHandleValue) {
      k32.closeHandle(_hOutputRead);
      _hOutputRead = 0;
    }
    if (pendingWaiter != null) {
      unawaited(pendingWaiter.whenComplete(_closeProcessHandle));
    } else {
      _closeProcessHandle();
    }
  }

  @override
  Future<void> resize(int cols, int rows) async {
    if (!isActive || _hPC == 0 || cols <= 0 || rows <= 0) return;
    _Kernel32.instance.resizePseudoConsole(_hPC, _packCoord(cols, rows));
  }
}

/// Windows ConPTY implementation of [PtyRunner] using `dart:ffi`
/// (`CreatePseudoConsole` + `STARTUPINFOEXW` + `ProcessTreeTracker`).
final class WindowsPtyRunner extends PtySessionRunner {
  /// Creates a Windows ConPTY runner.
  const new({
    super.processTracker,
    super.processTreeKiller,
    super.sessionRegistry,
    super.maxOutputLength,
    super.drainTimeout,
    super.initialInputDelay,
    super.isolateStartupTimeout,
    super.isolateSpawner,
  });

  /// Default retained stdout cap (1 MiB of characters).
  static const int defaultMaxOutputLength =
      PtySessionRunner.defaultMaxOutputLength;

  /// Default maximum time to wait for PTY output drain after exit.
  static const Duration defaultDrainTimeout =
      PtySessionRunner.defaultDrainTimeout;

  /// Default brief startup delay before writing [PtyInvocation.initialInput]
  /// so the child console/TUI has initialized its input mode.
  static const Duration defaultInitialInputDelay =
      PtySessionRunner.defaultInitialInputDelay;

  /// Default maximum time to wait for reader/writer isolate startup readiness.
  static const Duration defaultIsolateStartupTimeout =
      PtySessionRunner.defaultIsolateStartupTimeout;

  @override
  Future<Result<PtyChildSession>> spawnChild(
    PtyInvocation invocation,
    PtySessionKey key,
  ) async {
    final k32 = _Kernel32.instance;
    final hInputReadPtr = calloc<IntPtr>();
    final hInputWritePtr = calloc<IntPtr>();
    final hOutputReadPtr = calloc<IntPtr>();
    final hOutputWritePtr = calloc<IntPtr>();
    final hPcPtr = calloc<IntPtr>();

    var hInputRead = 0;
    var hInputWrite = 0;
    var hOutputRead = 0;
    var hOutputWrite = 0;
    var hPC = 0;

    try {
      if (k32.createPipe(hInputReadPtr, hInputWritePtr, nullptr, 0) == 0 ||
          k32.createPipe(hOutputReadPtr, hOutputWritePtr, nullptr, 0) == 0) {
        final err = k32.getLastError();
        return FailureResult(
          NodeExecutionFailure(
            'Failed to create ConPTY pipes (Win32 error $err).',
          ),
        );
      }
      hInputRead = hInputReadPtr.value;
      hInputWrite = hInputWritePtr.value;
      hOutputRead = hOutputReadPtr.value;
      hOutputWrite = hOutputWritePtr.value;

      final hr = k32.createPseudoConsole(
        _packCoord(invocation.cols, invocation.rows),
        hInputRead,
        hOutputWrite,
        0,
        hPcPtr,
      );
      if (hr != 0) {
        final hex = hr.toRadixString(16);
        return FailureResult(
          NodeExecutionFailure(
            'CreatePseudoConsole failed with HRESULT 0x$hex.',
          ),
        );
      }
      hPC = hPcPtr.value;

      // Close the child-side pipe ends in the parent so closing ConPTY sends
      // EOF to hOutputRead.
      k32.closeHandle(hInputRead);
      hInputRead = 0;
      k32.closeHandle(hOutputWrite);
      hOutputWrite = 0;
    } finally {
      calloc
        ..free(hInputReadPtr)
        ..free(hInputWritePtr)
        ..free(hOutputReadPtr)
        ..free(hOutputWritePtr)
        ..free(hPcPtr);
      if (hPC == 0) {
        if (hInputRead != 0) k32.closeHandle(hInputRead);
        if (hInputWrite != 0) k32.closeHandle(hInputWrite);
        if (hOutputRead != 0) k32.closeHandle(hOutputRead);
        if (hOutputWrite != 0) k32.closeHandle(hOutputWrite);
      }
    }

    final mergedEnv = _mergeWindowsEnvironment(invocation.environment);
    final cmdLine = _resolveWindowsCommandLine(
      invocation.executable,
      invocation.arguments,
      workingDirectory: invocation.workingDirectory,
      env: mergedEnv,
    );

    final attrSizePtr = calloc<UintPtr>();
    Pointer<Void> attrList = nullptr;
    final siEx = calloc<_StartupInfoExW>();
    final pi = calloc<_ProcessInformation>();
    final cmdLinePtr = cmdLine.toNativeUtf16();
    final cwdPtr = invocation.workingDirectory.toNativeUtf16();
    final envBlockPtr = _buildEnvironmentBlockFromMerged(mergedEnv);

    var hProcess = 0;
    var hThread = 0;
    var pid = 0;

    try {
      k32.initAttrList(nullptr, 1, 0, attrSizePtr);
      attrList = calloc<Uint8>(attrSizePtr.value).cast<Void>();
      if (k32.initAttrList(attrList, 1, 0, attrSizePtr) == 0) {
        return FailureResult(
          NodeExecutionFailure(
            'InitializeProcThreadAttributeList failed (Win32 error '
            '${k32.getLastError()}).',
          ),
        );
      }
      if (k32.updateAttrList(
            attrList,
            0,
            _procThreadAttributePseudoConsole,
            Pointer<Void>.fromAddress(hPC),
            sizeOf<IntPtr>(),
            nullptr,
            nullptr,
          ) ==
          0) {
        return FailureResult(
          NodeExecutionFailure(
            'UpdateProcThreadAttribute failed (Win32 error '
            '${k32.getLastError()}).',
          ),
        );
      }

      siEx.ref.startupInfo.cb = sizeOf<_StartupInfoExW>();
      siEx.ref.startupInfo.dwFlags = _startfUseStdHandles;
      siEx.ref.lpAttributeList = attrList;

      const flags =
          _extendedStartupInfoPresent |
          _createUnicodeEnvironment |
          _createSuspended;
      final created = k32.createProcessW(
        nullptr,
        cmdLinePtr,
        nullptr,
        nullptr,
        0,
        flags,
        envBlockPtr,
        cwdPtr,
        siEx,
        pi,
      );
      if (created == 0) {
        final err = k32.getLastError();
        return FailureResult(
          NodeExecutionFailure(
            'Failed to start "${invocation.executable}" in ConPTY '
            '(Win32 error $err).',
          ),
        );
      }

      hProcess = pi.ref.hProcess;
      hThread = pi.ref.hThread;
      pid = pi.ref.dwProcessId;
    } finally {
      if (attrList != nullptr) {
        k32.deleteAttrList(attrList);
        calloc.free(attrList);
      }
      calloc
        ..free(attrSizePtr)
        ..free(siEx)
        ..free(pi)
        ..free(cmdLinePtr)
        ..free(cwdPtr)
        ..free(envBlockPtr);

      if (hProcess == 0) {
        k32
          ..closePseudoConsole(hPC)
          ..closeHandle(hInputWrite)
          ..closeHandle(hOutputRead);
      }
    }

    return Success(
      _WindowsPtyChild(
        key: key,
        pid: pid,
        hPC: hPC,
        hInputWrite: hInputWrite,
        hOutputRead: hOutputRead,
        hProcess: hProcess,
        hThread: hThread,
      ),
    );
  }
}

String _buildCommandLine(String executable, List<String> arguments) {
  final parts = <String>[_quoteWinArg(executable)];
  for (final arg in arguments) {
    parts.add(_quoteWinArg(arg));
  }
  return parts.join(' ');
}

String _quoteWinArg(String arg) {
  if (arg.isNotEmpty &&
      !arg.contains(' ') &&
      !arg.contains('\t') &&
      !arg.contains('"')) {
    return arg;
  }
  final buffer = StringBuffer('"');
  var backslashes = 0;
  for (var i = 0; i < arg.length; i++) {
    final ch = arg[i];
    if (ch == r'\') {
      backslashes++;
    } else if (ch == '"') {
      buffer
        ..write(r'\' * (backslashes * 2 + 1))
        ..write('"');
      backslashes = 0;
    } else {
      if (backslashes > 0) {
        buffer.write(r'\' * backslashes);
        backslashes = 0;
      }
      buffer.write(ch);
    }
  }
  if (backslashes > 0) {
    buffer.write(r'\' * (backslashes * 2));
  }
  buffer.write('"');
  return buffer.toString();
}

Map<String, String> _mergeWindowsEnvironment(Map<String, String> overrides) {
  final merged = LinkedHashMap<String, String>(
    equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
    hashCode: (key) => key.toLowerCase().hashCode,
  );
  for (final entry in Platform.environment.entries) {
    merged[entry.key] = entry.value;
  }
  for (final entry in overrides.entries) {
    merged
      ..remove(entry.key)
      ..[entry.key] = entry.value;
  }
  return merged;
}

String _resolveWindowsCommandLine(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
  required Map<String, String> env,
}) {
  final resolved = resolveWindowsExecutable(
    executable,
    workingDirectory: workingDirectory,
    env: env,
  );
  final target = resolved ?? executable;
  final ext = p.extension(target).toLowerCase();
  if (ext == '.cmd' || ext == '.bat') {
    final comSpec = env['ComSpec'] ?? 'cmd.exe';
    final inner = _buildCommandLine(target, arguments);
    return '${_quoteWinArg(comSpec)} /d /s /c "$inner"';
  }
  return _buildCommandLine(target, arguments);
}

/// Resolves [executable] on Windows using `PATHEXT` and `PATH`
/// (case-insensitively), returning `null` if no matching file exists.
///
/// An extensionless name only matches through `PATHEXT`; an extensionless
/// file is never returned because Windows cannot execute it.
String? resolveWindowsExecutable(
  String executable, {
  required String workingDirectory,
  required Map<String, String> env,
}) {
  final pathExtRaw = env['PATHEXT'] ?? '.COM;.EXE;.BAT;.CMD';
  final extensions = pathExtRaw
      .split(';')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  String? tryCandidate(String basePath) {
    if (p.extension(basePath).isNotEmpty) {
      return File(basePath).existsSync() ? basePath : null;
    }
    for (final ext in extensions) {
      final withExt = '$basePath$ext';
      if (File(withExt).existsSync()) return withExt;
    }
    return null;
  }

  if (executable.contains(r'\') || executable.contains('/')) {
    final candidate = p.isAbsolute(executable)
        ? executable
        : p.join(workingDirectory, executable);
    return tryCandidate(candidate);
  }

  final inCwd = tryCandidate(p.join(workingDirectory, executable));
  if (inCwd != null) return inCwd;

  final pathVar = env['PATH'] ?? '';
  for (final dir in pathVar.split(';')) {
    if (dir.isEmpty) continue;
    final found = tryCandidate(p.join(dir, executable));
    if (found != null) return found;
  }
  return null;
}

Pointer<Void> _buildEnvironmentBlockFromMerged(Map<String, String> merged) {
  final sortedEntries = merged.entries.toList()
    ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
  final buffer = StringBuffer();
  for (final entry in sortedEntries) {
    buffer
      ..write(entry.key)
      ..write('=')
      ..write(entry.value)
      ..writeCharCode(0);
  }
  buffer.writeCharCode(0);
  final units = buffer.toString().codeUnits;
  final ptr = calloc<Uint16>(units.length);
  ptr.asTypedList(units.length).setAll(0, units);
  return ptr.cast<Void>();
}
