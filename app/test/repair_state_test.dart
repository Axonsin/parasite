import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:parasite_console/parasite.dart';

void main() {
  group('InstallState', () {
    test('parses the status probe fields', () {
      final s = InstallState.fromMap({
        'fs': 'incremental-fs',
        'installer': 'com.android.shell',
        'pairip': true,
      });
      expect(s.incremental, isTrue);
      expect(s.needsRepair, isTrue);
      expect(s.installer, 'com.android.shell');
      expect(s.pairip, isTrue);
    });

    test('a normal store install is not incremental', () {
      final s = InstallState.fromMap({
        'fs': 'normal',
        'installer': 'com.android.vending',
        'pairip': false,
      });
      expect(s.incremental, isFalse);
      expect(s.needsRepair, isFalse);
    });

    test('old modules without the probe default to unknown', () {
      const s = InstallState();
      expect(s.fs, 'none');
      expect(s.incremental, isFalse);
      expect(s.needsRepair, isFalse);
    });
  });

  group('TargetState install probe', () {
    test('parses the nested install object', () {
      final t = TargetState.fromMap({
        'package': 'com.example.game',
        'installed': true,
        'deployed': false,
        'libdir': '/data/app/x/lib/arm64',
        'pid': '',
        'install': {'fs': 'incremental-fs', 'installer': 'none', 'pairip': true},
      });
      expect(t.install?.incremental, isTrue);
      expect(t.install?.pairip, isTrue);
    });

    test('tolerates modules that omit install', () {
      final t = TargetState.fromMap({
        'package': 'com.example.game',
        'installed': true,
        'deployed': false,
        'libdir': '/data/app/x/lib/arm64',
        'pid': '123',
      });
      expect(t.install, isNull);
    });
  });

  group('ParasiteState repair capability', () {
    test('exposes repair_install and the active target probe', () {
      final s = ParasiteState.fromJson({
        'api': 4,
        'armed': false,
        'capabilities': {'repair_install': true},
        'config': {
          'targets': 'com.example.game',
          'active_target': 'com.example.game',
        },
        'targets': [
          {
            'package': 'com.example.game',
            'installed': true,
            'deployed': false,
            'libdir': '/data/app/x/lib/arm64',
            'pid': '',
            'install': {
              'fs': 'incremental-fs',
              'installer': 'com.android.shell',
              'pairip': true,
            },
          },
        ],
      });
      expect(s.repairInstall, isTrue);
      expect(s.activeInstall?.incremental, isTrue);
      expect(s.activeInstall?.pairip, isTrue);
    });

    test('absent capability reads as unsupported', () {
      final s = ParasiteState.fromJson({
        'api': 4,
        'armed': false,
        'capabilities': <String, dynamic>{},
        'config': {'targets': 'com.example.game'},
      });
      expect(s.repairInstall, isFalse);
      expect(s.activeInstall, isNull);
    });
  });

  group('RepairJobState', () {
    test('parses the status line and reports active phases', () {
      final j = RepairJobState.fromMap({
        'job': 'abc-123',
        'state': 'extracting',
        'pkg': 'com.example.game',
        'error': '',
        'bytes': 100,
        'total': 400,
        'spoof': true,
      });
      expect(j.active, isTrue);
      expect(j.phaseText, '提取安装包');
      expect(j.spoof, isTrue);
    });

    test('terminal states are not active', () {
      for (final state in ['done', 'error', 'cancelled']) {
        final j = RepairJobState.fromMap({'state': state});
        expect(j.active, isFalse, reason: state);
      }
    });

    test('error phase text maps cleanly', () {
      expect(
        RepairJobState.fromMap({
          'state': 'error',
          'error': 'extract_failed',
        }).phaseText,
        '修复失败',
      );
    });
  });

  group('repair command parsing', () {
    test('repairStart reads the job id and plan', () async {
      // Bridge.channel is not reachable in unit tests; exercise the JSON contract instead.
      final stdout =
          '{"job":"abc-123","plan":{"pkg":"com.example.game","fs":"incremental-fs",'
          '"installer":"com.android.shell","pairip":true,"spoof":true,"total":1024,"apks":2}}';
      final json = (jsonDecode(stdout) as Map).cast<String, dynamic>();
      final plan = RepairPlan.fromMap(
        (json['plan'] as Map).cast<String, dynamic>(),
      );
      expect(json['job'], 'abc-123');
      expect(plan.pkg, 'com.example.game');
      expect(plan.spoof, isTrue);
      expect(plan.total, 1024);
      expect(plan.apks, 2);
    });

    test('repairStart error output maps to a machine code', () {
      final text = 'ERROR: repair_not_needed: com.example.game 安装目录为 normal，无需修复';
      final m = RegExp(r'ERROR: ([a-z_]+)[:：]').firstMatch(text);
      expect(m?.group(1), 'repair_not_needed');
    });
  });
}
