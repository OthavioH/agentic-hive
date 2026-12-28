import 'package:dart_mcp/server.dart';

/// The single place where backend-served MCP tool definitions live.
abstract final class HiveMcpToolCatalog {
  static final _workspace = StringSchema(
    description:
        'Workspace id, root path or "global". Default: the workspace '
        'containing the current directory, else global.',
  );

  /// Tools served by the backend's `/api/v1/internal/mcp/tools` route.
  static final List<Tool> backendTools = <Tool>[
    Tool(
      name: 'list_workspaces',
      description:
          'List workspaces (and the Global scope) with their ids, roots and '
          'workflow counts.',
      inputSchema: ObjectSchema(
        properties: const <String, Schema>{},
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'list_workflows',
      description: 'List workflows in a scope with their ids and revisions.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{'workspace': _workspace},
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'get_workflow',
      description: 'Read one workflow: nodes, edges, validation and revision.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'id': StringSchema(description: 'Workflow id from list_workflows.'),
          'detail': UntitledSingleSelectEnumSchema(
            values: const <String>['compact', 'full'],
            defaultValue: 'compact',
            description: 'compact text (default) or full JSON.',
          ),
          'workspace': _workspace,
        },
        required: const <String>['id'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'create_workflow',
      description:
          'Create a workflow from nodes and edges. Returns its id, revision '
          'and validation; graph problems are saved as a draft. '
          'A fan_out config may set childWorktrees: useAppSetting (default), '
          'delete or keep; see list_building_blocks.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'name': StringSchema(description: 'Workflow name.'),
          'description': StringSchema(description: 'Optional description.'),
          'nodes': ListSchema(
            description: 'Nodes with short unique ids and node types.',
            items: ObjectSchema(
              properties: <String, Schema>{
                'id': StringSchema(),
                'type': StringSchema(),
                'label': StringSchema(),
                'config': ObjectSchema(),
                'position': ObjectSchema(
                  properties: <String, Schema>{
                    'x': NumberSchema(),
                    'y': NumberSchema(),
                  },
                  required: const <String>['x', 'y'],
                ),
              },
              required: const <String>['id', 'type', 'label'],
            ),
          ),
          'edges': ListSchema(
            description: 'Edges with from/to ids and a source output.',
            items: ObjectSchema(
              properties: <String, Schema>{
                'from': StringSchema(),
                'to': StringSchema(),
                'output': StringSchema(),
                'maxRetries': IntegerSchema(),
              },
              required: const <String>['from', 'to', 'output'],
            ),
          ),
          'entryNodeId': StringSchema(),
          'workspace': _workspace,
        },
        required: const <String>['name', 'nodes', 'edges', 'entryNodeId'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'duplicate_workflow',
      description: 'Copy a workflow in the same scope with an optional name.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'id': StringSchema(description: 'Workflow id from list_workflows.'),
          'name': StringSchema(description: 'Optional name of the copy.'),
          'workspace': _workspace,
        },
        required: const <String>['id'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'edit_workflow',
      description:
          'Apply patch operations to a workflow as one transaction. Needs the '
          'revision you read; returns a summary, the new revision and '
          'validation.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'id': StringSchema(description: 'Workflow id from list_workflows.'),
          'revision': StringSchema(
            description:
                'Revision from your last get_workflow or list_workflows.',
          ),
          'operations': ListSchema(
            description:
                'Applied in order; if one fails none is applied. '
                'add_node {id, type, label, config?, position?}; '
                'update_node {id, label?, config?, type?} (config merges, null '
                'removes a key; type switches a headless harness '
                '(harness.claude_code, harness.codex, harness.gemini_cli, '
                'harness.antigravity) to another one, keeping id, edges and '
                'supported config; dropped config fields are named in the '
                'answer; a headless harness config may hold fallback: '
                '[{harness, model?, effort?}], the harnesses tried in order '
                'when the node hits a rate limit (effort only on harnesses '
                'that have one)); remove_node {id} (also its edges); '
                'connect {from, to, output, maxRetries?}; '
                'disconnect {from, to, output?}; set_entry {id}; '
                'set_meta {name?, description?}. '
                'A fan_out config may set childWorktrees: useAppSetting '
                '(default), delete or keep; see list_building_blocks.',
            minItems: 1,
            items: ObjectSchema(
              properties: <String, Schema>{
                'op': UntitledSingleSelectEnumSchema(
                  values: const <String>[
                    'add_node',
                    'update_node',
                    'remove_node',
                    'connect',
                    'disconnect',
                    'set_entry',
                    'set_meta',
                  ],
                ),
                'id': StringSchema(),
                'type': StringSchema(),
                'label': StringSchema(),
                'config': ObjectSchema(),
                'position': ObjectSchema(
                  properties: <String, Schema>{
                    'x': NumberSchema(),
                    'y': NumberSchema(),
                  },
                  required: const <String>['x', 'y'],
                ),
                'from': StringSchema(),
                'to': StringSchema(),
                'output': StringSchema(),
                'maxRetries': IntegerSchema(),
                'name': StringSchema(),
                'description': StringSchema(),
              },
              required: const <String>['op'],
            ),
          ),
          'workspace': _workspace,
        },
        required: const <String>['id', 'revision', 'operations'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'delete_workflow',
      description:
          'Delete a workflow and its runs. Needs the revision you read. '
          'Refuses while runs are active; never stops runs. The answer lists '
          'workflows whose fan-out nodes reference it.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'id': StringSchema(description: 'Workflow id from list_workflows.'),
          'revision': StringSchema(
            description:
                'Revision from your last get_workflow or list_workflows.',
          ),
          'workspace': _workspace,
        },
        required: const <String>['id', 'revision'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'list_building_blocks',
      description:
          'List the node types (config fields, outputs) and agents a workflow '
          'can use in a scope. Call it before create_workflow '
          'or edit_workflow. Includes how fan-out nodes and node overrides '
          'work.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{'workspace': _workspace},
        additionalProperties: false,
      ),
    ),
  ];

