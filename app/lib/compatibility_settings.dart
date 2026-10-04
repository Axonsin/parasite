import 'package:flutter/material.dart';

class CompatibilitySettings extends StatelessWidget {
  final Map<String, dynamic> state;
  final bool disabled;
  final bool armed;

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
      final value = state[key] as String?;
      return ListTile(
        title: Text(title),
        subtitle: DropdownButton<String>(
          key: ValueKey(key),
          isExpanded: true,
          value: options.containsKey(value) ? value : options.keys.first,
          items: options.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: disabled || armed
              ? null
              : (v) {
                  if (v != null) onChanged(key, v);
                },
        ),
      );
    }

    const hooks = {
      'short': '短入口 hook 已成功',
      'inline': '常规 inline hook 已成功',
      'fallback': '存在入口回退到 PLT / dlsym',
      'unknown': '尚无当前进程记录',
    };
    return Card(
      child: ExpansionTile(
        key: ValueKey('compat-${state['package']}'),
        title: const Text('高级兼容设置'),
        subtitle: Text('${state['package'] ?? ''}'),
        children: [
          choice('hook_policy', 'Vulkan hook 策略', const {
            'auto': '自动（推荐）',
            'legacy': '不使用短入口修复',
          }),
          // 文件名选项仅影响默认捕获层，自定义 SO 保留原名。khronos 冒用系统
          // 自带校验层名；random 每次 arm 换一个随机后缀，不留稳定特征。
          choice('deployment_name', '投送文件名', const {
            'parasite': 'Parasite 名称（推荐）',
            'original': '原始名称',
            'khronos': '伪装系统校验层（khronos_validation）',
            'random': '随机后缀（每次武装更换）',
          }),
          if (pending)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '兼容设置已修改，重新武装并启动后生效。',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12.5,
                ),
              ),
            ),
          ListTile(
            title: const Text('本次运行状态'),
            subtitle: Text(
              '已投送：${(state['deployed_file'] ?? '').isEmpty ? '无' : state['deployed_file']}\n'
              '进程：${(state['pid'] ?? '').isEmpty ? '未运行' : state['pid']}\n'
              '实际策略：${const {'auto': '自动', 'legacy': '不使用短入口修复'}[state['runtime_policy']] ?? '尚无记录'}\n'
              '${hooks[state['runtime_hook']] ?? hooks['unknown']}\n'
              '引擎捕获层：$captureText',
            ),
          ),
        ],
      ),
    );
  }
}
