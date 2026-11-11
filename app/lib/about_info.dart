import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'l10n/app_localizations.dart';
import 'locale_controller.dart';
import 'parasite.dart';

Map<String, dynamic> infoMap(dynamic value) => value is Map
    ? value.map((key, value) => MapEntry('$key', value))
    : <String, dynamic>{};

String infoText(dynamic value, AppLocalizations l10n) {
  if (value == null || value == '' || value == 'unknown') {
    return l10n.aboutUnknownNotProvided;
  }
  if (value is bool) return value ? l10n.aboutYes : l10n.aboutNo;
  if (value is List) return value.map((item) => infoText(item, l10n)).join(' / ');
  return '$value';
}

String infoBytes(dynamic value, AppLocalizations l10n) {
  if (value is! num || value < 0) return l10n.aboutUnknownUnavailable;
  return l10n.aboutBytesGiB(
    value.toInt().toString(),
    (value / 1073741824).toStringAsFixed(2),
  );
}

/// Only hash-matched provenance may describe the installed layer, including renamed artifacts.
class LayerProvenance {
  const LayerProvenance(
    this.state, [
    this.record = const {},
    this.artifact = const {},
    this.verified = false,
  ]);
  final String state;
  final Map<String, dynamic> record;
  final Map<String, dynamic> artifact;
  final bool verified;

