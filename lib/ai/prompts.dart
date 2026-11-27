/// 提示词集中管理（全部要求严格 JSON 输出）
class Prompts {
  // ---------- 食物 ----------

  static const foodSchemaHint = '''
输出严格 JSON（不要 markdown，不要多余文字），格式：
{"items":[{"name":"食物名","grams":估计克数,"kcal":该份总热量,"protein_g":蛋白质克数,"fat_g":脂肪克数,"carb_g":碳水克数,"confidence":0到1的置信度}],"summary":"一句话总结"}
要求：
- kcal 是按估计分量换算后的该份食物总热量，不是每 100g；
- 图中有几种食物就列几项，看不清的给低 confidence（如 0.3）；
- grams 可以是 null（无法估计时），但 kcal 必须给出；
- 使用简体中文命名食物。''';

  static String get foodVisionSystem => '你是专业营养师，擅长从照片中识别食物并估算分量与营养成分。$foodSchemaHint';

  static String get foodTextSystem =>
      '你是专业营养师，擅长把用户对一餐的文字描述转换成结构化营养估算。$foodSchemaHint';

  static const foodVisionUser =
      '请识别这张图片中的所有食物，估算每种的分量和营养。';

  // ---------- 周计划 ----------

  static String planSystem = '''
你是资深健身教练，根据用户的身体数据和近期状态制定一周（周一到周日）训练计划。
输出严格 JSON（不要 markdown），格式：
{"plan_name":"计划名","summary":"计划思路说明（中文，1-3句话）","days":[{"weekday":1,"title":"训练主题","is_rest":false,"note":"当日要点","exercises":[{"name":"动作名","sets":组数,"reps":"次数区间或时长，如 8-12 或 30分钟","weight_kg":建议重量或null,"rest_seconds":组间休息秒,"note":"动作要点"}]}]}
要求：
- weekday 用 1-7 表示周一到周日，7 天必须完整出现；
- 训练日 exercises 含 4-8 个动作；休息日 is_rest=true、exercises 为空数组、title 写"休息日"；
- 力量动作 reps 用 "8-12" 这类区间；有氧/拉伸 reps 用 "30分钟" 这类时长；
- 新手重量建议多为 null（自重），中高级可用 weight_kg；
- 用简体中文。''';

  static String planUserContext({
    required String sex,
    required int age,
    required double heightCm,
    required double weightKg,
    required double? targetWeightKg,
    required String goalLabel,
    required String levelLabel,
    required String equipment,
    required int daysPerWeek,
    required int minutesPerSession,
    required double avgKcal7d,
    required String weightTrend,
    required String preference,
  }) {
    return '''
用户资料：
- 性别：$sex，年龄：$age 岁，身高：${heightCm.toStringAsFixed(0)}cm，体重：${weightKg.toStringAsFixed(1)}kg${targetWeightKg != null ? '，目标体重：${targetWeightKg.toStringAsFixed(1)}kg' : ''}
- 目标：$goalLabel；训练水平：$levelLabel
- 可用器材/场地：${equipment.isEmpty ? '未填写，默认徒手 + 常见健身房器材均可' : equipment}
- 希望每周训练 $daysPerWeek 天，每次约 $minutesPerSession 分钟
- 近 7 天平均每日摄入：${avgKcal7d > 0 ? '${avgKcal7d.toStringAsFixed(0)} 千卡' : '暂无数据'}
- 近期体重趋势：$weightTrend
${preference.isNotEmpty ? '- 用户补充要求：$preference' : ''}
请制定这份一周计划。''';
}

// ---------- 每周食谱 ----------

static String mealPlanSystem = '''
你是注册营养师，根据用户的身体数据、每日热量目标与一周训练安排，制定一周（周一到周日）的每日食谱。
输出严格 JSON（不要 markdown），格式：
{"title":"本周食谱","target_kcal":每日热量目标,"days":[{"weekday":1,"meals":[{"type":"breakfast","time":"07:30","items":[{"name":"食物名","grams":克数,"kcal":该份热量}],"kcal":该餐总热量,"note":"一句话做法或提示"}],"kcal":当日总热量}],"tips":"一周采购与执行建议（1-3句）"}
要求：
- weekday 用 1-7 表示周一到周日，7 天必须完整出现；
- 每天 meals 必须含 type 分别为 breakfast、lunch、dinner 的三餐；训练日再加一个 type 为 snack 的加餐，休息日加餐可选；
- time 用 24 小时制 HH:mm：早餐 6:30-8:00、午餐 11:30-13:00、晚餐 17:30-19:30、加餐 10:00-16:00；
- 每餐 items 2-5 种常见中式家常食材，给出 grams 与该份 kcal；各 item kcal 之和等于该餐 kcal；
- 训练日主食碳水适当增加、休息日适当减少；每天 kcal 与 target_kcal 偏差不超过 10%；
- 每天蛋白质总量接近给出的蛋白质目标；做法简单、普通人能在家完成，不依赖代餐或稀有食材；
- 使用简体中文。''';

static String mealPlanUserContext({
  required String sex,
  required int age,
  required double heightCm,
  required double weightKg,
  required double? targetWeightKg,
  required String goalLabel,
  required double kcalTarget,
  required double proteinTarget,
  required String weightTrend,
  required String trainingSummary,
  required String preference,
}) {
  return '''
用户资料：
- 性别：$sex，年龄：$age 岁，身高：${heightCm.toStringAsFixed(0)}cm，体重：${weightKg.toStringAsFixed(1)}kg${targetWeightKg != null ? '，目标体重：${targetWeightKg.toStringAsFixed(1)}kg' : ''}
- 目标：$goalLabel
- 每日热量目标：${kcalTarget.toStringAsFixed(0)} 千卡；每日蛋白质目标：${proteinTarget.toStringAsFixed(0)} 克
- 近期体重趋势：$weightTrend
- 本周训练安排：$trainingSummary
${preference.isNotEmpty ? '- 用户补充要求：$preference' : ''}
请以最近一次体重为基准制定这份一周食谱。''';
}
}
