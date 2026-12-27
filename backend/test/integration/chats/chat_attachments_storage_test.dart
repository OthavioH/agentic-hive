import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/layered_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_repository.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/agents/workspace_agent_repositories.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  late ChatService service;
  var nextId = 0;
  final now = DateTime.utc(2026, 12, 7, 12);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hive_chat_att_storage_');
    db = AppDatabase(NativeDatabase.memory());
    chatRepo = DriftChatRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
    final wsRepo = DriftWorkspaceRepository(db);
    service = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: WorktreeService(
        git: const GitClient(IoProcessRunner()),
        activeRuns: _NoActiveRuns(),
        worktreesDir: p.join(tempDir.path, 'worktrees'),
      ),
      agents: AgentService(
        LocalAgentRepository(agentsDir: p.join(tempDir.path, 'global_agents')),
        workspaces: _TestWorkspaceAgentRepositories(wsRepo),
        layer: ({required global, required workspace}) =>
            LayeredAgentRepository(global: global, workspace: workspace),
      ),
      harnesses: _FakeHarnessService([
        HarnessInfo(
          id: HarnessId.claudeCode,
          displayName: 'Claude Code',
          status: HarnessStatus.ready,
          adapterStatus: HarnessAdapterStatus.acpInUse,
          checkedAt: now,
        ),
      ]),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: const [],
      ),
      agentPrompts: const ToolAgentResolver(),
      generateId: () => 'id-${++nextId}',
      now: () => now,
    );
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('writeAttachments, deleteChat, and sweepOrphanFolders', () async {
    await service.sweepOrphanFolders();

    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final bytes = Uint8List.fromList(utf8.encode('hello'));

    final writeRes = await folderStore.writeAttachments(chat.id, [
      ('att-1.txt', bytes),
    ]);
    expect(writeRes.isSuccess, isTrue);
    final filePath = p.join(folderStore.attachmentsDir(chat.id), 'att-1.txt');
    expect(File(filePath).existsSync(), isTrue);

    final orphanDir = Directory(p.join(tempDir.path, 'chats', 'orphan-chat'))
      ..createSync(recursive: true);
    File(p.join(orphanDir.path, 'stale.txt')).writeAsStringSync('stale');

    await service.sweepOrphanFolders();
    expect(orphanDir.existsSync(), isFalse);
    expect(File(filePath).existsSync(), isTrue);

    final deleted = await service.delete(chat.id);
    expect(deleted.isSuccess, isTrue);
    expect(
      Directory(p.join(tempDir.path, 'chats', chat.id)).existsSync(),
      isFalse,
    );
  });

  test('writeAttachments failure deletes only that call files', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final existing = p.join(folderStore.attachmentsDir(chat.id), 'keep.txt');
    Directory(folderStore.attachmentsDir(chat.id)).createSync(recursive: true);
    File(existing).writeAsStringSync('keep');

    final badName = 'missing_sub${Platform.pathSeparator}bad.txt';
    final res = await folderStore.writeAttachments(chat.id, [
      ('temp-1.txt', Uint8List.fromList(utf8.encode('temp'))),
      (badName, Uint8List.fromList(utf8.encode('bad'))),
    ]);
    expect(res.isFailure, isTrue);
    expect(
      File(p.join(folderStore.attachmentsDir(chat.id), 'temp-1.txt'))
          .existsSync(),
      isFalse,
    );
    expect(File(existing).existsSync(), isTrue);
  });

  test('copyAttachment enforces ADR 0050 limits, classifies content, and '
      'leaves no temp files on failure', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final srcDir = Directory(p.join(tempDir.path, 'src'))..createSync();
    final attDir = folderStore.attachmentsDir(chat.id);

    // 1. Arbitrary binary video -> kind file, video/mp4, .mp4 extension.
    final mp4Path = p.join(srcDir.path, 'clip.mp4');
    final mp4Bytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x18, 0xFF, 0xFE]);
    File(mp4Path).writeAsBytesSync(mp4Bytes);
    final mp4Res = await folderStore.copyAttachment(
      chat.id,
      sourcePath: mp4Path,
      attachmentId: 'a-mp4',
      fileName: 'clip.mp4',
      blockBytesSoFar: 0,
      index: 1,
    );
    final mp4 = mp4Res.valueOrNull!;
    expect(mp4.kind, ChatAttachmentKind.file);
    expect(mp4.mimeType, 'video/mp4');
    expect(mp4.storedFileName, 'a-mp4.mp4');
    expect(mp4.sizeBytes, mp4Bytes.length);
    expect(File(p.join(attDir, 'a-mp4.mp4')).readAsBytesSync(), mp4Bytes);

    // 2. Spoofed binary named fake.png -> file / octet-stream / .bin.
    final fakePngPath = p.join(srcDir.path, 'fake.png');
    final zipBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0xFF]);
    File(fakePngPath).writeAsBytesSync(zipBytes);
    final fakePng = (await folderStore.copyAttachment(
      chat.id,
      sourcePath: fakePngPath,
      attachmentId: 'a-fake',
      fileName: 'fake.png',
      blockBytesSoFar: 0,
      index: 1,
    )).valueOrNull!;
    expect(fakePng.kind, ChatAttachmentKind.file);
    expect(fakePng.mimeType, ChatAttachmentLimits.octetStreamMimeType);
    expect(fakePng.storedFileName, 'a-fake.bin');

    // 3. 10 MiB + 1 B valid UTF-8 disguised as .bin -> rejected & cleaned.
    final bigTxtPath = p.join(srcDir.path, 'big.bin');
    final raf = File(bigTxtPath).openSync(mode: FileMode.write);
    final aChunk = Uint8List(64 * 1024)..fillRange(0, 64 * 1024, 0x61);
    const over10 = ChatAttachmentLimits.maxBytesEach + 1;
    for (var written = 0; written < over10; written += aChunk.length) {
      final take = (over10 - written) < aChunk.length
          ? (over10 - written)
          : aChunk.length;
      raf.writeFromSync(aChunk, 0, take);
    }
    raf.closeSync();

    final bigTxtRes = await folderStore.copyAttachment(
      chat.id,
      sourcePath: bigTxtPath,
      attachmentId: 'a-bigtxt',
      fileName: 'big.bin',
      blockBytesSoFar: 0,
      index: 1,
    );
    expect(bigTxtRes.isFailure, isTrue);
    expect(bigTxtRes.failureOrNull!.message, contains('10 MiB'));
    expect(File(p.join(attDir, 'a-bigtxt.part')).existsSync(), isFalse);

    // 4. 10 MiB + 1 B sparse binary (with 0x00) -> accepted as file, NOT text!
    final sparsePath = p.join(srcDir.path, 'data.bin');
    File(sparsePath).openSync(mode: FileMode.write)
      ..truncateSync(over10)
      ..closeSync();
    final sparseRes = await folderStore.copyAttachment(
      chat.id,
      sourcePath: sparsePath,
      attachmentId: 'a-sparse',
      fileName: 'data.bin',
      blockBytesSoFar: ChatAttachmentLimits.maxTotalBytes, // block budget full!
      index: 1,
    );
    expect(sparseRes.isSuccess, isTrue);
    expect(sparseRes.valueOrNull!.kind, ChatAttachmentKind.file);
    expect(sparseRes.valueOrNull!.sizeBytes, over10);

    // 5. Block file pushing blockBytesSoFar > 25 MiB -> rejected & cleaned.
    final pdfPath = p.join(srcDir.path, 'doc.pdf');
    File(pdfPath).writeAsBytesSync(utf8.encode('%PDF-1.7\nhello'));
    final overTotalRes = await folderStore.copyAttachment(
      chat.id,
      sourcePath: pdfPath,
      attachmentId: 'a-overtotal',
      fileName: 'doc.pdf',
      blockBytesSoFar: ChatAttachmentLimits.maxTotalBytes,
      index: 1,
    );
    expect(overTotalRes.isFailure, isTrue);
    expect(overTotalRes.failureOrNull!.message, contains('25 MiB'));
    expect(File(p.join(attDir, 'a-overtotal.part')).existsSync(), isFalse);

    // 6. 100 MiB + 1 B file -> rejected before copying.
    final hugePath = p.join(srcDir.path, 'huge.mp4');
    File(hugePath).openSync(mode: FileMode.write)
      ..truncateSync(ChatAttachmentLimits.maxOtherFileBytesEach + 1)
      ..closeSync();
    final hugeRes = await folderStore.copyAttachment(
      chat.id,
      sourcePath: hugePath,
      attachmentId: 'a-huge',
      fileName: 'huge.mp4',
      blockBytesSoFar: 0,
      index: 1,
    );
    expect(hugeRes.isFailure, isTrue);
    expect(hugeRes.failureOrNull!.message, contains('100 MiB'));
    expect(File(p.join(attDir, 'a-huge.part')).existsSync(), isFalse);
  });

  test('sendMessage rollback cleans copied files and newly created attachments '
      'dir when a later disk attachment fails validation', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final srcDir = Directory(p.join(tempDir.path, 'rollback_src'))
      ..createSync();
    final okBin = p.join(srcDir.path, 'ok.bin');
    File(okBin).writeAsBytesSync([0xFF, 0xFE, 0x01]);

    final over10Txt = p.join(srcDir.path, 'too_big.txt');
    final raf = File(over10Txt).openSync(mode: FileMode.write);
    final chunk = Uint8List(64 * 1024)..fillRange(0, 64 * 1024, 0x62);
    const len = ChatAttachmentLimits.maxBytesEach + 1;
    for (var written = 0; written < len; written += chunk.length) {
      final take = (len - written) < chunk.length
          ? (len - written)
          : chunk.length;
      raf.writeFromSync(chunk, 0, take);
    }
    raf.closeSync();

    final res = await service.sendMessage(
      chat.id,
      SendChatMessageRequest(
        attachments: [
          ChatAttachmentPayload(fileName: 'ok.bin', path: okBin),
          ChatAttachmentPayload(fileName: 'too_big.txt', path: over10Txt),
        ],
      ),
    );
    expect(res.isFailure, isTrue);
    expect(
      Directory(folderStore.attachmentsDir(chat.id)).existsSync(),
      isFalse,
    );
  });

  test('sendMessage enforces combined 25 MiB block limit when disk files '
      'precede an inline attachment', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final srcDir = Directory(p.join(tempDir.path, 'mixed_budget_src'))
      ..createSync();
    final nineMib = Uint8List(9 * 1024 * 1024)
      ..fillRange(0, 9 * 1024 * 1024, 0x61);
    final file1 = p.join(srcDir.path, 'one.txt');
    final file2 = p.join(srcDir.path, 'two.txt');
    final file3 = p.join(srcDir.path, 'three.txt');
    File(file1).writeAsBytesSync(nineMib);
    File(file2).writeAsBytesSync(nineMib);
    File(file3).writeAsBytesSync(
      Uint8List(7 * 1024 * 1024)..fillRange(0, 7 * 1024 * 1024, 0x61),
    );

    final res = await service.sendMessage(
      chat.id,
      SendChatMessageRequest(
        attachments: [
          ChatAttachmentPayload(fileName: 'one.txt', path: file1),
          ChatAttachmentPayload(fileName: 'two.txt', path: file2),
          ChatAttachmentPayload(fileName: 'three.txt', path: file3),
          ChatAttachmentPayload(
            fileName: 'inline.txt',
            mimeType: 'text/plain',
            data: base64Encode(utf8.encode('x')),
          ),
        ],
      ),
    );
    expect(res.isFailure, isTrue);
    expect(res.failureOrNull!.message, contains('25 MiB'));
    expect(
      Directory(folderStore.attachmentsDir(chat.id)).existsSync(),
      isFalse,
    );
  });
}

final class _FakeHarnessService implements HarnessService {
  new(this.harnesses);

  final List<HarnessInfo> harnesses;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success(harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeExecutionSettingsService implements ExecutionSettingsService {
  @override
  Future<Result<ExecutionSettings>> getGlobal() async =>
      const Success(ExecutionSettings());

  @override
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async => const Success(
    EffectiveExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.direct,
      ignorePatterns: [],
      defaultShell: '/bin/sh',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TestWorkspaceAgentRepositories
    implements WorkspaceAgentRepositories {
  new(this._workspaces);

  final WorkspaceRepository _workspaces;

  @override
  AgentRepository forRoot(
    String workspaceRoot, {
    required String workspaceId,
  }) => LocalAgentRepository(
    agentsDir: p.join(workspaceRoot, '.agents', 'agents'),
    scope: WorkspaceScope(workspaceId),
  );

  @override
  Future<Result<AgentRepository>> forWorkspaceId(String workspaceId) async {
    final ws = await _workspaces.getById(workspaceId);
    return ws.map((w) => forRoot(w.rootPath, workspaceId: w.id));
  }
}

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}
