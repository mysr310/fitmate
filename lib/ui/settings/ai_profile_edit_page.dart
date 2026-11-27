import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_client.dart';
import '../../data/db/database.dart';
import '../../providers.dart';

/// OpenCode（Zen Go）接口地址：OpenAI 兼容网关
const String kOpenCodeBaseUrl = 'https://opencode.ai/zen/go/v1';

/// OpenCode 网关要求 chat 请求携带会话头（/models 不需要）；
/// 保存档案时自动生成一个稳定 UUID。
const String kOpenCodeSessionHeader = 'x-opencode-session';

/// 生成标准格式 UUID（8-4-4-4-12，M-09：首段曾是 12 位）
String _uuidHex([int len = 12]) {
  const chars = '0123456789abcdef';
  final rnd = math.Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < len; i++) {
    sb.write(chars[rnd.nextInt(chars.length)]);
  }
  return sb.toString();
}

String generateOpenCodeSessionId() =>
    '${_uuidHex(8)}-${_uuidHex(4)}-${_uuidHex(4)}-${_uuidHex(4)}-${_uuidHex(12)}';

/// 保存前确保 OpenCode 档案带 x-opencode-session 头（已有则不动）。
/// M-09：host 与已有 header 名统一按小写比较，不区分大小写。
/// 非 OpenCode 域名时移除遗留的会话头（换供应商后不再发送）。
String withOpenCodeHeaders(String baseUrl, String extraHeaders) {
  final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? baseUrl.toLowerCase();
  final parsed = AiEndpoint.parseExtraHeaders(extraHeaders);
  final sessionKey = parsed.keys
      .where((k) => k.trim().toLowerCase() == kOpenCodeSessionHeader)
      .toList();
  if (!host.contains('opencode.ai')) {
    if (sessionKey.isEmpty) return extraHeaders;
    final stripped = {...parsed};
    for (final k in sessionKey) {
      stripped.remove(k);
    }
    return jsonEncode(stripped);
  }
  if (sessionKey.isNotEmpty) return extraHeaders;
  final merged = {...parsed, kOpenCodeSessionHeader: generateOpenCodeSessionId()};
  return jsonEncode(merged);
}

/// 接口档案编辑（新增/修改）
class AiProfileEditPage extends ConsumerStatefulWidget {
  final AiConfig? existing;

  const AiProfileEditPage({this.existing, super.key});

  @override
  ConsumerState<AiProfileEditPage> createState() => _AiProfileEditPageState();
}

class _AiProfileEditPageState extends ConsumerState<AiProfileEditPage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _baseUrl =
      TextEditingController(text: widget.existing?.baseUrl ?? '');
  late final TextEditingController _apiKey =
      TextEditingController(text: widget.existing?.apiKey ?? '');
  String _extraHeaders = ''; // 编辑已有档案时保留其额外头

  @override
  void initState() {
    super.initState();
    _extraHeaders = widget.existing?.extraHeaders ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  void _applyPreset(String name, String baseUrl) {
    setState(() {
      _name.text = name;
      _baseUrl.text = baseUrl;
    });
  }

  /// 保存前确保 OpenCode 档案带 x-opencode-session 头（已有则不动）
  String _withOpenCodeHeaders(String baseUrl, String extraHeaders) =>
      withOpenCodeHeaders(baseUrl, extraHeaders);

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return; // R3-低11
    final name = _name.text.trim();
    final baseUrl = _baseUrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final apiKey = _apiKey.text.trim();
    if (name.isEmpty || baseUrl.isEmpty || apiKey.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('名称、接口地址、API Key 都不能为空')));
      return;
    }
      final extraHeaders = _withOpenCodeHeaders(baseUrl, _extraHeaders);
      _saving = true;
      if (mounted) setState(() {});
      try {
        final db = ref.read(databaseProvider);
        if (widget.existing == null) {
          await db.addAiConfig(AiConfigsCompanion.insert(
            name: name,
            baseUrl: baseUrl,
            apiKey: apiKey,
            extraHeaders: Value(extraHeaders),
            createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          ));
        } else {
          final old = widget.existing!;
          await db.updateAiConfig(old.copyWith(
            name: name,
            baseUrl: baseUrl,
            apiKey: apiKey,
            extraHeaders: extraHeaders,
          ));
          // M-02 残留修复：编辑档案改了 baseUrl 也必须失效旧模型名，
          // 否则旧供应商模型名会打到新接口（404）还被判为"已配置"
          if (old.baseUrl != baseUrl) {
            final slots = ref.read(aiSlotServiceProvider);
            for (final slot in const [AiSlotService.slotVision, AiSlotService.slotPlan]) {
              final raw = slots.settings['slot_${slot}_profile_id'];
              if (int.tryParse(raw ?? '') == old.id) {
                await db.setSetting('slot_${slot}_model', '');
              }
            }
          }
        }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      _saving = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? '添加接口' : '编辑接口'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('快速预设（点选自动填地址）',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _presetChip('DeepSeek', 'https://api.deepseek.com'),
              _presetChip('智谱 GLM', 'https://open.bigmodel.cn/api/paas/v4'),
              _presetChip('OpenAI', 'https://api.openai.com/v1'),
              _presetChip(
                'OpenCode',
                kOpenCodeBaseUrl,
                note: '自动带会话请求头',
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '名称（如：DeepSeek）'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _baseUrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '接口地址（baseUrl，不带 /chat/completions）',
              helperText: '示例：https://api.deepseek.com',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apiKey,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'API Key',
              helperText: '只存在你手机里，不会上传，也不会随备份泄露（备份文件不含 Key）',
            ),
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
          const SizedBox(height: 12),
          Text(
            '提示：DeepSeek 的 Key 在 platform.deepseek.com 获取；'
            '智谱在 bigmodel.cn → API 密钥；OpenCode 在 opencode.ai/auth 获取。'
            '选 OpenCode 预设会自动补上所需的会话请求头。'
            '任何「OpenAI 兼容」的中转服务只要填对应 baseUrl 和 Key 也能用。',
            style: TextStyle(
                fontSize: 12, color: Theme.of(context).colorScheme.outline, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _presetChip(String label, String baseUrl, {String? note}) {
    return ActionChip(
      label: Text(note == null ? label : '$label（$note）'),
      onPressed: () => _applyPreset(label, baseUrl),
    );
  }
}
