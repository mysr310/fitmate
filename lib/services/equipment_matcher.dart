import '../data/db/database.dart';

/// 在动作名称文本里匹配器材库条目（名称 + 别名，均做不区分大小写包含匹配）。
/// 返回按名称长度降序的结果（更具体的器材排前面），无匹配返回空表。
List<EquipmentItem> matchEquipmentInText(String text, List<EquipmentItem> items) {
  final t = text.toLowerCase();
  final out = <EquipmentItem>[];
  for (final e in items) {
    final keys = <String>[e.name, ...e.aliases.split(',')];
    var hit = false;
    for (final k in keys) {
      final key = k.trim().toLowerCase();
      if (key.isEmpty) continue;
      if (t.contains(key)) {
        hit = true;
        break;
      }
    }
    if (hit) out.add(e);
  }
  out.sort((a, b) => b.name.length.compareTo(a.name.length));
  return out;
}
