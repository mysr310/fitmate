// One-off E2E check: meal-plan generation via the real OpenCode gateway,
// using the exact AiClient + Prompts + parser code path the app uses.
// Reads the key from the local ZCode provider config; never prints it.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'package:fitmate/ai/ai_client.dart';
import 'package:fitmate/ai/parsers.dart';
import 'package:fitmate/ai/prompts.dart';

Future<void> main(List<String> args) async {
  final model = args.isNotEmpty ? args[0] : 'glm-5.3-flash';
  final pc = jsonDecode(File(
          r'C:\Users\ASUS\.zcode\v2\provider_config.json')
      .readAsStringSync());
  final rules = pc['config']['providerConfigRules']['providerRules'] as List;
  var key = '';
  for (final r in rules) {
    if (r['providerId'] == 'opencode-go-chat') {
      key = r['config']['access']['apiKey'] as String;
    }
  }
  if (key.isEmpty) {
    stderr.writeln('NO_KEY');
    exit(1);
  }
  final ep = AiEndpoint(
    name: 'OpenCode',
    baseUrl: 'https://opencode.ai/zen/go/v1',
    apiKey: key,
    extraHeaders: {
      'x-opencode-session':
          'fitmate-verify-${DateTime.now().millisecondsSinceEpoch}',
    },
  );
  final client = AiClient(Dio());
  final sw = Stopwatch()..start();
  try {
    final raw = await client.chat(
      endpoint: ep,
      model: model,
      messages: [
        AiMessage.system(Prompts.mealPlanSystem),
        AiMessage.userText(Prompts.mealPlanUserContext(
          sex: '男',
          age: 28,
          heightCm: 175,
          weightKg: 70.2,
          targetWeightKg: 66,
          goalLabel: '减脂',
          kcalTarget: 1900,
          proteinTarget: 120,
          weightTrend: '基本稳定，当前 70.2kg',
          trainingSummary:
              '周一：胸+三头；周二：休息日；周三：背+二头；周四：休息日；周五：腿；周六：肩+核心；周日：休息日',
          preference: '',
        )),
      ],
      jsonMode: true,
      temperature: 0.6,
      timeoutSeconds: 300,
      reasoningEffort: 'high',
    );
    sw.stop();
    stdout.writeln('RAW_LEN=${raw.length} elapsed=${sw.elapsed.inSeconds}s');
    final content = parseMealPlanAi(raw);
    stdout.writeln(
        'PARSE_OK title=${content.title} days=${content.days.length} target=${content.targetKcal}');
    final d1 = content.days.first;
    stdout.writeln(
        'day1 meals=${d1.meals.length} kcal=${d1.kcal} firstTime=${d1.meals.isEmpty ? '-' : d1.meals.first.time}');
    stdout.writeln('tips=${content.tips}');
  } catch (e) {
    sw.stop();
    stdout.writeln('FAIL elapsed=${sw.elapsed.inSeconds}s: $e');
    exit(1);
  }
}
