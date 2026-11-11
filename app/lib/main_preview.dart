import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart' as app;
import 'locale_controller.dart';
import 'theme_controller.dart';
import 'wallpaper_controller.dart';

/// Run this entry point in debug mode for UI work without a phone or root module.
Future<void> main() async {
  if (!kDebugMode) {
    throw StateError('UI preview is available only in debug builds.');
  }
  _PreviewBinding();
  await themeController.load();
  await wallpaperController.load();
  await localeController.load();
  runApp(
    AnimatedBuilder(
      animation: localeController,
      child: const app.ConsoleApp(),
      builder: (context, child) => Banner(
        message: localeController.l10n.previewBanner,
        location: BannerLocation.topEnd,
        textDirection: TextDirection.ltr,
        layoutDirection: TextDirection.ltr,
        child: child!,
      ),
    ),
  );
}

class _PreviewBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      _PreviewMessenger(super.createBinaryMessenger());
}

/// Intercept only Parasite channels. Flutter's own platform channels stay native.
class _PreviewMessenger extends BinaryMessenger {
  _PreviewMessenger(this.delegate);

  final BinaryMessenger delegate;
  final _PreviewBackend backend = _PreviewBackend();
  static const codec = StandardMethodCodec();
  static const moduleChannel = 'com.rdcparasite.console/module';
  static const logChannel = 'com.rdcparasite.console/log';
  static const overlayChannel = 'com.rdcparasite.console/overlay';
  static const captureChannel = 'com.rdcparasite.console/capture_notifications';

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel != moduleChannel &&
        channel != logChannel &&
        channel != overlayChannel && channel != captureChannel) {
      return delegate.send(channel, message);
    }
    return _respond(channel, message);
  }

  Future<ByteData?> _respond(String channel, ByteData? message) async {
    try {
      final call = codec.decodeMethodCall(message!);
      if (channel == logChannel || channel == overlayChannel || channel == captureChannel) {
        return codec.encodeSuccessEnvelope(null);
      }
      return codec.encodeSuccessEnvelope(await backend.invoke(call));
    } catch (error) {
      return codec.encodeErrorEnvelope(
        code: 'UI_PREVIEW',
        message: error.toString(),
      );
    }
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      delegate.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    ServicesBinding.instance.channelBuffers.push(
      channel,
      data,
      callback ?? (_) {},
    );
  }
}

class _PreviewBackend {
  Map<String, Object?> wallpaper = {
    'enabled': false, 'path': null, 'opacity': 0.6, 'blur': 0.0, 'cardTransparency': 0.12,
  };
  String themeMode = 'system';
  String language = 'en';
  int captureSequence = 100;
  final launchProfiles = <String, String>{};
  final launchArguments = <String, String>{};
  final launchArgumentsEnabled = <String, bool>{};
  bool armed = true;
  bool running = true;
  bool overlay = false;
  bool permission = true;
  String? _thumbnail;
  final config = <String, dynamic>{
    'targets': 'com.hypergryph.endfield com.hottagames.yh.laohu',
    'active_target': 'com.hypergryph.endfield',
    'overlay': '1',
    'agent': 1,
    'settings_gate': 1,
    'force_debuggable': 1,
    'trigger_mode': 'prop',
    'trigger_wait': 30,
    'layer_log_keep': 7,
    'launch_activity': '',
  };
  final captures = <Map<String, dynamic>>[
    {
      'capture_id': '11111111111111111111111111111111',
      'name': 'Endfield_frame3581.rdc',
      'package': 'com.hypergryph.endfield',
      'origin': 'media',
      'size': 149794806,
      'mtime': 1790752019,
    },
    {
      'capture_id': '22222222222222222222222222222222',
      'name': 'Endfield_frame552.rdc',
      'package': 'com.hypergryph.endfield',
      'origin': 'media',
      'size': 149384685,
      'mtime': 1790751600,
    },
    {
      'capture_id': '33333333333333333333333333333333',
      'name': 'NTE_frame1873.rdc',
      'package': 'com.hottagames.yh.laohu',
      'origin': 'media',
      'size': 111448561,
      'mtime': 1790751900,
    },
  ];
  final exports = <Map<String, dynamic>>[];

