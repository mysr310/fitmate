import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/db/database.dart';
import '../../providers.dart';
import '../../services/calorie_budget.dart';
import '../diet/add_food_sheet.dart';
import '../weight/weight_page.dart' show showWeightRecordDialog;

/// 今日页：聚合（热量、训练、体重、AI 引导）
class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 5) return '夜深了';
    if (hour < 11) return '早上好';
    if (hour < 14) return '中午好';
    if (hour < 18) return '下午好';
    return '晚上好';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(uiRefreshProvider); // R4-N3：跨午夜恢复时强制重建
    final budgetAsync = ref.watch(budgetProvider);
    final totals = ref.watch(intakeTotalsProvider(todayString()));
    final profile = ref.watch(profileProvider).value;
    final weightLogs = ref.watch(weightLogsProvider).value;
    final budget = budgetAsync.value;
    final budgetLabel = budget != null
        ? (budget.kcalTarget > 0
            ? '每日预算 ${fmtKcal(budget.kcalTarget)} 千卡'
            : '预算待完善')
        : (budgetAsync.isLoading
            ? '正在计算预算…'
            : (budgetAsync.hasError ? '预算计算失败' : '完善身体档案后显示预算'));
    final name = profile?.name.trim() ?? '';

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 20,
        toolbarHeight: 66,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              name.isEmpty ? _greeting() : '${_greeting()}，$name',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${todayString()} ${weekdayName(weekdayOf(todayString()))}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 2, bottom: 28),
        children: [
          // 热量主卡
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: _CalorieHero(
              eaten: totals.kcal,
              protein: totals.protein,
              fat: totals.fat,
              carb: totals.carb,
              budget: budget,
              budgetLabel: budgetLabel,
              onAddFood: () {
                ref.read(rootTabProvider.notifier).go(1);
                // B4：从今日页记账固定写今天，不沿用饮食页的历史选中日期
                showAddFoodSheet(context, fixedDate: todayString());
              },
              onRecordWeight: () {
                final current = weightLogs?.firstOrNull?.weightKg;
                showWeightRecordDialog(context, ref, current);
              },
            ),
          ),
          // 今日安排
          const SectionHeader(
            title: '今日安排',
            padding: EdgeInsets.fromLTRB(20, 16, 20, 6),
          ),
          _TodayWorkoutCard(
            onJumpWorkout: () => ref.read(rootTabProvider.notifier).go(2),
          ),
          // 体重卡
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () async {
                final current = weightLogs?.firstOrNull?.weightKg;
                await showWeightRecordDialog(context, ref, current);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    const IconBadge(
                      icon: Icons.monitor_weight_rounded,
                      color: AppColors.blue,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            weightLogs == null || weightLogs.isEmpty
                                ? '记录今天体重'
                                : '最新体重 ${fmtWeight(weightLogs.first.weightKg)}kg'
                                    '${profile?.targetWeightKg != null ? ' · 目标 ${fmtWeight(profile!.targetWeightKg!)}kg' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            weightLogs == null || weightLogs.isEmpty
                                ? '记录体重，追踪趋势'
                                : weightLogs.first.date == todayString()
                                    ? '今天已记录 ✓'
                                    : '今天还没记录，点这里称一称',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          ),
          // AI 配置引导卡
          if (!(ref.watch(aiSlotServiceProvider).anyReady))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
              child: GradientCard(
                gradient: AppGradients.warm,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                shadows: const [
                  BoxShadow(
                    color: Color(0x14F5A524),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
                onTap: () => ref.read(rootTabProvider.notifier).go(4),
                child: const Row(
                  children: [
                    IconBadge(icon: Icons.auto_awesome_rounded, color: AppColors.amber),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '还没配置 AI 接口',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '配置后可用：拍照识别卡路里、AI 生成训练计划与食谱',
                            style: TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CalorieHero extends StatelessWidget {
  final double eaten;
  final double protein;
  final double fat;
  final double carb;
  final DailyBudget? budget;
  final String budgetLabel;
  final VoidCallback onAddFood;
  final VoidCallback onRecordWeight;

  const _CalorieHero({
    required this.eaten,
    required this.protein,
    required this.fat,
    required this.carb,
    required this.budget,
    required this.budgetLabel,
    required this.onAddFood,
    required this.onRecordWeight,
  });

  @override
  Widget build(BuildContext context) {
    final target = budget?.kcalTarget ?? 0;
    return GradientCard(
      gradient: AppGradients.primaryDeep,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            right: -46,
            top: -56,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Positioned(
            left: -30,
            bottom: -64,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const Text(
                      '今日摄入',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Pill(
                      label: budgetLabel,
                      icon: Icons.local_fire_department_rounded,
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      foregroundColor: Colors.white,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  SizedBox(
                    width: 112,
                    height: 112,
                    child: CalorieRing(
                      eaten: eaten,
                      target: target,
                      onDark: true,
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MacroProgress(
                          label: '蛋白质',
                          value: protein,
                          target: budget?.proteinTarget,
                          color: const Color(0xFFFFB692),
                          onDark: true,
                        ),
                        const SizedBox(height: 10),
                        MacroProgress(
                          label: '脂肪',
                          value: fat,
                          target: budget?.fatTarget,
                          color: const Color(0xFFFFD37A),
                          onDark: true,
                        ),
                        const SizedBox(height: 10),
                        MacroProgress(
                          label: '碳水',
                          value: carb,
                          target: budget?.carbTarget,
                          color: const Color(0xFFA9CBFF),
                          onDark: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onAddFood,
                      icon: const Icon(Icons.add_rounded, size: 19),
                      label: const Text('记录饮食'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primaryDark,
                        minimumSize: const Size.fromHeight(46),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onRecordWeight,
                      icon: const Icon(Icons.monitor_weight_outlined, size: 18),
                      label: const Text('记体重'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                        minimumSize: const Size.fromHeight(46),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayWorkoutCard extends ConsumerWidget {
  final VoidCallback onJumpWorkout;

  const _TodayWorkoutCard({required this.onJumpWorkout});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(activePlanProvider);
    final plan = planAsync.value;
    final todayWeekday = DateTime.now().weekday;

    return planAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => const SizedBox.shrink(),
      data: (_) {
        if (plan == null) {
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onJumpWorkout,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    const IconBadge(
                      icon: Icons.fitness_center_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '还没有训练计划',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '去「训练」页让 AI 生成一份周计划',
                            style: TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          );
        }
        final days = ref.watch(planDaysProvider(plan.id)).value ?? const <PlanDay>[];
        final today = days.where((d) => d.weekday == todayWeekday).firstOrNull;
        if (today == null) {
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onJumpWorkout,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    const IconBadge(
                      icon: Icons.fitness_center_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '当前计划：${plan.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ),
          );
        }
        final isRest = today.isRest;
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onJumpWorkout,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  IconBadge(
                    icon: isRest
                        ? Icons.self_improvement_rounded
                        : Icons.fitness_center_rounded,
                    color: isRest ? AppColors.amber : AppColors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isRest
                              ? '今天休息日'
                              : '今天：${today.title.isEmpty ? '训练日' : today.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isRest ? '好好恢复，明天见' : '${plan.name} · 点开始训练打卡',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Pill(
                    label: isRest ? '恢复日' : '去训练',
                    backgroundColor: isRest
                        ? const Color(0xFFFFF1D6)
                        : AppColors.primarySoft,
                    foregroundColor: isRest
                        ? const Color(0xFF8A5B00)
                        : AppColors.primaryDark,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 热量圆环
class CalorieRing extends StatelessWidget {
  final double eaten;
  final double target;
  final bool onDark;

  const CalorieRing({
    required this.eaten,
    required this.target,
    this.onDark = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = target <= 0 ? 0.0 : (eaten / target).clamp(0.0, 1.0);
    final over = target > 0 && eaten > target;
    final remain = (target - eaten);
    final valueColor = onDark
        ? Colors.white
        : (over ? scheme.error : scheme.primary);
    final subColor = onDark ? Colors.white.withValues(alpha: 0.8) : scheme.outline;

    return CustomPaint(
      painter: _RingPainter(
        progress: progress,
        stroke: 10,
        trackColor: onDark
            ? Colors.white.withValues(alpha: 0.18)
            : scheme.surfaceContainerHighest,
        progressColor: onDark
            ? (over ? const Color(0xFFFFC2B8) : Colors.white)
            : (over ? scheme.error : scheme.primary),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fmtKcal(eaten),
                  style: TextStyle(
                    fontSize: 26,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  target <= 0
                      ? '千卡'
                      : (remain >= 0
                          ? '剩 ${fmtKcal(remain)} 千卡'
                          : '超出 ${fmtKcal(-remain)} 千卡'),
                  style: TextStyle(fontSize: 10.5, color: subColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final double stroke;
  final Color trackColor;
  final Color progressColor;

  _RingPainter({
    required this.progress,
    required this.stroke,
    required this.trackColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = progressColor;
    final sweep = 2 * math.pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress ||
      old.progressColor != progressColor ||
      old.trackColor != trackColor ||
      old.stroke != stroke;
}
