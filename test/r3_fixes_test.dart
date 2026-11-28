import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/core/validators.dart';
import 'package:fitmate/data/db/database.dart';
import 'package:fitmate/services/backup_service.dart';
import 'package:fitmate/ui/settings/ai_profile_edit_page.dart';

/// R3 终审修复的回归测试
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('R3 M-01/M-02/M-07 数值校验工具', () {
    test('parseFinite 拒绝 NaN/Infinity/非法', () {
      expect(parseFinite('1e999'), isNull, reason: 'Infinity 必须拒绝');
      expect(parseFinite('abc'), isNull);
      expect(parseFinite(''), isNull);
      expect(parseFinite(' 65.5 '), 65.5);
      expect(parseFinite('-3'), -3, reason: '负数由区间校验拒绝');
    });

    test('validateRange / validateIntRange', () {
      expect(validateRange(65.0, 20, 300, '体重'), isNull);
      expect(validateRange(19.0, 20, 300, '体重'), contains('20'));
      expect(validateRange(301.0, 20, 300, '体重'), contains('300'));
      expect(validateRange(null, 20, 300, '体重'), contains('格式'));
      expect(validateIntRange(25, 10, 100, '年龄'), isNull);
      expect(validateIntRange(9, 10, 100, '年龄'), isNotNull);
    });
  });

  group('R3 M-09 OpenCode 会话头补充', () {
    test('已有其他自定义头时新增会话头保留原头', () {
      final out =
          withOpenCodeHeaders('https://opencode.ai/zen/go/v1', '{"X-Custom":"keep"}');
      final map = jsonDecode(out) as Map<String, dynamic>;
      expect(map['X-Custom'], 'keep');
      expect(map.keys, contains('x-opencode-session'));
    });

    test('换供应商后移除遗留会话头（保留其他自定义头）', () {
      final out = withOpenCodeHeaders('https://api.deepseek.com',
          '{"X-OpenCode-Session":"old","X-Custom":"v"}');
      final map = jsonDecode(out) as Map<String, dynamic>;
      expect(map.containsKey('X-OpenCode-Session'), isFalse);
      expect(map['X-Custom'], 'v');
    });
  });

  group('R3 M-05 备份行级校验', () {
    late Directory tmp;
    late AppDatabase db;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('fitbak_r3_test');
      db = AppDatabase(executor: NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
      tmp.delete(recursive: true);
    });

    Uint8List zipOf(Map<String, dynamic> payload) {
      final archive = Archive()
        ..addFile(ArchiveFile.bytes(
            'data.json', Uint8List.fromList(utf8.encode(jsonEncode(payload)))));
      return Uint8List.fromList(ZipEncoder().encode(archive));
    }

    Map<String, dynamic> v2Payload({
      // 注意：这里故意用 Object? 而不是 double? —— double? 上下文会把 ?? 1
      // 推断成 1.0（double），严格整数校验就会误报
      Object? weightId,
      dynamic workoutCompletedAt,
      dynamic workoutPlanId,
      String? mealContentJson,
    }) {
      return {
        'app': 'fitmate',
        'version': 2,
        'created_at': 0,
        'tables': {
          'profiles': <Map<String, dynamic>>[],
          'ai_configs': <Map<String, dynamic>>[],
          'settings': <Map<String, dynamic>>[],
          'workout_plans': <Map<String, dynamic>>[],
          'plan_days': <Map<String, dynamic>>[],
          'plan_exercises': <Map<String, dynamic>>[],
          'workout_logs': [
            {
              'id': 1,
              'date': '2026-11-28',
              'dayTitle': '',
              'startedAt': 0,
              if (workoutCompletedAt != null) 'completedAt': workoutCompletedAt,
              'feeling': '',
              'note': '',
            },
          ],
          'exercise_logs': <Map<String, dynamic>>[],
          'foods': <Map<String, dynamic>>[],
          'food_entries': <Map<String, dynamic>>[],
          'weight_logs': [
            {
              'id': weightId ?? 1,
              'date': '2026-11-28',
              'weightKg': 65.0,
              'note': '',
            },
          ],
          'meal_plans': [
            {
              'id': 1,
              'weekStart': '2026-11-23',
              'createdAt': 0,
              'baseWeightKg': 65.0,
              'contentJson': mealContentJson ?? '{"days":[]}',
              'source': 'ai',
            },
          ],
          'equipment_items': <Map<String, dynamic>>[],
        },
      };
    }

    test('整型字段传小数会被拒绝（友好错误而非 TypeError）', () async {
      final svc = BackupService(db, baseDir: tmp);
      await expectLater(
        svc.parseBackup(zipOf(v2Payload(weightId: 1.5))),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('必须是整数'))),
      );
    });

    test('可空整型字段传字符串会被拒绝（completedAt: "oops"）', () async {
      final svc = BackupService(db, baseDir: tmp);
      await expectLater(
        svc.parseBackup(zipOf(v2Payload(workoutCompletedAt: 'oops'))),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('必须是整数'))),
      );
    });

    test('R4：可空整型字段传小数也会被拒绝（completedAt: 1.5）', () async {
      final svc = BackupService(db, baseDir: tmp);
      await expectLater(
        svc.parseBackup(zipOf(v2Payload(workoutCompletedAt: 1.5))),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('必须是整数'))),
      );
    });

    test('食谱 contentJson 不是 JSON 对象会被拒绝', () async {
      final svc = BackupService(db, baseDir: tmp);
      await expectLater(
        svc.parseBackup(zipOf(v2Payload(mealContentJson: 'not-json'))),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('合法 JSON'))),
      );
    });

    test('合法 v2 载荷仍可通过（防误伤）', () async {
      final svc = BackupService(db, baseDir: tmp);
      final parsed = await svc.parseBackup(zipOf(v2Payload()));
      expect(parsed.payload['version'], 2);
    });
  });
}
