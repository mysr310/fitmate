import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/db/database.dart';
import '../../providers.dart';
import '../../services/calorie_budget.dart';
import 'add_food_sheet.dart';
import 'food_library_page.dart';
import 'meal_plan_page.dart';

/// 饮食页：四餐记录
class DietPage extends ConsumerWidget {
  const DietPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = ref.watch(selectedDateProvider);
    final entriesAsync = ref.watch(foodEntriesProvider(date));
    final budgetAsync = ref.watch(budgetProvider);
    final totals = ref.watch(intakeTotalsProvider(date));
    final budget = budgetAsync.value;

    return Scaffold(
      appBar: AppBar(
        title: _DateTitle(date: date),
        actions: [
          IconButton(
            icon: const Icon(Icons.restaurant_menu_rounded),
            tooltip: '每周食谱',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MealPlanPage()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu_book_rounded),
            tooltip: '常吃食物库',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FoodLibraryPage()),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // 热量与宏量概览
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: _IntakeSummary(
              date: date,
              kcal: totals.kcal,
              protein: totals.protein,
              fat: totals.fat,
              carb: totals.carb,
              budget: budget,
            ),
          ),
          // 四餐
          Expanded(
            child: entriesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载失败：$e')),
              data: (entries) {
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96, top: 2),
                  children: [
                    for (final meal in MealType.values)
                      _MealSection(
                        meal: meal,
                        date: date,
                        entries: entries.where((e) => e.mealType == meal.index).toList(),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddFoodSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('记录饮食'),
      ),
    );
  }
}

class _IntakeSummary extends StatelessWidget {
  final String date;
  final double kcal;
  final double protein;
  final double fat;
  final double carb;
  final DailyBudget? budget;

  const _IntakeSummary({
    required this.date,
    required this.kcal,
    required this.protein,
    required this.fat,
    required this.carb,
    required this.budget,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final double? target = budget?.kcalTarget;
    final progress = target == null || target <= 0 ? 0.0 : (kcal / target).clamp(0.0, 1.0);
    final over = target != null && target > 0 && kcal > target;
    final remain = target == null ? 0.0 : (target - kcal);

    return GradientCard(
      gradient: AppGradients.softMint,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      shadows: const [
        BoxShadow(
          color: Color(0x120E9F6E),
          blurRadius: 18,
          offset: Offset(0, 8),
        ),
      ],
      child: Column(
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
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      date == todayString() ? '今日摄入' : '当日摄入',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 210),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text.rich(
                          TextSpan(
                            text: fmtKcal(kcal),
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                              letterSpacing: -0.5,
                            ),
                            children: [
                              TextSpan(
                                text: target == null
                                    ? ' 千卡'
                                    : ' / ${fmtKcal(target)} 千卡',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (target != null && target > 0)
                  Pill(
                    label: over
                        ? '已超出 ${fmtKcal(-remain)} 千卡'
                        : '还能吃 ${fmtKcal(remain)} 千卡',
                    icon: over
                        ? Icons.warning_amber_rounded
                        : Icons.local_fire_department_rounded,
                    backgroundColor: over
                        ? scheme.errorContainer
                        : Colors.white.withValues(alpha: 0.85),
                    foregroundColor: over ? scheme.onErrorContainer : AppColors.primaryDark,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 9,
              color: over ? scheme.error : AppColors.primary,
              backgroundColor: Colors.white.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              Expanded(
                child: _MacroTile(
                  label: '蛋白质',
                  value: protein,
                  target: budget?.proteinTarget,
                  color: AppColors.protein,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroTile(
                  label: '脂肪',
                  value: fat,
                  target: budget?.fatTarget,
                  color: AppColors.fat,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroTile(
                  label: '碳水',
                  value: carb,
                  target: budget?.carbTarget,
                  color: AppColors.carb,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MacroTile extends StatelessWidget {
  final String label;
  final double value;
  final double? target;
  final Color color;

  const _MacroTile({
    required this.label,
    required this.value,
    required this.target,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final progress =
        target == null || target! <= 0 ? 0.0 : (value / target!).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '${fmtKcal(value)}g${target != null ? ' / ${fmtKcal(target!)}g' : ''}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 5,
            color: color,
            backgroundColor: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }
}

class _DateTitle extends ConsumerWidget {
  final String date;
  const _DateTitle({required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isToday = date == todayString();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => ref.read(selectedDateProvider.notifier).shift(-1),
        ),
        // R5-N-02：Flexible 提到 Row 直接子级，FittedBox 才能拿到有限宽度缩放
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(isToday ? '今天' : date,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Text(weekdayName(weekdayOf(date)),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: date == todayString()
              ? null
              : () => ref.read(selectedDateProvider.notifier).shift(1),
        ),
      ],
    );
  }
}

class _MealSection extends StatelessWidget {
  final MealType meal;
  final String date;
  final List<FoodEntry> entries;

  const _MealSection({required this.meal, required this.date, required this.entries});

  (IconData, Color) _visual() {
    return switch (meal) {
      MealType.breakfast => (Icons.free_breakfast_outlined, AppColors.amber),
      MealType.lunch => (Icons.lunch_dining_outlined, AppColors.accent),
      MealType.dinner => (Icons.dinner_dining_outlined, AppColors.blue),
      MealType.snack => (Icons.cookie_outlined, AppColors.primary),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = entries.fold<double>(0, (s, e) => s + e.kcal);
    final (icon, color) = _visual();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                IconBadge(
                  icon: icon,
                  color: color,
                  size: 34,
                  iconSize: 18,
                  radius: 11,
                ),
                const SizedBox(width: 10),
                Text(
                  meal.label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${fmtKcal(total)} 千卡',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text(
                '暂无记录，点右下角「记录饮食」添加',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
              ),
            )
          else ...[
            for (final e in entries) _EntryTile(entry: e),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _EntryTile extends ConsumerWidget {
  final FoodEntry entry;

  const _EntryTile({required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final srcIcon = switch (entry.source) {
      'ai_photo' => Icons.photo_camera_outlined,
      'ai_text' => Icons.chat_bubble_outline_rounded,
      'library' => Icons.bookmark_outline_rounded,
      _ => Icons.edit_outlined,
    };
    return Dismissible(
      key: ValueKey('food_${entry.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete_outline_rounded, color: scheme.onErrorContainer),
      ),
      // R3-低12：删除失败时返回 false，条目留在列表里（避免视觉移除与数据不一致）
      confirmDismiss: (_) async {
        try {
          await ref.read(databaseProvider).deleteFoodEntry(entry.id);
          return true;
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('删除失败：$e')));
          }
          return false;
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(srcIcon, size: 18, color: AppColors.primaryDark),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.grams != null ? '${fmtKcal(entry.grams!)}g · ' : ''}'
                    '蛋白质 ${fmtKcal(entry.proteinG)}g · 脂肪 ${fmtKcal(entry.fatG)}g · 碳水 ${fmtKcal(entry.carbG)}g',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmtKcal(entry.kcal),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const Text('千卡', style: TextStyle(fontSize: 10, color: AppColors.muted)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