  /// Subagent management tools exposed to main agents in chats and workflow
  /// nodes (ADR 0052).
  static final List<Tool> subagentTools = <Tool>[
    Tool(
      name: 'list_subagent_options',
      description:
          'List the available harnesses, models, effort levels and agents for '
          'starting hive subagents.',
      inputSchema: ObjectSchema(
        properties: const <String, Schema>{},
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'start_subagent',
      description:
          'Start a hive subagent on any available harness, model, effort and '
          'agent, in the same folder or a new git worktree, in wait or '
          'parallel mode. Always delegate through hive subagents instead of '
          "the harness's own subagent feature.",
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'name': StringSchema(
            minLength: 1,
            description: 'Unique name for this subagent among your subagents.',
          ),
          'task': StringSchema(
            minLength: 1,
            description: 'Clear task instructions for the subagent.',
          ),
          'harness': StringSchema(
            minLength: 1,
            description:
                'Harness id from list_subagent_options (for example '
                'claude_code, codex, antigravity).',
          ),
          'model': StringSchema(
            description:
                'Optional model id from list_subagent_options; omit to use '
                'the harness default.',
          ),
          'effort': StringSchema(
            description:
                'Optional effort level from list_subagent_options; omit to '
                'use the harness default.',
          ),
          'agent': StringSchema(
            description:
                'Optional agent id from list_subagent_options; omit to run '
                'without an agent role.',
          ),
          'folder': UntitledSingleSelectEnumSchema(
            values: const <String>['same', 'worktree'],
            defaultValue: 'same',
            description:
                'same (default): share your current folder. worktree: create '
                'a new git worktree branched from your current commit.',
          ),
          'mode': UntitledSingleSelectEnumSchema(
            values: const <String>['wait', 'parallel'],
            defaultValue: 'wait',
            description:
                'wait (default): block until the subagent finishes or asks a '
                'question. parallel: return at once and deliver the answer '
                'later.',
          ),
        },
        required: const <String>['name', 'task', 'harness'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'wait_subagents',
      description:
          'Wait for one or more subagents to finish, fail, cancel, or ask a '
          'question. Never expires; returns early if a subagent asks a '
          'question so you can reply with message_subagent and wait again.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'names': ListSchema(
            description:
                'Optional list of subagent names to wait for. Omit to wait '
                'for all currently running subagents.',
            items: StringSchema(minLength: 1),
          ),
          'wait_for': UntitledSingleSelectEnumSchema(
            values: const <String>['all', 'any'],
            defaultValue: 'all',
            description:
                'all (default): wait until every listed subagent finishes. '
                'any: return as soon as any one finishes or asks a question.',
          ),
        },
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'message_subagent',
      description:
          'Send a message or reply to a running hive subagent. Unblocks a '
          'subagent waiting for an answer to its question.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'name': StringSchema(
            minLength: 1,
            description: 'Name of the running subagent.',
          ),
          'message': StringSchema(
            minLength: 1,
            description: 'Message or reply to deliver to the subagent.',
          ),
        },
        required: const <String>['name', 'message'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'list_subagents',
      description:
          'List all hive subagents you started with their status, settings, '
          'branch and any pending question.',
      inputSchema: ObjectSchema(
        properties: const <String, Schema>{},
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'stop_subagent',
      description:
          'Stop a running hive subagent and wait until its process tree '
          'exits. Keeps its worktree if it had one.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'name': StringSchema(
            minLength: 1,
            description: 'Name of the subagent to stop.',
          ),
        },
        required: const <String>['name'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'remove_subagent_worktree',
      description:
          'Remove a finished or stopped subagent worktree after you have '
          'merged its branch. Refuses while uncommitted changes or unmerged '
          'commits remain.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'name': StringSchema(
            minLength: 1,
            description: 'Name of the subagent whose worktree to remove.',
          ),
        },
        required: const <String>['name'],
        additionalProperties: false,
      ),
    ),
  ];

  /// Tools exposed only inside a running hive subagent process (ADR 0052).
  static final List<Tool> subagentWorkerTools = <Tool>[
    Tool(
      name: 'message_parent',
      description:
          'Send a message or question to your main agent while working. Set '
          'expect_reply to true to block until the main agent replies.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'message': StringSchema(
            minLength: 1,
            description: 'Message or question for your main agent.',
          ),
          'expect_reply': BooleanSchema(
            description:
                'Set true when you need a reply before continuing; false '
                '(default) sends an update and returns immediately.',
          ),
        },
        required: const <String>['message'],
        additionalProperties: false,
      ),
    ),
    Tool(
      name: 'finish_subagent',
      description:
          'Report your final answer to the main agent and finish the '
          'subagent task. Ending without calling this tool is a failure.',
      inputSchema: ObjectSchema(
        properties: <String, Schema>{
          'answer': StringSchema(
            minLength: 1,
            description: 'Your final answer to the main agent.',
          ),
        },
        required: const <String>['answer'],
        additionalProperties: false,
      ),
    ),
  ];

  /// All tools documented in the bundled `agentic-hive` skill.
  static final List<Tool> skillDocumentedTools = <Tool>[
    ...backendTools,
    ...subagentTools,
  ];
}
