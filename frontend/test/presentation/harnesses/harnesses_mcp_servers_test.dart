import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'scripted_harness_repository.dart';

Widget _app() => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: HiveTheme.dark(),
  home: const Scaffold(body: HarnessesPage()),
);

void main() {
  const desktop = Size(1280, 960);

  testWidgets(
    'shows masked MCP servers, hides unsupported harness, and validates add',
    (tester) async {
      await tester.binding.setSurfaceSize(desktop);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = ScriptedHarnessRepository()
        ..getResult = Success(<HarnessInfo>[
          harnessWith(),
          harnessWith(
            id: HarnessId.geminiCli,
            executablePath: '/usr/bin/gemini',
          ),
        ])
        ..mcpServersByHarness[HarnessId.claudeCode] =
            const HarnessMcpConfigListResponse(
              harnessId: HarnessId.claudeCode,
              supported: true,
              reach: McpServerReach.allFolders,
              supportedTransports: <McpServerTransport>[
                McpServerTransport.stdio,
                McpServerTransport.http,
                McpServerTransport.sse,
              ],
              servers: <McpServerConfig>[
                McpServerConfig(
                  name: 'local-srv',
                  transport: McpServerTransport.stdio,
                  enabled: true,
                  command: 'npx',
                  args: <McpServerArg>[
                    McpServerArg.literal(value: '-y'),
                    McpServerArg.secret(originalIndex: 1, prefix: '--token='),
                  ],
                  envKeys: <String>['API_KEY', 'MODE'],
                ),
                McpServerConfig(
                  name: 'remote-docs',
                  transport: McpServerTransport.http,
                  enabled: true,
                  host: 'https://docs.example.com',
                  urlMasked: true,
                  headerKeys: <String>['Authorization'],
                ),
                McpServerConfig(
                  name: 'inline-ro',
                  transport: McpServerTransport.unknown,
                  enabled: true,
                  canEdit: false,
                  canRemove: false,
                  readOnlyReason: 'Inline TOML cannot be edited safely.',
                ),
              ],
            );
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
          child: _app(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('harness_mcp_servers_claude_code')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('harness_mcp_servers_gemini_cli')),
        findsNothing,
      );
      expect(find.text('2 env vars hidden'), findsOneWidget);
      expect(find.text('1 header hidden'), findsOneWidget);
      expect(find.text('https://docs.example.com'), findsOneWidget);

      final roEdit = tester.widget<HiveIconButton>(
        find.byKey(
          const ValueKey<String>('harness_mcp_edit_claude_code_inline-ro'),
        ),
      );
      expect(roEdit.onPressed, isNull);
      expect(roEdit.disabledReason, 'Inline TOML cannot be edited safely.');

      // Open Add dialog and verify inline validation blocks blank submission.
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_add_claude_code')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_save')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Server name is required.'), findsOneWidget);
      expect(
        find.text('Command is required for a local server.'),
        findsOneWidget,
      );
      expect(repo.addMcpServerCalls, isEmpty);

      // Fill and submit a new local server with env secret.
      repo.nextAddMcpServerResult = const Success(
        HarnessMcpConfigListResponse(
          harnessId: HarnessId.claudeCode,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: <McpServerTransport>[
            McpServerTransport.stdio,
            McpServerTransport.http,
            McpServerTransport.sse,
          ],
          servers: <McpServerConfig>[
            McpServerConfig(
              name: 'added-srv',
              transport: McpServerTransport.stdio,
              enabled: true,
              command: 'node',
              envKeys: <String>['TOKEN'],
            ),
          ],
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('harness_mcp_name_field')),
        'added-srv',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('harness_mcp_command_field')),
        'node',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_add_env_button')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('harness_mcp_env_key_0')),
        'TOKEN',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('harness_mcp_env_value_0')),
        'secret-123',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_save')),
      );
      await tester.pumpAndSettle();

      expect(repo.addMcpServerCalls, hasLength(1));
      final req = repo.addMcpServerCalls.single.request;
      expect(req.name, 'added-srv');
      expect(req.command, 'node');
      expect(req.env.single.key, 'TOKEN');
      expect(req.env.single.value, 'secret-123');
      expect(req.env.single.keepExisting, isFalse);
      expect(find.text('added-srv'), findsOneWidget);
    },
  );

  testWidgets(
    'edit keeps untouched masked secrets and replaces only edited ones; '
    'failed save keeps dialog open',
    (tester) async {
      await tester.binding.setSurfaceSize(desktop);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = ScriptedHarnessRepository()
        ..getResult = Success(<HarnessInfo>[harnessWith()])
        ..mcpServersByHarness[HarnessId.claudeCode] =
            const HarnessMcpConfigListResponse(
              harnessId: HarnessId.claudeCode,
              supported: true,
              reach: McpServerReach.allFolders,
              supportedTransports: <McpServerTransport>[
                McpServerTransport.stdio,
                McpServerTransport.http,
              ],
              servers: <McpServerConfig>[
                McpServerConfig(
                  name: 'remote-docs',
                  transport: McpServerTransport.http,
                  enabled: true,
                  host: 'https://docs.example.com',
                  urlMasked: true,
                  headerKeys: <String>['Authorization', 'X-Api-Key'],
                ),
              ],
            )
        ..nextUpdateMcpServerResult = const FailureResult(
          ValidationFailure('Write failed safely.'),
        );
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
          child: _app(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          const ValueKey<String>('harness_mcp_edit_claude_code_remote-docs'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hidden'), findsNWidgets(2));
      await tester.enterText(
        find.byKey(const ValueKey<String>('harness_mcp_header_value_1')),
        'new-api-key',
      );
      await tester.pumpAndSettle();
      expect(find.text('Will replace'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_save')),
      );
      await tester.pumpAndSettle();

      // Failed write keeps dialog open with inline error banner.
      expect(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_error')),
        findsOneWidget,
      );
      expect(find.text('Write failed safely.'), findsOneWidget);

      final sent = repo.updateMcpServerCalls.single.request;
      expect(sent.url, isNull);
      expect(sent.headers[0].key, 'Authorization');
      expect(sent.headers[0].keepExisting, isTrue);
      expect(sent.headers[0].value, isNull);
      expect(sent.headers[1].key, 'X-Api-Key');
      expect(sent.headers[1].keepExisting, isFalse);
      expect(sent.headers[1].value, 'new-api-key');

      // Now succeed on retry.
      repo.nextUpdateMcpServerResult = const Success(
        HarnessMcpConfigListResponse(
          harnessId: HarnessId.claudeCode,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: <McpServerTransport>[
            McpServerTransport.stdio,
            McpServerTransport.http,
          ],
          servers: <McpServerConfig>[
            McpServerConfig(
              name: 'remote-docs',
              transport: McpServerTransport.http,
              enabled: true,
              host: 'https://docs.example.com',
              urlMasked: true,
              headerKeys: <String>['Authorization', 'X-Api-Key'],
            ),
          ],
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_save')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('harness_mcp_dialog_save')),
        findsNothing,
      );
    },
  );

  testWidgets('remove asks for confirmation naming server and preserves list '
      'on failure', (tester) async {
    await tester.binding.setSurfaceSize(desktop);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = ScriptedHarnessRepository()
      ..getResult = Success(<HarnessInfo>[harnessWith()])
      ..mcpServersByHarness[HarnessId.claudeCode] =
          const HarnessMcpConfigListResponse(
            harnessId: HarnessId.claudeCode,
            supported: true,
            reach: McpServerReach.allFolders,
            supportedTransports: <McpServerTransport>[
              McpServerTransport.stdio,
              McpServerTransport.http,
            ],
            servers: <McpServerConfig>[
              McpServerConfig(
                name: 'hive',
                transport: McpServerTransport.stdio,
                enabled: true,
                isHive: true,
                command: 'dart',
              ),
            ],
          )
      ..nextRemoveMcpServerResult = const FailureResult(
        BackendFailure('Permission denied'),
      );
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
        child: _app(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('harness_mcp_remove_claude_code_hive')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HiveConfirmDialog), findsOneWidget);
    expect(find.text('Remove hive?'), findsOneWidget);
    expect(find.textContaining('ask_human'), findsOneWidget);

    // Cancel leaves server intact without calling backend.
    await tester.tap(
      find.descendant(
        of: find.byType(HiveConfirmDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.removeMcpServerCalls, isEmpty);

    // Confirm fails -> server stays listed and error banner is visible.
    await tester.tap(
      find.byKey(const ValueKey<String>('harness_mcp_remove_claude_code_hive')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(HiveConfirmDialog),
        matching: find.text('Remove'),
      ),
    );
    await tester.pumpAndSettle();

    expect(repo.removeMcpServerCalls, hasLength(1));
    expect(
      find.byKey(
        const ValueKey<String>('harness_mcp_server_row_claude_code_hive'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('harness_mcp_servers_action_error_claude_code'),
      ),
      findsOneWidget,
    );
  });
}