  Map<String, dynamic> snapshot() => {
    'api': 4,
    'module': {'version': 'v0.7.0', 'dir': '/data/adb/modules/parasite'},
    'config': {
      ...config,
      'launch_activity': launchProfiles[config['active_target']] ?? '',
    },
    'layer_selection': {'source': config['layer_source'] ?? 'bundled', 'package': config['layer_package'] ?? '', 'available': true, 'locked': armed, 'features': {'prop_trigger': (config['layer_source'] ?? 'bundled') == 'bundled', 'overlay_control': (config['layer_source'] ?? 'bundled') == 'bundled', 'short_hook': (config['layer_source'] ?? 'bundled') == 'bundled'}, 'effective_trigger_mode': (config['layer_source'] ?? 'bundled') == 'bundled' ? config['trigger_mode'] : 'socket', 'deployments': <Map<String,dynamic>>[]},
    'armed': armed,
    'port': 38920,
    'layer': {
      'path': '/data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so',
      'size': 29098624,
      'sha256':
          '46d9d76c5c5ececb09590d9a98ad6b3c5a1f1c364fae4f2be6001fa9dcbe1fce',
      'prop_trigger': true,
    },
    'props': {
      'force_debuggable': armed ? '1' : '0',
      'enable_gpu_debug_layers': armed ? '1' : '0',
      'gpu_debug_app': config['active_target'],
      'rdoc_capturenow': '',
      'rdoc_overlay': config['overlay'],
      'gles_layers': armed ? 'libVkLayer_Parasite.so' : '',
    },
    'targets': [
      for (final package in (config['targets'] as String).split(' '))
        if (package.isNotEmpty)
          {
            'package': package,
            'installed': true,
            'deployed': armed,
            'deployed_sha': '46d9d76c5c5ececb09590d9a98ad6b3c5a1f1c364fae4f2be6001fa9dcbe1fce',
            'libdir': '/data/app/$package/lib/arm64',
            'pid': running && package == config['active_target'] ? '12345' : '',
          },
    ],
    'agent': {'running': true},
    'captures': captures.map(Map<String, dynamic>.from).toList(),
  };

  Map<String, dynamic> reply(Object body) => {
    'code': 0,
    'stdout': body is String ? body : jsonEncode(body),
    'stderr': '',
  };

