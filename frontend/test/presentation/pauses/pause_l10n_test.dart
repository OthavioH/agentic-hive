import 'dart:ui';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/pauses/utils/pause_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  group('PauseKind presentation', () {
    test('permissionRequest has its own label and muted accent tone', () {
      expect(PauseKind.permissionRequest.label(l10n), 'Permission request');
      expect(
        PauseL10n.kindLabel(l10n, PauseKind.permissionRequest),
        'Permission request',
      );
      expect(PauseKind.permissionRequest.badgeTone, HiveBadgeTone.accentMuted);
    });

    test('existing kinds keep their labels and tones', () {
      expect(PauseKind.humanApproval.label(l10n), 'Approval');
      expect(PauseKind.humanApproval.badgeTone, HiveBadgeTone.warning);
      expect(PauseKind.askHuman.label(l10n), 'Question');
      expect(PauseKind.askHuman.badgeTone, HiveBadgeTone.info);
    });

    test('ask_human multi-question copy is localized', () {
      expect(
        l10n.pausesAnswerRequiredError,
        'Answer at least one question before submitting.',
      );
      expect(l10n.pausesQuestionLabel(1), 'Question 1');
      expect(l10n.pausesQuestionOfLabel(2, 3), 'Question 2 of 3');
      expect(
        l10n.pausesQuestionFieldSemantic(1, 'Target?'),
        'Question 1: Target?',
      );
      expect(l10n.pausesSuggestionHint(2), 'Fill answer for question 2');
    });
  });
}
