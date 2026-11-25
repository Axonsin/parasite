import 'dart:async';

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';
import 'settings_widgets.dart';
import 'theme.dart';

/// Shown while a disarmed edit waits for the next arm to apply it.
Widget _pendingNotice(BuildContext context, AppLocalizations l10n) {
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(vertical: Space.xs),
    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: Radii.controlBorder,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: Theme.of(context).colorScheme.onErrorContainer,
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            l10n.compatPendingWarning,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Stands in for the controls while armed: the module rejects edits then.
Widget _lockedNotice(AppLocalizations l10n) => SettingsRow(
  title: l10n.compatLockedTitle,
  subtitle: l10n.compatLockedSubtitle,
);

class CompatibilitySettings extends StatelessWidget {
  final Map<String, dynamic> state;
  final bool disabled;
  final bool armed;
  final bool shortHookSupported;
  final bool embedded;

  /// True once the user edited this target's policy while disarmed; the module
  /// only applies the file at the next arm, so show a pending warning until then.
  final bool pending;
  final void Function(String key, String value) onChanged;

  const CompatibilitySettings({
    super.key,
    required this.state,
    required this.disabled,
    required this.armed,
    required this.onChanged,
    this.pending = false,
    this.shortHookSupported = true,
    this.embedded = false,
  });

  /// Engine-capture evidence; graphics_api says which side proved it (Vulkan
  /// VKINJECT engine records, or GLES layer init plus capturer registration).
  String captureText(AppLocalizations l10n) {
    if (state['engine_capture'] != 'observed') return l10n.compatNotConfirmed;
    final api = switch (state['graphics_api']) {
      'vulkan' => 'Vulkan',
      'gles' => 'GLES',
      _ => '',
    };
    return api.isEmpty
        ? l10n.compatEngineCaptureGeneric
        : l10n.compatEngineCaptureWithApi(api);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget choice(String key, String title, Map<String, String> options) {
      return SettingsChoice(
        key: ValueKey(key),
        label: title,
        value: state[key] as String? ?? options.keys.first,
        options: options,
        enabled: !disabled && !armed && (key != 'hook_policy' || shortHookSupported),
        onChanged: (value) => onChanged(key, value),
      );
    }

    final hooks = {
      'short': l10n.compatHookShort,
      'inline': l10n.compatHookInline,
      'fallback': l10n.compatHookFallback,
      'unknown': l10n.compatHookUnknown,
    };
    final children = <Widget>[
      SettingsRow(
        title: l10n.compatCurrentTarget,
        subtitle: '${state['package'] ?? ''}',
      ),
      choice('hook_policy', l10n.compatHookPolicyTitle, {
        'auto': l10n.compatHookAuto,
        'legacy': l10n.compatHookLegacy,
      }),
      if (!shortHookSupported)
        SettingsRow(
          title: l10n.compatShortHookUnsupportedTitle,
          subtitle: l10n.compatShortHookUnsupportedDescription,
          enabled: false,
        ),
      // 文件名选项仅影响默认捕获层，自定义 SO 保留原名。khronos 冒用系统
      // 自带校验层名；random 每次 arm 换一个随机后缀，不留稳定特征。
      choice('deployment_name', l10n.compatDeploymentTitle, {
        'parasite': l10n.compatDeployParasite,
        'original': l10n.compatDeployOriginal,
        'khronos': l10n.compatDeployKhronos,
        'random': l10n.compatDeployRandom,
      }),
      if (pending) _pendingNotice(context, l10n),
      if (armed) _lockedNotice(l10n),
      SettingsRow(
        title: l10n.compatDeployedFile,
        subtitle: (state['deployed_file'] ?? '').isEmpty
            ? l10n.compatNone
            : '${state['deployed_file']}',
      ),
      SettingsRow(
        title: l10n.compatTargetProcess,
        subtitle: (state['pid'] ?? '').isEmpty
            ? l10n.compatNotRunning
            : '${state['pid']}',
      ),
      SettingsRow(
        title: l10n.compatRuntimePolicy,
        enabled: shortHookSupported,
        subtitle: !shortHookSupported
            ? l10n.compatExtensionUnconfirmed
            : {
                    'auto': l10n.compatRuntimeAuto,
                    'legacy': l10n.compatHookLegacy,
                  }[state['runtime_policy']] ??
                  l10n.compatRuntimeUnknown,
      ),
      SettingsRow(
        title: l10n.compatHookStatusTitle,
        enabled: shortHookSupported,
        subtitle: shortHookSupported
            ? hooks[state['runtime_hook']] ?? hooks['unknown']
            : l10n.compatExtensionUnconfirmed,
      ),
      SettingsRow(
        title: l10n.compatEngineCaptureTitle,
        subtitle: captureText(l10n),
      ),
    ];
    if (embedded) {
      return SettingsSubsection(
        title: l10n.compatSectionTitle,
        description: l10n.compatSectionDescription,
        children: children,
      );
    }
    return SettingsSection(
      title: l10n.compatSectionTitle,
      description: l10n.compatSectionDescription,
      children: children,
    );
  }
}

/// Per-target Frida settings. They save through the same compat-set command and
/// share the notices with [CompatibilitySettings], but live in the Frida section.
class FridaCompatibilitySettings extends StatelessWidget {
  final Map<String, dynamic> state;
  final bool disabled;
  final bool armed;
  final bool pending;

  /// Returns the save's future so an input row can tell a rejected value from a
  /// saved one.
  final FutureOr<void> Function(String key, String value) onChanged;

  const FridaCompatibilitySettings({
    super.key,
    required this.state,
    required this.disabled,
    required this.armed,
    required this.onChanged,
    this.pending = false,
  });

  // The basename rule the module's compat-set applies to frida_preload.
  static final RegExp _libraryName = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final enabled = !disabled && !armed;
    // A module older than a setting omits its key from status. Sending it anyway
    // would only draw "invalid compatibility policy", so leave the control out.
    final renameSupported = state.containsKey('frida_rename');
    final preloadSupported = state.containsKey('frida_preload');
    final children = <Widget>[
      if (!renameSupported && !preloadSupported)
        SettingsRow(title: l10n.compatFridaUnsupported, enabled: false)
      else ...[
        SettingsRow(
          title: l10n.compatCurrentTarget,
          subtitle: '${state['package'] ?? ''}',
        ),
        if (renameSupported) ...[
          SettingsChoice(
            key: const ValueKey('frida_rename'),
            label: l10n.compatFridaRenameTitle,
            value: state['frida_rename'] == '0' ? '0' : '1',
            options: {
              '1': l10n.compatFridaRenameOn,
              '0': l10n.compatFridaRenameOff,
            },
            enabled: enabled,
            onChanged: (value) => onChanged('frida_rename', value),
          ),
          SettingsNumber(
            key: const ValueKey('frida_unhook'),
            label: l10n.compatFridaUnhookTitle,
            value: '${int.tryParse('${state['frida_unhook'] ?? ''}') ?? 0}',
            enabled: enabled,
            validator: (text) {
              final seconds = int.tryParse(text);
              return seconds == null || seconds < 0 || seconds > 600
                  ? l10n.compatFridaUnhookInvalid
                  : null;
            },
            onSubmitted: (value) => onChanged('frida_unhook', value),
          ),
        ],
        if (preloadSupported)
          SettingsInput(
            key: const ValueKey('frida_preload'),
            label: l10n.compatFridaPreloadTitle,
            value: '${state['frida_preload'] ?? ''}',
            hint: l10n.compatFridaPreloadHint,
            enabled: enabled,
            compact: false,
            width: 220,
            validator: (text) => text.isEmpty || _libraryName.hasMatch(text)
                ? null
                : l10n.compatFridaPreloadInvalid,
            onSubmitted: (value) => onChanged('frida_preload', value),
          ),
        if (pending) _pendingNotice(context, l10n),
        if (armed) _lockedNotice(l10n),
      ],
    ];
    return SettingsSubsection(
      title: l10n.compatFridaSectionTitle,
      description: l10n.compatFridaSectionDescription,
      children: children,
    );
  }
}
