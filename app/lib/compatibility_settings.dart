import 'package:flutter/material.dart';

class CompatibilitySettings extends StatelessWidget {
  final Map<String, dynamic> state;
  final bool disabled;
  final bool armed;
  final void Function(String key, String value) onChanged;

  const CompatibilitySettings({
    super.key,
    required this.state,
    required this.disabled,
    required this.armed,
    required this.onChanged,
  });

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
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '仅对当前目标保存。解除武装后修改，重新武装并启动生效。'
              '传统方式和原始文件名用于兼容性对照，可能导致无法捕获或游戏退出。',
            ),
          ),
          choice('hook_policy', 'Vulkan hook 策略', const {
            'auto': '自动（推荐）',
            'legacy': '传统方式（不使用短入口修复）',
          }),
          choice('deployment_name', '投送文件名', const {
            'parasite': 'Parasite 名称（推荐）',
            'original': '原始名称',
          }),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('文件名选项仅影响默认捕获层，自定义 SO 保留原名。'),
          ),
          ListTile(
            title: const Text('本次运行状态'),
            subtitle: Text(
              '已投送：${(state['deployed_file'] ?? '').isEmpty ? '无' : state['deployed_file']}\n'
              '进程：${(state['pid'] ?? '').isEmpty ? '未运行' : state['pid']}\n'
              '实际策略：${const {'auto': '自动', 'legacy': '传统方式'}[state['runtime_policy']] ?? '尚无记录'}\n'
              '${hooks[state['runtime_hook']] ?? hooks['unknown']}\n'
              'Unity 捕获层：${state['engine_capture'] == 'observed' ? '已观察到引擎注入及层初始化' : '尚未确认'}',
            ),
          ),
        ],
      ),
    );
  }
}
