import 'package:agentic_hive_shared/src/chats/chat_context_usage.dart';
import 'package:agentic_hive_shared/src/chats/chat_target_kind.dart';
import 'package:agentic_hive_shared/src/chats/chat_turn.dart';
import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat.freezed.dart';
part 'chat.g.dart';

/// A direct conversation with a harness outside runs.
@freezed
sealed class Chat with _$Chat {
  /// Creates a chat.
  const factory({
    required String id,
    required String title,
    required ChatTargetKind targetKind,
    required String targetPath,
    required HarnessId harnessId,
    required bool fullPermissions,
    required DateTime createdAt,
    required DateTime updatedAt,
    required DateTime lastUsedAt,
    String? workspaceId,
    String? worktreeId,
    String? model,
    String? effort,
    String? agentId,
    @Default(false) bool folderMissing,
    ChatTurnStatus? latestTurnStatus,
    ChatContextUsage? contextUsage,
  }) = _Chat;

  /// Decodes a chat; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatFromJson);
}
