import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/database.dart';
import '../../data/equipment_images.dart';
import '../../providers.dart';

/// 从资产路径取 slug（credits 的键）
String _slugOf(EquipmentItem e) {
  if (e.image.isEmpty) return '';
  return e.image.split('/').last.replaceAll(RegExp(r'\.(jpg|png)$'), '');
}

/// 器材库页：搜索 + 分类筛选 + 详情
class EquipmentLibraryPage extends ConsumerStatefulWidget {
  const EquipmentLibraryPage({super.key});

  @override
  ConsumerState<EquipmentLibraryPage> createState() => _EquipmentLibraryPageState();
}

class _EquipmentLibraryPageState extends ConsumerState<EquipmentLibraryPage> {
  String _query = '';
  String _category = '';

  static const _categories = ['', '自由重量', '固定器械', '有氧心肺', '小件辅助', '徒手'];

  @override
  Widget build(BuildContext context) {
    final allAsync = ref.watch(equipmentListProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('器材库')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              decoration: const InputDecoration(
                hintText: '搜索器材或别名（如：杠铃 / 龙门架 / 拉力带）',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final c in _categories)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(c.isEmpty ? '全部' : c),
                      selected: _category == c,
                      onSelected: (_) => setState(() => _category = c),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: allAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载失败：$e')),
              data: (items) {
                final q = _query.toLowerCase(); // L-06：英文别名大小写不敏感
                final filtered = items.where((e) {
                  if (_category.isNotEmpty && e.category != _category) return false;
                  if (q.isEmpty) return true;
                  return e.name.toLowerCase().contains(q) ||
                      e.aliases.toLowerCase().contains(q);
                }).toList();
                if (filtered.isEmpty) {
                  return Center(
                    child: Text('没有匹配的器材', style: TextStyle(color: scheme.outline)),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) {
                    final e = filtered[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: _EquipmentThumb(item: e),
                        title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(e.category, style: const TextStyle(fontSize: 12)),
                        trailing: const Icon(Icons.chevron_right, size: 20),
                        onTap: () => showEquipmentDetailSheet(context, e),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 器材缩略图：优先资产图片，缺失/加载失败时用 emoji 兜底
class _EquipmentThumb extends StatelessWidget {
  final EquipmentItem item;

  const _EquipmentThumb({required this.item});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = 52.0;
    if (item.image.isEmpty) {
      return _emojiBox(scheme, size);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.asset(
        item.image,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // L-06：限制解码尺寸，避免 39 张 960px 图全尺寸解码占内存
        cacheWidth: (size * 3).round(),
        cacheHeight: (size * 3).round(),
        errorBuilder: (_, __, ___) => _emojiBox(scheme, size),
      ),
    );
  }

  Widget _emojiBox(ColorScheme scheme, double size) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(item.emoji, style: TextStyle(fontSize: size * 0.5)),
    );
  }
}

/// 器材详情弹层（器材库与训练计划页共用）
void showEquipmentDetailSheet(BuildContext context, EquipmentItem e) {
  final scheme = Theme.of(context).colorScheme;
  final slug = _slugOf(e);
  final credit = slug.isEmpty ? null : kEquipmentImageCredits[slug];

  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.4,
        builder: (ctx, scrollCtrl) {
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              if (e.image.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    e.image,
                    height: 220,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheWidth: 900, // L-06：详情图按显示宽度解码
                    errorBuilder: (_, __, ___) => Container(
                      height: 120,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(e.emoji, style: const TextStyle(fontSize: 56)),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(e.name,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                  Chip(
                    label: Text(e.category,
                        style: TextStyle(fontSize: 11, color: scheme.onSecondaryContainer)),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: scheme.secondaryContainer,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('使用教程',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(e.usage.isEmpty ? '暂无教程' : e.usage,
                  style: const TextStyle(fontSize: 14, height: 1.6)),
              const SizedBox(height: 14),
              if (e.mistakes.isNotEmpty) ...[
                Text('常见错误',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: scheme.error)),
                const SizedBox(height: 6),
                Text(e.mistakes,
                    style: TextStyle(fontSize: 14, height: 1.6, color: scheme.error)),
                const SizedBox(height: 14),
              ],
              if (credit != null)
                Text(credit,
                    style: TextStyle(fontSize: 11, color: scheme.outline)),
            ],
          );
        },
      );
    },
  );
}
