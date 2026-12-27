import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/data/db/database.dart';
import 'package:fitmate/data/equipment_seed.dart';

/// v1.2.0 器材插画迁移：旧库里「当时无图 / 已下架图片」的条目必须按当前种子同步，
/// 否则老用户升级后器材库会缺图或加载不存在的旧资产。
void main() {
  test('ensureEquipmentSeeded 补齐缺失器材并把旧版图片路径同步为当前种子', () async {
    final db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);

    // 模拟 v1.1.0 遗留行：
    // 卧推凳当时没有合格图片（image=''），v1.2.0 已补统一插画；
    await db.addEquipmentItem(EquipmentItemsCompanion.insert(
      name: '卧推凳',
      category: '自由重量',
      emoji: const Value('🛏️'),
      image: const Value(''),
      usage: const Value('旧教程'),
      mistakes: const Value(''),
      aliases: const Value(''),
    ));
    // 瑜伽垫当时有旧实拍图，v1.2.0 下架改为图标兜底；
    await db.addEquipmentItem(EquipmentItemsCompanion.insert(
      name: '瑜伽垫',
      category: '小件辅助',
      emoji: const Value('🧘'),
      image: const Value('assets/equipment/yoga_mat.jpg'),
      usage: const Value('旧教程'),
      mistakes: const Value(''),
      aliases: const Value(''),
    ));
    // 用户自定义器材：完全不动
    await db.addEquipmentItem(EquipmentItemsCompanion.insert(
      name: '我的自定义器械',
      category: '小件辅助',
      emoji: const Value('🧩'),
      image: const Value('assets/equipment/custom.jpg'),
      usage: const Value('用法'),
      mistakes: const Value(''),
      aliases: const Value('自定义件'),
    ));

    await db.ensureEquipmentSeeded();

    final rows = await db.select(db.equipmentItems).get();
    expect(rows.length, kEquipmentSeed.length + 1);
    final bench = rows.firstWhere((e) => e.name == '卧推凳');
    expect(bench.image, 'assets/equipment/bench.jpg');
    // 只同步图片资产路径，旧版文案等其它字段不覆盖
    expect(bench.usage, '旧教程');

    // 新版已下架插画（改为图标兜底）的条目，旧路径必须清空，避免加载不存在的资产
    final yoga = rows.firstWhere((e) => e.name == '瑜伽垫');
    expect(yoga.image, '');

    // 自定义器材完全不动
    final custom = rows.firstWhere((e) => e.name == '我的自定义器械');
    expect(custom.image, 'assets/equipment/custom.jpg');
  });

  test('同名重复内置行会被去重并同步图片；并发补种不产生重复', () async {
    final db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);

    await db.ensureEquipmentSeeded();
    // 人为制造一条重复的「杠铃」旧图行（模拟历史竞态残留）
    await db.addEquipmentItem(EquipmentItemsCompanion.insert(
      name: '杠铃',
      category: '自由重量',
      emoji: const Value('🏋️'),
      image: const Value('assets/equipment/old_barbell.jpg'),
      usage: const Value('旧教程'),
      mistakes: const Value(''),
      aliases: const Value(''),
    ));
    await db.ensureEquipmentSeeded();

    final rows = await db.select(db.equipmentItems).get();
    final barbells = rows.where((e) => e.name == '杠铃').toList();
    expect(barbells.length, 1, reason: '重复内置行应被清理');
    expect(barbells.single.image, 'assets/equipment/barbell.jpg');
    expect(rows.length, kEquipmentSeed.length);

    // 冷启动并发两次补种（事务串行）不应重复插入
    final db2 = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db2.close);
    await Future.wait([
      db2.ensureEquipmentSeeded(),
      db2.ensureEquipmentSeeded(),
    ]);
    final rows2 = await db2.select(db2.equipmentItems).get();
    expect(rows2.length, kEquipmentSeed.length);
  });
}
