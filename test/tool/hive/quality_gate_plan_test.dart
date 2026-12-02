import 'package:test/test.dart';

import '../../../tool/src/hive/quality_gate_plan.dart';

void main() {
  test('a shared change tests shared and its dependents', () {
    expect(affectedPackages(['shared/lib/src/x.dart']), {
      WorkspacePackage.shared,
      WorkspacePackage.backend,
      WorkspacePackage.frontend,
    });
  });

  test('a design system change tests its dependents', () {
    expect(affectedPackages(['design_system/lib/a.dart']), {
      WorkspacePackage.designSystem,
      WorkspacePackage.widgetbook,
      WorkspacePackage.frontend,
    });
  });

  test('tool and root tests map to the root package', () {
    expect(affectedPackages(['tool/hive/x.dart', 'test/tool/y.dart']), {
      WorkspacePackage.root,
    });
  });

  test('hive_lints maps to its package; old tools path does not', () {
    const oldPath =
        'tools'
        '/hive_lints/lib/a.dart';
    expect(WorkspacePackage.hiveLints.folder, 'packages/hive_lints');
    expect(affectedPackages(['packages/hive_lints/lib/a.dart']), {
      WorkspacePackage.hiveLints,
    });
    expect(affectedPackages([oldPath]), isEmpty);
  });

  test('acp_client maps to its package; other packages folders do not', () {
    expect(affectedPackages(['packages/acp_client/lib/a.dart']), {
      WorkspacePackage.acpClient,
    });
    expect(affectedPackages(['packages/other/a.dart']), isEmpty);
  });

  test('docs, agents and CI files need no tests', () {
    expect(
      affectedPackages([
        'docs/adrs/0001.md',
        '.agents/agents/a.md',
        '.github/workflows/ci.yml',
      ]),
      isEmpty,
    );
  });

  group('pickBase', () {
    test('picks the ref with the fewest commits ahead', () {
      expect(
        pickBase({'origin/development': 12, 'origin/spec/7': 3}),
        'origin/spec/7',
      );
      expect(
        pickBase({'origin/development': 2, 'origin/spec/7': 3}),
        'origin/development',
      );
    });

    test('prefers a spec branch on a tie', () {
      expect(
        pickBase({'origin/development': 3, 'origin/spec/7': 3}),
        'origin/spec/7',
      );
    });
  });
}
