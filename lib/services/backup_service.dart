import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/db/database.dart';

/// 备份/恢复服务：.fitbak = zip(data.json + 照片)
/// 安全承诺：备份中的 AI 接口不包含 API Key（导出时置空，恢复后需重新粘贴 Key）
class BackupService {
  BackupService(this.db, {Directory? baseDir}) : _baseDirOverride = baseDir;

  final AppDatabase db;

  static const int version = 2;
  /// 兼容读取的备份版本（v1 = 1.0.0 时代的备份，无食谱/器材表）
  static const List<int> supportedVersions = [1, 2];
  static const String manualPrefix = '健身备份_';
  static const String autoPrefix = '自动备份_';
  static const String ext = '.fitbak';
  static const int keepAutoCount = 7;

  Directory _docs = Directory.systemTemp;
  final Directory? _baseDirOverride;

  /// R3-高6：服务级互斥——备份与恢复（含照片 GC）串行执行。
  /// Future 链实现跨入口互斥；错误不会阻塞后续操作。
  Future<dynamic> _opLock = Future.value();

  Future<T> _withLock<T>(Future<T> Function() action) {
    final task = _opLock.then((_) => action());
    _opLock = task.then((_) {}, onError: (_) {});
    return task;
  }

  /// R3-中8：每天首次启动自动做一份本地滚动备份（文档承诺的兜底）。
  /// 整个方法包在 try/catch 里，失败静默（明天再试）。
  Future<void> maybeAutoBackup() async {
    await _withLock(() async {
      try {
        final now = DateTime.now();
        final todayStr =
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final last = await db.getSetting('last_auto_backup_date');
        if (last == todayStr) return;
        await _createBackupInner(auto: true);
        await db.setSetting('last_auto_backup_date', todayStr);
      } catch (_) {}
    });
  }

  /// R4-N7：应用启动时清理历史崩溃残留的暂存目录。
  /// M-07：纳入服务级互斥，避免与正在进行的恢复/自动备份竞态。
  Future<void> cleanupStaging() async {
    await _withLock(() async {
      try {
        _docs = _baseDirOverride ?? await getApplicationDocumentsDirectory();
        final staging = Directory(p.join(_docs.path, 'food_photos_staging'));
        if (await staging.exists()) {
          await staging.delete(recursive: true);
        }
      } catch (_) {
        // path_provider 在 Web 冒烟环境会抛 MissingPluginException，静默即可
      }
    });
  }

