@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/reduced_motion.dart';
import 'scripted_harness_repository.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'harnesses_mcp_gallery_boundary',
);

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/${entry.value}').readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String fileName) async {
  if (_envCaptureDir.isEmpty) return;
  Directory(_envCaptureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_envCaptureDir, '$fileName.png')).writeAsBytesSync(bytes!);
}

ScriptedHarnessRepository _fixtureRepo() => ScriptedHarnessRepository()
  ..getResult = Success(<HarnessInfo>[
    harnessWith(),
    harnessWith(
      id: HarnessId.codex,
      executablePath: '/usr/local/bin/codex',
      version: '0.177.4',
    ),
    harnessWith(
      id: HarnessId.antigravity,
      executablePath: '/usr/local/bin/agy',
      version: '1.6.4',
    ),
    harnessWith(
      id: HarnessId.geminiCli,
      executablePath: '/usr/local/bin/gemini',
      version: '0.12.0',
    ),
  ])
  ..mcpServersByHarness = <HarnessId, HarnessMcpConfigListResponse>{
    HarnessId.claudeCode: const HarnessMcpConfigListResponse(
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
          name: 'hive',
          transport: McpServerTransport.stdio,
          enabled: true,
          isHive: true,
          command: 'dart',
          args: <McpServerArg>[
            McpServerArg.literal(value: 'run'),
            McpServerArg.literal(value: 'hive_mcp.dart'),
          ],
        ),
        McpServerConfig(
          name: 'github',
          transport: McpServerTransport.stdio,
          enabled: true,
          command: 'npx',
          args: <McpServerArg>[
            McpServerArg.literal(value: '-y'),
            McpServerArg.literal(value: '@modelcontextprotocol/server-github'),
            McpServerArg.secret(originalIndex: 2, prefix: '--token='),
          ],
          envKeys: <String>['GITHUB_TOKEN', 'LOG_LEVEL'],
        ),
        McpServerConfig(
          name: 'docs',
          transport: McpServerTransport.http,
          enabled: true,
          host: 'https://docs.example.com',
          urlMasked: true,
          headerKeys: <String>['Authorization'],
          hasPreservedExtras: true,
        ),
      ],
    ),
    HarnessId.codex: const HarnessMcpConfigListResponse(
      harnessId: HarnessId.codex,
      supported: true,
      reach: McpServerReach.allFolders,
      supportedTransports: <McpServerTransport>[
        McpServerTransport.stdio,
        McpServerTransport.http,
      ],
      servers: <McpServerConfig>[
        McpServerConfig(
          name: 'context7',
          transport: McpServerTransport.http,
          enabled: true,
          host: 'https://mcp.context7.com',
          urlMasked: true,
          headerKeys: <String>['X-Api-Key'],
        ),
      ],
    ),
    HarnessId.antigravity: const HarnessMcpConfigListResponse(
      harnessId: HarnessId.antigravity,
      supported: true,
      reach: McpServerReach.allFolders,
      supportedTransports: <McpServerTransport>[
        McpServerTransport.stdio,
        McpServerTransport.http,
      ],
      servers: <McpServerConfig>[
        McpServerConfig(
          name: 'pencil',
          transport: McpServerTransport.stdio,
          enabled: false,
          command: 'pencil-mcp',
          envKeys: <String>['PENCIL_API_KEY'],
        ),
      ],
    ),
  };

void main() {
  setUpAll(_loadFonts);

  const viewports = <({String label, Size size, ThemeData Function() theme})>[
    (label: '1280x800_dark', size: Size(1280, 800), theme: HiveTheme.dark),
    (label: '1280x800_light', size: Size(1280, 800), theme: HiveTheme.light),
    (label: '1024x720_dark', size: Size(1024, 720), theme: HiveTheme.dark),
    (label: '1024x720_light', size: Size(1024, 720), theme: HiveTheme.light),
  ];

  Future<void> pumpPage(
    WidgetTester tester,
    ({String label, Size size, ThemeData Function() theme}) vp,
  ) async {
    tester.view.physicalSize = vp.size;
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _fixtureRepo();
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            theme: vp.theme(),
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: HarnessesPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final vp in viewports) {
    testWidgets('01_harnesses_mcp_section ${vp.label}', (tester) async {
      await pumpPage(tester, vp);
      expect(tester.takeException(), isNull);
      await _capture(tester, '01_harnesses_mcp_section_${vp.label}');
    });

    testWidgets('02_edit_mcp_server_masked_dialog ${vp.label}', (tester) async {
      await pumpPage(tester, vp);
      await tester.tap(
        find.byKey(
          const ValueKey<String>('harness_mcp_edit_claude_code_github'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '02_edit_mcp_server_masked_dialog_${vp.label}');
    });

    testWidgets('03_edit_mcp_remote_masked_dialog ${vp.label}', (tester) async {
      await pumpPage(tester, vp);
      await tester.tap(
        find.byKey(const ValueKey<String>('harness_mcp_edit_claude_code_docs')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '03_edit_mcp_remote_masked_dialog_${vp.label}');
    });
  }
}
