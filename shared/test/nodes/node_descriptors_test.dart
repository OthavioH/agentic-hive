import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

JsonMap _overTheWire(JsonMap json) => jsonDecode(jsonEncode(json)) as JsonMap;

Object? _sampleValue(NodeConfigField field) => switch (field.kind) {
  NodeConfigFieldKind.string =>
    field.name == 'proposalSchema'
        ? '{"type":"object"}'
        : field.values.isEmpty
        ? 'x'
        : field.values.first,
  NodeConfigFieldKind.integer => 1,
  NodeConfigFieldKind.boolean => true,
  NodeConfigFieldKind.stringList => ['x'],
  NodeConfigFieldKind.stringMap => {'k': 'v'},
  NodeConfigFieldKind.objectList => [_sample(field.itemFields)],
};

JsonMap _sample(List<NodeConfigField> fields) => {
  for (final field in fields) field.name: _sampleValue(field),
};

NodeConfigField _field(NodeDescriptor descriptor, String name) =>
    descriptor.configFields.singleWhere((f) => f.name == name);

void main() {
  group('NodeDescriptors catalog', () {
    test('contains all 11 canonical node types across 4 categories', () {
      expect(NodeDescriptors.all, hasLength(11));
      expect(
        NodeDescriptors.byTypeId.keys,
        unorderedEquals([
          NodeTypeId.claudeCode,
          NodeTypeId.codex,
          NodeTypeId.geminiCli,
          NodeTypeId.antigravity,
          NodeTypeId.terminal,
          NodeTypeId.command,
          NodeTypeId.testsValidator,
          NodeTypeId.checklistValidator,
          NodeTypeId.reviewValidator,
          NodeTypeId.humanApproval,
          NodeTypeId.fanOut,
        ]),
      );

      expect(
        NodeDescriptors.all
            .where((d) => d.category == NodeCategory.harnesses)
            .length,
        5,
      );
      expect(
        NodeDescriptors.all
            .where((d) => d.category == NodeCategory.execution)
            .length,
        2,
      );
      expect(
        NodeDescriptors.all
            .where((d) => d.category == NodeCategory.validators)
            .length,
        3,
      );
      expect(
        NodeDescriptors.all
            .where((d) => d.category == NodeCategory.human)
            .length,
        1,
      );
    });

    test('each descriptor exposes non-empty outputs and defaultConfig', () {
      for (final descriptor in NodeDescriptors.all) {
        expect(descriptor.availableOutputs, isNotEmpty);
        final defaults = descriptor.defaultConfig();
        expect(defaults, isA<JsonMap>());
        expect(NodeDescriptors.of(descriptor.typeId), same(descriptor));
      }
      expect(NodeDescriptors.of('nonexistent'), isNull);
    });

    test('descriptor validateConfig catches invalid JSON shape', () {
      final issues = NodeDescriptors.command.validateConfig(const {
        'command': 123,
      });
      expect(issues, hasLength(1));
      expect(issues.first.field, 'config');
    });
  });

  group('Typed NodeConfig models', () {
    test('HarnessNodeConfig round-trips and validates', () {
      const config = HarnessNodeConfig(
        agentId: 'reviewer',
        additionalInstructions: 'Focus on correctness.',
        workingDirectory: 'packages/core',
        timeoutSeconds: 120,
        extraArgs: ['--verbose'],
      );
      final decoded = HarnessNodeConfig.fromJson(_overTheWire(config.toJson()));
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      expect(
        const HarnessNodeConfig(
          workingDirectory: '../escape',
          timeoutSeconds: 0,
        ).validate().map((i) => i.field),
        containsAll(['agentId', 'workingDirectory', 'timeoutSeconds']),
      );
      expect(
        const HarnessNodeConfig(
          additionalInstructions: 'ok',
          workingDirectory: '/abs/path',
        ).validate().map((i) => i.field),
        contains('workingDirectory'),
      );
      expect(
        const HarnessNodeConfig(
          additionalInstructions: 'ok',
          workingDirectory: r'C:\Windows\System32',
        ).validate().map((i) => i.field),
        contains('workingDirectory'),
      );
    });

    test('HarnessNodeConfig model and effort round-trip and validate', () {
      const config = HarnessNodeConfig(
        additionalInstructions: 'x',
        model: 'opus',
        effort: 'high',
      );
      final json = config.toJson();
      final decoded = HarnessNodeConfig.fromJson(_overTheWire(json));
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      final defaultJson = const HarnessNodeConfig(additionalInstructions: 'x')
          .toJson();
      expect(defaultJson.containsKey('model'), isFalse);
      expect(defaultJson.containsKey('effort'), isFalse);

      for (final effort in ['turbo', 'xhigh', 'ultra']) {
        expect(
          HarnessNodeConfig(
            additionalInstructions: 'x',
            effort: effort,
          ).validate(),
          isEmpty,
        );
      }
      expect(
        const HarnessNodeConfig(
          additionalInstructions: 'x',
          effort: '-x',
        ).validate().map((i) => i.field),
        contains('effort'),
      );
      expect(
        const HarnessNodeConfig(
          additionalInstructions: 'x',
          model: '  ',
          effort: '',
        ).validate(),
        isEmpty,
      );
      expect(
        const HarnessNodeConfig(
          additionalInstructions: 'x',
          model: '--dangerously-skip-permissions',
        ).validate().map((i) => i.field),
        contains('model'),
      );
    });

    test('FallbackEntry round-trips and validates', () {
      const config = HarnessNodeConfig(
        additionalInstructions: 'x',
        fallback: [
          FallbackEntry(
            harness: NodeTypeId.codex,
            model: 'm',
            effort: 'medium',
          ),
        ],
      );
      final json = config.toJson();
      expect(json['fallback'], [
        {'harness': 'harness.codex', 'model': 'm', 'effort': 'medium'},
      ]);
      final decoded = HarnessNodeConfig.fromJson(_overTheWire(json));
      expect(decoded, config);

      final legacy = HarnessNodeConfig.fromJson(const {
        'additionalInstructions': 'x',
      });
      expect(legacy.fallback, isEmpty);

      expect(
        NodeDescriptors.claudeCode.validateConfig(const {
          'additionalInstructions': 'x',
          'model': 'sonnet',
          'fallback': [
            {'harness': NodeTypeId.claudeCode, 'model': 'sonnet'},
            {'harness': NodeTypeId.codex, 'model': 'm', 'effort': 'high'},
            {'harness': NodeTypeId.codex, 'model': 'm', 'effort': 'high'},
          ],
        }),
        isEmpty,
      );

      final badHarness = NodeDescriptors.claudeCode.validateConfig(const {
        'additionalInstructions': 'x',
        'fallback': [
          {'harness': NodeTypeId.terminal},
          {'harness': 'x'},
        ],
      });
      expect(badHarness.map((i) => i.field), [
        'fallback[0].harness',
        'fallback[1].harness',
      ]);
      expect(
        badHarness.first.message,
        'Must be one of the headless harness types: '
        '${headlessHarnessTypeIds.join(', ')}.',
      );

      final badFields = NodeDescriptors.claudeCode.validateConfig(const {
        'additionalInstructions': 'x',
        'fallback': [
          {'harness': NodeTypeId.codex, 'model': '-p', 'effort': '-x'},
          {'harness': NodeTypeId.codex, 'model': ' -x', 'effort': 'huge'},
        ],
      });
      expect(badFields.map((i) => i.field), [
        'fallback[0].model',
        'fallback[0].effort',
        'fallback[1].model',
      ]);

      final unsupportedEffort = NodeDescriptors.claudeCode.validateConfig(
        const {
          'additionalInstructions': 'x',
          'fallback': [
            {'harness': NodeTypeId.geminiCli, 'effort': 'high'},
          ],
        },
      );
      expect(unsupportedEffort, hasLength(1));
      expect(unsupportedEffort.first.field, 'fallback[0].effort');
      expect(
        unsupportedEffort.first.message,
        'harness.gemini_cli does not support choosing an effort.',
      );
    });

    test('TerminalHarnessNodeConfig round-trips and validates', () {
      const config = TerminalHarnessNodeConfig(
        command: 'claude',
        args: ['--dangerously-skip-permissions'],
        workingDirectory: 'sub',
        timeoutSeconds: 60,
        sendPromptToStdin: true,
      );
      final decoded = TerminalHarnessNodeConfig.fromJson(
        _overTheWire(config.toJson()),
      );
      expect(decoded, config);
      expect(decoded.sendPromptToStdin, isTrue);
      expect(const TerminalHarnessNodeConfig().sendPromptToStdin, isFalse);
      expect(decoded.validate(), isEmpty);

      expect(
        const TerminalHarnessNodeConfig().validate().map((i) => i.field),
        contains('command'),
      );
    });

    test('CommandNodeConfig round-trips and validates', () {
      const config = CommandNodeConfig(
        command: 'dart',
        args: ['test'],
        workingDirectory: 'backend',
        timeoutSeconds: 30,
        env: {'CI': 'true'},
      );
      final decoded = CommandNodeConfig.fromJson(_overTheWire(config.toJson()));
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      expect(
        const CommandNodeConfig(
          command: '  ',
          workingDirectory: '/root',
          timeoutSeconds: -5,
        ).validate().map((i) => i.field),
        containsAll(['command', 'workingDirectory', 'timeoutSeconds']),
      );
    });

    test('TestsValidatorNodeConfig round-trips and validates', () {
      const config = TestsValidatorNodeConfig(
        command: 'dart',
        args: ['test', '-r', 'expanded'],
        workingDirectory: 'shared',
        timeoutSeconds: 90,
      );
      final decoded = TestsValidatorNodeConfig.fromJson(
        _overTheWire(config.toJson()),
      );
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      expect(
        const TestsValidatorNodeConfig(command: '').validate(),
        isNotEmpty,
      );
    });

    test(
      'ChecklistValidatorNodeConfig round-trips and validates all kinds',
      () {
        const config = ChecklistValidatorNodeConfig(
          rules: [
            ChecklistRule(
              label: 'Readme present',
              kind: ChecklistRuleKind.fileExists,
              path: 'README.md',
            ),
            ChecklistRule(
              label: 'Analyzer passes',
              kind: ChecklistRuleKind.commandSucceeds,
              command: 'dart analyze',
              workingDirectory: 'backend',
            ),
            ChecklistRule(
              label: 'Version printed',
              kind: ChecklistRuleKind.outputMatchesRegex,
              command: 'dart --version',
              pattern: r'Dart SDK version: \d+',
            ),
          ],
        );
        final decoded = ChecklistValidatorNodeConfig.fromJson(
          _overTheWire(config.toJson()),
        );
        expect(decoded, config);
        expect(decoded.validate(), isEmpty);

        expect(
          const ChecklistValidatorNodeConfig(rules: []).validate().first.field,
          'rules',
        );
        expect(
          const ChecklistValidatorNodeConfig(
            rules: [
              ChecklistRule(
                label: '',
                kind: ChecklistRuleKind.fileExists,
                path: '../secret',
              ),
              ChecklistRule(
                label: 'Bad regex',
                kind: ChecklistRuleKind.outputMatchesRegex,
                command: '',
                pattern: '[unclosed',
              ),
            ],
          ).validate().map((i) => i.field),
          containsAll([
            'rules[0].label',
            'rules[0].path',
            'rules[1].command',
            'rules[1].pattern',
          ]),
        );
      },
    );

    test('ReviewValidatorNodeConfig round-trips and validates', () {
      const config = ReviewValidatorNodeConfig(
        harnessType: NodeTypeId.codex,
        reviewCriteria: 'Check error handling.',
        timeoutSeconds: 180,
      );
      final decoded = ReviewValidatorNodeConfig.fromJson(
        _overTheWire(config.toJson()),
      );
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      expect(
        const ReviewValidatorNodeConfig(harnessType: NodeTypeId.terminal)
            .validate()
            .map((i) => i.field),
        containsAll(['harnessType', 'agentId']),
      );
    });

    test('HumanApprovalNodeConfig round-trips and validates', () {
      const config = HumanApprovalNodeConfig(
        title: 'Deploy check',
        instructions: 'Confirm staging looks healthy.',
        allowFeedback: false,
      );
      final decoded = HumanApprovalNodeConfig.fromJson(
        _overTheWire(config.toJson()),
      );
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      expect(
        const HumanApprovalNodeConfig(instructions: '   ').validate(),
        isNotEmpty,
      );
    });

    test('HumanApprovalNodeConfig round-trips proposal keys', () {
      const config = HumanApprovalNodeConfig(
        instructions: 'Review the plan.',
        proposalNodeId: 'planner',
        proposalPath: 'issues',
        proposalSchema: '{"type":"array"}',
      );
      final decoded = HumanApprovalNodeConfig.fromJson(
        _overTheWire(config.toJson()),
      );
      expect(decoded, config);
      expect(decoded.validate(), isEmpty);

      final defaultJson = NodeDescriptors.humanApproval.defaultConfig();
      expect(defaultJson.containsKey('proposalNodeId'), isFalse);
      expect(defaultJson.containsKey('proposalPath'), isFalse);
      expect(defaultJson.containsKey('proposalSchema'), isFalse);
    });

    test(
      'HumanApprovalNodeConfig validates proposalNodeId and proposalPath',
      () {
        final missingPath = const HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: 'planner',
        ).validate();
        expect(missingPath.map((i) => i.field), contains('proposalPath'));

        final missingNode = const HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalPath: 'issues',
        ).validate();
        expect(missingNode.map((i) => i.field), contains('proposalNodeId'));

        final bothBlank = const HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: '   ',
          proposalPath: '',
        ).validate();
        expect(bothBlank, isEmpty);
      },
    );

    test('HumanApprovalNodeConfig proposalSchema requires proposalNodeId', () {
      final issues = const HumanApprovalNodeConfig(
        instructions: 'Review.',
        proposalSchema: '{"type":"object"}',
      ).validate();
      expect(issues.map((i) => i.field), contains('proposalSchema'));
    });

    test(
      'HumanApprovalNodeConfig validates proposalSchema JSON Schema syntax',
      () {
        final invalid = const HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: 'planner',
          proposalPath: 'issues',
          proposalSchema: '{bad',
        ).validate();
        expect(invalid.map((i) => i.field), contains('proposalSchema'));

        final valid = const HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: 'planner',
          proposalPath: 'issues',
          proposalSchema: '{"type":"array"}',
        ).validate();
        expect(valid, isEmpty);
      },
    );

    test('HumanApprovalNodeConfig validates proposalPath dot segments', () {
      for (final bad in ['a..b', '.a', 'a.']) {
        final issues = HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: 'planner',
          proposalPath: bad,
        ).validate();
        expect(
          issues.map((i) => i.field),
          contains('proposalPath'),
          reason: 'Expected issue for $bad',
        );
      }

      for (final good in ['issues', 'plan.items.0']) {
        final issues = HumanApprovalNodeConfig(
          instructions: 'Review.',
          proposalNodeId: 'planner',
          proposalPath: good,
        ).validate();
        expect(issues, isEmpty, reason: 'Expected no issue for $good');
      }
    });
  });

  group('Config fields', () {
    // Typed config round-trip per canonical type (drift guard).
    final typedRoundTrip = <String, JsonMap Function(JsonMap)>{
      NodeTypeId.claudeCode: (json) =>
          HarnessNodeConfig.fromJson(json).toJson(),
      NodeTypeId.codex: (json) => HarnessNodeConfig.fromJson(json).toJson(),
      NodeTypeId.geminiCli: (json) => HarnessNodeConfig.fromJson(json).toJson(),
      NodeTypeId.antigravity: (json) =>
          HarnessNodeConfig.fromJson(json).toJson(),
      NodeTypeId.terminal: (json) =>
          TerminalHarnessNodeConfig.fromJson(json).toJson(),
      NodeTypeId.command: (json) => CommandNodeConfig.fromJson(json).toJson(),
      NodeTypeId.testsValidator: (json) =>
          TestsValidatorNodeConfig.fromJson(json).toJson(),
      NodeTypeId.checklistValidator: (json) =>
          ChecklistValidatorNodeConfig.fromJson(json).toJson(),
      NodeTypeId.reviewValidator: (json) =>
          ReviewValidatorNodeConfig.fromJson(json).toJson(),
      NodeTypeId.humanApproval: (json) =>
          HumanApprovalNodeConfig.fromJson(json).toJson(),
      NodeTypeId.fanOut: (json) => FanOutNodeConfig.fromJson(json).toJson(),
    };

    test('T-S1 every descriptor declares config fields', () {
      for (final descriptor in NodeDescriptors.all) {
        expect(descriptor.configFields, isNotEmpty, reason: descriptor.typeId);
      }
    });

    test('T-S2 declared fields match the typed config class', () {
      for (final descriptor in NodeDescriptors.all) {
        final sampleJson = _sample(descriptor.configFields);
        final roundTrip = typedRoundTrip[descriptor.typeId]!(
          _overTheWire(sampleJson),
        );
        expect(
          roundTrip.keys.toSet(),
          descriptor.configFields.map((f) => f.name).toSet(),
          reason: descriptor.typeId,
        );
        if (descriptor.typeId == NodeTypeId.checklistValidator) {
          final rules = roundTrip['rules']! as List<Object?>;
          final firstRule = rules.first! as JsonMap;
          expect(
            firstRule.keys.toSet(),
            _field(descriptor, 'rules').itemFields.map((f) => f.name).toSet(),
          );
        }
        if (headlessHarnessTypeIds.contains(descriptor.typeId)) {
          final fallback = roundTrip['fallback']! as List<Object?>;
          final firstEntry = fallback.first! as JsonMap;
          expect(
            firstEntry.keys.toSet(),
            _field(
              descriptor,
              'fallback',
            ).itemFields.map((f) => f.name).toSet(),
          );
        }
        expect(
          descriptor.validateConfig(sampleJson),
          isEmpty,
          reason: descriptor.typeId,
        );
      }
    });

    test('T-S3 required flags match the freezed required parameters', () {
      expect(
        NodeDescriptors.claudeCode.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        isEmpty,
      );
      expect(
        _field(
          NodeDescriptors.claudeCode,
          'fallback',
        ).itemFields.where((f) => f.required).map((f) => f.name),
        ['harness'],
      );
      expect(
        NodeDescriptors.terminal.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        isEmpty,
      );
      expect(
        NodeDescriptors.command.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        ['command'],
      );
      expect(
        NodeDescriptors.testsValidator.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        ['command'],
      );
      final checklist = _field(NodeDescriptors.checklistValidator, 'rules');
      expect(
        NodeDescriptors.checklistValidator.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        ['rules'],
      );
      expect(checklist.itemFields.where((f) => f.required).map((f) => f.name), [
        'label',
        'kind',
      ]);
      expect(
        NodeDescriptors.reviewValidator.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        ['harnessType'],
      );
      expect(
        NodeDescriptors.humanApproval.configFields
            .where((f) => f.required)
            .map((f) => f.name),
        ['instructions'],
      );
      expect(NodeDescriptors.humanApproval.configFields.map((f) => f.name), [
        'instructions',
        'title',
        'allowFeedback',
        'proposalNodeId',
        'proposalPath',
        'proposalSchema',
      ]);
    });

    test('T-S4 closed values come from the shared constants', () {
      expect(
        _field(NodeDescriptors.reviewValidator, 'harnessType').values,
        headlessHarnessTypeIds,
      );
      final kind = _field(
        NodeDescriptors.checklistValidator,
        'rules',
      ).itemFields.singleWhere((f) => f.name == 'kind');
      expect(kind.values, ChecklistRuleKind.values.map((k) => k.name).toSet());
      final fallbackFields = _field(
        NodeDescriptors.claudeCode,
        'fallback',
      ).itemFields;
      expect(
        fallbackFields.singleWhere((f) => f.name == 'harness').values,
        headlessHarnessTypeIds,
      );
      expect(
        fallbackFields.singleWhere((f) => f.name == 'effort').values,
        isEmpty,
      );
    });

    test('T-S5 requiredOneOf mirrors validate()', () {
      expect(NodeDescriptors.claudeCode.requiredOneOf, [
        'agentId',
        'additionalInstructions',
      ]);
      expect(NodeDescriptors.terminal.requiredOneOf, [
        'agentId',
        'additionalInstructions',
        'command',
      ]);
      expect(NodeDescriptors.reviewValidator.requiredOneOf, [
        'agentId',
        'reviewCriteria',
      ]);
      expect(NodeDescriptors.command.requiredOneOf, isEmpty);
      expect(NodeDescriptors.testsValidator.requiredOneOf, isEmpty);
      expect(NodeDescriptors.checklistValidator.requiredOneOf, isEmpty);
      expect(NodeDescriptors.humanApproval.requiredOneOf, isEmpty);
    });

    test('T-S7 harness descriptors declare model and effort per support', () {
      for (final descriptor in [
        NodeDescriptors.claudeCode,
        NodeDescriptors.codex,
        NodeDescriptors.antigravity,
      ]) {
        expect(_field(descriptor, 'model').values, isEmpty);
        expect(_field(descriptor, 'effort').values, isEmpty);
        expect(descriptor.configFields.map((f) => f.name).toList(), [
          'agentId',
          'additionalInstructions',
          'workingDirectory',
          'timeoutSeconds',
          'model',
          'effort',
          'extraArgs',
          'fallback',
        ]);
      }

      expect(
        NodeDescriptors.geminiCli.configFields.map((f) => f.name).toList(),
        [
          'agentId',
          'additionalInstructions',
          'workingDirectory',
          'timeoutSeconds',
          'model',
          'extraArgs',
          'fallback',
        ],
      );

      final terminalFieldNames = NodeDescriptors.terminal.configFields
          .map((f) => f.name)
          .toSet();
      expect(terminalFieldNames.contains('model'), isFalse);
      expect(terminalFieldNames.contains('effort'), isFalse);
      expect(terminalFieldNames.contains('fallback'), isFalse);
      final reviewFieldNames = NodeDescriptors.reviewValidator.configFields
          .map((f) => f.name)
          .toSet();
      expect(reviewFieldNames.contains('fallback'), isFalse);
    });

    test('T-S8 unsupported fields are refused', () {
      final geminiIssues = NodeDescriptors.geminiCli.validateConfig(const {
        'additionalInstructions': 'x',
        'effort': 'high',
      });
      expect(geminiIssues, hasLength(1));
      expect(geminiIssues.first.field, 'effort');
      expect(
        geminiIssues.first.message,
        'harness.gemini_cli does not support choosing an effort.',
      );

      final terminalIssues = NodeDescriptors.terminal.validateConfig(const {
        'command': 'x',
        'model': 'opus',
      });
      expect(terminalIssues, hasLength(1));
      expect(terminalIssues.first.field, 'model');
      expect(
        terminalIssues.first.message,
        'harness.terminal does not support choosing a model.',
      );

      final terminalFallbackIssues = NodeDescriptors.terminal.validateConfig(
        const {
          'command': 'x',
          'fallback': [
            {'harness': NodeTypeId.codex},
          ],
        },
      );
      expect(terminalFallbackIssues, hasLength(1));
      expect(terminalFallbackIssues.first.field, 'fallback');
      expect(
        terminalFallbackIssues.first.message,
        'harness.terminal does not support choosing a fallback.',
      );

      expect(
        NodeDescriptors.terminal.validateConfig(const {
          'command': 'x',
          'fallback': <Object?>[],
        }),
        isEmpty,
      );

      expect(
        NodeDescriptors.geminiCli.validateConfig(const {
          'additionalInstructions': 'x',
          'effort': '',
        }),
        isEmpty,
      );
      expect(
        NodeDescriptors.claudeCode.validateConfig(const {
          'additionalInstructions': 'x',
          'model': 'opus',
          'effort': 'max',
        }),
        isEmpty,
      );
    });

    test('T-S3 fan_out declares required and optional fields', () {
      expect(
        NodeDescriptors.fanOut.configFields
            .where((f) => f.required)
            .map((f) => f.name)
            .toList(),
        ['workflowId', 'itemsNodeId', 'itemsPath'],
      );
      expect(NodeDescriptors.fanOut.configFields.map((f) => f.name).toList(), [
        'workflowId',
        'itemsNodeId',
        'itemsPath',
        'inputField',
        'overridesField',
        'nameField',
        'concurrency',
        'maxItems',
        'childWorktrees',
      ]);
    });
  });

  group('FanOutNodeConfig', () {
    const base = FanOutNodeConfig(
      workflowId: 'child',
      itemsNodeId: 'planner',
      itemsPath: 'issues',
    );

    test('valid config has no issues and defaults are 2 and 20', () {
      expect(base.validate(), isEmpty);
      expect(base.concurrency, fanOutDefaultConcurrency);
      expect(base.concurrency, 2);
      expect(base.maxItems, 20);
    });

    test('blank required fields are refused', () {
      expect(
        const FanOutNodeConfig(
          workflowId: '  ',
          itemsNodeId: 'planner',
          itemsPath: 'issues',
        ).validate().map((i) => i.field),
        contains('workflowId'),
      );
      expect(
        const FanOutNodeConfig(
          workflowId: 'child',
          itemsNodeId: '  ',
          itemsPath: 'issues',
        ).validate().map((i) => i.field),
        contains('itemsNodeId'),
      );
      expect(
        const FanOutNodeConfig(
          workflowId: 'child',
          itemsNodeId: 'planner',
          itemsPath: '  ',
        ).validate().map((i) => i.field),
        contains('itemsPath'),
      );
    });

    test('dot paths are validated', () {
      for (final bad in ['a..b', '.a', 'a.']) {
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: bad,
          ).validate().map((i) => i.field),
          contains('itemsPath'),
        );
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: 'issues',
            inputField: bad,
          ).validate().map((i) => i.field),
          contains('inputField'),
        );
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: 'issues',
            overridesField: bad,
          ).validate().map((i) => i.field),
          contains('overridesField'),
        );
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: 'issues',
            nameField: bad,
          ).validate().map((i) => i.field),
          contains('nameField'),
        );
      }

      expect(
        const FanOutNodeConfig(
          workflowId: 'child',
          itemsNodeId: 'planner',
          itemsPath: 'plan.items.0',
          inputField: 'title',
          overridesField: '  ',
          nameField: '  ',
        ).validate(),
        isEmpty,
      );
    });

    test('concurrency and maxItems must be positive', () {
      for (final bad in [0, -1]) {
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: 'issues',
            concurrency: bad,
          ).validate().map((i) => i.field),
          contains('concurrency'),
        );
        expect(
          FanOutNodeConfig(
            workflowId: 'child',
            itemsNodeId: 'planner',
            itemsPath: 'issues',
            maxItems: bad,
          ).validate().map((i) => i.field),
          contains('maxItems'),
        );
      }
    });

    test('optional fields are omitted from JSON when null', () {
      final json = base.toJson();
      expect(json.containsKey('inputField'), isFalse);
      expect(json.containsKey('overridesField'), isFalse);
      expect(json.containsKey('nameField'), isFalse);
      expect(json['concurrency'], 2);
      expect(json['maxItems'], 20);
      expect(FanOutNodeConfig.fromJson(_overTheWire(json)), base);
    });

    test('defaultConfig is a blank draft with defaults', () {
      final defaults = NodeDescriptors.fanOut.defaultConfig();
      expect(defaults, {
        'workflowId': '',
        'itemsNodeId': '',
        'itemsPath': '',
        'concurrency': 2,
        'maxItems': 20,
        'childWorktrees': 'useAppSetting',
      });
      expect(
        NodeDescriptors.fanOut.validateConfig(defaults).map((i) => i.field),
        containsAll(['workflowId', 'itemsNodeId', 'itemsPath']),
      );
    });

    test('childWorktrees absent decodes as useAppSetting', () {
      final decoded = FanOutNodeConfig.fromJson(const {
        'workflowId': 'child-wf',
        'itemsNodeId': 'plan',
        'itemsPath': 'items',
      });
      expect(decoded.childWorktrees, ChildWorktreePolicy.useAppSetting);
    });

    test('childWorktrees round trip', () {
      for (final policy in ChildWorktreePolicy.values) {
        final config = FanOutNodeConfig(
          workflowId: 'child-wf',
          itemsNodeId: 'plan',
          itemsPath: 'items',
          childWorktrees: policy,
        );
        final json = config.toJson();
        expect(json['childWorktrees'], policy.name);
        expect(FanOutNodeConfig.fromJson(_overTheWire(json)), config);
      }
    });

    test('unknown childWorktrees is a config issue', () {
      for (final bad in const <Object?>['purge', 1]) {
        final issues = NodeDescriptors.fanOut.validateConfig({
          'workflowId': 'child-wf',
          'itemsNodeId': 'plan',
          'itemsPath': 'items',
          'childWorktrees': bad,
        });
        expect(issues, hasLength(1));
        expect(issues.single.field, 'config');
        expect(issues.single.message, contains('childWorktrees'));
      }
    });

    test('outputs and category', () {
      expect(NodeDescriptors.fanOut.availableOutputs, [
        NodeOutput.onSuccess,
        NodeOutput.onFailure,
      ]);
      expect(NodeDescriptors.fanOut.category, NodeCategory.execution);
      expect(NodeDescriptors.of('fan_out'), same(NodeDescriptors.fanOut));
    });

    test('a malformed config is a config issue', () {
      final issues = NodeDescriptors.fanOut.validateConfig(const {
        'workflowId': 1,
        'itemsNodeId': 'planner',
        'itemsPath': 'issues',
      });
      expect(issues, hasLength(1));
      expect(issues.first.field, 'config');
    });
  });
}
