import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/utils.dart';
import 'data/db/database.dart';
import 'services/web_font_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    await loadWebCjkFont();
    // R3 M-08：冒烟测试后门收紧 —— 仅调试构建生效、参数值必须为 '1'，
    // 且只在「数据库为空」时建演示档案；绝不覆盖真实用户数据
    if (kDebugMode && Uri.base.queryParameters['autofill'] == '1') {
      try {
        await _bootstrapDemoProfile();
      } catch (e) {
        setDebugTitle('建档失败: $e');
      }
    }
  }
  runApp(const ProviderScope(child: FitMateApp()));
}

Future<void> _bootstrapDemoProfile() async {
  final db = AppDatabase();
  try {
    // 仅空库时建档；已有真实档案时什么都不做
    final existing = await db.getProfile();
    if (existing != null) return;
    await db.saveProfile(ProfilesCompanion.insert(
      name: const Value('测试用户'),
      sex: 'male',
      age: 25,
      heightCm: 172,
      weightKg: 65,
      activityLevel: ActivityLevel.light.name,
      goal: GoalType.cut.name,
      targetWeightKg: const Value(60),
      onboardingDone: const Value(true),
      createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    ));
    await db.upsertWeight(todayString(), 65);
  } finally {
    await db.close();
  }
}
