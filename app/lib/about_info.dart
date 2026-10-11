import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'parasite.dart';

Map<String, dynamic> infoMap(dynamic value) => value is Map
    ? value.map((key, value) => MapEntry('$key', value))
    : <String, dynamic>{};
String infoText(dynamic value) {
  if (value == null || value == '' || value == 'unknown') return '未知（未提供）';
  if (value is bool) return value ? '是' : '否';
  if (value is List) return value.map(infoText).join(' / ');
  return '$value';
}

String infoBytes(dynamic value) {
  if (value is! num || value < 0) return '未知（读取不可用）';
  return '${(value / 1073741824).toStringAsFixed(2)} GiB（${value.toInt()} 字节）';
}

/// Only hash-matched provenance may describe the installed layer, including renamed artifacts.
class LayerProvenance {
  const LayerProvenance(
    this.state, [
    this.record = const {},
    this.artifact = const {},
  ]);
  final String state;
  final Map<String, dynamic> record;
  final Map<String, dynamic> artifact;
  bool get verified => state == '已匹配 SHA-256';

  factory LayerProvenance.read(Map<String, dynamic> detail, String sha) {
    final encoded = detail['build_info_base64'];
    if (detail['build_record_state'] != 'present') {
      return LayerProvenance(switch (detail['build_record_state']) {
        'invalid_size' => '构建记录大小无效',
        'unreadable' => '构建记录无法读取',
        _ => '未知（无构建记录）',
      });
    }
    try {
      final record = infoMap(
        jsonDecode(utf8.decode(base64Decode(encoded as String))),
      );
      if (record.isEmpty || record['artifacts'] is! List) {
        return const LayerProvenance('构建记录格式无效');
      }
      if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha)) {
        return const LayerProvenance('无法核验（SO 哈希不可用）');
      }
      for (final value in record['artifacts'] as List) {
        final artifact = infoMap(value);
        if (artifact['sha256'] is String &&
            (artifact['sha256'] as String).toLowerCase() == sha.toLowerCase()) {
          return LayerProvenance('已匹配 SHA-256', record, artifact);
        }
      }
      return const LayerProvenance('不匹配（记录不属于当前 SO）');
    } catch (_) {
      return const LayerProvenance('构建记录格式无效');
    }
  }
}

class AboutSnapshot {
  const AboutSnapshot({
    this.environment = const {},
    this.status,
    this.detail = const {},
    this.errors = const {},
    this.collectedAt,
  });
  final Map<String, dynamic> environment;
  final ParasiteState? status;
  final Map<String, dynamic> detail;
  final Map<String, String> errors;
  final DateTime? collectedAt;
  LayerProvenance get provenance =>
      LayerProvenance.read(detail, status?.layerSha ?? '');
  Map<String, dynamic> get app => infoMap(environment['app']);
  Map<String, dynamic> get appBuild {
    try {
      return infoMap(jsonDecode(app['build_info'] as String));
    } catch (_) {
      return {};
    }
  }

