import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../core/utils.dart';
import '../../providers.dart';
import 'plan_preview_page.dart';

/// AI 生成计划表单
class PlanGeneratePage extends ConsumerStatefulWidget {
  /// adjustMode：从「按新体重调整」横幅进入时预填上次参数
  final bool adjustMode;

  const PlanGeneratePage({this.adjustMode = false, super.key});

  @override
  ConsumerState<PlanGeneratePage> createState() => _PlanGeneratePageState();
}

class _PlanGeneratePageState extends ConsumerState<PlanGeneratePage> {
  String _level = '新手';
  int _days = 4;
  int _minutes = 60;
  final _equipmentCtrl = TextEditingController();
  final _prefCtrl = TextEditingController();
  bool _busy = false;
  double? _latestWeight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 预填上次参数（每周调整场景）与档案里的器材说明
      _prefillLastParams();
      final profile = ref.read(profileProvider).value;
      if (profile != null &&
          profile.equipmentNote.isNotEmpty &&
          _equipmentCtrl.text.isEmpty) {
        setState(() => _equipmentCtrl.text = profile.equipmentNote);
      }
      // 展示最近体重（本页不需要响应式刷新，取一次即可）
      ref.read(latestWeightLogProvider.future).then((w) {
        if (mounted && w != null) setState(() => _latestWeight = w.weightKg);
      }).catchError((_) {});
    });
  }

  Future<void> _prefillLastParams() async {
    if (!widget.adjustMode) return;
    try {
      final raw = await ref.read(databaseProvider).getSetting('last_plan_params');
      if (raw == null || raw.isEmpty) return;
      final j = jsonDecode(raw);
      if (j is! Map) return;
      if (!mounted) return;
      setState(() {
        final level = '${j['level'] ?? ''}';
        if (const ['新手', '有一定基础', '高级'].contains(level)) _level = level;
        _days = (asIntSafe(j['days']) ?? _days).clamp(2, 6);
        _minutes = (asIntSafe(j['minutes']) ?? _minutes).clamp(15, 180);
        final eq = '${j['equipment'] ?? ''}';
        if (eq.isNotEmpty) _equipmentCtrl.text = eq;
        final pref = '${j['preference'] ?? ''}';
        if (pref.isNotEmpty) _prefCtrl.text = pref;
      });
    } catch (_) {
      // 参数损坏时忽略，用默认值
    }
  }

  static int? asIntSafe(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.round();
    if (v is String) return int.tryParse(v);
    return null;
  }

  @override
  void dispose() {
    _equipmentCtrl.dispose();
    _prefCtrl.dispose();
    super.dispose();
  }

  /// 生成成功后记录参数，供下一周「按新体重调整」沿用
  Future<void> _rememberParams() async {
    try {
      await ref.read(settingsControllerProvider).set('last_plan_params',
          jsonEncode({
            'level': _level,
            'days': _days,
            'minutes': _minutes,
            'equipment': _equipmentCtrl.text.trim(),
            'preference': _prefCtrl.text.trim(),
          }));
    } catch (_) {}
  }

  Future<void> _generate() async {
    if (_busy) return; // R3-低11：防止双发 180 秒 AI 请求（双倍计费）
    setState(() => _busy = true);
    try {
      final plan = await ref.read(planAiServiceProvider).generate(PlanGenParams(
            daysPerWeek: _days,
            minutesPerSession: _minutes,
            levelLabel: _level,
            equipment: _equipmentCtrl.text.trim(),
            preference: _prefCtrl.text.trim(),
          ));
      await _rememberParams();
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => PlanPreviewPage(plan: plan)),
        );
      }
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.adjustMode ? '按最新体重调整计划' : 'AI 生成周计划')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.adjustMode
                ? '已沿用上次参数。AI 会以最近一次体重记录（${_latestWeight != null ? '${fmtWeight(_latestWeight!)}kg' : '最新体重'}）和本周状态为基础调整计划'
                : 'AI 会结合你的身体档案、近 7 天平均摄入热量和体重趋势来定制计划',
            style: TextStyle(fontSize: 13, color: scheme.outline, height: 1.5),
          ),
          if (widget.adjustMode && _latestWeight == null) ...[
            const SizedBox(height: 8),
            Text('尚未记录体重：建议先到「体重」页记录一次，调整会更有针对性',
                style: TextStyle(fontSize: 12, color: scheme.tertiary, height: 1.5)),
          ],
          const SizedBox(height: 20),
          const Text('训练水平', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '新手', label: Text('新手')),
                ButtonSegment(value: '有一定基础', label: Text('有基础')),
                ButtonSegment(value: '高级', label: Text('高级')),
              ],
              selected: {_level},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _level = s.first),
            ),
          ),
          const SizedBox(height: 20),
          const Text('每周训练天数', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [2, 3, 4, 5, 6].map((d) {
              final sel = _days == d;
              return ChoiceChip(
                label: Text('$d 天'),
                selected: sel,
                onSelected: (_) => setState(() => _days = d),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          const Text('每次训练时长', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [30, 45, 60, 90].map((m) {
              final sel = _minutes == m;
              return ChoiceChip(
                label: Text('$m 分钟'),
                selected: sel,
                onSelected: (_) => setState(() => _minutes = m),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _equipmentCtrl,
            decoration: const InputDecoration(
              labelText: '可用器材/场地',
              hintText: '如：只有哑铃和瑜伽垫 / 家附近有健身房',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _prefCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '其他要求（可选）',
              hintText: '如：想重点练腿；膝盖不好不能跑步；喜欢早上训练',
            ),
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: _busy ? null : _generate,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.auto_awesome),
            label: Text(_busy ? 'AI 正在制定计划…' : '生成计划'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
          ),
        ],
      ),
    );
  }
}
