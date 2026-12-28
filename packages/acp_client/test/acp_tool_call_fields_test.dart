import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

AcpToolCallUpdate _update(Map<String, Object?> fields) =>
    AcpSessionUpdate.fromParams({
      'sessionId': 's',
      'update': {
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't',
        ...fields,
      },
    }) as AcpToolCallUpdate;

Map<String, Object?> _content(Map<String, Object?> block) => {
  'type': 'content',
  'content': block,
};

void main() {
  test('a plain ACP update has no adapter fields', () {
    final update = _update({'title': 'Look', 'status': 'completed'});
    expect(update.toolName, isNull);
    expect(update.mcpTool, isNull);
    expect(update.parentToolCallId, isNull);
    expect(update.exitCode, isNull);
    expect(update.terminalOutput, isNull);
    expect(update.terminalOutputDelta, isNull);
    expect(update.resultText, isNull);
  });

  test('unreadable adapter fields are null and never throw', () {
    final update = _update({
      'name': 1,
      'status': 'failed',
      'rawInput': 'x',
      'rawOutput': {'exit_code': 'three', 'output': 4, 'error': null},
      'content': [
        3,
        {'type': 'content', 'content': null},
        {'type': 'text', 'text': 4},
      ],
      '_meta': {
        'claudeCode': 'no',
        'is_mcp_tool_call': true,
        'terminal_exit': {'exit_code': '3'},
        'terminal_output_delta': 5,
      },
    });
    expect(update.toolName, isNull);
    expect(update.mcpTool, isNull);
    expect(update.parentToolCallId, isNull);
    expect(update.exitCode, isNull);
    expect(update.terminalOutputDelta, isNull);
    expect(update.resultText, isNull);
  });

  test('toolName falls back to the Claude Code meta', () {
    expect(_update({'name': 'read_file'}).toolName, 'read_file');
    expect(
      _update({
        '_meta': {
          'claudeCode': {'toolName': 'Bash'},
        },
      }).toolName,
      'Bash',
    );
  });

  test('toolArguments leaves out MCP wrappers and empty inputs', () {
    const arguments = {'text': 'hi'};
    expect(_update({'rawInput': arguments}).toolArguments, arguments);
    expect(
      _update({
        'rawInput': {'server': 's', 'tool': 't', 'arguments': arguments},
        '_meta': {'is_mcp_tool_call': true},
      }).toolArguments,
      arguments,
    );
    expect(
      _update({
        'name': 'call_mcp_tool',
        'rawInput': {
          'ServerName': 's',
          'ToolName': 't',
          'Arguments': arguments,
        },
      }).toolArguments,
      arguments,
    );
    expect(
      _update({
        'rawInput': {'server': 's', 'tool': 't'},
        '_meta': {'is_mcp_tool_call': true},
      }).toolArguments,
      isNull,
    );
    for (final empty in [<String, Object?>{}, null, 'x', 3]) {
      expect(_update({'rawInput': empty}).toolArguments, isNull);
    }
  });

  group('mcpTool', () {
    test('reads the three harness shapes', () {
      const expected = (server: 'my_probe', tool: 'echo__all');
      expect(_update({'name': 'mcp__my_probe__echo__all'}).mcpTool, expected);
      expect(
        _update({
          'rawInput': {'server': 'my_probe', 'tool': 'echo__all'},
          '_meta': {'is_mcp_tool_call': true},
        }).mcpTool,
        expected,
      );
      expect(
        _update({
          'name': 'call_mcp_tool',
          'rawInput': {'ServerName': 'my_probe', 'ToolName': 'echo__all'},
        }).mcpTool,
        expected,
      );
    });

    test('ignores other tools whose input names a server', () {
      expect(
        _update({
          'name': 'deploy',
          'rawInput': {'server': 'prod', 'tool': 'x'},
        }).mcpTool,
        isNull,
      );
    });
  });

  group('exitCode', () {
    test('reads terminal_exit and rawOutput', () {
      expect(
        _update({
          '_meta': {
            'terminal_exit': {'exit_code': -1},
          },
        }).exitCode,
        -1,
      );
      expect(
        _update({
          'rawOutput': {'exit_code': 0},
        }).exitCode,
        0,
      );
    });

    test('trusts text only when the call failed', () {
      expect(
        _update({'status': 'failed', 'rawOutput': 'Exit code 3\nout'}).exitCode,
        3,
      );
      expect(
        _update({'status': 'completed', 'rawOutput': 'Exit code 3\nout'})
            .exitCode,
        isNull,
      );
    });
  });

  group('resultText', () {
    test('prefers rawOutput over content', () {
      expect(
        _update({
          'rawOutput': 'raw',
          'content': [
            _content({'type': 'text', 'text': '```\nfenced\n```'}),
          ],
        }).resultText,
        'raw',
      );
    });

    test('takes a whole-text Markdown fence off content', () {
      String? text(String value) => _update({
        'content': [
          _content({'type': 'text', 'text': value}),
        ],
      }).resultText;
      expect(text('```console\na\nb\n```'), 'a\nb');
      expect(text('````md\n```\nx\n```\n````'), '```\nx\n```');
      expect(text('```\n```'), '');
      expect(text('see ```\na\n```'), 'see ```\na\n```');
    });

    test('reads MCP results and errors', () {
      expect(
        _update({
          'rawOutput': {
            'result': {
              'content': [
                {'type': 'text', 'text': 'hi'},
              ],
            },
            'error': null,
          },
        }).resultText,
        'hi',
      );
      expect(
        _update({
          'rawOutput': {
            'error': {'message': 'no server'},
          },
        }).resultText,
        'no server',
      );
    });

    test('marks images without their data', () {
      expect(
        _update({
          'rawOutput': [
            {
              'type': 'image',
              'source': {'media_type': 'image/png', 'data': 'AAAA'},
            },
            {'type': 'image', 'mimeType': 'image/jpeg', 'data': 'AAAA'},
            {'type': 'image', 'data': 'AAAA'},
          ],
        }).resultText,
        '[image/png]\n[image/jpeg]\n[image]',
      );
    });

    test('shows resources by text or uri', () {
      expect(
        _update({
          'content': [
            _content({'type': 'resource_link', 'uri': 'pic.png'}),
            _content({
              'type': 'resource',
              'resource': {'uri': 'a', 'text': 'body'},
            }),
            _content({
              'type': 'resource',
              'resource': {'uri': 'b.bin', 'blob': 'AAAA'},
            }),
          ],
        }).resultText,
        'pic.png\nbody\nb.bin',
      );
    });
  });

  group('toolResultImages and resourceLinkUris', () {
    test('prefers rawOutput images over duplicated content images', () {
      final update = _update({
        'rawOutput': [
          {
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': 'image/png',
              'data': 'RAW1',
            },
          },
        ],
        'content': [
          _content({'type': 'image', 'mimeType': 'image/png', 'data': 'DUP1'}),
        ],
      });
      expect(update.toolResultImages, [(data: 'RAW1', mimeType: 'image/png')]);
    });

    test('reads Codex MCP images and falls back to content images', () {
      expect(
        _update({
          'rawOutput': {
            'result': {
              'content': [
                {'type': 'text', 'text': 'ok'},
                {'type': 'image', 'mimeType': 'image/webp', 'data': 'CODEX'},
              ],
            },
          },
        }).toolResultImages,
        [(data: 'CODEX', mimeType: 'image/webp')],
      );
      expect(
        _update({
          'rawOutput': 'plain text',
          'content': [
            _content({'type': 'image', 'mimeType': 'image/jpeg', 'data': 'C1'}),
            _content({
              'type': 'image',
              'source': {
                'type': 'url',
                'media_type': 'image/png',
                'data': 'NO',
              },
            }),
            _content({'type': 'image', 'mimeType': 'image/png', 'data': ''}),
          ],
        }).toolResultImages,
        [(data: 'C1', mimeType: 'image/jpeg')],
      );
    });

    test('extracts and deduplicates resource_link uris', () {
      final update = _update({
        'content': [
          _content({'type': 'resource_link', 'uri': '/w/pic.png'}),
          _content({'type': 'resource_link', 'uri': ''}),
          _content({'type': 'resource_link', 'uri': 42}),
        ],
        'rawOutput': [
          {'type': 'resource_link', 'uri': '/w/pic.png'},
          {'type': 'resource_link', 'uri': 'file:///w/other.jpg'},
        ],
      });
      expect(update.resourceLinkUris, ['/w/pic.png', 'file:///w/other.jpg']);
    });
  });

  group('file paths', () {
    test('strips the leading slash from file URI drive paths only', () {
      final update = _update({
        'content': [
          {
            'type': 'diff',
            'path': '/C:/Users/x/repo/calc.py',
            'newText': 'x\n',
          },
          {'type': 'diff', 'path': '/home/x/calc.py', 'newText': 'x\n'},
        ],
        'locations': [
          {'path': r'/c:\Users\x\calc.py', 'line': 3},
          {'path': 'C:/Users/x/native.py'},
          {'path': '/tmp/posix.py'},
        ],
      });
      final diffs = update.content!.cast<AcpToolCallDiff>();
      expect(diffs.map((d) => d.path), [
        'C:/Users/x/repo/calc.py',
        '/home/x/calc.py',
      ]);
      expect(update.locations!.map((l) => l.path), [
        r'c:\Users\x\calc.py',
        'C:/Users/x/native.py',
        '/tmp/posix.py',
      ]);
    });
  });
}
