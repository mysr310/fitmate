import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/data/db/database.dart';
import 'package:fitmate/services/equipment_matcher.dart';

EquipmentItem _item(int id, String name, String aliases) => EquipmentItem(
      id: id,
      name: name,
      category: '自由重量',
      emoji: '',
      image: '',
      usage: '',
      mistakes: '',
      aliases: aliases,
    );

void main() {
  final items = [
    _item(1, '杠铃', '奥杆,杠铃杆,barbell'),
    _item(2, '哑铃', 'dumbbell,手铃'),
    _item(3, '龙门架', '绳索,拉索,cable machine'),
    _item(4, '高位下拉机', 'lat pulldown,下拉机,高位下拉'),
    _item(5, '壶铃', 'kettlebell'),
    _item(6, '腿举机', 'leg press,倒蹬机'),
  ];

  test('动作名包含器材名 → 命中', () {
    final r = matchEquipmentInText('杠铃卧推', items);
    expect(r.map((e) => e.name), ['杠铃']);
  });

  test('动作名包含别名 → 命中', () {
    final r = matchEquipmentInText('绳索夹胸', items);
    expect(r.map((e) => e.name), ['龙门架']);
  });

  test('英文别名不区分大小写', () {
    final r = matchEquipmentInText('Kettlebell Swing', items);
    expect(r.map((e) => e.name), ['壶铃']);
  });

  test('多个匹配 → 更长（更具体）的排前面', () {
    final r = matchEquipmentInText('龙门架高位下拉', items);
    expect(r.map((e) => e.name), ['高位下拉机', '龙门架']);
  });

  test('无匹配 → 空表（自重动作不误报）', () {
    expect(matchEquipmentInText('俯卧撑', items), isEmpty);
    expect(matchEquipmentInText('平板支撑', items), isEmpty);
    expect(matchEquipmentInText('', items), isEmpty);
  });

  test('别名中的空格与大小写容错', () {
    final r = matchEquipmentInText('Cable Machine Fly', items);
    expect(r.map((e) => e.name), ['龙门架']);
  });
}
