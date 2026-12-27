import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/db/database.dart';
import '../../providers.dart';
import 'equipment_library_page.dart';
import 'plan_day_detail_page.dart';
import 'plan_generate_page.dart';
import 'plan_history_page.dart';

/// 训练页：当前周计划视图
class WorkoutPage extends ConsumerWidget {
  const WorkoutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(uiRefreshProvider); // R4-N3：跨午夜恢复时强制重建
    final planAsync = ref.watch(activePlanProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('训练'),
        actions: [
          IconButton(
            tooltip: '器材库',
            icon: const Icon(Icons.fitness_center_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const EquipmentLibraryPage()),
            ),
          ),
          IconButton(
            tooltip: '历史记录',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PlanHistoryPage()),
            ),
          ),
          IconButton(
            tooltip: '计划管理',
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: () => _showPlanManager(context, ref),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: planAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (plan) {
          if (plan == null) {
            return AppEmptyState(
              icon: Icons.fitness_center_rounded,
              title: '还没有训练计划',
              message: 'AI 会根据你的身体数据、近期热量摄入和体重趋势\n生成适合你的一周计划',
              actionLabel: 'AI 生成我的第一份计划',
              actionIcon: Icons.auto_awesome_rounded,
              onAction: () => _goGenerate(context),
            );
          }
          return _WeekView(plan: plan);
        },
      ),
      floatingActionButton: planAsync.value != null
          ? FloatingActionButton.extended(
              onPressed: () => _goGenerate(context),
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('AI 生成新计划'),
            )
          : null,
    );
  }

  void _goGenerate(BuildContext context) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const PlanGeneratePage()));
  }

  void _showPlanManager(BuildContext context, WidgetRef ref) {
    // L-07：先拿到页面级 Navigator，弹层 pop 后仍可用它继续 push
    final rootNav = Navigator.of(context, rootNavigator: true);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // M-03：计划多时内容可滚，避免 RenderFlex 溢出
      builder: (ctx) => Consumer(builder: (ctx, ref2, _) {
        final plansAsync = ref2.watch(allPlansProvider);
        final plans = plansAsync.value ?? const <WorkoutPlan>[];
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('计划管理',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              if (plans.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('还没有计划，先让 AI 生成一份吧'),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      ...plans.map((p) => ListTile(
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            leading: Icon(
                              p.isActive
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: p.isActive ? scheme.primary : scheme.outline,
                            ),
                            title: Text(p.name),
                            subtitle: Text(
                              '${p.source == 'ai' ? 'AI 生成' : '手动创建'} · ${fmtDate(DateTime.fromMillisecondsSinceEpoch(p.createdAt * 1000))}',
                            ),
                            onTap: () async {
                              await ref2.read(databaseProvider).setActivePlan(p.id);
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: ctx,
                                  builder: (dctx) => AlertDialog(
                                    title: const Text('删除计划'),
                                    content: Text('确定删除「${p.name}」？该操作不可恢复。'),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(dctx, false),
                                          child: const Text('取消')),
                                      FilledButton(
                                          onPressed: () => Navigator.pop(dctx, true),
                                          child: const Text('删除')),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await ref2.read(databaseProvider).deletePlan(p.id);
                                }
                              },
                            ),
                          )),
                    ],
                  ),
                ),
              const Divider(height: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: const Text('AI 生成新计划'),
                    onPressed: () {
                      // L-07：pop 与 push 用同一个 Navigator，避免竞态
                      rootNav.pop();
                      rootNav.push(MaterialPageRoute(
                        builder: (_) => const PlanGeneratePage(),
                      ));
                    },
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
          ),
        );
      }),
    );
  }
}

class _WeekView extends ConsumerWidget {
  final WorkoutPlan plan;

  const _WeekView({required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final daysAsync = ref.watch(planDaysProvider(plan.id));
    final hintAsync = ref.watch(workoutRefreshHintProvider(currentWeekStart()));
    final todayWeekday = DateTime.now().weekday;
    final scheme = Theme.of(context).colorScheme;

    return daysAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('加载失败：$e')),
      data: (days) {
        final hint = hintAsync.value;
        return ListView(
          padding: const EdgeInsets.only(bottom: 100, top: 6),
          children: [
            // 每周联动调整：生成后有新体重 / 新的一周 → 提示按最新体重重新生成
            if (hint != null && hint.needs)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: GradientCard(
                  gradient: AppGradients.warm,
                  borderRadius: BorderRadius.circular(20),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  shadows: const [
                    BoxShadow(
                      color: Color(0x12F5A524),
                      blurRadius: 16,
                      offset: Offset(0, 6),
                    ),
                  ],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const IconBadge(
                            icon: Icons.auto_fix_high_rounded,
                            color: AppColors.amber,
                            size: 36,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              hint.latestWeight != null
                                  ? '${hint.reason}（最近体重 ${fmtWeight(hint.latestWeight!)}kg）'
                                  : hint.reason,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.ink,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const PlanGeneratePage(adjustMode: true),
                            ),
                          ),
                          icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                          label: const Text('按新体重调整'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(42),
                            backgroundColor: Colors.white.withValues(alpha: 0.85),
                            foregroundColor: const Color(0xFF8A5B00),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // 计划标题
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      plan.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  if (plan.source == 'ai')
                    const Pill(
                      label: 'AI 计划',
                      icon: Icons.auto_awesome_rounded,
                      backgroundColor: AppColors.primarySoft,
                      foregroundColor: AppColors.primaryDark,
                    ),
                ],
              ),
            ),
            if (plan.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Text(
                  plan.note,
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 4),
            for (final day in days)
              _DayCard(
                day: day,
                isToday: day.weekday == todayWeekday,
              ),
          ],
        );
      },
    );
  }
}

class _DayCard extends ConsumerWidget {
  final PlanDay day;
  final bool isToday;

  const _DayCard({required this.day, required this.isToday});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final exercisesAsync = ref.watch(exercisesOfDayProvider(day.id));
    final tinted = isToday && !day.isRest;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      color: tinted ? const Color(0xFFECFAF3) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: tinted
              ? AppColors.primary.withValues(alpha: 0.35)
              : AppColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: day.isRest
            ? null
            : () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlanDayDetailPage(planId: day.planId, dayId: day.id),
                  ),
                ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: day.isRest
                      ? AppColors.surfaceSoft
                      : (isToday ? AppColors.primary : AppColors.primarySoft),
                ),
                child: Text(
                  weekdayName(day.weekday).substring(1),
                  style: TextStyle(
                    color: day.isRest
                        ? AppColors.muted
                        : (isToday ? Colors.white : AppColors.primaryDark),
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day.isRest ? '休息日' : (day.title.isEmpty ? '训练日' : day.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: day.isRest ? scheme.onSurfaceVariant : AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    exercisesAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (e, _) => const SizedBox.shrink(),
                      data: (ex) => Text(
                        day.isRest
                            ? (day.note.isEmpty ? '好好恢复，为下一次训练储能' : day.note)
                            : '${ex.length} 个动作 · ${ex.fold<int>(0, (s, e) => s + e.sets)} 组',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isToday && !day.isRest)
                FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PlanDayDetailPage(planId: day.planId, dayId: day.id),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('去训练'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFamilyFallback: ['AppCJK']),
                  ),
                )
              else if (!day.isRest)
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted)
              else
                const Icon(Icons.bedtime_outlined, size: 20, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