  factory LayerProvenance.read(
    Map<String, dynamic> detail,
    String sha, {
    AppLocalizations? l10n,
  }) {
    final strings = l10n ?? localeController.l10n;
    final encoded = detail['build_info_base64'];
    if (detail['build_record_state'] != 'present') {
      return LayerProvenance(switch (detail['build_record_state']) {
        'invalid_size' => strings.aboutBuildRecordInvalidSize,
        'unreadable' => strings.aboutBuildRecordUnreadable,
        _ => strings.aboutBuildRecordMissing,
      });
    }
    try {
      final record = infoMap(
        jsonDecode(utf8.decode(base64Decode(encoded as String))),
      );
      if (record.isEmpty || record['artifacts'] is! List) {
        return LayerProvenance(strings.aboutBuildRecordInvalid);
      }
      if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha)) {
        return LayerProvenance(strings.aboutProvenanceUnverifiable);
      }
      for (final value in record['artifacts'] as List) {
        final artifact = infoMap(value);
        final artifactSha = artifact['sha256'];
        if (artifactSha is String &&
            artifactSha.toLowerCase() == sha.toLowerCase()) {
          return LayerProvenance(
            strings.aboutProvenanceVerified,
            record,
            artifact,
            true,
          );
        }
      }
      return LayerProvenance(strings.aboutProvenanceMismatch);
    } catch (_) {
      return LayerProvenance(strings.aboutBuildRecordInvalid);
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

  /// Strings for callers without a [BuildContext] (the controller, clipboard, tests).
  AppLocalizations get _l10n => localeController.l10n;

  LayerProvenance get provenance => provenanceFor(_l10n);
  LayerProvenance provenanceFor(AppLocalizations l10n) =>
      LayerProvenance.read(detail, status?.layerSha ?? '', l10n: l10n);

  Map<String, dynamic> get app => infoMap(environment['app']);
  Map<String, dynamic> get appBuild {
    try {
      return infoMap(jsonDecode(app['build_info'] as String));
    } catch (_) {
      return {};
    }
  }

  /// Shared by the page and clipboard: explicit fields exclude tokens, identifiers and app lists.
  Map<String, Map<String, String>> get groups => groupsFor(_l10n);
  Map<String, Map<String, String>> groupsFor(AppLocalizations l10n) {
    final s = status;
    final device = infoMap(environment['device']);
    final graphics = infoMap(environment['graphics']);
    final permissions = infoMap(environment['permissions']);
    final module = infoMap(detail['module_details']);
    final root = infoMap(detail['environment']);
    final agent = infoMap(s?.snapshot['agent']);
    final storage = infoMap(device['download_storage']);
    final p = provenanceFor(l10n);
    final r = p.record;
    final artifact = p.artifact;
    final toolchain = infoMap(r['toolchain']);
    final flags = infoMap(r['cmake_flags']);
    final build = appBuild;
    String text(dynamic v) => infoText(v, l10n);
    return {
      l10n.aboutGroupApplication: {
        l10n.aboutFieldName: 'Parasite · RDC Parasite',
        l10n.aboutFieldAppVersion: text(app['version']),
        l10n.aboutFieldBuildNumber: text(app['build_number']),
        l10n.aboutFieldPackageName: text(app['package']),
        l10n.aboutFieldRunMode: kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
        l10n.aboutFieldSourceCommit: text(build['commit']),
        l10n.aboutFieldSourceDirty: text(build['dirty']),
        l10n.aboutFieldBuildTime: text(build['build_time']),
        l10n.aboutFieldFlutterBuild: text(build['flutter']),
        l10n.aboutFieldDartBuild: text(build['dart']),
      },
      l10n.aboutGroupModule: {
        l10n.aboutFieldModuleName: text(module['name']),
        l10n.aboutFieldModuleVersion: text(s?.moduleVersion),
        l10n.aboutFieldModuleVersionCode: text(module['version_code']),
        l10n.aboutFieldModuleAuthor: text(module['author']),
        l10n.aboutFieldModuleApi: text(s?.api),
        l10n.aboutFieldSupportedApi: '${Parasite.supportedApi}',
        l10n.aboutFieldApi3Features: s == null
            ? l10n.aboutUnknownAgentUnavailable
            : s.api >= 3
            ? l10n.aboutSupported
            : l10n.aboutModuleUpgradeRequired,
        l10n.aboutFieldModuleDir: text(s?.moduleDir),
        l10n.aboutFieldConfigDir: text(module['config_dir']),
        l10n.aboutFieldLogDir: text(module['log_dir']),
        l10n.aboutFieldAgentEnabled: s == null
            ? l10n.aboutUnknownAgentUnavailable
            : text(s.agentEnabled),
        l10n.aboutFieldAgentConnection: s == null
            ? l10n.aboutUnavailable
            : l10n.aboutAgentResponded,
        l10n.aboutFieldAgentRunning: text(agent['running']),
      },
      l10n.aboutGroupRenderDic: {
        l10n.aboutFieldFileName: text(s?.layerPath.split('/').last),
        l10n.aboutFieldPath: text(s?.layerPath),
        l10n.aboutFieldSize: s == null
            ? l10n.aboutUnknownAgentUnavailable
            : l10n.aboutSizeMiB(
                '${s.layerSize}',
                (s.layerSize / 1048576).toStringAsFixed(2),
              ),
        'SHA-256': text(s?.layerSha),
        l10n.aboutFieldProvenance: p.state,
        l10n.aboutFieldRenderdocVersion: text(r['renderdoc_version']),
        l10n.aboutFieldRenderdicCommit: text(r['renderdic_commit']),
        l10n.aboutFieldSourceDirty: text(r['renderdic_dirty']),
        l10n.aboutFieldSoBuildTime: text(r['build_time'] ?? r['build_date']),
        'Build ID': text(artifact['build_id']),
        'ABI': text(
          artifact['abi'] ?? flags['ANDROID_ABI'] ?? artifact['machine'],
        ),
        l10n.aboutFieldHasDebugInfo: text(artifact['has_debug_info']),
        l10n.aboutFieldPropTrigger: s == null
            ? l10n.aboutUnknownAgentUnavailable
            : text(s.layerPropTrigger),
      },
      l10n.aboutGroupBuildEnv: {
        l10n.aboutFieldSource: p.verified
            ? l10n.aboutProvenanceMatchedRecord
            : p.state,
        'NDK': text(toolchain['ndk']),
        'Clang': text(toolchain['ndk_clang']),
        'Android API': text(toolchain['android_api']),
        l10n.aboutFieldBuildType: text(flags['CMAKE_BUILD_TYPE']),
      },
      l10n.aboutGroupDevice: {
        l10n.aboutFieldBrandManufacturer:
            '${text(device['brand'])} / ${text(device['manufacturer'])}',
        l10n.aboutFieldModel: text(device['model']),
        'Android': text(device['android']),
        'SDK': text(device['sdk']),
        l10n.aboutFieldSecurityPatch: text(device['security_patch']),
        l10n.aboutFieldSystemBuildNumber: text(device['build_id']),
        l10n.aboutFieldKernel: text(root['kernel'] ?? device['kernel']),
        'CPU / SoC': text(device['soc']),
        l10n.aboutFieldSocManufacturer: text(device['soc_manufacturer']),
        l10n.aboutFieldCpuCores: text(device['cpu_cores']),
        l10n.aboutFieldSupportedAbis: text(device['abis']),
        l10n.aboutFieldMemoryTotal: infoBytes(device['memory_bytes'], l10n),
        l10n.aboutFieldExportDir: storage['path'] == null
            ? l10n.aboutUnknownUnavailable
            : '${storage['path']}/RDCParasite',
        l10n.aboutFieldExportStorageTotal: infoBytes(
          storage['total_bytes'],
          l10n,
        ),
        l10n.aboutFieldExportStorageAvailable: infoBytes(
          storage['available_bytes'],
          l10n,
        ),
        l10n.aboutFieldUptime: switch (device['uptime_ms']) {
          final num uptime when uptime > 0 => l10n.aboutHours(
            (uptime / 3600000).toStringAsFixed(2),
          ),
          _ => l10n.aboutUnknownNotProvided,
        },
      },
      l10n.aboutGroupGraphics: {
        l10n.aboutFieldGpuDriver: text(root['gles']),
        l10n.aboutFieldGpuSource: text(root['graphics_source']),
        l10n.aboutFieldEglImplementation: text(graphics['egl_implementation']),
        l10n.aboutFieldVulkanImplementation: text(
          graphics['vulkan_implementation'],
        ),
        l10n.aboutFieldVulkanVersion: text(graphics['vulkan_version']),
        l10n.aboutFieldVulkanSource: text(graphics['source']),
        'SELinux': text(root['selinux']),
        l10n.aboutFieldOverlayGranted: text(permissions['overlay_granted']),
        l10n.aboutFieldOverlayRunning: text(permissions['overlay_running']),
        l10n.aboutFieldOverlayError: permissions['overlay_error'] == ''
            ? l10n.aboutNone
            : text(permissions['overlay_error']),
        l10n.aboutFieldNotificationPermission: text(permissions['granted']),
        l10n.aboutFieldGlobalNotifications: text(permissions['enabled']),
        l10n.aboutFieldOverlayChannel: text(
          permissions['overlayChannelEnabled'],
        ),
        l10n.aboutFieldExportChannel: text(permissions['exportChannelEnabled']),
        l10n.aboutFieldCurrentTarget: text(s?.first?.package),
        l10n.aboutFieldArmed: s == null
            ? l10n.aboutUnknownAgentUnavailable
            : s.armed
            ? l10n.aboutArmed
            : l10n.aboutNotArmed,
        l10n.aboutFieldDeploymentConsistency: deploymentConsistencyFor(l10n),
      },
    };
  }

  String get deploymentConsistency => deploymentConsistencyFor(_l10n);
  String deploymentConsistencyFor(AppLocalizations l10n) {
    final s = status;
    if (s == null) return l10n.aboutUnknownAgentUnavailable;
    final targets = (s.snapshot['targets'] as List? ?? [])
        .map(infoMap)
        .where((t) => t['deployed'] == true)
        .toList();
    if (targets.isEmpty) return l10n.aboutNotDeployed;
    if (s.layerSha.isEmpty ||
        targets.any(
          (t) => t['deployed_sha'] == null || t['deployed_sha'] == '',
        )) {
      return l10n.aboutUnknownDeployedHash;
    }
    final mismatched = targets
        .where((t) => t['deployed_sha'] != s.layerSha)
        .map((t) => '${t['package']}')
        .toList();
    return mismatched.isEmpty
        ? l10n.aboutDeployedConsistent
        : l10n.aboutDeployedMismatch(mismatched.join(l10n.aboutListSeparator));
  }

  Map<String, String> get buildDetails => buildDetailsFor(_l10n);
  Map<String, String> buildDetailsFor(AppLocalizations l10n) {
    final p = provenanceFor(l10n);
    final r = p.record;
    return {
      l10n.aboutFieldBuildHost: infoText(r['host'], l10n),
      'Lima': infoText(r['lima_version'], l10n),
      for (final section in ['vm', 'container', 'toolchain', 'cmake_flags'])
        for (final entry in infoMap(r[section]).entries)
          '$section.${entry.key}': infoText(entry.value, l10n),
      l10n.aboutFieldDynamicDeps: infoText(p.artifact['needed'], l10n),
    };
  }

  String get summary => summaryFor(_l10n);
  String summaryFor(AppLocalizations l10n) {
    final collected =
        collectedAt?.toLocal().toIso8601String() ?? l10n.aboutNeverCollected;
    final out = StringBuffer(
      '${l10n.aboutSummaryTitle}\n${l10n.aboutSummaryCollected(collected)}\n',
    );
    for (final group in groupsFor(l10n).entries) {
      out.writeln('\n[${group.key}]');
      for (final row in group.value.entries) {
        out.writeln(l10n.aboutSummaryRow(row.key, row.value));
      }
    }
    if (errors.isNotEmpty) {
      out.writeln('\n[${l10n.aboutSummaryErrorsSection}]');
      for (final error in errors.entries) {
        out.writeln(l10n.aboutSummaryRow(error.key, error.value));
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
    final l10n = localeController.l10n;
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
            errors[l10n.aboutErrorDevice(entry.key)] = '${entry.value}';
          }
        } catch (e) {
          errors[l10n.aboutErrorAppEnvironment] = '$e';
        }
      }(),
      () async {
        try {
          final result = await Bridge.moduleArgs(['about'], timeoutMs: 30000);
          if (result.code != 0) throw StateError(result.text);
          detail = infoMap(jsonDecode(result.stdout));
          if (detail['schema'] != 1 || detail['status'] is! Map) {
            throw FormatException(l10n.aboutModuleInfoFormatInvalid);
          }
          status = ParasiteState.fromJson(infoMap(detail['status']));
        } catch (e) {
          errors[l10n.aboutErrorModule] = '$e';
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
