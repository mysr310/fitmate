import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../ai/parsers.dart';
import '../../core/utils.dart';
import '../../data/db/database.dart';
import '../../providers.dart';

/// 每周食谱：按最近一次体重生成，每周可一键重新生成调整
class MealPlanPage extends ConsumerStatefulWidget {
  const MealPlanPage({super.key});

  @override
  ConsumerState<MealPlanPage> createState() => _MealPlanPageState();
}

class _MealPlanPageState extends ConsumerState<MealPlanPage> {
  bool _busy = false;
  // R3 L-05：weekStart 固化在 State，页面停留期间跨周不静默切换；
  // 顶部提供"切换到本周"入口，生成请求也固定写入发起时那一周
  late String _weekStart = currentWeekStart();

  Future<void> _generate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final db = ref.read(databaseProvider);
      // L-03：发起请求前固化 weekStart / 最近体重 / 预算快照，
      // 避免 AI 返回跨过周一同夜/体重变化导致内容与元数据错位
      final weekStart = _weekStart;
      final latest = await ref.read(latestWeightLogProvider.future);
      final profile = await ref.read(profileProvider.future);
      final budgetSnapshot = ref.read(budgetProvider).value;
      final content = await ref.read(mealAiServiceProvider).generate();
      await db.upsertMealPlan(MealPlansCompanion.insert(
        weekStart: weekStart,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        baseWeightKg: latest?.weightKg ?? profile?.weightKg ?? 0,
        contentJson: jsonEncode(content.toJson()),
        targetKcal: Value(budgetSnapshot?.kcalTarget),
      ));
      if (!mounted) return; // L-01：invalidate/ref 都不能跨 dispose 使用
      ref.invalidate(mealRefreshHintProvider(weekStart));
      final crossWeek = weekStart != currentWeekStart();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(crossWeek
            ? '已生成该周食谱（当前周尚未生成，可点顶部「切换到本周」）'
            : '本周食谱已生成，可以在下方查看每天安排'),
        duration: const Duration(seconds: 4),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$e'),
          duration: const Duration(seconds: 5),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // M-01：与训练页一致监听跨午夜/跨周刷新，防止页面挂着过周一后仍展示上一周
    ref.watch(uiRefreshProvider);
    final weekStart = _weekStart;
    final planAsync = ref.watch(mealPlanProvider(weekStart));
    final hintAsync = ref.watch(mealRefreshHintProvider(weekStart));
    final budget = ref.watch(budgetProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final todayWeekday = DateTime.now().weekday;
    final isStaleWeek = weekStart != currentWeekStart();

    return Scaffold(
      appBar: AppBar(title: const Text('每周食谱')),
      body: planAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (plan) {
          final hint = hintAsync.value;
          if (plan == null) {
            return _EmptyMealPlan(
              busy: _busy,
              latestWeight: hint?.latestWeight,
              onGenerate: _generate,
              staleWeek: isStaleWeek,
              onBackToCurrent: () => setState(() => _weekStart = currentWeekStart()),
            );
          }
          MealPlanContentAi content;
          try {
            content = MealPlanContentAi.fromJsonString(plan.contentJson);
          } catch (_) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('食谱内容解析失败（可能来自旧版本数据）'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _generate,
                      child: Text(isStaleWeek ? '重新生成这一周的食谱' : '重新生成本周食谱'),
                    ),
                    if (isStaleWeek) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _weekStart = currentWeekStart()),
                        icon: const Icon(Icons.today, size: 16),
                        label: const Text('切换到本周'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }
          final created =
              DateTime.fromMillisecondsSinceEpoch(plan.createdAt * 1000);
          final stale = hint != null && hint.needs;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32, top: 8),
            children: [
              // R4 N-11：非空态也提供跨周切换入口（此前只在空态出现）
              if (isStaleWeek)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                                '当前查看的是 ${fmtDate(parseDate(weekStart))} 那一周的食谱',
                                style: const TextStyle(fontSize: 13)),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _weekStart = currentWeekStart()),
                            icon: const Icon(Icons.today, size: 16),
                            label: const Text('切换到本周'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // 概览卡
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(content.title.isEmpty ? '本周食谱' : content.title,
                                  style: const TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.w700)),
                            ),
                            Text('生成于 ${fmtDate(created)}',
                                style:
                                    TextStyle(fontSize: 11, color: scheme.outline)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '基准体重 ${fmtWeight(plan.baseWeightKg)}kg'
                          '${budget != null ? ' · 每日目标 ${fmtKcal(budget.kcalTarget)} 千卡' : ''}'
                          '${content.targetKcal != null ? ' · 食谱按 ${fmtKcal(content.targetKcal!)} 千卡/日设计' : ''}',
                          style: TextStyle(fontSize: 12.5, color: scheme.outline, height: 1.5),
                        ),
                        if (content.tips.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(content.tips,
                              style: const TextStyle(fontSize: 13, height: 1.5)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              // 每周调整提示
              if (stale)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Card(
                    color: scheme.tertiaryContainer.withValues(alpha: 0.45),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Row(
                        children: [
                          Icon(Icons.update, size: 20, color: scheme.onTertiaryContainer),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              hint.latestWeight != null
                                  ? '${hint.reason}（最近体重 ${fmtWeight(hint.latestWeight!)}kg）'
                                  : hint.reason,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onTertiaryContainer,
                                  height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: FilledButton.icon(
                  onPressed: _busy ? null : _generate,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.refresh),
                  label: Text(_busy
                      ? 'AI 正在制定食谱…'
                      : (isStaleWeek
                          ? (stale
                              ? '按最新体重重新生成这一周的食谱'
                              : '重新生成这一周的食谱')
                          : (stale
                              ? '按最新体重重新生成本周食谱'
                              : '重新生成本周食谱'))),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                ),
              ),
              // 7 天安排（R5-N-06：查看旧周时不用"今天"标记误导）
              for (final day in content.days)
                _DayCard(
                    day: day,
                    isToday: !isStaleWeek && day.weekday == todayWeekday),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyMealPlan extends StatelessWidget {
  final bool busy;
  final double? latestWeight;
  final VoidCallback onGenerate;
  final bool staleWeek;
  final VoidCallback onBackToCurrent;

  const _EmptyMealPlan({
    required this.busy,
    required this.latestWeight,
    required this.onGenerate,
    this.staleWeek = false,
    required this.onBackToCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 横屏 / 大字号下可滚动，避免内容纵向溢出把「生成」按钮挤出屏幕
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight.isFinite
                ? (constraints.maxHeight - 64).clamp(0.0, double.infinity)
                : 0,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.restaurant_menu, size: 72, color: scheme.outline),
                const SizedBox(height: 16),
                Text(staleWeek ? '这一周还没有食谱' : '还没有本周食谱',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  'AI 会以你最近一次体重记录${latestWeight != null ? '（${fmtWeight(latestWeight!)}kg）' : ''}为基准，\n结合训练安排生成一周每日食谱（含用餐时间）',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.outline, fontSize: 13, height: 1.6),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: busy ? null : onGenerate,
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.auto_awesome),
                  label: Text(busy
                      ? 'AI 正在制定食谱…'
                      : (staleWeek ? '生成这一周的食谱' : '生成本周食谱')),
                ),
                if (staleWeek) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: onBackToCurrent,
                    icon: const Icon(Icons.today, size: 16),
                    label: const Text('切换到本周'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  final MealDayAi day;
  final bool isToday;

  const _DayCard({required this.day, required this.isToday});

  static const _mealIcons = <int, IconData>{
    0: Icons.wb_twilight,
    1: Icons.wb_sunny,
    2: Icons.nightlight_round,
    3: Icons.apple,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        color: isToday ? scheme.primaryContainer.withValues(alpha: 0.35) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    weekdayName(day.weekday),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: isToday ? scheme.primary : null,
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (isToday)
                    Chip(
                      label: Text('今天',
                          style: TextStyle(fontSize: 10, color: scheme.onPrimaryContainer)),
                      visualDensity: VisualDensity.compact,
                      backgroundColor: scheme.primaryContainer,
                    ),
                  const Spacer(),
                  if (day.meals.isNotEmpty)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text('约 ${fmtKcal(day.kcal)} 千卡',
                            style: TextStyle(fontSize: 12, color: scheme.outline)),
                      ),
                    ),
                ],
              ),
              if (day.meals.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('暂无安排', style: TextStyle(fontSize: 13, color: scheme.outline)),
                )
              else
                for (final m in day.meals)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(_mealIcons[m.type] ?? Icons.restaurant,
                            size: 16, color: scheme.primary),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 96,
                          child: Text(
                            '${mealTypeFromIndex(m.type).label} ${m.time}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.items.map((i) {
                                  final g = i.grams != null ? '${fmtKcal(i.grams!)}g' : '';
                                  final k = i.kcal > 0 ? '(${fmtKcal(i.kcal)})' : '';
                                  return '${i.name}$g$k';
                                }).join('、'),
                                style: const TextStyle(fontSize: 12.5, height: 1.5),
                              ),
                              if (m.note.isNotEmpty)
                                Text(m.note,
                                    style: TextStyle(
                                        fontSize: 11.5, color: scheme.outline, height: 1.4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
