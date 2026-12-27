import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/data/equipment_images.dart';
import 'package:fitmate/data/equipment_seed.dart';

/// 器材图片资产管线冒烟：所有非空 image 键都必须能从真实资产包解析出有效 JPEG。
/// 这条链路（pubspec 声明 → AssetManifest → rootBundle）与 Image.asset 完全一致；
/// 任何一项失败都意味着图片在 APK/Web 里加载不出来。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('器材库图片资产键全部可解析且为合法 JPEG 字节', () async {
    var checked = 0;
    for (final s in kEquipmentSeed) {
      if (s.image.isEmpty) continue;
      final data = await rootBundle.load(s.image);
      expect(data.lengthInBytes, greaterThan(1000), reason: '${s.image} 文件过小');
      final b = data.buffer.asUint8List();
      final isJpg = b[0] == 0xFF && b[1] == 0xD8;
      expect(isJpg, isTrue, reason: '${s.image} 不是 JPEG');
      expect(s.image.endsWith('.jpg'), isTrue, reason: '${s.image} 扩展名不正确');
      checked++;
    }
    expect(checked, 42, reason: '带统一插画的器材数量');
  });

  test('所有器材条目都有分类与教程文案', () {
    for (final s in kEquipmentSeed) {
      expect(s.name.isNotEmpty, isTrue);
      expect(s.category.isNotEmpty, isTrue, reason: '${s.name} 缺分类');
      expect(s.usage.isNotEmpty, isTrue, reason: '${s.name} 缺使用教程');
      expect(s.emoji.isNotEmpty, isTrue, reason: '${s.name} 缺 emoji 兜底');
    }
  });

  test('别名列表格式合法（无空项）', () {
    for (final s in kEquipmentSeed) {
      for (final a in s.aliases.split(',')) {
        expect(a.trim().isNotEmpty, isTrue, reason: '${s.name} 别名含空项');
      }
    }
  });

  test('带图器材都有版权署名（credits 与 seed 一致）', () {
    for (final s in kEquipmentSeed) {
      if (s.image.isEmpty) continue;
      final slug = s.image.split('/').last.replaceAll(RegExp(r'\.(jpg|png|webp)$'), '');
      expect(
        kEquipmentImageCredits.containsKey(slug),
        isTrue,
        reason: '$slug 缺少版权署名条目',
      );
    }
    // credits 里不应存在 seed 用不到的多余条目
    final usedSlugs = {
      for (final s in kEquipmentSeed)
        if (s.image.isNotEmpty)
          s.image.split('/').last.replaceAll(RegExp(r'\.(jpg|png|webp)$'), ''),
    };
    for (final slug in kEquipmentImageCredits.keys) {
      expect(usedSlugs.contains(slug), isTrue, reason: '$slug 是多余的署名条目');
    }
  });

  test('别名不含过短的高误报词（M-04）', () {
    final banned = {'片', 'erg', '球', '带'};
    for (final s in kEquipmentSeed) {
      for (final a in s.aliases.split(',')) {
        expect(banned.contains(a.trim().toLowerCase()), isFalse,
            reason: '${s.name} 的别名「${a.trim()}」误报风险高');
      }
    }
  });
}