  Future<Directory> get backupDir async {
    _docs = _baseDirOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(_docs.path, 'backups'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> createBackup({required bool auto}) =>
      _withLock(() => _createBackupInner(auto: auto));

  Future<File> _createBackupInner({required bool auto}) async {
    final dir = await backupDir;
    final now = DateTime.now();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(now);

    // C3：打包前回收没有饮食记录引用的照片，备份体积只随有效数据增长
    await _gcPhotos();

    // A5：所有表在同一事务里读取，保证跨表一致的快照
    final tables = await db.transaction(() async {
      return <String, List<dynamic>>{
        'profiles': await db.select(db.profiles).get(),
        'ai_configs': await db.select(db.aiConfigs).get(),
        'settings': await db.select(db.settings).get(),
        'workout_plans': await db.select(db.workoutPlans).get(),
        'plan_days': await db.select(db.planDays).get(),
        'plan_exercises': await db.select(db.planExercises).get(),
        'workout_logs': await db.select(db.workoutLogs).get(),
        'exercise_logs': await db.select(db.exerciseLogs).get(),
        'foods': await db.select(db.foods).get(),
        'food_entries': await db.select(db.foodEntries).get(),
        'weight_logs': await db.select(db.weightLogs).get(),
        'meal_plans': await db.select(db.mealPlans).get(),
        'equipment_items': await db.select(db.equipmentItems).get(),
      };
    });
    final payload = {
      'app': 'fitmate',
      'version': version,
      'created_at': now.millisecondsSinceEpoch ~/ 1000,
      'tables': {
        for (final e in tables.entries)
          e.key: [
            for (final row in e.value)
              e.key == 'ai_configs'
                  ? _sanitizeAiConfigRow(row.toJson())
                  : row.toJson(),
          ],
      },
    };
    final jsonBytes = utf8.encode(const JsonEncoder.withIndent(' ').convert(payload));

    final archive = Archive();
    archive.addFile(ArchiveFile.bytes('data.json', Uint8List.fromList(jsonBytes)));

    final photoDir = Directory(p.join(_docs.path, 'food_photos'));
    if (await photoDir.exists()) {
      for (final f in photoDir.listSync().whereType<File>()) {
        final bytes = await f.readAsBytes();
        archive.addFile(ArchiveFile.bytes('food_photos/${p.basename(f.path)}', bytes));
      }
    }

    final zipBytes = ZipEncoder().encode(archive);

    // A6：独占命名——同名文件已存在时追加序号重试，绝不覆盖旧备份
    var file = File(p.join(dir.path, '${auto ? autoPrefix : manualPrefix}$stamp$ext'));
    var attempt = 0;
    while (await file.exists()) {
      attempt++;
      file = File(p.join(dir.path, '${auto ? autoPrefix : manualPrefix}$stamp-$attempt$ext'));
    }

    // A5：先写临时文件再原子改名，防止分享/导入读到半成品
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(zipBytes, flush: true);
    if (await file.exists()) await file.delete();
    await tmp.rename(file.path);

    await db.addBackup(BackupsCompanion.insert(
      path: file.path,
      sizeBytes: Value(await file.length()),
      kind: Value(auto ? 'auto' : 'manual'),
      createdAt: now.millisecondsSinceEpoch ~/ 1000,
    ));

    if (auto) await _rollAutoBackups(dir);
    return file;
  }

  /// C3：删除 food_photos 下不再被任何饮食记录引用的照片。
  /// R4-N10：最近 1 小时内新写入的文件跳过，避免与照片保存产生窄竞态。
  Future<void> _gcPhotos() async {
    _docs = _baseDirOverride ?? await getApplicationDocumentsDirectory();
    final photoDir = Directory(p.join(_docs.path, 'food_photos'));
    if (!await photoDir.exists()) return;
    final rows = await db.select(db.foodEntries).get();
    final referenced = {for (final r in rows) if (r.photoPath.isNotEmpty) p.basename(r.photoPath)};
    final grace = DateTime.now().subtract(const Duration(hours: 1));
    for (final f in photoDir.listSync().whereType<File>()) {
      final modified = await f.lastModified();
      if (modified.isAfter(grace)) continue;
      if (!referenced.contains(p.basename(f.path))) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _rollAutoBackups(Directory dir) async {
    final autos = dir
        .listSync()
        .whereType<File>()
        // R4-N10：只数已完成的 .fitbak，排除崩溃残留的 .tmp 半成品
        .where((f) => p.basename(f.path).startsWith(autoPrefix))
        .where((f) => p.basename(f.path).endsWith(ext))
        .toList()
      ..sort((a, b) => BackupService.compareBackupRecency(a.path, b.path));
    for (var i = keepAutoCount; i < autos.length; i++) {
      final victim = autos[i];
      try {
        await victim.delete();
        await (db.delete(db.backups)..where((b) => b.path.equals(victim.path))).go();
      } catch (_) {}
    }
  }

  /// 最新备份文件（无则 null）。
  /// 按文件名里的时间戳排序，不能按整条路径排序——
  /// "自动备份_"/"健身备份_" 前缀会把新旧顺序打乱。
  Future<File?> latestBackup() async {
    final dir = await backupDir;
    final fit = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).endsWith(ext))
        .toList()
      ..sort((a, b) => compareBackupRecency(a.path, b.path));
    return fit.isEmpty ? null : fit.first;
  }

  /// 从备份文件名解析时间戳，统一归一化为 14 位（yyyyMMddHHmmss）。
  /// 4 位时间（HHmm）补 00 秒；5 位非法返回 0；
  /// 边界防贪：后面跟更多数字时不匹配（R4-N10）。
  static int backupStamp(String fileName) {
    final m = RegExp(r'(\d{8})_(\d{4,6})(?!\d)').firstMatch(p.basename(fileName));
    if (m == null) return 0;
    final date = m.group(1)!;
    var time = m.group(2)!;
    if (time.length == 5) return 0;
    if (time.length == 4) time = '${time}00';
    return int.tryParse('$date$time') ?? 0;
  }

  /// 备份新旧比较（新的排前面）；时间戳相同再按路径兜底
  static int compareBackupRecency(String pathA, String pathB) {
    final byStamp = backupStamp(pathB).compareTo(backupStamp(pathA));
    if (byStamp != 0) return byStamp;
    return pathB.compareTo(pathA);
  }

  /// 校验并解析备份
  Future<({Map<String, dynamic> payload, Map<String, List<int>> photos})> parseBackup(
      List<int> bytes) async {
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(Uint8List.fromList(bytes));
    } catch (_) {
      throw Exception('文件不是有效的备份包（应为 .fitbak）');
    }
    Map<String, List<int>> photos = {};
    Map<String, dynamic>? payload;
    for (final f in archive.files) {
      if (f.name == 'data.json') {
        final content = utf8.decode(f.content);
        final decoded = jsonDecode(content);
        if (decoded is Map<String, dynamic>) payload = decoded;
      } else if (f.name.startsWith('food_photos/')) {
        photos[f.name.substring('food_photos/'.length)] = List<int>.from(f.content);
      }
    }
    if (payload == null) throw Exception('备份包缺少数据文件');
    if (payload['app'] != 'fitmate') throw Exception('这不是健身管家的备份文件');
    final ver = payload['version'];
    if (ver is! int || !supportedVersions.contains(ver)) {
      throw Exception('备份版本不兼容（v$ver，当前支持 v${supportedVersions.join('/')}）');
    }
    final tables = payload['tables'];
    if (tables is! Map<String, dynamic>) throw Exception('备份数据损坏');
    _validateTables(tables, ver);
    return (payload: payload, photos: photos);
  }

  /// R3-高1：必需表集合校验——任何一张表缺失/不是 List/行不是 Map 都直接拒绝。
  /// 没有这道闸，一个损坏或伪造的备份会在"覆盖恢复"里把整个数据库清空。
  static const List<String> _requiredTables = [
    'profiles',
    'ai_configs',
    'settings',
    'workout_plans',
    'plan_days',
    'plan_exercises',
    'workout_logs',
    'exercise_logs',
    'foods',
    'food_entries',
    'weight_logs',
  ];

  /// v2 新增表（v1 备份里没有，恢复时按空表处理）
  static const List<String> _v2Tables = [
    'meal_plans',
    'equipment_items',
  ];

  /// M-06 行级校验：每张表非空必填键（列类 fromJson 对缺失键会直接抛 TypeError）
  static const Map<String, List<String>> _requiredRowKeys = {
    'profiles': [
      'id', 'name', 'sex', 'age', 'heightCm', 'weightKg',
      'activityLevel', 'goal', 'proteinPerKg', 'equipmentNote',
      'onboardingDone', 'createdAt',
    ],
    'ai_configs': ['id', 'name', 'baseUrl', 'apiKey', 'createdAt'],
    'settings': ['key', 'value'],
    'workout_plans': ['id', 'name', 'source', 'note', 'isActive', 'createdAt'],
    'plan_days': ['id', 'planId', 'weekday', 'isRest', 'title', 'note'],
    'plan_exercises': [
      'id', 'dayId', 'name', 'sets', 'reps', 'restSeconds', 'note', 'orderIdx',
    ],
    'workout_logs': ['id', 'date', 'dayTitle', 'startedAt', 'feeling', 'note'],
    'exercise_logs': [
      'id', 'workoutLogId', 'name', 'plannedSets', 'plannedReps',
      'doneSets', 'doneReps', 'done', 'note', 'orderIdx',
    ],
    'foods': [
      'id', 'name', 'kcal100', 'protein100', 'fat100', 'carb100',
      'servingDesc', 'useCount', 'lastUsedAt',
    ],
    'food_entries': [
      'id', 'date', 'mealType', 'name', 'kcal', 'proteinG', 'fatG',
      'carbG', 'source', 'photoPath', 'createdAt',
    ],
    'weight_logs': ['id', 'date', 'weightKg', 'note'],
    'meal_plans': ['id', 'weekStart', 'createdAt', 'baseWeightKg', 'contentJson', 'source'],
    'equipment_items': [
      'id', 'name', 'category', 'emoji', 'image', 'usage', 'mistakes', 'aliases',
    ],
  };

  /// M-06：必须是数字的键（备份里出现字符串/null 时友好报错而非 TypeError）
  static const Map<String, List<String>> _numericRowKeys = {
    'profiles': ['id', 'age', 'heightCm', 'weightKg', 'proteinPerKg', 'createdAt'],
    'ai_configs': ['id', 'createdAt'],
    'workout_plans': ['id', 'createdAt'],
    'plan_days': ['id', 'planId', 'weekday'],
    'plan_exercises': ['id', 'dayId', 'sets', 'restSeconds', 'orderIdx'],
    'workout_logs': ['id', 'startedAt'],
    'exercise_logs': ['id', 'workoutLogId', 'plannedSets', 'doneSets', 'orderIdx'],
    'foods': ['id', 'kcal100', 'protein100', 'fat100', 'carb100', 'useCount', 'lastUsedAt'],
    'food_entries': ['id', 'mealType', 'kcal', 'proteinG', 'fatG', 'carbG', 'createdAt'],
    'weight_logs': ['id', 'weightKg'],
    'meal_plans': ['id', 'createdAt', 'baseWeightKg'],
    'equipment_items': ['id'],
  };

  /// epoch 秒的合理上限（2100 年）
  static const int _maxEpochSeconds = 4102444800;

  /// R3/R4 M-05：整型列必须严格为 int（1.5 会在 fromJson<int> 抛 TypeError）
  static const Map<String, List<String>> _intRowKeys = {
    'profiles': ['id', 'age', 'createdAt'],
    'ai_configs': ['id', 'createdAt'],
    'workout_plans': ['id', 'createdAt'],
    'plan_days': ['id', 'planId', 'weekday'],
    'plan_exercises': ['id', 'dayId', 'sets', 'restSeconds', 'orderIdx'],
    'workout_logs': ['id', 'startedAt'],
    'exercise_logs': ['id', 'workoutLogId', 'plannedSets', 'doneSets', 'orderIdx'],
    'foods': ['id', 'useCount', 'lastUsedAt'],
    'food_entries': ['id', 'mealType', 'createdAt'],
    'weight_logs': ['id'],
    'meal_plans': ['id', 'createdAt'],
    'equipment_items': ['id'],
  };

  /// R3/R4 M-05：可空整型列出现时也必须严格为 int（completedAt: 1.5 会抛 TypeError）
  static const Map<String, List<String>> _optionalIntRowKeys = {
    'workout_logs': ['completedAt', 'planId'],
  };

  /// R3/R4 M-05：double 列出现时必须是有限数字
  static const Map<String, List<String>> _doubleRowKeys = {
    'profiles': ['heightCm', 'weightKg', 'proteinPerKg'],
    'foods': ['kcal100', 'protein100', 'fat100', 'carb100'],
    'food_entries': ['kcal', 'proteinG', 'fatG', 'carbG'],
    'weight_logs': ['weightKg'],
    'meal_plans': ['baseWeightKg'],
  };

  /// R3/R4 M-05：可空 double 列出现时必须严格为 double（grams: 100 会抛 TypeError）
  static const Map<String, List<String>> _optionalDoubleRowKeys = {
    'profiles': ['targetWeightKg'],
    'food_entries': ['grams'],
    'foods': ['servingGrams'],
    'plan_exercises': ['weightKg'],
    'exercise_logs': ['plannedWeightKg', 'doneWeightKg'],
    'meal_plans': ['targetKcal'],
  };

  /// R3/R4 M-05：字符串列必须真的是 String（name: 123 会抛 TypeError）
  static const Map<String, List<String>> _stringRowKeys = {
    'profiles': ['name', 'sex', 'activityLevel', 'goal', 'equipmentNote'],
    'ai_configs': ['name', 'baseUrl', 'apiKey', 'extraHeaders'],
    'settings': ['key', 'value'],
    'workout_plans': ['name', 'source', 'note'],
    'plan_days': ['title', 'note'],
    'plan_exercises': ['name', 'reps', 'note'],
    'workout_logs': ['date', 'dayTitle', 'feeling', 'note'],
    'exercise_logs': ['name', 'plannedReps', 'doneReps', 'note'],
    'foods': ['name', 'servingDesc'],
    'food_entries': ['date', 'name', 'source', 'photoPath'],
    'weight_logs': ['date', 'note'],
    'meal_plans': ['weekStart', 'contentJson', 'source'],
    'equipment_items': ['name', 'category', 'emoji', 'image', 'usage', 'mistakes', 'aliases'],
  };

  /// R3/R4 M-05：布尔列必须真的是 bool（isActive: "yes" 会抛 TypeError）
  static const Map<String, List<String>> _boolRowKeys = {
    'profiles': ['onboardingDone'],
    'workout_plans': ['isActive'],
    'plan_days': ['isRest'],
    'exercise_logs': ['done'],
  };

  void _validateTables(Map<String, dynamic> tables, int version) {
    final required = [
      ..._requiredTables,
      if (version >= 2) ..._v2Tables,
    ];
    for (final name in required) {
      final v = tables[name];
      if (v is! List) {
        throw Exception('备份数据损坏：表 "$name" 缺失或格式不正确');
      }
      final rowRequired = _requiredRowKeys[name] ?? const <String>[];
      final rowNumeric = _numericRowKeys[name] ?? const <String>[];
      for (var i = 0; i < v.length; i++) {
        final row = v[i];
        if (row is! Map) {
          throw Exception('备份数据损坏：表 "$name" 中存在非对象行');
        }
        for (final k in rowRequired) {
          if (!row.containsKey(k)) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行缺少字段 "$k"，文件可能被改动过');
          }
        }
        for (final k in rowNumeric) {
          final val = row[k];
          if (val is! num || val.isNaN || val.isInfinite) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 不是有效数字');
          }
        }
        // 时间戳合理性（epoch 秒）：越界值会让 UI 在 fromMillisecondsSinceEpoch 崩溃
        // （completedAt 虽可空，出现时也必须合法 —— R2 复审补充）
        for (final k in const ['createdAt', 'startedAt', 'completedAt', 'lastUsedAt']) {
          final val = row[k];
          if (val is num && (val < 0 || val > _maxEpochSeconds)) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行时间戳 "$k" 超出合理范围');
          }
        }
        // R3/R4 M-05：字符串列必须是 String、布尔列必须是 bool
        for (final k in (_stringRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (row.containsKey(k) && val is! String) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 必须是文本');
          }
        }
        for (final k in (_boolRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (row.containsKey(k) && val is! bool) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 必须是 true/false');
          }
        }
        // R4：可空整型/可空 double 出现时必须严格匹配类型
        for (final k in (_optionalIntRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (row.containsKey(k) && val != null && val is! int) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 必须是整数');
          }
        }
        // R3/R4 M-05：整型列严格 int、double 列有限数
        for (final k in (_intRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (row.containsKey(k) && val is! int) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 必须是整数');
          }
        }
        for (final k in (_doubleRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (val is! num || val.isNaN || val.isInfinite) {
            throw Exception(
                '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 不是有效数字');
          }
        }
        for (final k in (_optionalDoubleRowKeys[name] ?? const <String>[])) {
          final val = row[k];
          if (row.containsKey(k) && val != null) {
            if (val is! num || val.isNaN || val.isInfinite) {
              throw Exception(
                  '备份数据损坏：表 "$name" 第 ${i + 1} 行字段 "$k" 不是有效数字');
            }
          }
        }
        // R3 M-05：食谱内容必须是合法 JSON 对象，坏内容提前拦截而不是进库
        if (name == 'meal_plans') {
          final cj = row['contentJson'];
          if (cj is String && cj.isNotEmpty) {
            try {
              final decoded = jsonDecode(cj);
              if (decoded is! Map) {
                throw const FormatException('not an object');
              }
            } catch (_) {
              throw Exception(
                  '备份数据损坏：表 "meal_plans" 第 ${i + 1} 行的食谱内容不是合法 JSON');
            }
          } else if (cj != null && cj is! String) {
            throw Exception(
                '备份数据损坏：表 "meal_plans" 第 ${i + 1} 行字段 "contentJson" 必须是文本');
          }
        }
      }
    }
  }

  /// 恢复。overwrite=清空后写入 / merge=合并
  Future<RestoreSummary> restore({
    required Map<String, dynamic> payload,
    required Map<String, List<int>> photos,
    required bool overwrite,
  }) =>
      _withLock(() => _restoreInner(
            payload: payload,
            photos: photos,
            overwrite: overwrite,
          ));

  Future<RestoreSummary> _restoreInner({
    required Map<String, dynamic> payload,
    required Map<String, List<int>> photos,
    required bool overwrite,
  }) async {
    // L-08：公共入口也可能绕过 parseBackup 被直接调用，这里做一次结构性复检。
    // 只检查"已出现的表"的行结构（完全缺失的表按空表恢复），
    // 行级键校验在 parseBackup 主流程完成，避免误伤合法的精简 payload。
    final ver = payload['version'];
    if (ver is int && supportedVersions.contains(ver)) {
      final tablesCheck = payload['tables'];
      if (tablesCheck is Map<String, dynamic>) {
        for (final e in tablesCheck.entries) {
          final v = e.value;
          if (v is List) {
            for (final row in v) {
              if (row is! Map) {
                throw Exception('备份数据损坏：表 "${e.key}" 中存在非对象行');
              }
            }
          }
        }
      }
    }
    final tables = payload['tables'] as Map<String, dynamic>;

    // 照片先写进暂存目录，数据库提交成功后再换入正式目录；
    // 任何失败都清理暂存并保留旧照片（R3-高6 / R4-N6）。
    _docs = _baseDirOverride ?? await getApplicationDocumentsDirectory();
    final photoDir = Directory(p.join(_docs.path, 'food_photos'));
    final staging = Directory(p.join(_docs.path, 'food_photos_staging'));
    if (await staging.exists()) {
      await staging.delete(recursive: true);
    }
    if (photos.isNotEmpty) {
      await staging.create(recursive: true);
      for (final e in photos.entries) {
        final safeName = p.basename(e.key);
        if (safeName.isEmpty) continue;
        final f = File(p.join(staging.path, safeName));
        await f.writeAsBytes(e.value, flush: true);
      }
    }

    // ---------- 第一阶段：数据库事务（失败 = 一切保持原状） ----------
    final ({Map<String, int> counts, Map<String, List<int>> photoRefs}) txResult;
    try {
      txResult = await db.transaction(() async {
        final counts = <String, int>{};
        // 记录本次恢复插入的、引用了备份照片的饮食条目 id：
        // 合并模式下照片文件名冲突会被重命名，照片落位后需要回写新文件名（L）
        final photoRefs = <String, List<int>>{};

        if (overwrite) {
          await db.delete(db.exerciseLogs).go();
          await db.delete(db.workoutLogs).go();
          await db.delete(db.planExercises).go();
          await db.delete(db.planDays).go();
          await db.delete(db.workoutPlans).go();
          await db.delete(db.foodEntries).go();
          await db.delete(db.foods).go();
          await db.delete(db.weightLogs).go();
          await db.delete(db.mealPlans).go();
          await db.delete(db.equipmentItems).go();
          await db.delete(db.profiles).go();
          await db.delete(db.aiConfigs).go();
          await db.delete(db.settings).go();
        }

        // 档案最多恢复一条（多条会让 watchProfile 断言失败），取最新
        final profiles = _listOf(tables['profiles'])
            .cast<Map<String, dynamic>>()
            .toList()
          ..sort((a, b) =>
              ((b['createdAt'] as num?) ?? 0).compareTo((a['createdAt'] as num?) ?? 0));
        if (profiles.isNotEmpty &&
            (overwrite || (await db.select(db.profiles).get()).isEmpty)) {
          // R3 M-05：档案业务字段钳制到合理范围（历史备份可能有越界值）
          final p0row = profiles.first;
          final ageVal = p0row['age'];
          final heightVal = p0row['heightCm'];
          final weightVal = p0row['weightKg'];
          final proteinVal = p0row['proteinPerKg'];
          final targetVal = p0row['targetWeightKg'];
          if (ageVal is num) p0row['age'] = ageVal.round().clamp(1, 120);
          if (heightVal is num) {
            p0row['heightCm'] = heightVal.toDouble().clamp(50.0, 250.0);
          }
          if (weightVal is num) {
            p0row['weightKg'] = weightVal.toDouble().clamp(1.0, 500.0);
          }
          if (proteinVal is num) {
            p0row['proteinPerKg'] = proteinVal.toDouble().clamp(0.3, 6.0);
          }
          if (targetVal is num && (targetVal < 20 || targetVal > 300)) {
            p0row['targetWeightKg'] = null; // 越界目标清空而不是带病入库
          }
          final p0 = Profile.fromJson(Map<String, dynamic>.from(p0row));
          await db.into(db.profiles).insert(p0, mode: InsertMode.insertOrReplace);
          counts['profiles'] = 1;
        }

        // AI 接口（导出时 Key 已置空）
        // v1 旧备份的行没有 extraHeaders 键（v2 才新增的列），
        // fromJson 对缺失键会空值崩溃 → 恢复前补上默认值（兼容 v1 关键修复）
        final ai = _listOf(tables['ai_configs']);
        for (final j in ai) {
          final row = Map<String, dynamic>.from(j);
          row.putIfAbsent('extraHeaders', () => '');
          await db.into(db.aiConfigs).insert(
                AiConfig.fromJson(row),
                mode: overwrite ? InsertMode.insertOrReplace : InsertMode.insertOrIgnore,
              );
        }
        counts['ai_configs'] = ai.length;

        final settings = _listOf(tables['settings']);
        for (final j in settings) {
          final s = Setting.fromJson(Map<String, dynamic>.from(j));
          // B10：合并模式不导入模型槽位配置——备份里的接口 id 与本地可能
          // 指向不同的服务，沿用本地的槽位选择更安全
          if (!overwrite && s.key.startsWith('slot_')) continue;
          await db.into(db.settings).insert(s,
              mode: overwrite ? InsertMode.insertOrReplace : InsertMode.insertOrIgnore);
        }
        counts['settings'] = settings.length;

        // 食物库（按名称替换/新增；备份内同名行去重，R3-低12）
        // R4 N-03：每100g 营养值业务钳制，防止 Infinity 进库
        final foods = _listOf(tables['foods']);
        final seenFoodNames = <String>{};
        for (final j in foods) {
          final f0row = Map<String, dynamic>.from(j);
          final f = Food.fromJson(f0row);
          if (!seenFoodNames.add(f.name)) continue;
          double clampNutrient(double v) =>
              v.isFinite ? v.clamp(0.0, 10000.0) : 0.0;
          final fClamped = f.copyWith(
            kcal100: clampNutrient(f.kcal100),
            protein100: clampNutrient(f.protein100),
            fat100: clampNutrient(f.fat100),
            carb100: clampNutrient(f.carb100),
            servingGrams: f.servingGrams == null
                ? const Value<double?>.absent()
                : Value<double?>(f.servingGrams!.isFinite
                    ? f.servingGrams!.clamp(0.0, 5000.0)
                    : null),
          );
          final existing = await db.findFoodByName(fClamped.name);
          if (overwrite) {
            if (existing == null) {
              await db.into(db.foods).insert(FoodsCompanion.insert(
                    name: fClamped.name,
                    kcal100: fClamped.kcal100,
                    protein100: Value(fClamped.protein100),
                    fat100: Value(fClamped.fat100),
                    carb100: Value(fClamped.carb100),
                    servingGrams: Value(fClamped.servingGrams),
                    servingDesc: Value(fClamped.servingDesc),
                    useCount: Value(fClamped.useCount),
                    lastUsedAt: Value(fClamped.lastUsedAt),
                  ));
            } else {
              // 用本地行 id 更新，避免备份 id 与本地行冲突形成同名多行
              await (db.update(db.foods)..where((x) => x.id.equals(existing.id))).write(
                FoodsCompanion(
                  name: Value(fClamped.name),
                  kcal100: Value(fClamped.kcal100),
                  protein100: Value(fClamped.protein100),
                  fat100: Value(fClamped.fat100),
                  carb100: Value(fClamped.carb100),
                  servingGrams: Value(fClamped.servingGrams),
                  servingDesc: Value(fClamped.servingDesc),
                  useCount: Value(fClamped.useCount),
                  lastUsedAt: Value(fClamped.lastUsedAt),
                ),
              );
            }
          } else if (existing == null) {
            // 合并：不能沿用备份里的主键，否则会覆盖本地同 id 的另一条食物
            await db.into(db.foods).insert(FoodsCompanion.insert(
                  name: fClamped.name,
                  kcal100: fClamped.kcal100,
                  protein100: Value(fClamped.protein100),
                  fat100: Value(fClamped.fat100),
                  carb100: Value(fClamped.carb100),
                  servingGrams: Value(fClamped.servingGrams),
                  servingDesc: Value(fClamped.servingDesc),
                  useCount: Value(fClamped.useCount),
                  lastUsedAt: Value(fClamped.lastUsedAt),
                ));
          }
        }
        counts['foods'] = foods.length;

        // 体重（覆盖=按日期替换；合并=已存在跳过，保留本机较新数据，H-02）
        // R4 N-03：体重业务范围钳制 20-300，异常值（1e308）不再污染图表与预算
        final dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
        final weights = _listOf(tables['weight_logs']);
        var weightCount = 0;
        for (final j in weights) {
          final w0row = Map<String, dynamic>.from(j);
          // R4 N-03：体重业务钳制到 20-300（与录入校验一致），异常值带病入库会让
          // 趋势图展示异常、预算页计算溢出
          final wk = w0row['weightKg'];
          if (wk is num && wk.isFinite) {
            w0row['weightKg'] = wk.toDouble().clamp(20.0, 300.0);
          }
          final w = WeightLog.fromJson(w0row);
          if (!dateRe.hasMatch(w.date)) continue;
          final weightKgSafe = w.weightKg.clamp(20.0, 300.0);
          if (overwrite) {
            await db.into(db.weightLogs).insert(w.copyWith(weightKg: weightKgSafe),
                mode: InsertMode.insertOrReplace);
          } else {
            final existing = await db.getWeightOn(w.date);
            if (existing != null) continue; // 合并模式：本机已有该日体重 → 保留本机
            await db.into(db.weightLogs).insert(WeightLogsCompanion.insert(
                  date: w.date,
                  weightKg: weightKgSafe,
                  note: Value(w.note),
                ));
          }
          weightCount++;
        }
        counts['weight_logs'] = weightCount;

        // 计划（merge 时重生成 id，导入为未启用状态）
        final plans = _listOf(tables['workout_plans']);
        final days = _listOf(tables['plan_days']);
        final exs = _listOf(tables['plan_exercises']);
        for (final pj in plans) {
          final plan = WorkoutPlan.fromJson(Map<String, dynamic>.from(pj));
          final planDays = days.where((d) => d['planId'] == plan.id).toList();
          final newId = await db.into(db.workoutPlans).insert(
                WorkoutPlansCompanion.insert(
                  name: plan.name,
                  source: plan.source,
                  note: Value(plan.note),
                  createdAt: plan.createdAt,
                  isActive: Value(overwrite ? plan.isActive : false),
                ),
              );
          for (final dj in planDays) {
            final day = PlanDay.fromJson(Map<String, dynamic>.from(dj));
            final newDayId = await db.into(db.planDays).insert(
                  PlanDaysCompanion.insert(
                    planId: newId,
                    weekday: day.weekday.clamp(1, 7),
                    isRest: Value(day.isRest),
                    title: Value(day.title),
                    note: Value(day.note),
                  ),
                );
            for (final ej in exs.where((e) => e['dayId'] == day.id)) {
              final ex = PlanExercise.fromJson(Map<String, dynamic>.from(ej));
              // B10：动作参数钳制到合法范围，防止恢复后训练页 RangeError
              await db.into(db.planExercises).insert(
                    PlanExercisesCompanion.insert(
                      dayId: newDayId,
                      name: ex.name,
                      sets: Value(ex.sets.clamp(1, 50)),
                      reps: Value(ex.reps),
                      weightKg:
                          // R5-N-08：负重钳制 0-1000kg，防总负重溢出
                      Value(ex.weightKg != null && ex.weightKg! > 0
                          ? ex.weightKg!.clamp(0.0, 1000.0)
                          : null),
                      restSeconds: Value(ex.restSeconds.clamp(0, 600)),
                      note: Value(ex.note),
                      orderIdx: Value(ex.orderIdx),
                    ),
                  );
            }
          }
        }
        counts['workout_plans'] = plans.length;

        // 饮食记录（append；日期格式非法的行跳过，R4-N10）
        // R4 N-03：热量/宏量/克数业务钳制 —— 异常大值会让摄入汇总溢出 Infinity，
        // 随后 fmtKcal 在 Today/饮食页抛异常红屏
        final entries = _listOf(tables['food_entries']);
        var entryCount = 0;
        for (final j in entries) {
          final e0row = Map<String, dynamic>.from(j);
          final e = FoodEntry.fromJson(e0row);
          if (!dateRe.hasMatch(e.date)) continue;
          double clamp01(double v, double max) => v.isFinite ? v.clamp(0.0, max) : 0.0;
          final kcalSafe = clamp01(e.kcal, 10000);
          final proteinSafe = clamp01(e.proteinG, 1000);
          final fatSafe = clamp01(e.fatG, 1000);
          final carbSafe = clamp01(e.carbG, 1000);
          final gramsSafe =
              e.grams == null ? null : clamp01(e.grams!, 5000);
          final newId = await db.into(db.foodEntries).insert(FoodEntriesCompanion.insert(
                date: e.date,
                mealType: e.mealType.clamp(0, 3),
                name: e.name,
                grams: Value(gramsSafe),
                kcal: kcalSafe,
                proteinG: Value(proteinSafe),
                fatG: Value(fatSafe),
                carbG: Value(carbSafe),
                source: e.source,
                photoPath: Value(e.photoPath),
                createdAt: e.createdAt,
              ));
          // 引用了备份照片的条目登记 id，供合并恢复改名后回写（L）
          if (e.photoPath.isNotEmpty) {
            final base = e.photoPath.replaceAll('\\', '/').split('/').last;
            if (photos.containsKey(base)) {
              photoRefs.putIfAbsent(base, () => []).add(newId);
            }
          }
          entryCount++;
        }
        counts['food_entries'] = entryCount;

        // 训练日志（append，重生成 id；日期非法跳过，R4-N10）
        final logs = _listOf(tables['workout_logs']);
        final exLogs = _listOf(tables['exercise_logs']);
        for (final lj in logs) {
          final l = WorkoutLog.fromJson(Map<String, dynamic>.from(lj));
          if (!dateRe.hasMatch(l.date)) continue;
          final newLogId = await db.into(db.workoutLogs).insert(
                WorkoutLogsCompanion.insert(
                  date: l.date,
                  dayTitle: Value(l.dayTitle),
                  startedAt: l.startedAt,
                  completedAt: Value(l.completedAt),
                  feeling: Value(l.feeling),
                  note: Value(l.note),
                  planId: const Value(null),
                ),
              );
          for (final ej in exLogs.where((e) => e['workoutLogId'] == l.id)) {
            final el = ExerciseLog.fromJson(Map<String, dynamic>.from(ej));
            await db.into(db.exerciseLogs).insert(
                  ExerciseLogsCompanion.insert(
                    workoutLogId: newLogId,
                    name: el.name,
                    plannedSets: Value(el.plannedSets),
                    plannedReps: Value(el.plannedReps),
                    plannedWeightKg: Value(el.plannedWeightKg == null
                        ? null
                        : el.plannedWeightKg!.clamp(0.0, 1000.0)),
                    doneSets: Value(el.doneSets),
                    doneReps: Value(el.doneReps),
                    doneWeightKg: Value(el.doneWeightKg == null
                        ? null
                        : el.doneWeightKg!.clamp(0.0, 1000.0)),
                    done: Value(el.done),
                    note: Value(el.note),
                    orderIdx: Value(el.orderIdx),
                  ),
                );
          }
        }
        counts['workout_logs'] = logs.length;

        // 每周食谱（v1 备份无此表 → 空表跳过；weekStart 非法行跳过；
        // 合并模式已存在同周食谱 → 跳过，保留本机数据，H-02）
        final meals = _listOf(tables['meal_plans']);
        var mealCount = 0;
        for (final j in meals) {
          final m = MealPlan.fromJson(Map<String, dynamic>.from(j));
          if (!dateRe.hasMatch(m.weekStart)) continue;
          if (!overwrite) {
            final existing = await db.getMealPlan(m.weekStart);
            if (existing != null) continue;
          }
          // R4 N-03：参考热量与基准体重业务钳制
          final Value<double?> targetKcalSafe =
              (m.targetKcal == null || !m.targetKcal!.isFinite)
                  ? const Value.absent()
                  : Value(m.targetKcal!.clamp(800.0, 10000.0));
          final baseWeightSafe = m.baseWeightKg.isFinite
              ? m.baseWeightKg.clamp(20.0, 300.0)
              : 65.0;
          await db.upsertMealPlan(MealPlansCompanion.insert(
            weekStart: m.weekStart,
            createdAt: m.createdAt,
            baseWeightKg: baseWeightSafe,
            contentJson: m.contentJson,
            targetKcal: targetKcalSafe,
            source: Value(m.source),
          ));
          mealCount++;
        }
        counts['meal_plans'] = mealCount;

        // 器材库（按名称合并；overwrite 时已清空 → 全量写入；
        // 完成后保证内置种子存在，器材库永远不会是空的）
        final equips = _listOf(tables['equipment_items']);
        final seenEquip = <String>{};
        var equipCount = 0;
        for (final j in equips) {
          final e = EquipmentItem.fromJson(Map<String, dynamic>.from(j));
          if (e.name.isEmpty || !seenEquip.add(e.name)) continue;
          final existing = await (db.select(db.equipmentItems)
                ..where((x) => x.name.equals(e.name))
                ..limit(1))
              .getSingleOrNull();
          if (existing == null) {
            await db.addEquipmentItem(EquipmentItemsCompanion.insert(
              name: e.name,
              category: e.category.isEmpty ? '小件辅助' : e.category,
              emoji: Value(e.emoji),
              image: Value(e.image),
              usage: Value(e.usage),
              mistakes: Value(e.mistakes),
              aliases: Value(e.aliases),
            ));
            equipCount++;
          }
        }
        await db.ensureEquipmentSeeded();
        counts['equipment_items'] = equipCount;

        // B10：激活计划只保留一份（多个激活会让 watchActivePlan 断言失败）
        final actives = await (db.select(db.workoutPlans)
              ..where((p) => p.isActive.equals(true))
              ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
            .get();
        for (var i = 1; i < actives.length; i++) {
          await (db.update(db.workoutPlans)..where((p) => p.id.equals(actives[i].id)))
              .write(const WorkoutPlansCompanion(isActive: Value(false)));
        }
        return (counts: counts, photoRefs: photoRefs);
      });
    } catch (e) {
      // DB 恢复失败：清理暂存目录，正式照片目录保持原状
      if (await staging.exists()) {
        await staging.delete(recursive: true);
      }
      rethrow;
    }

    // ---------- 第二阶段：照片换入（DB 已提交；采用可回滚交换，R4-N6） ----------
    try {
      if (overwrite) {
        // 覆盖恢复：旧目录改名 → 新目录换入 → 删旧；任一步失败可整体回滚
        final oldDir = Directory(p.join(_docs.path, 'food_photos_old'));
        if (await oldDir.exists()) {
          await oldDir.delete(recursive: true);
        }
        if (await photoDir.exists()) {
          await photoDir.rename(oldDir.path);
        }
        try {
          if (await staging.exists()) {
            await staging.rename(photoDir.path);
          }
          if (await oldDir.exists()) {
            await oldDir.delete(recursive: true);
          }
        } catch (_) {
          // 回滚：把旧目录换回
          if (await oldDir.exists() && !await photoDir.exists()) {
            await oldDir.rename(photoDir.path);
          }
          rethrow;
        }
      } else if (photos.isNotEmpty) {
        // N1 合并恢复：绝不清空本机照片目录，只把备份照片并入；
        // 文件名冲突时生成唯一名，本机原有照片不受影响；
        // 冲突改名后回写本次恢复条目的 photoPath（L：引用与文件必须一致）
        if (!await photoDir.exists()) await photoDir.create(recursive: true);
        for (final e in photos.entries) {
          final safeName = p.basename(e.key);
          if (safeName.isEmpty) continue;
          final src = File(p.join(staging.path, safeName));
          var dst = File(p.join(photoDir.path, safeName));
          var attempt = 0;
          while (await dst.exists()) {
            attempt++;
            final dot = safeName.lastIndexOf('.');
            final stem = dot <= 0 ? safeName : safeName.substring(0, dot);
            dst = File(p.join(photoDir.path, '${stem}-r$attempt.jpg'));
          }
          await src.rename(dst.path);
          final refs = txResult.photoRefs[safeName];
          if (refs != null && refs.isNotEmpty && p.basename(dst.path) != safeName) {
            // photoPath 约定存相对路径（food_photos/xxx.jpg），与 PhotoStore 一致
            final newRel = 'food_photos/${p.basename(dst.path)}';
            for (final id in refs) {
              try {
                await (db.update(db.foodEntries)..where((x) => x.id.equals(id)))
                    .write(FoodEntriesCompanion(photoPath: Value(newRel)));
              } catch (_) {
                // 单条回写失败不阻断整体恢复；照片仍在暂存清理前可用
              }
            }
          }
        }
      }
      return RestoreSummary(counts: txResult.counts, photos: photos.length);
    } finally {
      if (await staging.exists()) {
        await staging.delete(recursive: true);
      }
    }
  }

  List<dynamic> _listOf(dynamic v) => v is List ? v : const [];

  /// 导出时剥离接口档案中的敏感信息：API Key + 请求头里的凭证类字段（L-08）。
  /// 保持承诺「备份文件不含 Key」。
  /// R3 L-12：补充常见凭证头名。
  static const _sensitiveHeaderKeys = {
    'authorization',
    'proxy-authorization',
    'x-api-key',
    'api-key',
    'apikey',
    'x-auth-token',
    'auth-token',
    'access-token',
    'x-goog-api-key',
    'openai-api-key',
    'cookie',
    'set-cookie',
  };

  Map<String, dynamic> _sanitizeAiConfigRow(Map<String, dynamic> row) {
    final out = Map<String, dynamic>.from(row);
    out['apiKey'] = '';
    final raw = out['extraHeaders'];
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          out['extraHeaders'] = jsonEncode({
            for (final e in decoded.entries)
              if (!_sensitiveHeaderKeys.contains(
                  '${e.key}'.trim().toLowerCase()))
                '${e.key}': '${e.value}',
          });
        } else {
          out['extraHeaders'] = '';
        }
      } catch (_) {
        out['extraHeaders'] = '';
      }
    }
    return out;
  }
}

