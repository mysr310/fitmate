import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/ai/parsers.dart';

void main() {
  test('解析标准周食谱 JSON（7 天、三餐+训练日加餐）', () {
    final raw = jsonEncode({
      'title': '减脂一周食谱',
      'target_kcal': 1900,
      'days': [
        {
          'weekday': 1,
          'meals': [
            {
              'type': 'breakfast',
              'time': '07:30',
              'items': [
                {'name': '燕麦片', 'grams': 50, 'kcal': 190},
                {'name': '牛奶', 'grams': 250, 'kcal': 135},
              ],
              'kcal': 325,
              'note': '快煮即可',
            },
            {
              'type': 'snack',
              'time': '10:00',
              'items': [
                {'name': '苹果', 'grams': 200, 'kcal': 90},
              ],
              'kcal': 90,
            },
          ],
          'kcal': 1900,
        },
        for (var i = 2; i <= 7; i++)
          {
            'weekday': i,
            'meals': [
              {
                'type': i.isEven ? 'lunch' : 'dinner',
                'time': '12:00',
                'items': [
                  {'name': '鸡胸肉', 'grams': 150, 'kcal': 240},
                ],
                'kcal': 240,
              }
            ],
            'kcal': 600,
          }
      ],
      'tips': '提前备餐',
    });

    final c = parseMealPlanAi(raw);
    expect(c.title, '减脂一周食谱');
    expect(c.targetKcal, 1900);
    expect(c.days, hasLength(7), reason: '缺失的星期应自动补空日');
    expect(c.days[0].meals, hasLength(2));
    expect(c.days[0].meals[0].type, 0, reason: 'breakfast → 0');
    expect(c.days[0].meals[1].type, 3, reason: 'snack → 加餐');
    expect(c.tips, '提前备餐');
  });

  test('容忍 markdown 围栏与前后缀文字', () {
    final raw = '好的，以下是食谱：\n```json\n{"days":[{"weekday":1,"meals":[]}]}\n```\n请查收';
    final c = parseMealPlanAi(raw);
    expect(c.days, hasLength(7));
  });

  test('items 为纯字符串时降级为名字', () {
    final raw = '{"days":[{"weekday":2,"meals":[{"type":"午餐","time":"中午12点","items":["米饭200g","鸡腿一个"],"kcal":800}]}]}';
    final c = parseMealPlanAi(raw);
    final meals = c.days[1].meals;
    expect(meals, hasLength(1));
    expect(meals[0].type, 1, reason: '午餐 → 1');
    expect(meals[0].time, '12:00', reason: '「中午12点」提取出 12:00');
    expect(meals[0].items.map((e) => e.name), ['米饭200g', '鸡腿一个']);
  });

  test('缺省时间按餐次给默认值；缺省餐 kcal 由 items 求和', () {
    final raw = jsonEncode({
      'days': [
        {
          'weekday': 3,
          'meals': [
            {
              'type': 'dinner',
              'items': [
                {'name': 'A', 'kcal': 100},
                {'name': 'B', 'kcal': 250},
              ]
            }
          ]
        }
      ]
    });
    final c = parseMealPlanAi(raw);
    final m = c.days[2].meals.single;
    expect(m.time, '18:30');
    expect(m.kcal, 350);
  });

  test('fromJsonString/toJson 往返一致', () {
    final raw = '{"title":"T","target_kcal":2000,"days":[{"weekday":1,"meals":[{"type":0,"time":"07:00","items":[{"name":"蛋","grams":60,"kcal":90}],"kcal":90}],"kcal":800}],"tips":"x"}';
    final a = MealPlanContentAi.fromJsonString(raw);
    final b = MealPlanContentAi.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>);
    expect(b.title, a.title);
    expect(b.targetKcal, a.targetKcal);
    expect(b.days.first.meals.single.items.single.name, '蛋');
    expect(b.tips, 'x');
  });

  test('L-05：无冒号时间写法（晚上7点 → 19:00）', () {
    final raw = '{"days":[{"weekday":4,"meals":[{"type":"晚餐","time":"晚上7点","items":[]}]}]}';
    final c = parseMealPlanAi(raw);
    expect(c.days[3].meals.single.time, '19:00');
  });

  test('L-05：下午茶映射为加餐而非午餐', () {
    final raw = '{"days":[{"weekday":5,"meals":[{"type":"下午茶","items":[]}]}]}';
    final c = parseMealPlanAi(raw);
    expect(c.days[4].meals.single.type, 3);
  });

  test('L-05：asDouble 优先取带单位的重量（1个(约50g) → 50）', () {
    final raw = '{"days":[{"weekday":6,"meals":[{"type":"午餐","items":[{"name":"鸡胸肉 1个(约50g)","kcal":80}]}]}]}';
    final c = parseMealPlanAi(raw);
    final item = c.days[5].meals.single.items.single;
    expect(item.name, '鸡胸肉 1个(约50g)');
    // name 里带单位数字时 grams 为空也能从 name 提取——这里直接验证 asDouble 行为
    expect(asDouble('1个(约50g)'), 50);
    expect(asDouble('牛奶 250ml'), 250);
  });
}
