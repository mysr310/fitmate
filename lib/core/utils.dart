import 'package:intl/intl.dart';

/// 餐次
enum MealType { breakfast, lunch, dinner, snack }

extension MealTypeX on MealType {
  String get label => switch (this) {
        MealType.breakfast => '早餐',
        MealType.lunch => '午餐',
        MealType.dinner => '晚餐',
        MealType.snack => '加餐',
      };

  int get index0 => index;
}

MealType mealTypeFromIndex(int i) =>
    MealType.values.firstWhere((e) => e.index == i.clamp(0, 3), orElse: () => MealType.breakfast);

/// 目标类型
enum GoalType { cut, maintain, bulk }

extension GoalTypeX on GoalType {
  String get label => switch (this) {
        GoalType.cut => '减脂',
        GoalType.maintain => '保持',
        GoalType.bulk => '增肌',
      };
}

GoalType goalFrom(String? s) => GoalType.values
    .firstWhere((e) => e.name == s, orElse: () => GoalType.maintain);

/// 活动水平
enum ActivityLevel { sedentary, light, moderate, active, veryActive }

extension ActivityLevelX on ActivityLevel {
  String get label => switch (this) {
        ActivityLevel.sedentary => '久坐（很少运动）',
        ActivityLevel.light => '轻度（每周运动1-3次）',
        ActivityLevel.moderate => '中度（每周运动3-5次）',
        ActivityLevel.active => '高强度（每周运动6-7次）',
        ActivityLevel.veryActive => '极高（体力劳动/每天训练）',
      };

  double get factor => switch (this) {
        ActivityLevel.sedentary => 1.2,
        ActivityLevel.light => 1.375,
        ActivityLevel.moderate => 1.55,
        ActivityLevel.active => 1.725,
        ActivityLevel.veryActive => 1.9,
      };
}

ActivityLevel activityFrom(String? s) => ActivityLevel.values
    .firstWhere((e) => e.name == s, orElse: () => ActivityLevel.light);

/// 日期工具（内部统一用 yyyy-MM-dd 文本存储）
final DateFormat _dayFmt = DateFormat('yyyy-MM-dd');

String todayString([DateTime? now]) => _dayFmt.format(now ?? DateTime.now());

String fmtDate(DateTime d) => _dayFmt.format(d);

DateTime parseDate(String s) => DateTime.tryParse(s) ?? DateTime.now();

/// 周一=1 ... 周日=7
int weekdayOf(String date) => parseDate(date).weekday;

String weekdayName(int weekday) =>
    const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][(weekday - 1).clamp(0, 6)];

/// 本周一的日期（以周一作为一周起点）
DateTime mondayOf(DateTime d) {
  final date = DateTime(d.year, d.month, d.day);
  return date.subtract(Duration(days: date.weekday - 1));
}

/// 当前周周一的 yyyy-MM-dd 文本（每周食谱的 weekStart 键）
String currentWeekStart([DateTime? now]) => fmtDate(mondayOf(now ?? DateTime.now()));

/// 生成时间是否"过期"（建议按最新体重重新生成）：
/// - 最近一次体重记录的日期晚于生成日期 → 体重已变化；
/// - 生成时间不在本周（上一个 ISO 周之前生成）→ 新的一周。
bool needsWeeklyRefresh({
  required int createdAtEpoch,
  required String? latestWeightDate,
  DateTime? now,
}) {
  final createdDate = fmtDate(DateTime.fromMillisecondsSinceEpoch(createdAtEpoch * 1000));
  if (latestWeightDate != null &&
      latestWeightDate.isNotEmpty &&
      latestWeightDate.compareTo(createdDate) > 0) {
    return true;
  }
  final created = DateTime.fromMillisecondsSinceEpoch(createdAtEpoch * 1000);
  final n = now ?? DateTime.now();
  return fmtDate(mondayOf(created)) != fmtDate(mondayOf(n));
}

/// 返回包含 [from]（含）之前/之后的 n 天日期文本列表（从旧到新）
List<String> lastNDays(int n, {DateTime? end}) {
  final e = (end ?? DateTime.now());
  final list = <String>[];
  for (var i = n - 1; i >= 0; i--) {
    list.add(fmtDate(e.subtract(Duration(days: i))));
  }
  return list;
}

String fmtKcal(num v) {
  // R5-N-04：非有限值（Infinity/NaN）返回占位符 —— 聚合溢出不再抛异常红屏
  if (v.isNaN || v.isInfinite) return '—';
  if (v >= 1000) return v.toStringAsFixed(v.truncate() == v ? 0 : 1);
  return v.toStringAsFixed(v % 1 == 0 ? 0 : 1);
}

String fmtWeight(num v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