  Future<Object?> invoke(MethodCall call) async {
    final args = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
    final l10n = localeController.l10n;
    switch (call.method) {
      case 'getWallpaperSettings':
        return Map<String, Object?>.from(wallpaper);
      case 'setWallpaperSettings':
        wallpaper.addAll(args);
        return Map<String, Object?>.from(wallpaper);
      case 'pickWallpaper':
        wallpaper['path'] = await thumbnail();
        wallpaper['enabled'] = true;
        return Map<String, Object?>.from(wallpaper);
      case 'resetWallpaper':
        wallpaper = {'enabled': false, 'path': null, 'opacity': 0.6, 'blur': 0.0, 'cardTransparency': 0.12};
        return Map<String, Object?>.from(wallpaper);
      case 'getThemeMode':
        return themeMode;
      case 'setThemeMode':
        themeMode = args['mode'] as String;
        return null;
      case 'getLanguage':
        return language;
      case 'setLanguage':
        language = args['language'] as String;
        return null;
      case 'environmentInfo':
        return {
          'app': {
            'package': 'com.rdcparasite.console',
            'version': l10n.previewSimulatedValue('0.2.0'),
            'build_number': 2,
            'build_info': jsonEncode({
              'commit': l10n.previewSimulatedPlaceholder,
              'dirty': true,
              'flutter': l10n.previewSimulatedPlaceholder,
              'dart': l10n.previewSimulatedPlaceholder,
            }),
          },
          'device': {
            'brand': 'Lenovo',
            'manufacturer': 'Lenovo',
            'model': l10n.previewSimulatedValue('TB322FC'),
            'android': '15',
            'sdk': 35,
            'abis': ['arm64-v8a'],
            'soc': l10n.previewSimulatedValue('Snapdragon'),
            'memory_bytes': 12884901888,
            'download_storage': {
              'path': '/sdcard/Download',
              'total_bytes': 274877906944,
              'available_bytes': 137438953472,
            },
          },
          'graphics': {
            'source': l10n.previewSimulatedData,
            'vulkan_version': '1.3.0',
          },
          'permissions': {
            'overlay_granted': permission,
            'overlay_running': overlay,
            'overlay_error': '',
            'granted': true,
            'enabled': true,
            'overlayChannelEnabled': true,
            'exportChannelEnabled': true,
          },
        };
      case 'openProject':
        return null;
      case 'exec':
        return command((args['args'] as List).cast<String>());
      case 'listActivities':
        final package = args['package'] as String;
        return [
          for (final name in [
            'com.unity3d.player.UnityPlayerActivity',
            'com.sdk.LoginActivity',
            'com.sdk.WebActivity',
          ])
            {
              'component': '$package/$name',
              'name': name,
              'enabled': true,
              'exported': name.contains('Unity'),
              'alias': false,
            },
        ];
      case 'listApps':
        return [
          {'package': 'com.hypergryph.endfield', 'label': l10n.previewAppEndfield},
          {'package': 'com.hottagames.yh.laohu', 'label': l10n.previewAppNte},
          {'package': 'com.example.demo', 'label': l10n.previewAppDemo},
        ];
      case 'notificationState':
        return {'enabled': true, 'exportChannelEnabled': true, 'captureChannelEnabled': true};
      case 'consumeCaptureNotification':
        return null;
      case 'hasOverlayPermission':
        return permission;
      case 'requestOverlayPermission':
        permission = true;
        return null;
      case 'overlayRunning':
        return overlay;
      case 'overlayError':
        return '';
      case 'startOverlay':
        overlay = true;
        return null;
      case 'stopOverlay':
        overlay = false;
        return null;
      case 'thumbnail':
        return thumbnail();
      case 'exportState':
        return exports;
      case 'startExport':
        final id = 'preview-${exports.length + 1}';
        exports.add({
          ...args,
          'id': id,
          'name': args['name'],
          'state': 'done',
          'bytes': args['size'],
          'total': args['size'],
          'path': 'Download/RDCParasite/${args['name']}',
          'uri': 'content://preview/$id',
          'updated': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        });
        return {'id': id};
      case 'cancelExport':
        for (final job in exports) {
          if (job['id'] == args['id']) job['state'] = 'cancelled';
        }
        return null;
      case 'deleteExport':
        exports.removeWhere((job) => job['id'] == args['id']);
        return null;
      case 'sharePath':
      case 'sharePaths':
        return null;
      case 'openFolder':
        return null;
      case 'startLog':
        for (final line in [
          l10n.previewLogNotice,
          'RenderDoc: Initialised capture layer in Vulkan instance.',
          'RenderDoc: Starting capture of frame 3581.',
          'RenderDoc: Finished capture, 57 draw calls.',
        ]) {
          ServicesBinding.instance.channelBuffers.push(
            _PreviewMessenger.logChannel,
            _PreviewMessenger.codec.encodeSuccessEnvelope(line),
            (_) {},
          );
        }
        return null;
      case 'stopLog':
      case 'requestNotificationPermission':
      case 'notificationSettings':
      case 'shareCapture':
        return null;
      default:
        throw UnsupportedError('Preview method: ${call.method}');
    }
  }

