import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/db/database.dart';
import '../../data/equipment_images.dart';
import '../../data/equipment_seed.dart';
import '../../providers.dart';

/// 从资产路径取 slug（credits 的键）
String _slugOf(EquipmentItem e) {
  if (e.image.isEmpty) return '';
  return e.image.split('/').last.replaceAll(RegExp(r'\.[a-z0-9]+$'), '');
}

Color _categoryColor(String category) {
  return switch (category) {
    '自由重量' => AppColors.primary,
    '固定器械' => AppColors.blue,
    '有氧心肺' => AppColors.accent,
    '小件辅助' => AppColors.amber,
    _ => const Color(0xFF8B5CF6),
  };
}

/// 器材库页：搜索 + 分类筛选 + 统一风格插画网格
class EquipmentLibraryPage extends ConsumerStatefulWidget {
  const EquipmentLibraryPage({super.key});

  @override
  ConsumerState<EquipmentLibraryPage> createState() => _EquipmentLibraryPageState();
}

class _EquipmentLibraryPageState extends ConsumerState<EquipmentLibraryPage> {
  String _query = '';
  String _category = '';
  final _searchCtrl = TextEditingController();

  static const _categories = ['', '自由重量', '固定器械', '有氧心肺', '小件辅助', '徒手'];

  /// 按种子顺序展示（自由重量 → 固定器械 → 有氧心肺 → 小件辅助 → 徒手），
  /// 自定义器材排在最后。
  static final Map<String, int> _seedOrder = {
    for (var i = 0; i < kEquipmentSeed.length; i++) kEquipmentSeed[i].name: i,
  };

  @override
  void initState() {
    super.initState();
    // L-11：启动补种若曾静默失败，打开器材库时再幂等补一次（事务串行，安全）。
    // L-20：同步取出 db，microtask 内不再触碰 ref，避免极短销毁窗口的 unmounted 风险。
    final db = ref.read(databaseProvider);
    Future.microtask(() {
      db.ensureEquipmentSeeded().catchError((Object e) {
        debugPrint('ensureEquipmentSeeded retry failed: $e');
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allAsync = ref.watch(equipmentListProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('器材库')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: '搜索器材或别名（如：杠铃 / 龙门架 / 拉力带）',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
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
                }).toList()
                  ..sort((a, b) {
                    final oa = _seedOrder[a.name] ?? 9999;
                    final ob = _seedOrder[b.name] ?? 9999;
                    return oa != ob ? oa.compareTo(ob) : a.name.compareTo(b.name);
                  });
                if (filtered.isEmpty) {
                  return AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: '没有匹配的器材',
                    message: '换个关键词或切换分类试试',
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
                      child: Text(
                        '共 ${filtered.length} 件器材 · 点击查看使用教程',
                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: GridView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.84,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (context, i) => _EquipmentCard(item: filtered[i]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 网格卡片：统一深色影棚插画 + 名称 + 分类
class _EquipmentCard extends StatelessWidget {
  final EquipmentItem item;

  const _EquipmentCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(item.category);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: () => showEquipmentDetailSheet(context, item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 12,
              child: _EquipmentArt(item: item, cacheWidth: 400),
            ),
            Expanded(
              flex: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(11, 4, 11, 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            item.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 统一风格的器材画面：有插画用 JPG（深色影棚背景，contain 完整展示不裁切），
/// 无插画用同色系「深色影棚」图标卡兜底。
class _EquipmentArt extends StatelessWidget {
  final EquipmentItem item;
  final double emojiSize;
  final int? cacheWidth;

  const _EquipmentArt({
    required this.item,
    this.emojiSize = 46,
    this.cacheWidth,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = _StudioFallback(
      emoji: item.emoji,
      emojiSize: emojiSize,
    );
    if (item.image.isEmpty) return fallback;
    // 插画宽高比不一（3:4 竖图居多），contain 完整展示人物与器材；
    // 留边由与插画背景一致的近黑影棚渐变填充，视觉上无断层。
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppGradients.studio),
      child: SizedBox.expand(
        child: Image.asset(
          item.image,
          fit: BoxFit.contain,
          cacheWidth: cacheWidth,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}

class _StudioFallback extends StatelessWidget {
  final String emoji;
  final double emojiSize;

  const _StudioFallback({required this.emoji, required this.emojiSize});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: AppGradients.studio),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Container(
              width: emojiSize * 1.75,
              height: emojiSize * 1.75,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Center(
            child: Text(
              emoji,
              style: TextStyle(fontSize: emojiSize),
            ),
          ),
        ],
      ),
    );
  }
}

/// 器材详情弹层（器材库与训练计划页共用）
void showEquipmentDetailSheet(BuildContext context, EquipmentItem e) {
  final scheme = Theme.of(context).colorScheme;
  final slug = _slugOf(e);
  final credit = slug.isEmpty ? null : kEquipmentImageCredits[slug];
  final categoryColor = _categoryColor(e.category);

  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (ctx, scrollCtrl) {
          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _EquipmentArt(item: e, emojiSize: 72, cacheWidth: 900),
                      if (e.image.isNotEmpty)
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0x55000000)],
                              stops: [0.62, 1.0],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      e.name,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Pill(
                      label: e.category,
                      backgroundColor:
                          Color.alphaBlend(categoryColor.withValues(alpha: 0.12), Colors.white),
                      foregroundColor: categoryColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.menu_book_rounded, size: 18, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          '使用教程',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      e.usage.isEmpty ? '暂无教程' : e.usage,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.65,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              if (e.mistakes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF4F2),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFFDCD6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
                          const SizedBox(width: 6),
                          Text(
                            '常见错误',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.error,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        e.mistakes,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.65,
                          color: Color(0xFF6B2B28),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (credit != null) ...[
                const SizedBox(height: 14),
                Text(
                  credit,
                  style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant, height: 1.4),
                ),
              ],
            ],
          );
        },
      );
    },
  );
}
