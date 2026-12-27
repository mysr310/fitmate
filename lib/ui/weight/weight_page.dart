import 'package:drift/drift.dart' show Value;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../core/validators.dart';
import '../../data/db/database.dart';
import '../../providers.dart';

/// 体重页：记录 + 趋势图 + 目标
class WeightPage extends ConsumerWidget {
  const WeightPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(uiRefreshProvider); // R4-N3：跨午夜恢复时强制重建
    final logsAsync = ref.watch(weightLogsProvider);
    final profile = ref.watch(profileProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('体重'),
        actions: [
          IconButton(
            tooltip: '设置目标体重',
            icon: const Icon(Icons.flag_outlined),
            onPressed: profile == null ? null : () => _editTarget(context, ref, profile),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: logsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (logsRaw) {
          final logs = logsRaw.reversed.toList(); // 旧 → 新
          if (logs.isEmpty) {
            return AppEmptyState(
              icon: Icons.monitor_weight_rounded,
              title: '还没有体重记录',
              message: '每周至少称一次体重，AI 生成计划与食谱时会参考你的体重变化',
              actionLabel: '记录今天体重',
              actionIcon: Icons.add_rounded,
              onAction: () => _record(context, ref, null),
            );
          }
          final current = logs.last;
          final first = logs.first;
          final diff = current.weightKg - first.weightKg;
          final target = profile?.targetWeightKg;
          final recent = logs.reversed.take(14).toList();

          return ListView(
            padding: const EdgeInsets.only(bottom: 32, top: 4),
            children: [
              // 当前体重主卡
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: _WeightHero(
                  current: current.weightKg,
                  first: first.weightKg,
                  target: target,
                  diff: diff,
                  progress: target == null
                      ? null
                      : _targetProgress(first.weightKg, current.weightKg, target)
                          .clamp(0.0, 1.0),
                ),
              ),
              // 趋势图
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const IconBadge(
                            icon: Icons.show_chart_rounded,
                            color: AppColors.blue,
                            size: 34,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              '体重趋势',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          Text(
                            '最近 ${logs.length > 90 ? 90 : logs.length} 条',
                            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 200,
                        child: _TrendChart(logs: logs),
                      ),
                    ],
                  ),
                ),
              ),
              // 记录按钮
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: FilledButton.icon(
                  onPressed: () => _record(context, ref, current.weightKg),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(current.date == todayString() ? '更新今天的体重' : '记录今天的体重'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              ),
              // 近期记录
              const SectionHeader(
                title: '近期记录',
                padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
              ),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < recent.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 58, endIndent: 14),
                      _WeightRow(
                        log: recent[i],
                        // R3-中7：用 Drift 生成 API 删除（customStatement 不刷新流，
                        // 会导致列表/趋势图/预算仍用已删除体重）
                        onDelete: () => _deleteLog(context, ref, recent[i].id),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _deleteLog(BuildContext context, WidgetRef ref, int id) async {
    try {
      final d = ref.read(databaseProvider);
      await (d.delete(d.weightLogs)..where((w) => w.id.equals(id))).go();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  double _targetProgress(double start, double current, double target) {
    final total = target - start;
    if (total.abs() < 0.01) return 1;
    return (current - start) / total;
  }

  Future<void> _record(BuildContext context, WidgetRef ref, double? current) =>
      showWeightRecordDialog(context, ref, current);

  Future<void> _editTarget(BuildContext context, WidgetRef ref, Profile profile) async {
    final ctrl = TextEditingController(
        text: profile.targetWeightKg == null ? '' : fmtWeight(profile.targetWeightKg!));
    String? error; // R3 M-07：非法输入保留对话框并显示错误
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('目标体重'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: '目标体重（kg，留空则取消目标）',
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                // R3 M-07：留空=取消目标；非法值保留对话框提示，不静默清空
                final text = ctrl.text.trim();
                if (text.isEmpty) {
                  Navigator.pop(ctx, true);
                  return;
                }
                final v = parseFinite(text);
                final err = validateRange(v, 20, 300, '目标体重');
                if (err != null) {
                  setD(() => error = err);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    final text = ctrl.text.trim();
    final v = text.isEmpty ? null : parseFinite(text);
    ctrl.dispose();
    if (ok == true && context.mounted) {
      try {
        await ref.read(databaseProvider).saveProfile(ProfilesCompanion(
              targetWeightKg: Value(v),
            ));
      } catch (e) {
        // R4 N-09：写库失败给用户明确提示
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('保存失败：$e')));
        }
      }
    }
  }
}

class _WeightHero extends StatelessWidget {
  final double current;
  final double first;
  final double? target;
  final double diff;
  final double? progress;

  const _WeightHero({
    required this.current,
    required this.first,
    required this.target,
    required this.diff,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    return GradientCard(
      gradient: AppGradients.primaryDeep,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            right: -50,
            top: -60,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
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
                  runSpacing: 6,
                  children: [
                    const Text(
                      '当前体重',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    ),
                    Pill(
                      label: target == null
                          ? '未设置目标'
                          : '目标 ${fmtWeight(target!)} kg',
                      icon: Icons.flag_rounded,
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      foregroundColor: Colors.white,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 8,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          fmtWeight(current),
                          style: const TextStyle(
                            fontSize: 42,
                            height: 1.0,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -1.0,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'kg',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Pill(
                    label:
                        '${diff >= 0 ? '+' : ''}${fmtWeight(diff)} kg 较起始',
                    icon: diff < 0
                        ? Icons.trending_down_rounded
                        : (diff > 0 ? Icons.trending_up_rounded : Icons.trending_flat_rounded),
                    backgroundColor: Colors.white.withValues(alpha: 0.16),
                    foregroundColor: Colors.white,
                  ),
                ],
              ),
              if (target != null && progress != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    color: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '目标进度 ${(progress! * 100).round()}% · 距目标 ${fmtWeight((target! - current).abs())} kg',
                  style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _HeroStat(label: '起始', value: '${fmtWeight(first)}kg'),
                    _HeroStat(
                      label: '目标',
                      value: target == null ? '未设置' : '${fmtWeight(target!)}kg',
                    ),
                    _HeroStat(
                      label: '累计变化',
                      value: '${diff >= 0 ? '+' : ''}${fmtWeight(diff)}kg',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String label;
  final String value;

  const _HeroStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Colors.white.withValues(alpha: 0.68),
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeightRow extends StatelessWidget {
  final WeightLog log;
  final VoidCallback onDelete;

  const _WeightRow({required this.log, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          const IconBadge(
            icon: Icons.monitor_weight_outlined,
            color: AppColors.blue,
            size: 34,
            iconSize: 17,
            radius: 11,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${log.date} ${weekdayName(weekdayOf(log.date))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${fmtWeight(log.weightKg)}kg',
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          IconButton(
            tooltip: '删除记录',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.muted),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// 记录体重对话框（今日页与体重页共用）
Future<void> showWeightRecordDialog(BuildContext context, WidgetRef ref, double? current) async {
  final ctrl = TextEditingController(text: current == null ? '' : fmtWeight(current));
  String? error; // R3 M-07：非法输入不再静默关闭
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('记录体重'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          decoration: InputDecoration(
            labelText: '体重（kg，20-300）',
            errorText: error,
            prefixIcon: const Icon(Icons.monitor_weight_outlined),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final v = parseFinite(ctrl.text);
              final err = validateRange(v, 20, 300, '体重');
              if (err != null) {
                setD(() => error = err);
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  final v = parseFinite(ctrl.text.trim());
  ctrl.dispose();
  if (ok == true && v != null && context.mounted) {
    try {
      await ref.read(databaseProvider).upsertWeight(todayString(), v);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已记录：${fmtWeight(v)}kg')));
      }
    } catch (e) {
      // R4 N-09：写库失败给用户明确提示
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    }
  }
}

class _TrendChart extends StatelessWidget {
  final List<WeightLog> logs;

  const _TrendChart({required this.logs});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 最多展示最近 90 条
    final shown = logs.length > 90 ? logs.sublist(logs.length - 90) : logs;
    final values = shown.map((l) => l.weightKg).toList();
    final minY = values.reduce((a, b) => a < b ? a : b);
    final maxY = values.reduce((a, b) => a > b ? a : b);
    final pad = ((maxY - minY) * 0.15).clamp(0.3, 5.0);
    final yInterval = _yInterval(maxY - minY);

    return LineChart(
      LineChartData(
        minY: minY - pad,
        maxY: maxY + pad,
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (v) =>
              FlLine(color: scheme.outlineVariant.withValues(alpha: 0.55), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, meta) => Text(
                v.toStringAsFixed(yInterval < 1 ? 1 : 0),
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: shown.length > 2,
              reservedSize: 22,
              interval: (shown.length / 4).ceilToDouble().clamp(1, 45),
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= shown.length) return const SizedBox.shrink();
                // 首尾与分段显示日期
                final d = shown[i].date;
                final md = d.substring(5);
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(md, style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant)),
                );
              },
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.ink,
            getTooltipItems: (spots) => spots
                .map((s) => LineTooltipItem(
                      '${shown[s.x.toInt()].date}\n${fmtWeight(s.y)}kg',
                      const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600),
                    ))
                .toList(),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < shown.length; i++) FlSpot(i.toDouble(), shown[i].weightKg),
            ],
            isCurved: true,
            curveSmoothness: 0.25,
            preventCurveOverShooting: true,
            barWidth: 3,
            color: AppColors.primary,
            dotData: FlDotData(
              show: shown.length <= 40,
              getDotPainter: (spot, _, __, ___) => FlDotCirclePainter(
                radius: 3.2,
                color: AppColors.primary,
                strokeColor: Colors.white,
                strokeWidth: 1.5,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.primary.withValues(alpha: 0.22),
                  AppColors.primary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  double _yInterval(double range) {
    if (range <= 2) return 0.5;
    if (range <= 6) return 1;
    return (range / 5).ceilToDouble();
  }
}
