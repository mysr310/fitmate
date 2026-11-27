import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/data/db/database.dart';
import 'package:fitmate/services/backup_service.dart';

/// v2 备份格式：食谱与器材表进出 + v1 旧备份兼容
void main() {
  late Directory tmp;
  late AppDatabase db;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fitbak_v2_test');
    db = AppDatabase(executor: NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    tmp.delete(recursive: true);
  });

  test('备份 v2 → 覆盖恢复：食谱与器材保留，器材库恢复后仍非空', () async {
    // 源库：一条食谱 + 一件自定义器材（内置种子不手动插入）
    await db.upsertMealPlan(MealPlansCompanion.insert(
      weekStart: '2026-11-23',
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      baseWeightKg: 65.5,
      contentJson: '{"title":"T","days":[]}',
      targetKcal: const Value(1900),
    ));
    await db.addEquipmentItem(EquipmentItemsCompanion.insert(
      name: '我的自定义器械',
      category: '小件辅助',
      emoji: const Value('🧩'),
      image: const Value(''),
      usage: const Value('用法'),
      mistakes: const Value(''),
      aliases: const Value('自定义件'),
    ));

    final svc0 = BackupService(db, baseDir: tmp);
    final file = await svc0.createBackup(auto: false);
    final parsed = await svc0.parseBackup(await file.readAsBytes());

    final db2 = AppDatabase(executor: NativeDatabase.memory());
    final svc2 = BackupService(db2, baseDir: tmp);
    final summary = await svc2.restore(
      payload: parsed.payload,
      photos: parsed.photos,
      overwrite: true,
    );
    expect(summary.counts['meal_plans'], 1);
    expect(summary.counts['equipment_items'], 1);

    final meals = await db2.select(db2.mealPlans).get();
    expect(meals.single.weekStart, '2026-11-23');
    expect(meals.single.baseWeightKg, 65.5);

    final equips = await db2.select(db2.equipmentItems).get();
    // 自定义器械 + 内置种子（恢复后保证非空）
    expect(equips.map((e) => e.name), contains('我的自定义器械'));
    expect(equips.length, greaterThan(10), reason: '覆盖恢复后内置种子应被补回');

    await db2.close();
  });

  test('v1 旧备份（无食谱/器材表）仍可恢复，恢复后器材库自动补种', () async {
    // 手工构造 v1 结构：必需表齐全，但没有 meal_plans / equipment_items
    final payload = {
      'app': 'fitmate',
      'version': 1,
      'created_at': 0,
      'tables': {
        'profiles': <Map<String, dynamic>>[],
        // v1 备份的接口行没有 extraHeaders 键（v2 新增列）——恢复不应崩溃
        'ai_configs': [
          {
            'id': 1,
            'name': 'DeepSeek',
            'baseUrl': 'https://api.deepseek.com',
            'apiKey': '',
            'createdAt': 0,
          },
        ],
        'settings': <Map<String, dynamic>>[],
        'workout_plans': <Map<String, dynamic>>[],
        'plan_days': <Map<String, dynamic>>[],
        'plan_exercises': <Map<String, dynamic>>[],
        'workout_logs': <Map<String, dynamic>>[],
        'exercise_logs': <Map<String, dynamic>>[],
        'foods': <Map<String, dynamic>>[],
        'food_entries': [
          {
            'id': 1,
            'date': '2026-11-25',
            'mealType': 0,
            'name': '米饭',
            'grams': 200.0,
            'kcal': 232.0,
            'proteinG': 5.4,
            'fatG': 0.6,
            'carbG': 51.7,
            'source': 'manual',
            'photoPath': '',
            'createdAt': 0,
          },
        ],
        'weight_logs': <Map<String, dynamic>>[],
      },
    };
    final archive = Archive()
      ..addFile(ArchiveFile.bytes(
          'data.json', Uint8List.fromList(utf8.encode(jsonEncode(payload)))));
    final zip = ZipEncoder().encode(archive);

    final svc = BackupService(db, baseDir: tmp);
    final parsed = await svc.parseBackup(zip);
    final summary = await svc.restore(
      payload: parsed.payload,
      photos: parsed.photos,
      overwrite: true,
    );
    expect(summary.counts['food_entries'], 1);
    expect(summary.counts['meal_plans'], 0);
    expect(summary.counts['ai_configs'], 1);
    final configs = await db.getAiConfigs();
    expect(configs.single.name, 'DeepSeek');
    expect(configs.single.extraHeaders, '');

    final meals = await db.select(db.mealPlans).get();
    expect(meals, isEmpty);
    final equips = await db.select(db.equipmentItems).get();
    expect(equips, isNotEmpty, reason: 'v1 备份覆盖恢复后内置器材种子必须补回');
  });

  test('v2 备份缺少新增必需表 → 拒绝（防损坏数据清库）', () async {
    final payload = {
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
        'workout_logs': <Map<String, dynamic>>[],
        'exercise_logs': <Map<String, dynamic>>[],
        'foods': <Map<String, dynamic>>[],
        'food_entries': <Map<String, dynamic>>[],
        'weight_logs': <Map<String, dynamic>>[],
        // 缺 meal_plans / equipment_items
      },
    };
    final archive = Archive()
      ..addFile(ArchiveFile.bytes(
          'data.json', Uint8List.fromList(utf8.encode(jsonEncode(payload)))));
    final zip = ZipEncoder().encode(archive);

    final svc = BackupService(db, baseDir: tmp);
    await expectLater(
      svc.parseBackup(zip),
      throwsA(isA<Exception>()
          .having((e) => e.toString(), 'message', contains('缺失或格式不正确'))),
    );
  });
}
