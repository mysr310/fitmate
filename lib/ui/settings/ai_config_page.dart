import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_client.dart';
import '../../ai/ai_service.dart';
import '../../core/theme.dart';
import '../../data/db/database.dart';
import '../../providers.dart';
import 'ai_profile_edit_page.dart';

/// AI 配置页：接口档案 + 模型槽位
class AiConfigPage extends ConsumerWidget {
  const AiConfigPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configsAsync = ref.watch(aiConfigsProvider);
    final slots = ref.watch(aiSlotServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('AI 配置')),
      body: configsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (configs) => ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const _Header('接口档案（任选一家或多家）'),
            if (configs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Text('还没有接口，点下方「添加接口」，选个预设粘贴 API Key 即可',
                    style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            for (final c in configs)
              Card(
                child: ListTile(
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(c.baseUrl, style: const TextStyle(fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AiProfileEditPage(existing: c),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('删除接口'),
                              content: Text('删除「${c.name}」？使用它的模型槽位将失效。'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('取消')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('删除')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            try {
                              final db = ref.read(databaseProvider);
                              await db.transaction(() async {
                                await db.deleteAiConfig(c.id);
                                // B7：清理引用该接口的模型槽位，避免下拉框 value 悬空断言
                                await clearSlotReferencesFor(db, c.id);
                              });
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('删除失败：$e')));
                              }
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AiProfileEditPage()),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('添加接口'),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const _Header('模型槽位'),
            _SlotCard(
              slotKey: AiSlotService.slotVision,
              title: '拍照识别食物',
              desc: '需要一个支持图片输入的视觉模型',
              configs: configs,
              slots: slots,
              modelHint: const {
                'DeepSeek': 'deepseek-chat-vision（或官网当前视觉模型名）',
                '智谱 GLM': 'glm-4.6v / glm-4.5v',
                'OpenAI': 'gpt-4o / gpt-4o-mini',
                'OpenCode': 'deepseek-v4-flash-vision-exp 等视觉模型',
              },
            ),
            _SlotCard(
              slotKey: AiSlotService.slotPlan,
              title: '计划 / 食谱生成',
              desc: '普通文本模型即可；训练计划与每周食谱共用此模型',
              configs: configs,
              slots: slots,
              modelHint: const {
                'DeepSeek': 'deepseek-chat',
                '智谱 GLM': 'glm-4.6 / glm-4.5',
                'OpenAI': 'gpt-4o / gpt-4o-mini',
                'OpenCode': 'glm-5.3 / kimi-k3 / deepseek-v4-pro 等',
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;

  const _Header(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Text(text,
          style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark)),
    );
  }
}

class _SlotCard extends ConsumerStatefulWidget {
  final String slotKey;
  final String title;
  final String desc;
  final List<AiConfig> configs;
  final AiSlotService slots;
  final Map<String, String> modelHint;

  const _SlotCard({
    required this.slotKey,
    required this.title,
    required this.desc,
    required this.configs,
    required this.slots,
    required this.modelHint,
  });

  @override
  ConsumerState<_SlotCard> createState() => _SlotCardState();
}

class _SlotCardState extends ConsumerState<_SlotCard> {
  bool _testing = false;
  String? _testResult;
  bool _fetching = false;
  List<String> _models = const [];
  String? _fetchError;
  // L-19：请求序号，防止 A→B→A 快速切换时旧请求覆盖新结果/清掉新 loading
  int _fetchSeq = 0;
  int _testSeq = 0;
  late final TextEditingController _modelCtrl;
  late String _syncedModel;

  static const _effortOptions = <(String, String)>[
    ('', '不使用（默认）'),
    ('low', '低'),
    ('medium', '中'),
    ('high', '高'),
  ];

  int? get _profileId =>
      int.tryParse(widget.slots.settings['slot_${widget.slotKey}_profile_id'] ?? '');

  String get _storedModel => widget.slots.settings['slot_${widget.slotKey}_model'] ?? '';

  String get _storedEffort => widget.slots.settings['slot_${widget.slotKey}_effort'] ?? '';

  @override
  void initState() {
    super.initState();
    _syncedModel = _storedModel;
    _modelCtrl = TextEditingController(text: _syncedModel);
  }

  @override
  void didUpdateWidget(covariant _SlotCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldProfileId = int.tryParse(
        oldWidget.slots.settings['slot_${oldWidget.slotKey}_profile_id'] ?? '');
    if (oldProfileId != _profileId) {
      // L-03：删除/切换接口后清掉旧模型列表与连接测试结果，避免展示陈旧状态
      _fetchSeq++;
      _testSeq++;
      _models = const [];
      _fetchError = null;
      _testResult = null;
      _fetching = false;
      _testing = false;
    }
    final stored = _storedModel;
    if (stored == _syncedModel) return;
    if (_modelCtrl.text.trim() == stored) {
      _syncedModel = stored; // 自己刚保存成功，无需改动输入框
    } else if (_modelCtrl.text.trim() == _syncedModel) {
      _syncedModel = stored; // 用户未编辑时跟随设置（异步加载/其它页面修改）
      _modelCtrl.text = stored;
    }
  }

  @override
  void dispose() {
    _modelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ready = widget.slots.readyFor(widget.slotKey);
    final hints = widget.modelHint.entries
        .map((e) => '${e.key}：${e.value}')
        .join('\n');
    final isVision = widget.slotKey == AiSlotService.slotVision;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isVision ? const Color(0xFFFFEFE6) : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isVision
                        ? Icons.photo_camera_outlined
                        : Icons.auto_awesome_rounded,
                    size: 19,
                    color: isVision ? AppColors.accent : AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(widget.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15.5,
                          color: AppColors.ink)),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: ready
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    ready ? '已配置' : '未配置',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: ready ? scheme.onPrimaryContainer : scheme.outline),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(widget.desc,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              // B7：value 必须仍存在于 items，否则 Dropdown 断言崩溃
              value: widget.configs.any((c) => c.id == _profileId) ? _profileId : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '使用哪个接口', isDense: true),
              items: [
                for (final c in widget.configs)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) async {
                // L-01 残留修复：先取控制器再跨 await，ref 不跨 dispose 使用
                final ctrl = ref.read(settingsControllerProvider);
                await ctrl.setInt(
                  'slot_${widget.slotKey}_profile_id',
                  v ?? 0,
                );
                // M-02：换接口后旧模型名已失效 —— 同步清空已保存模型名与输入框，
                // 避免旧供应商模型名打到新接口（404）还被误判为"已配置"
                await ctrl.set('slot_${widget.slotKey}_model', '');
                if (!mounted) return; // L-01：跨异步后先检查
                setState(() {
                  _models = const [];
                  _fetchError = null;
                  _testResult = null;
                  _modelCtrl.clear();
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _effortOptions.any((o) => o.$1 == _storedEffort)
                  ? _storedEffort
                  : '',
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '思考强度（reasoning）',
                isDense: true,
                helperText: '深度思考更聪明但更慢；不支持该参数的模型会自动降级重试',
                helperMaxLines: 2,
              ),
              items: [
                for (final (v, label) in _effortOptions)
                  DropdownMenuItem(
                    value: v,
                    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) async {
                await ref
                    .read(settingsControllerProvider)
                    .set('slot_${widget.slotKey}_effort', v ?? '');
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelCtrl,
              decoration: InputDecoration(
                labelText: '模型名称',
                isDense: true,
                helperText: hints,
                helperMaxLines: 3,
              ),
              onSubmitted: (v) async {
                await ref
                    .read(settingsControllerProvider)
                    .set('slot_${widget.slotKey}_model', v.trim());
              },
            ),
            if (_models.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _models.contains(_modelCtrl.text.trim()) ? _modelCtrl.text.trim() : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '从已获取列表中选择',
                  isDense: true,
                ),
                items: [
                  for (final m in _models)
                    DropdownMenuItem(
                      value: m,
                      child: Text(m,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13)),
                    ),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  _modelCtrl.text = v;
                  await ref
                      .read(settingsControllerProvider)
                      .set('slot_${widget.slotKey}_model', v);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('已选择并保存模型：$v')));
                },
              ),
            ],
            const SizedBox(height: 14),
            // 窄屏适配：两个辅助按钮自动换行，保存按钮独占一行全宽，
            // 保证任何屏宽/字号下都不会被挤出屏幕。
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _fetching ? null : _fetchModels,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        fontFamilyFallback: ['AppCJK']),
                  ),
                  icon: _fetching
                      ? const SizedBox(
                          width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cloud_download_outlined, size: 18),
                  label: const Text('获取模型列表'),
                ),
                OutlinedButton.icon(
                  onPressed: _testing ? null : _test,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        fontFamilyFallback: ['AppCJK']),
                  ),
                  icon: _testing
                      ? const SizedBox(
                          width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.wifi_tethering_rounded, size: 18),
                  label: const Text('测试连接'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  // 用输入框里的内容保存，而不是设置里尚未更新的旧值
                  final model = _modelCtrl.text.trim();
                  await ref
                      .read(settingsControllerProvider)
                      .set('slot_${widget.slotKey}_model', model);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('已保存')));
                },
                child: const Text('保存模型'),
              ),
            ),
            if (_fetchError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('获取模型失败：$_fetchError',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error)),
              ),
            if (_models.isNotEmpty && _fetchError == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('已获取 ${_models.length} 个模型',
                    style: TextStyle(fontSize: 12, color: scheme.outline)),
              ),
            if (_testResult != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _testResult!,
                  style: TextStyle(
                      fontSize: 12,
                      color: _testResult!.startsWith('✓')
                          ? AppColors.primary
                          : Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 一键获取该槽位所配接口的模型列表（OpenAI 兼容 GET /models）
  Future<void> _fetchModels() async {
    final endpoint = widget.slots.endpointFor(widget.slotKey);
    if (endpoint == null) {
      setState(() => _fetchError = '请先选择接口');
      return;
    }
    if (endpoint.apiKey.trim().isEmpty) {
      setState(() => _fetchError = 'API Key 缺失，请先在接口档案里填写');
      return;
    }
    // M-02：请求前记录当前接口 id，回包时接口若已切换则丢弃（避免错配）
    final requestedProfileId = _profileId;
    final seq = ++_fetchSeq;
    setState(() {
      _fetching = true;
      _fetchError = null;
    });
    try {
      final models = await ref.read(aiClientProvider).fetchModels(endpoint);
      if (!mounted) return;
      if (seq != _fetchSeq || _profileId != requestedProfileId) return; // 请求期间已切换接口/有新请求
      setState(() {
        _models = models;
        if (models.isEmpty) _fetchError = '接口未返回任何模型';
      });
    } on AiException catch (e) {
      if (!mounted) return;
      if (seq != _fetchSeq || _profileId != requestedProfileId) return;
      setState(() => _fetchError = e.message);
    } catch (e) {
      if (!mounted) return;
      if (seq != _fetchSeq || _profileId != requestedProfileId) return;
      setState(() => _fetchError = '$e');
    } finally {
      // L-19：仅最后一次请求且接口未切换时清 loading
      if (mounted && seq == _fetchSeq) {
        setState(() => _fetching = false);
      }
    }
  }

  Future<void> _test() async {
    final endpoint = widget.slots.endpointFor(widget.slotKey);
    final model = _modelCtrl.text.trim();
    if (endpoint == null) {
      setState(() => _testResult = '✗ 请先选择接口');
      return;
    }
    if (model.isEmpty) {
      setState(() => _testResult = '✗ 请填写模型名称');
      return;
    }
    // M-02：请求前记录当前接口，回包时接口已切换则丢弃结果
    final requestedProfileId = _profileId;
    final seq = ++_testSeq;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final client = ref.read(aiClientProvider);
      final reply = await client.ping(endpoint, model);
      if (!mounted) return; // 请求期间页面可能已被关闭
      if (seq != _testSeq || _profileId != requestedProfileId) return;
      setState(() => _testResult = '✓ 连接成功，模型回复：${reply.length > 40 ? reply.substring(0, 40) : reply}');
    } on AiException catch (e) {
      if (!mounted) return;
      if (seq != _testSeq || _profileId != requestedProfileId) return;
      setState(() => _testResult = '✗ ${e.message}');
    } catch (e) {
      if (!mounted) return;
      if (seq != _testSeq || _profileId != requestedProfileId) return;
      setState(() => _testResult = '✗ $e');
    } finally {
      if (mounted && seq == _testSeq) {
        setState(() => _testing = false);
      }
    }
  }
}