  /// Shared by the page and clipboard: explicit fields exclude tokens, identifiers and app lists.
  Map<String, Map<String, String>> get groups {
    final s = status;
    final device = infoMap(environment['device']);
    final graphics = infoMap(environment['graphics']);
    final permissions = infoMap(environment['permissions']);
    final module = infoMap(detail['module_details']);
    final root = infoMap(detail['environment']);
    final agent = infoMap(s?.snapshot['agent']);
    final storage = infoMap(device['download_storage']);
    final p = provenance;
    final r = p.record;
    final artifact = p.artifact;
    final toolchain = infoMap(r['toolchain']);
    final flags = infoMap(r['cmake_flags']);
    final build = appBuild;
    String text(dynamic v) => infoText(v);
    return {
      '应用信息': {
        '名称': 'Parasite · RDC Parasite',
        'App 版本': text(app['version']),
        '构建号': text(app['build_number']),
        '包名': text(app['package']),
        '运行模式': kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
        '源码提交': text(build['commit']),
        '构建时源码有修改': text(build['dirty']),
        '构建时间（UTC）': text(build['build_time']),
        'Flutter 构建版本': text(build['flutter']),
        'Dart 构建版本': text(build['dart']),
      },
      '模块信息': {
        '模块名称': text(module['name']),
        '模块版本': text(s?.moduleVersion),
        '模块 versionCode': text(module['version_code']),
        '作者': text(module['author']),
        '模块 API': text(s?.api),
        'App 最低兼容 API': '${Parasite.supportedApi}',
        'API 3 扩展功能': s == null
            ? '未知（代理不可用）'
            : s.api >= 3
            ? '支持'
            : '需要升级模块',
        '模块目录': text(s?.moduleDir),
        '配置目录': text(module['config_dir']),
        '日志目录': text(module['log_dir']),
        '开机代理': s == null ? '未知（代理不可用）' : text(s.agentEnabled),
        '代理连接': s == null ? '不可用' : '已响应',
        '代理运行': text(agent['running']),
      },
      'RenderDic / SO': {
        '文件名': text(s?.soFile),
        '路径': text(s?.layerPath),
        '大小': s == null
            ? '未知（代理不可用）'
            : '${(s.layerSize / 1048576).toStringAsFixed(2)} MiB（${s.layerSize} 字节）',
        'SHA-256': text(s?.layerSha),
        '构建来源校验': p.state,
        'RenderDoc 基础版本': text(r['renderdoc_version']),
        'RenderDic 提交': text(r['renderdic_commit']),
        '构建时源码有修改': text(r['renderdic_dirty']),
        'SO 构建时间（UTC）': text(r['build_time'] ?? r['build_date']),
        'Build ID': text(artifact['build_id']),
        'ABI': text(
          artifact['abi'] ?? flags['ANDROID_ABI'] ?? artifact['machine'],
        ),
        '包含调试符号': text(artifact['has_debug_info']),
        '属性触发支持': s == null ? '未知（代理不可用）' : text(s.layerPropTrigger),
      },
      'SO 构建环境': {
        '来源': p.verified ? '与当前 SO 哈希匹配的构建记录' : p.state,
        'NDK': text(toolchain['ndk']),
        'Clang': text(toolchain['ndk_clang']),
        'Android API': text(toolchain['android_api']),
        '构建类型': text(flags['CMAKE_BUILD_TYPE']),
      },
      '手机环境': {
        '品牌 / 制造商':
            '${text(device['brand'])} / ${text(device['manufacturer'])}',
        '型号': text(device['model']),
        'Android': text(device['android']),
        'SDK': text(device['sdk']),
        '安全补丁': text(device['security_patch']),
        '系统构建号': text(device['build_id']),
        '内核': text(root['kernel'] ?? device['kernel']),
        'CPU / SoC': text(device['soc']),
        'SoC 制造商': text(device['soc_manufacturer']),
        'CPU 核数（App 可用）': text(device['cpu_cores']),
        '支持的 ABI': text(device['abis']),
        '内存总量': infoBytes(device['memory_bytes']),
        '导出目录': storage['path'] == null
            ? '未知（读取不可用）'
            : '${storage['path']}/RDCParasite',
        '导出存储总量': infoBytes(storage['total_bytes']),
        '导出存储可用空间': infoBytes(storage['available_bytes']),
        '开机时长': device['uptime_ms'] is num
            ? '${((device['uptime_ms'] as num) / 3600000).toStringAsFixed(2)} 小时'
            : text(null),
      },
      '图形与运行状态': {
        'GPU / OpenGL 驱动（系统报告）': text(root['gles']),
        'GPU 信息来源': text(root['graphics_source']),
        'EGL 实现': text(graphics['egl_implementation']),
        'Vulkan 实现': text(graphics['vulkan_implementation']),
        'Vulkan 版本（系统声明）': text(graphics['vulkan_version']),
        'Vulkan 信息来源': text(graphics['source']),
        'SELinux': text(root['selinux']),
        '悬浮窗系统授权': text(permissions['overlay_granted']),
        '悬浮窗实际运行': text(permissions['overlay_running']),
        '悬浮窗错误': permissions['overlay_error'] == ''
            ? '无'
            : text(permissions['overlay_error']),
        '通知权限': text(permissions['granted']),
        '全局通知': text(permissions['enabled']),
        '悬浮窗通知渠道': text(permissions['overlayChannelEnabled']),
        '导出通知渠道': text(permissions['exportChannelEnabled']),
        '当前目标': text(s?.first?.package),
        '武装状态': s == null
            ? '未知（代理不可用）'
            : s.armed
            ? '已武装'
            : '未武装',
        '投送 SO 一致性': deploymentConsistency,
      },
    };
  }

