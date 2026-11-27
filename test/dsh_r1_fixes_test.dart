import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/data/db/database.dart';
import 'package:fitmate/data/equipment_seed.dart';
import 'package:fitmate/providers.dart';
import 'package:fitmate/services/equipment_matcher.dart';
import 'package:fitmate/services/backup_service.dart';
import 'package:fitmate/ui/settings/ai_profile_edit_page.dart';

/// DSH R1 审查修复的回归测试（H-01/H-02/M-04/M-09/L-02）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('H-01 mealRefreshHintProvider 状态机（testWidgets + 真实流）', () {
    /// 通过真实 riverpod 流水线断言 hint 状态：
    /// 用一个捕获 Consumer 把 AsyncValue<RefreshHint> 逐帧记录下来。
    /// FakeAsync 教训：容器与数据库的清理必须包在 tester.runAsync 里，
    /// 否则 drift 的 close() 在 FakeAsync 区永远等不到定时器推进。
    Future<List<RefreshHint>> pumpHint({
      required WidgetTester tester,
      required ProviderContainer container,
      required String weekStart,
      int frames = 6,
    }) async {
      final results = <RefreshHint>[];
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: Consumer(builder: (ctx, ref, _) {
          final async = ref.watch(mealRefreshHintProvider(weekStart));
          async.whenData((h) {
            final last = results.isEmpty ? null : results.last;
            if (last == null || last.needs != h.needs || last.reason != h.reason) {
              results.add(h);
            }
          });
          return const SizedBox.shrink();
        }),
      ));
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return results;
    }

    Future<(AppDatabase, ProviderContainer)> makeEnv() async {
      final db = AppDatabase(executor: NativeDatabase.memory());
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
      ]);
      return (db, container);
    }

    testWidgets('无食谱 → needs=true，原因=还没有本周食谱', (tester) async {
      final (db, container) = await makeEnv();
      final results =
          await pumpHint(tester: tester, container: container, weekStart: '2099-01-01', frames: 6);
      expect(results, isNotEmpty, reason: '应至少产出一次 hint');
      expect(results.last.needs, isTrue);
      expect(results.last.reason, '还没有本周食谱');
      await tester.runAsync(() async {
        container.dispose();
        await db.close();
      });
    });

    testWidgets('已有本周食谱且无新体重 → needs=false（H-01 回归）', (tester) async {
      final (db, container) = await makeEnv();
      await db.upsertMealPlan(MealPlansCompanion.insert(
        weekStart: '2099-01-01',
        createdAt: DateTime(2099, 1, 2).millisecondsSinceEpoch ~/ 1000,
        baseWeightKg: 65.5,
        contentJson: '{"title":"T","days":[]}',
      ));
      final results =
          await pumpHint(tester: tester, container: container, weekStart: '2099-01-01', frames: 6);
      expect(results, isNotEmpty);
      expect(results.last.needs, isFalse, reason: '已有本周食谱时不应再提示生成');
      await tester.runAsync(() async {
        container.dispose();
        await db.close();
      });
    });

    testWidgets('已有食谱但生成后又记录了新体重 → needs=true 且理由为体重',
        (tester) async {
      final (db, container) = await makeEnv();
      // 生成于 2099-01-02 12:00；体重记录在 2099-01-03（生成之后）
      await db.upsertMealPlan(MealPlansCompanion.insert(
        weekStart: '2099-01-01',
        createdAt: DateTime(2099, 1, 2, 12).millisecondsSinceEpoch ~/ 1000,
        baseWeightKg: 65.5,
        contentJson: '{"title":"T","days":[]}',
      ));
      final results =
          await pumpHint(tester: tester, container: container, weekStart: '2099-01-01', frames: 6);
      expect(results.last.needs, isFalse, reason: '还没有体重记录 → 不提示');
      await db.upsertWeight('2099-01-03', 65.0);
      final after =
          await pumpHint(tester: tester, container: container, weekStart: '2099-01-01', frames: 6);
      expect(after.last.needs, isTrue);
      expect(after.last.reason, contains('体重'));
      await tester.runAsync(() async {
        container.dispose();
        await db.close();
      });
    });
  });

  group('H-02 合并恢复保留本机数据', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('fitbak_merge_test');
    });

    tearDown(() {
      tmp.delete(recursive: true);
    });

    test('同日体重与同周食谱：合并恢复保留本机较新值，只并入新日期', () async {
      final src = AppDatabase(executor: NativeDatabase.memory());
      await src.upsertWeight('2026-11-25', 70.0); // 备份里的旧值
      await src.upsertWeight('2026-11-24', 69.5); // 本机没有的日期 → 应并入
      await src.upsertMealPlan(MealPlansCompanion.insert(
        weekStart: '2026-11-23',
        createdAt: 1000,
        baseWeightKg: 70.0,
        contentJson: '{"title":"旧","days":[]}',
      ));
      final svc0 = BackupService(src, baseDir: tmp);
      final parsed = await svc0.parseBackup(await svc0.createBackup(auto: false).then((f) => f.readAsBytes()));

      final dst = AppDatabase(executor: NativeDatabase.memory());
      await dst.upsertWeight('2026-11-25', 63.0); // 本机较新
      await dst.upsertMealPlan(MealPlansCompanion.insert(
        weekStart: '2026-11-23',
        createdAt: 2000,
        baseWeightKg: 63.0,
        contentJson: '{"title":"新","days":[]}',
      ));

      final svc2 = BackupService(dst, baseDir: tmp);
      final summary = await svc2.restore(
        payload: parsed.payload,
        photos: parsed.photos,
        overwrite: false,
      );
      expect(summary.counts['weight_logs'], 1, reason: '只并入 11-24 一天');
      expect(summary.counts['meal_plans'], 0, reason: '同周食谱本机已存在 → 跳过');

      final w = await dst.getWeightOn('2026-11-25');
      expect(w!.weightKg, 63.0, reason: '本机同日体重不能被备份覆盖');
      final added = await dst.getWeightOn('2026-11-24');
      expect(added!.weightKg, 69.5);
      final meal = await dst.getMealPlan('2026-11-23');
      expect(meal!.contentJson, contains('新'), reason: '本机同周食谱不能被覆盖');
      expect(meal.baseWeightKg, 63.0);

      await src.close();
      await dst.close();
    });
  });

  group('M-09 OpenCode 会话头生成', () {
    test('opencode 域名生成标准 UUID 格式（8-4-4-4-12）', () {
      final out = withOpenCodeHeaders('https://opencode.ai/zen/go/v1', '');
      final map = jsonDecode(out) as Map<String, dynamic>;
      final sid = map['x-opencode-session'] as String;
      expect(
        RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
            .hasMatch(sid),
        isTrue,
        reason: 'sid=$sid',
      );
    });

    test('host 大小写不敏感（OpenCode.ai 也补头）', () {
      final out = withOpenCodeHeaders('https://OpenCode.ai/zen/go/v1', '');
      expect(out, contains('x-opencode-session'));
    });

    test('已存在同名头（任意大小写）不覆盖', () {
      final out = withOpenCodeHeaders(
          'https://opencode.ai/zen/go/v1',
          '{"X-OpenCode-Session":"keep-me"}');
      final map = jsonDecode(out) as Map<String, dynamic>;
      expect(map['X-OpenCode-Session'], 'keep-me');
      expect(map.length, 1, reason: '不应再生成第二个会话头');
    });

    test('非 OpenCode 域名不加头', () {
      expect(withOpenCodeHeaders('https://api.deepseek.com', ''), '');
    });

    test('换供应商后移除遗留会话头（保留其他自定义头）', () {
      final out = withOpenCodeHeaders('https://api.deepseek.com',
          '{"X-OpenCode-Session":"old","X-Custom":"v"}');
      final map = jsonDecode(out) as Map<String, dynamic>;
      expect(map.containsKey('X-OpenCode-Session'), isFalse);
      expect(map['X-Custom'], 'v');
    });
  });

  group('M-04 真实种子匹配正负例', () {
    final items = kEquipmentSeed
        .map((s) => EquipmentItem(
              id: 0,
              name: s.name,
              category: s.category,
              emoji: s.emoji,
              image: s.image,
              usage: s.usage,
              mistakes: s.mistakes,
              aliases: s.aliases,
            ))
        .toList();

    List<String> names(String text) =>
        matchEquipmentInText(text, items).map((e) => e.name).toList();

    test('常见动作名命中真实种子（R1 曾漏报）', () {
      expect(names('高位下拉'), contains('高位下拉机'));
      expect(names('坐姿划船'), contains('坐姿划船机'));
      expect(names('腿举'), contains('腿举机'));
      expect(names('引体向上'), contains('引体向上架'));
      expect(names('腿弯举'), contains('腿弯举机'));
      expect(names('腿屈伸'), contains('腿屈伸机'));
      expect(names('卷腹'), contains('卷腹训练器'));
      expect(names('提踵'), contains('提踵机'));
    });

    test('单字/过短别名不再误报', () {
      expect(names('哑铃弯举'), ['哑铃'], reason: '不应命中杠铃片或腿弯举机');
      expect(names('自由深蹲'), isEmpty, reason: '无匹配别名时不应误报深蹲架');
    });

    test('具体器材排前面', () {
      expect(names('龙门架高位下拉').first, '高位下拉机');
    });
  });
}
