import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the Add / Edit MCP server dialog for [harnessName].
///
/// Existing environment values, header values, secret command arguments, and
/// full remote URLs are never revealed; leaving a masked input blank preserves
/// the stored value on save (ADR 0047).
Future<bool> showHarnessMcpServerDialog(
  BuildContext context, {
  required String harnessName,
  required List<McpServerTransport> supportedTransports,
  required Future<Result<void>> Function(SaveMcpServerRequest request) onSubmit,
  McpServerConfig? existing,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final saved = await HiveDialog.show<bool>(
    context: context,
    barrierLabel: l10n.harnessesMcpDialogCancel,
    builder: (_) => _HarnessMcpServerDialog(
      harnessName: harnessName,
      supportedTransports: supportedTransports,
      onSubmit: onSubmit,
      existing: existing,
    ),
  );
  return saved ?? false;
}

final class _ArgRow {
  new({
    required this.isSecret,
    String initialText = '',
    this.originalIndex,
    this.prefix,
  }) : controller = TextEditingController(text: initialText);

  final LocalKey id = UniqueKey();
  final bool isSecret;
  final int? originalIndex;
  final String? prefix;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

final class _SecretRow {
  new({
    required this.isExistingMasked,
    String initialKey = '',
    String initialValue = '',
  }) : keyController = TextEditingController(text: initialKey),
       valueController = TextEditingController(text: initialValue);

  final LocalKey id = UniqueKey();
  final bool isExistingMasked;
  final TextEditingController keyController;
  final TextEditingController valueController;
  String? keyError;

  void dispose() {
    keyController.dispose();
    valueController.dispose();
  }
}

class _HarnessMcpServerDialog extends StatefulWidget {
  const new({
    required this.harnessName,
    required this.supportedTransports,
    required this.onSubmit,
    this.existing,
  });

  final String harnessName;
  final List<McpServerTransport> supportedTransports;
  final Future<Result<void>> Function(SaveMcpServerRequest request) onSubmit;
  final McpServerConfig? existing;

  @override
  State<_HarnessMcpServerDialog> createState() =>
      _HarnessMcpServerDialogState();
}

class _HarnessMcpServerDialogState extends State<_HarnessMcpServerDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _commandController;
  late final TextEditingController _urlController;
  late McpServerTransport _transport;
  late final List<_ArgRow> _args;
  late final List<_SecretRow> _envRows;
  late final List<_SecretRow> _headerRows;

  String? _nameError;
  String? _commandError;
  String? _urlError;
  String? _submitError;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;
  bool get _existingIsRemote =>
      widget.existing != null &&
      (widget.existing!.transport == McpServerTransport.http ||
          widget.existing!.transport == McpServerTransport.sse);

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final transports = widget.supportedTransports;
    _transport = existing != null && transports.contains(existing.transport)
        ? existing.transport
        : (transports.isNotEmpty ? transports.first : McpServerTransport.stdio);

    _nameController = TextEditingController(text: existing?.name ?? '');
    _commandController = TextEditingController(text: existing?.command ?? '');
    // Remote URLs stay blank on edit so path/query tokens are never exposed.
    _urlController = TextEditingController();

    _args = <_ArgRow>[
      if (existing != null)
        for (final arg in existing.args)
          switch (arg) {
            McpServerArgLiteral(:final value) => _ArgRow(
              isSecret: false,
              initialText: value,
            ),
            McpServerArgSecret(:final originalIndex, :final prefix) => _ArgRow(
              isSecret: true,
              originalIndex: originalIndex,
              prefix: prefix,
            ),
          },
    ];
    _envRows = <_SecretRow>[
      if (existing != null)
        for (final key in existing.envKeys)
          _SecretRow(isExistingMasked: true, initialKey: key),
    ];
    _headerRows = <_SecretRow>[
      if (existing != null)
        for (final key in existing.headerKeys)
          _SecretRow(isExistingMasked: true, initialKey: key),
    ];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _commandController.dispose();
    _urlController.dispose();
    for (final row in _args) {
      row.dispose();
    }
    for (final row in _envRows) {
      row.dispose();
    }
    for (final row in _headerRows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final request = _buildAndValidate(l10n);
    if (request == null) return;

    setState(() {
      _saving = true;
      _submitError = null;
    });
    final result = await widget.onSubmit(request);
    if (!mounted) return;
    switch (result) {
      case Success<void>():
        Navigator.of(context).pop(true);
      case FailureResult<void>(:final failure):
        setState(() {
          _saving = false;
          _submitError = failure.message.trim().isNotEmpty
              ? failure.message
              : l10n.harnessesMcpActionErrorFallback;
        });
    }
  }

  SaveMcpServerRequest? _buildAndValidate(AppLocalizations l10n) {
    String? nameError;
    String? commandError;
    String? urlError;
    var valid = true;

    final name = _nameController.text.trim();
    if (!_isEdit) {
      if (name.isEmpty) {
        nameError = l10n.harnessesMcpValidationNameRequired;
        valid = false;
      } else if (name.startsWith('-') ||
          name.contains(' ') ||
          name.contains('\t') ||
          name.contains('/') ||
          name.contains(r'\')) {
        nameError = l10n.harnessesMcpValidationNameInvalid;
        valid = false;
      }
    }

    final isStdio = _transport == McpServerTransport.stdio;
    if (isStdio) {
      if (_commandController.text.trim().isEmpty) {
        commandError = l10n.harnessesMcpValidationCommandRequired;
        valid = false;
      }
      final envValid = _validateSecretRows(
        _envRows,
        forbiddenChar: '=',
        caseInsensitive: false,
        l10n: l10n,
      );
      if (!envValid) valid = false;
    } else {
      final rawUrl = _urlController.text.trim();
      final canKeepUrl =
          _isEdit && _existingIsRemote && (widget.existing?.urlMasked ?? false);
      if (rawUrl.isEmpty) {
        if (!canKeepUrl) {
          urlError = l10n.harnessesMcpValidationUrlRequired;
          valid = false;
        }
      } else if (!_isValidRemoteUrl(rawUrl)) {
        urlError = l10n.harnessesMcpValidationUrlInvalid;
        valid = false;
      }
      final headersValid = _validateSecretRows(
        _headerRows,
        forbiddenChar: ':',
        caseInsensitive: true,
        l10n: l10n,
      );
      if (!headersValid) valid = false;
    }

    setState(() {
      _nameError = nameError;
      _commandError = commandError;
      _urlError = urlError;
    });
    if (!valid) return null;

    if (isStdio) {
      final args = <McpServerArgInput>[
        for (final row in _args)
          if (row.isSecret &&
              row.originalIndex != null &&
              row.controller.text.isEmpty)
            McpServerArgInput.keepExisting(originalIndex: row.originalIndex!)
          else
            McpServerArgInput.literal(
              value: row.isSecret && row.prefix != null
                  ? '${row.prefix}${row.controller.text}'
                  : row.controller.text,
            ),
      ];
      final env = <McpSecretEntryPatch>[
        for (final row in _envRows)
          McpSecretEntryPatch(
            key: row.keyController.text.trim(),
            keepExisting:
                row.isExistingMasked && row.valueController.text.isEmpty,
            value: row.isExistingMasked && row.valueController.text.isEmpty
                ? null
                : row.valueController.text,
          ),
      ];
      return SaveMcpServerRequest(
        name: _isEdit ? null : name,
        transport: McpServerTransport.stdio,
        command: _commandController.text.trim(),
        args: args,
        env: env,
      );
    }

    final rawUrl = _urlController.text.trim();
    final headers = <McpSecretEntryPatch>[
      for (final row in _headerRows)
        McpSecretEntryPatch(
          key: row.keyController.text.trim(),
          keepExisting:
              row.isExistingMasked && row.valueController.text.isEmpty,
          value: row.isExistingMasked && row.valueController.text.isEmpty
              ? null
              : row.valueController.text,
        ),
    ];
    return SaveMcpServerRequest(
      name: _isEdit ? null : name,
      transport: _transport,
      url: rawUrl.isEmpty ? null : rawUrl,
      headers: headers,
    );
  }

  bool _validateSecretRows(
    List<_SecretRow> rows, {
    required String forbiddenChar,
    required bool caseInsensitive,
    required AppLocalizations l10n,
  }) {
    var allValid = true;
    final seen = <String>{};
    for (final row in rows) {
      final key = row.keyController.text.trim();
      final norm = caseInsensitive ? key.toLowerCase() : key;
      if (key.isEmpty) {
        row.keyError = l10n.harnessesMcpValidationKeyRequired;
        allValid = false;
      } else if (key.contains(forbiddenChar) ||
          RegExp(r'[\s\x00-\x1F\x7F]').hasMatch(key)) {
        row.keyError = l10n.harnessesMcpValidationKeyInvalid;
        allValid = false;
      } else if (!seen.add(norm)) {
        row.keyError = l10n.harnessesMcpValidationDuplicateKey;
        allValid = false;
      } else {
        row.keyError = null;
      }
    }
    return allValid;
  }

  bool _isValidRemoteUrl(String raw) {
    if (RegExp(r'[\s\x00-\x1F\x7F]').hasMatch(raw)) return false;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final existing = widget.existing;
    final isStdio = _transport == McpServerTransport.stdio;
    final transports = widget.supportedTransports;

    final title = _isEdit
        ? l10n.harnessesMcpDialogEditTitle(existing!.name)
        : l10n.harnessesMcpDialogAddTitle(widget.harnessName);

    final urlMaskedOnEdit =
        _isEdit && _existingIsRemote && (existing?.urlMasked ?? false);

    return HiveDialog(
      title: title,
      content: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: spacing.space8 * 6,
          maxWidth: spacing.space8 * 8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            HiveInsetPanel(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  HiveIcon(
                    HiveIcons.info,
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                  SizedBox(width: spacing.space1),
                  Expanded(
                    child: Text(
                      l10n.harnessesMcpDialogReachNote(widget.harnessName),
                      style: typography.bodySmall.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_submitError case final error?) ...<Widget>[
              SizedBox(height: spacing.space2),
              HiveBanner(
                key: const ValueKey<String>('harness_mcp_dialog_error'),
                tone: HiveFeedbackTone.danger,
                density: HiveBannerDensity.compact,
                liveRegion: true,
                title: error,
              ),
            ],
            SizedBox(height: spacing.space2),
            HiveTextField(
              key: const ValueKey<String>('harness_mcp_name_field'),
              label: l10n.harnessesMcpDialogNameLabel,
              hint: l10n.harnessesMcpDialogNameHint,
              controller: _nameController,
              errorText: _nameError,
              readOnly: _isEdit,
              enabled: !_saving,
              autofocus: !_isEdit,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            if (transports.length >= 2) ...<Widget>[
              SizedBox(height: spacing.space2),
              Align(
                alignment: Alignment.centerLeft,
                child: HiveSegmentedControl<McpServerTransport>(
                  key: const ValueKey<String>('harness_mcp_transport_control'),
                  semanticLabel: l10n.harnessesMcpDialogTransportLabel,
                  selected: _transport,
                  onChanged: _saving
                      ? null
                      : (next) => setState(() {
                          _transport = next;
                          _commandError = null;
                          _urlError = null;
                          _submitError = null;
                        }),
                  segments: <HiveSegment<McpServerTransport>>[
                    for (final transport in transports)
                      HiveSegment<McpServerTransport>(
                        value: transport,
                        label: _transportLabel(transport, l10n),
                      ),
                  ],
                ),
              ),
            ],
            SizedBox(height: spacing.space2),
            if (isStdio) ...<Widget>[
              HiveTextField(
                key: const ValueKey<String>('harness_mcp_command_field'),
                label: l10n.harnessesMcpDialogCommandLabel,
                hint: l10n.harnessesMcpDialogCommandHint,
                controller: _commandController,
                errorText: _commandError,
                enabled: !_saving,
                autofocus: _isEdit,
                onChanged: (_) {
                  if (_commandError != null) {
                    setState(() => _commandError = null);
                  }
                },
              ),
              SizedBox(height: spacing.space2),
              _ArgsEditorSection(
                rows: _args,
                enabled: !_saving,
                onAdd: () =>
                    setState(() => _args.add(_ArgRow(isSecret: false))),
                onRemove: (row) => setState(() {
                  _args.remove(row);
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => row.dispose(),
                  );
                }),
                onChanged: () => setState(() {}),
              ),
              SizedBox(height: spacing.space2),
              _SecretMapEditorSection(
                keyPrefix: 'env',
                label: l10n.harnessesMcpDialogEnvLabel,
                emptyText: l10n.harnessesMcpDialogEnvEmpty,
                keyHint: l10n.harnessesMcpDialogKeyHintEnv,
                addButtonLabel: l10n.harnessesMcpDialogAddEnv,
                rows: _envRows,
                enabled: !_saving,
                onAdd: () => setState(
                  () => _envRows.add(_SecretRow(isExistingMasked: false)),
                ),
                onRemove: (row) => setState(() {
                  _envRows.remove(row);
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => row.dispose(),
                  );
                }),
                onChanged: () => setState(() {}),
              ),
            ] else ...<Widget>[
              HiveTextField(
                key: const ValueKey<String>('harness_mcp_url_field'),
                label: l10n.harnessesMcpDialogUrlLabel,
                hint: urlMaskedOnEdit
                    ? l10n.harnessesMcpDialogUrlMaskedHint
                    : l10n.harnessesMcpDialogUrlHint,
                helperText: urlMaskedOnEdit
                    ? (existing?.host != null && existing!.host!.isNotEmpty
                          ? l10n.harnessesMcpDialogUrlMaskedHelper(
                              existing.host!,
                            )
                          : l10n.harnessesMcpDialogUrlMaskedHelperNoHost)
                    : null,
                controller: _urlController,
                errorText: _urlError,
                enabled: !_saving,
                autofocus: _isEdit,
                onChanged: (_) {
                  if (_urlError != null) setState(() => _urlError = null);
                },
              ),
              SizedBox(height: spacing.space2),
              _SecretMapEditorSection(
                keyPrefix: 'header',
                label: l10n.harnessesMcpDialogHeadersLabel,
                emptyText: l10n.harnessesMcpDialogHeadersEmpty,
                keyHint: l10n.harnessesMcpDialogKeyHintHeader,
                addButtonLabel: l10n.harnessesMcpDialogAddHeader,
                rows: _headerRows,
                enabled: !_saving,
                onAdd: () => setState(
                  () => _headerRows.add(_SecretRow(isExistingMasked: false)),
                ),
                onRemove: (row) => setState(() {
                  _headerRows.remove(row);
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => row.dispose(),
                  );
                }),
                onChanged: () => setState(() {}),
              ),
            ],
            if (_isEdit && (existing?.hasPreservedExtras ?? false)) ...<Widget>[
              SizedBox(height: spacing.space2),
              Text(
                l10n.harnessesMcpServersPreservedExtras,
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        HiveButton(
          key: const ValueKey<String>('harness_mcp_dialog_cancel'),
          label: l10n.harnessesMcpDialogCancel,
          variant: HiveButtonVariant.secondary,
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        ),
        HiveButton(
          key: const ValueKey<String>('harness_mcp_dialog_save'),
          label: _isEdit
              ? l10n.harnessesMcpDialogSave
              : l10n.harnessesMcpDialogAddSubmit,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }

  String _transportLabel(McpServerTransport transport, AppLocalizations l10n) =>
      switch (transport) {
        McpServerTransport.stdio => l10n.harnessesMcpServersTransportStdio,
        McpServerTransport.http => l10n.harnessesMcpServersTransportHttp,
        McpServerTransport.sse => l10n.harnessesMcpServersTransportSse,
        McpServerTransport.unknown => transport.name,
      };
}

class _ArgsEditorSection extends StatelessWidget {
  const new({
    required this.rows,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
  });

  final List<_ArgRow> rows;
  final bool enabled;
  final VoidCallback onAdd;
  final ValueChanged<_ArgRow> onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    final secretHint = l10n.harnessesMcpDialogArgSecretHint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.harnessesMcpDialogArgsLabel,
          style: typography.label.copyWith(color: colors.onSurface),
        ),
        SizedBox(height: spacing.space1),
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: spacing.space1),
            child: Text(
              l10n.harnessesMcpDialogArgsEmpty,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          )
        else
          for (final (index, row) in rows.indexed) ...<Widget>[
            Row(
              key: row.id,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      HiveTextField(
                        key: ValueKey<String>('harness_mcp_arg_$index'),
                        label: l10n.harnessesMcpDialogArgLabel(index + 1),
                        showLabel: false,
                        controller: row.controller,
                        obscureText: row.isSecret,
                        enabled: enabled,
                        hint: row.isSecret
                            ? (row.prefix != null
                                  ? '${row.prefix} ($secretHint)'
                                  : secretHint)
                            : l10n.harnessesMcpDialogArgHint,
                        trailing: row.isSecret
                            ? HiveBadge(
                                label: row.controller.text.isEmpty
                                    ? l10n.harnessesMcpDialogSecretSavedBadge
                                    : l10n.harnessesMcpDialogSecretReplaceBadge,
                                tone: row.controller.text.isEmpty
                                    ? HiveBadgeTone.neutral
                                    : HiveBadgeTone.warning,
                              )
                            : null,
                        onChanged: (_) => onChanged(),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: spacing.space1),
                HiveIconButton(
                  icon: HiveIcons.delete,
                  semanticLabel: l10n.harnessesMcpDialogRemoveArg(index + 1),
                  onPressed: enabled ? () => onRemove(row) : null,
                ),
              ],
            ),
            SizedBox(height: spacing.space1),
          ],
        HiveButton(
          key: const ValueKey<String>('harness_mcp_add_arg_button'),
          label: l10n.harnessesMcpDialogAddArg,
          icon: HiveIcons.add,
          variant: HiveButtonVariant.secondary,
          size: HiveButtonSize.small,
          onPressed: enabled ? onAdd : null,
        ),
      ],
    );
  }
}

class _SecretMapEditorSection extends StatelessWidget {
  const new({
    required this.keyPrefix,
    required this.label,
    required this.emptyText,
    required this.keyHint,
    required this.addButtonLabel,
    required this.rows,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
  });

  final String keyPrefix;
  final String label;
  final String emptyText;
  final String keyHint;
  final String addButtonLabel;
  final List<_SecretRow> rows;
  final bool enabled;
  final VoidCallback onAdd;
  final ValueChanged<_SecretRow> onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label, style: typography.label.copyWith(color: colors.onSurface)),
        SizedBox(height: spacing.space1),
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: spacing.space1),
            child: Text(
              emptyText,
              style: typography.bodySmall.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          )
        else
          for (final (index, row) in rows.indexed) ...<Widget>[
            Row(
              key: row.id,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 2,
                  child: HiveTextField(
                    key: ValueKey<String>(
                      'harness_mcp_${keyPrefix}_key_$index',
                    ),
                    label: l10n.harnessesMcpDialogKeyLabel,
                    showLabel: false,
                    controller: row.keyController,
                    hint: keyHint,
                    errorText: row.keyError,
                    readOnly: row.isExistingMasked,
                    enabled: enabled,
                    onChanged: (_) {
                      row.keyError = null;
                      onChanged();
                    },
                  ),
                ),
                SizedBox(width: spacing.space1),
                Expanded(
                  flex: 3,
                  child: HiveTextField(
                    key: ValueKey<String>(
                      'harness_mcp_${keyPrefix}_value_$index',
                    ),
                    label: l10n.harnessesMcpDialogValueLabel(
                      row.keyController.text.trim().isEmpty
                          ? '${index + 1}'
                          : row.keyController.text.trim(),
                    ),
                    showLabel: false,
                    controller: row.valueController,
                    obscureText: true,
                    enabled: enabled,
                    hint: row.isExistingMasked
                        ? l10n.harnessesMcpDialogValueHintMasked
                        : l10n.harnessesMcpDialogValueHintNew,
                    trailing: row.isExistingMasked
                        ? HiveBadge(
                            label: row.valueController.text.isEmpty
                                ? l10n.harnessesMcpDialogSecretSavedBadge
                                : l10n.harnessesMcpDialogSecretReplaceBadge,
                            tone: row.valueController.text.isEmpty
                                ? HiveBadgeTone.neutral
                                : HiveBadgeTone.warning,
                          )
                        : null,
                    onChanged: (_) => onChanged(),
                  ),
                ),
                SizedBox(width: spacing.space1),
                HiveIconButton(
                  key: ValueKey<String>(
                    'harness_mcp_${keyPrefix}_remove_$index',
                  ),
                  icon: HiveIcons.delete,
                  semanticLabel: l10n.harnessesMcpDialogRemoveEntryTooltip(
                    row.keyController.text.trim().isEmpty
                        ? '${index + 1}'
                        : row.keyController.text.trim(),
                  ),
                  onPressed: enabled ? () => onRemove(row) : null,
                ),
              ],
            ),
            SizedBox(height: spacing.space1),
          ],
        HiveButton(
          key: ValueKey<String>('harness_mcp_add_${keyPrefix}_button'),
          label: addButtonLabel,
          icon: HiveIcons.add,
          variant: HiveButtonVariant.secondary,
          size: HiveButtonSize.small,
          onPressed: enabled ? onAdd : null,
        ),
      ],
    );
  }
}