  String get deploymentConsistency {
    final s = status;
    if (s == null) return '未知（代理不可用）';
    final targets = (s.snapshot['targets'] as List? ?? [])
        .map(infoMap)
        .where((t) => t['deployed'] == true)
        .toList();
    if (targets.isEmpty) return '未投送';
    if (s.layerSha.isEmpty ||
        targets.any(
          (t) => t['deployed_sha'] == null || t['deployed_sha'] == '',
        )) {
      return '未知（投送哈希不可用）';
    }
    final mismatched = targets
        .where((t) => t['deployed_sha'] != s.layerSha)
        .map((t) => '${t['package']}')
        .toList();
    return mismatched.isEmpty
        ? '所有已投送 SO 与模块 SO 一致'
        : '不一致：${mismatched.join('、')}';
  }

  Map<String, String> get buildDetails {
    final r = provenance.record;
    return {
      '构建主机': infoText(r['host']),
      'Lima': infoText(r['lima_version']),
      for (final section in ['vm', 'container', 'toolchain', 'cmake_flags'])
        for (final entry in infoMap(r[section]).entries)
          '$section.${entry.key}': infoText(entry.value),
      '动态依赖': infoText(provenance.artifact['needed']),
    };
  }

  String get summary {
    final out = StringBuffer(
      'Parasite 诊断摘要\n采集时间：${collectedAt?.toLocal().toIso8601String() ?? '尚未采集'}\n',
    );
    for (final group in groups.entries) {
      out.writeln('\n[${group.key}]');
      for (final row in group.value.entries) {
        out.writeln('${row.key}：${row.value}');
      }
    }
    if (errors.isNotEmpty) {
      out.writeln('\n[采集异常]');
      for (final error in errors.entries) {
        out.writeln('${error.key}：${error.value}');
      }
    }
    return out.toString();
  }
}

class AboutController extends ChangeNotifier {
  AboutController({this.statusHint});
  final ParasiteState? Function()? statusHint;
  AboutSnapshot snapshot = const AboutSnapshot();
  bool loading = false;
  bool loaded = false;
  int _revision = 0;
  Future<void>? _task;
  void invalidate() {
    _revision++;
    loaded = false;
    snapshot = AboutSnapshot(environment: snapshot.environment);
    notifyListeners();
  }

  Future<void> refresh() =>
      _task ??= _collect().whenComplete(() => _task = null);

  Future<void> _collect() async {
    final revision = _revision;
    loading = true;
    notifyListeners();
    Map<String, dynamic> environment = {}, detail = {};
    ParasiteState? status;
    final errors = <String, String>{};
    await Future.wait([
      () async {
        try {
          environment = await Bridge.environmentInfo();
          if (!loaded && revision == _revision) {
            snapshot = AboutSnapshot(environment: environment);
            notifyListeners();
          }
          for (final entry in infoMap(environment['errors']).entries) {
            errors['设备 ${entry.key}'] = '${entry.value}';
          }
        } catch (e) {
          errors['App / 手机环境'] = '$e';
        }
      }(),
      () async {
        try {
          var known = snapshot.status ?? statusHint?.call();
          if (infoMap(known?.snapshot['capabilities'])['about'] != true) {
            known = await Parasite.status();
            if (known == null) {
              errors['模块'] = Parasite.statusError;
              return;
            }
          }
          if (infoMap(known?.snapshot['capabilities'])['about'] == true) {
            final result = await Bridge.moduleArgs(['about'], timeoutMs: 30000);
            if (result.code != 0) throw StateError(result.text);
            detail = infoMap(jsonDecode(result.stdout));
            if (detail['schema'] != 1 || detail['status'] is! Map) {
              throw const FormatException('模块关于信息格式无效');
            }
            status = ParasiteState.fromJson(infoMap(detail['status']));
          } else {
            status = known;
            errors['模块扩展信息'] = '当前模块不支持 about，请升级模块；已有状态仍可查看。';
          }
        } catch (e) {
          errors['模块'] = '$e';
        }
      }(),
    ]);
    if (revision != _revision) {
      loading = false;
      notifyListeners();
      return;
    }
    snapshot = AboutSnapshot(
      environment: environment,
      status: status,
      detail: detail,
      errors: errors,
      collectedAt: DateTime.now(),
    );
    loading = false;
    loaded = true;
    notifyListeners();
  }
}