  Future<Map<String, dynamic>> command(List<String> args) async {
    final l10n = localeController.l10n;
    switch (args.first) {
      case 'about':
        return reply({
          'schema': 1,
          'status': snapshot(),
          'module_details': {
            'name': 'Parasite',
            'version_code': '5',
            'author': 'Axon',
            'config_dir': '/data/adb/parasite',
          },
          'environment': {
            'selinux': 'Enforcing',
            'kernel': l10n.previewSimulatedKernel,
            'gles': l10n.previewSimulatedGpu,
            'graphics_source': l10n.previewSimulatedData,
          },
          'build_record_state': 'present',
          'build_info_base64': base64Encode(
            utf8.encode(
              jsonEncode({
                'renderdoc_version': l10n.previewSimulatedValue('1.46'),
                'renderdic_commit': l10n.previewSimulatedPlaceholder,
                'renderdic_dirty': false,
                'toolchain': {
                  'ndk': l10n.previewSimulatedValue('r16b'),
                  'ndk_clang': l10n.previewSimulatedValue('5.0'),
                  'android_api': 23,
                },
                'cmake_flags': {
                  'ANDROID_ABI': 'arm64-v8a',
                  'CMAKE_BUILD_TYPE': 'RelWithDebInfo',
                },
                'artifacts': [
                  {
                    'file': 'libVkLayer_GLES_RenderDoc.so',
                    'sha256': snapshot()['layer']['sha256'],
                    'build_id': l10n.previewSimulatedBuildId,
                    'has_debug_info': false,
                  },
                ],
              }),
            ),
          ),
        });
      case 'status':
        return reply(snapshot());
      case 'control':
        await Future<void>.delayed(const Duration(milliseconds: 350));
        armed = args[1] == 'arm';
        return reply({
          'code': 0,
          'output': l10n.previewSimulatedDone,
          'state': snapshot(),
        });
      case 'launch-info':
        return reply({
          'package': args[1],
          'default_activity':
              '${args[1]}/com.unity3d.player.UnityPlayerActivity',
          'override_activity': launchProfiles[args[1]] ?? '',
          'extra_arguments': launchArguments[args[1]] ?? '',
          'extra_arguments_enabled': launchArgumentsEnabled[args[1]] == true
              ? 1
              : 0,
          'warning': '',
        });
      case 'launch-set':
        launchProfiles[args[1]] = args[2];
        if (args.length > 3) launchArguments[args[1]] = args[3];
        if (args.length > 4) launchArgumentsEnabled[args[1]] = args[4] == '1';
      case 'launch':
        running = true;
      case 'overlay':
        config['overlay'] = args[1];
      case 'set':
        config[args[1]] = args[2];
      case 'select-target':
        config['active_target'] = args[1];
      case 'target-add':
        final targets = (config['targets'] as String).split(' ').toSet();
        targets.add(args[1]);
        config['targets'] = targets.join(' ');
      case 'target-remove':
        final targets = (config['targets'] as String).split(' ')
          ..remove(args[1]);
        config['targets'] = targets.join(' ');
        if (config['active_target'] == args[1]) {
          config['active_target'] = targets.firstOrNull ?? '';
        }
      case 'trigger':
        captures.add({
          'capture_id': (++captureSequence).toRadixString(16).padLeft(32, '0'),
          'name': 'Preview_frame${4000 + captures.length}.rdc',
          'package': config['active_target'],
          'origin': 'media',
          'size': 149794806,
          'mtime': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        });
      case 'capture':
        if (args[1] == 'delete') {
          captures.removeWhere((c) => c['capture_id'] == args[2]);
        } else if (args[1] == 'delete-all') {
          final ids = captures.where((c) => args[2] == '--all' || c['package'] == args[2]).map((c) => c['capture_id']).toList();
          captures.removeWhere((c) => ids.contains(c['capture_id']));
          return reply({'deleted': ids, 'failed': <String>[]});
        } else if (args[1] == 'sync-start') {
          return reply({'request_id': 'preview-sync', 'state': 'queued'});
        } else if (args[1] == 'sync-status') {
          return reply({
            'request_id': args[2],
            'state': 'done',
            'progress': {'processed': captures.length},
          });
        }
      case 'layer':
        if (args[1] == 'scan') return reply({'candidates': [{'package': 'org.renderdoc.renderdoccmd.arm64', 'version': '1.46', 'size': 27679208, 'input': '/data/app/RenderDocCmd/lib/arm64/libVkLayer_GLES_RenderDoc.so', 'sha256': 'preview', 'valid': true}]});
        if (args[1] == 'select') { config['layer_source'] = args[2]; config['layer_package'] = args.length > 3 ? args[3] : 'org.renderdoc.renderdoccmd.arm64'; }
        return reply(snapshot()['layer_selection']);
      case 'diagnostics':
        return reply(l10n.previewDiagnosticsDone);
      default:
        throw UnsupportedError('Preview command: ${args.first}');
    }
    return reply(l10n.previewSimulatedDone);
  }

  Future<String> thumbnail() async {
    if (_thumbnail != null) return _thumbnail!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 384, 216),
      Paint()..color = const Color(0xFF203550),
    );
    canvas.drawCircle(
      const Offset(285, 62),
      30,
      Paint()..color = const Color(0xFFF5C77B),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 170)
        ..lineTo(105, 70)
        ..lineTo(230, 190)
        ..lineTo(300, 110)
        ..lineTo(384, 180)
        ..lineTo(384, 216)
        ..lineTo(0, 216)
        ..close(),
      Paint()..color = const Color(0xFF547D85),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(384, 216);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${Directory.systemTemp.path}/parasite-ui-preview.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
    image.dispose();
    picture.dispose();
    _thumbnail = file.path;
    return file.path;
  }
}
