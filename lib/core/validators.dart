/// 数值输入统一解析与校验（R3 M-01/M-02/M-07/M-05：
/// 拒绝 NaN/Infinity/越界/负数，避免污染数据库后崩溃预算页与备份）
library;

/// 解析有限 double：NaN/Infinity/非法 → null
double? parseFinite(String raw) {
  final v = double.tryParse(raw.trim());
  if (v == null || v.isNaN || v.isInfinite) return null;
  return v;
}

/// 解析有限 int：非法/带小数 → null
int? parseFiniteInt(String raw) {
  final v = int.tryParse(raw.trim());
  return v;
}

/// 区间校验：null=通过，否则错误文案
String? validateRange(double? v, double min, double max, String label) {
  if (v == null) return '$label 格式不正确';
  if (v < min || v > max) return '$label 需在 $min 到 $max 之间';
  return null;
}

String? validateIntRange(int? v, int min, int max, String label) {
  if (v == null) return '$label 格式不正确';
  if (v < min || v > max) return '$label 需在 $min 到 $max 之间';
  return null;
}

/// 身体档案常用区间
const kAgeRange = (10.0, 100.0);
const kHeightRange = (120.0, 230.0);
const kWeightRange = (20.0, 300.0);
const kProteinPerKgRange = (0.8, 4.0);

/// 饮食条目区间
const kGramsRange = (0.0, 5000.0);
const kKcalRange = (0.1, 10000.0);
const kMacroRange = (0.0, 1000.0);
