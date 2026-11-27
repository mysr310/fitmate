import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/core/utils.dart';
import 'package:fitmate/providers.dart';

void main() {
  // 2026-11-23 是周一；2026-11-27 是周五；2026-11-30 是下周一
  final fri = DateTime(2026, 11, 27, 15);

  test('本周内生成、无新体重 → 不需要刷新', () {
    final created = DateTime(2026, 11, 25, 12); // 周三
    expect(
      needsWeeklyRefresh(
        createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
        latestWeightDate: null,
        now: fri,
      ),
      isFalse,
    );
  });

  test('生成了上一周的计划 → 需要刷新', () {
    final created = DateTime(2026, 11, 20, 12); // 上周五
    expect(
      needsWeeklyRefresh(
        createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
        latestWeightDate: null,
        now: fri,
      ),
      isTrue,
    );
  });

  test('生成后出现了新的体重记录 → 需要刷新（即使在本周内）', () {
    final created = DateTime(2026, 11, 25, 12);
    expect(
      needsWeeklyRefresh(
        createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
        latestWeightDate: '2026-11-26',
        now: fri,
      ),
      isTrue,
    );
  });

  test('生成当天早些时候记录的体重不算新（日期相同）', () {
    final created = DateTime(2026, 11, 25, 20);
    expect(
      needsWeeklyRefresh(
        createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
        latestWeightDate: '2026-11-25',
        now: fri,
      ),
      isFalse,
    );
  });

  test('weekStart 工具：周一为一周起点', () {
    expect(currentWeekStart(fri), '2026-11-23');
    expect(currentWeekStart(DateTime(2026, 11, 23, 23)), '2026-11-23');
    expect(currentWeekStart(DateTime(2026, 11, 30)), '2026-11-30');
    expect(fmtDate(mondayOf(DateTime(2026, 11, 27))), '2026-11-23');
  });

  test('planRefreshHint：无新体重且本周生成 → 不提示', () {
    final created = DateTime(2026, 11, 25, 12);
    final hint = planRefreshHint(
      createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
      latestWeightDate: null,
      nowWeekStart: '2026-11-23',
    );
    expect(hint.needs, isFalse);
  });

  test('planRefreshHint：生成后有新体重 → 提示按最新体重调整', () {
    final created = DateTime(2026, 11, 25, 12);
    final hint = planRefreshHint(
      createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
      latestWeightDate: '2026-11-26',
      latestWeightKg: 64.2,
      nowWeekStart: '2026-11-23',
    );
    expect(hint.needs, isTrue);
    expect(hint.reason, contains('体重'));
    expect(hint.latestWeight, 64.2);
  });

  test('planRefreshHint：计划来自上一周 → 提示新一周', () {
    final created = DateTime(2026, 11, 20, 12);
    final hint = planRefreshHint(
      createdAtEpoch: created.millisecondsSinceEpoch ~/ 1000,
      latestWeightDate: null,
      nowWeekStart: '2026-11-23',
    );
    expect(hint.needs, isTrue);
    expect(hint.reason, contains('新的一周'));
  });

  test('planRefreshHint：空食谱占位原因', () {
    final hint = planRefreshHint(
      createdAtEpoch: 0,
      latestWeightDate: null,
      emptyReason: '还没有本周食谱',
    );
    expect(hint.needs, isTrue);
    expect(hint.reason, '还没有本周食谱');
  });
}
