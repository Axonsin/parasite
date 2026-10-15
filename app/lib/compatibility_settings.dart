import 'package:flutter/material.dart';

import 'settings_widgets.dart';
import 'theme.dart';

class CompatibilitySettings extends StatelessWidget {
  final Map<String, dynamic> state;
  final bool disabled;
  final bool armed;
  final bool shortHookSupported;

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
  });

  /// Engine-capture evidence; graphics_api says which side proved it (Vulkan
  /// VKINJECT engine records, or GLES layer init plus capturer registration).
  String get captureText {
    if (state['engine_capture'] != 'observed') return '尚未确认';
    const apis = {'vulkan': '（Vulkan）', 'gles': '（GLES）'};
    return '已观察到引擎注入及层初始化${apis[state['graphics_api']] ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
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

    const hooks = {
      'short': '短入口 hook 已成功',
      'inline': '常规 inline hook 已成功',
      'fallback': '存在入口回退到 PLT / dlsym',
      'unknown': '尚无当前进程记录',
    };
    return SettingsSection(
      title: '目标应用兼容',
      description: '设置按目标应用保存，重新附加并启动后生效',
      children: [
        SettingsRow(title: '当前目标', subtitle: '${state['package'] ?? ''}'),
        choice('hook_policy', 'Vulkan hook 策略', const {
          'auto': '自动（推荐）',
          'legacy': '不使用短入口修复',
        }),
        if (!shortHookSupported) const SettingsRow(title: '短入口 Hook 扩展未确认', subtitle: '当前捕获层不支持此设置，需要 bundled 扩展', enabled: false),
        // 文件名选项仅影响默认捕获层，自定义 SO 保留原名。khronos 冒用系统
        // 自带校验层名；random 每次 arm 换一个随机后缀，不留稳定特征。
        choice('deployment_name', '投送文件名', const {
          'parasite': 'Parasite 名称（推荐）',
          'original': '原始名称',
          'khronos': '伪装系统校验层（khronos_validation）',
          'random': '随机后缀（每次附加更换）',
        }),
        if (pending)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: Space.xs),
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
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
                    '兼容设置已修改，重新附加并启动后生效。',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (armed) const SettingsRow(title: '兼容设置已锁定', subtitle: '请先解除附加再修改'),
        SettingsRow(
          title: '已投送文件',
          subtitle: (state['deployed_file'] ?? '').isEmpty
              ? '无'
              : '${state['deployed_file']}',
        ),
        SettingsRow(
          title: '目标进程',
          subtitle: (state['pid'] ?? '').isEmpty ? '未运行' : '${state['pid']}',
        ),
        SettingsRow(
          title: '实际运行策略',
          enabled: shortHookSupported,
          subtitle:
              !shortHookSupported ? '当前捕获层未确认此扩展' : const {
                'auto': '自动',
                'legacy': '不使用短入口修复',
              }[state['runtime_policy']] ??
              '尚无记录',
        ),
        SettingsRow(
          title: 'Hook 运行状态',
          enabled: shortHookSupported,
          subtitle: shortHookSupported ? hooks[state['runtime_hook']] ?? hooks['unknown'] : '当前捕获层未确认此扩展',
        ),
        SettingsRow(title: '引擎捕获层', subtitle: captureText),
      ],
    );
  }
}