class RestoreSummary {
  final Map<String, int> counts;
  final int photos;

  const RestoreSummary({required this.counts, required this.photos});

  @override
  String toString() {
    final buf = StringBuffer();
    if ((counts['food_entries'] ?? 0) > 0) buf.write('饮食 ${counts['food_entries']} 条 ');
    if ((counts['workout_plans'] ?? 0) > 0) buf.write('计划 ${counts['workout_plans']} 份 ');
    if ((counts['workout_logs'] ?? 0) > 0) buf.write('训练 ${counts['workout_logs']} 次 ');
    if ((counts['weight_logs'] ?? 0) > 0) buf.write('体重 ${counts['weight_logs']} 条 ');
    if ((counts['foods'] ?? 0) > 0) buf.write('食物库 ${counts['foods']} 项 ');
    if ((counts['meal_plans'] ?? 0) > 0) buf.write('食谱 ${counts['meal_plans']} 份 ');
    if ((counts['equipment_items'] ?? 0) > 0) buf.write('器材 ${counts['equipment_items']} 项 ');
    if ((counts['ai_configs'] ?? 0) > 0) buf.write('AI接口 ${counts['ai_configs']} 个 ');
    if (photos > 0) buf.write('照片 $photos 张');
    return buf.toString().isEmpty ? '无数据' : buf.toString().trim();
  }
}
