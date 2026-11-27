import 'dart:convert';

import 'package:dio/dio.dart';

/// AI 接口档案的轻量引用（避免 UI 层依赖数据库对象）
class AiEndpoint {
  final String name;
  final String baseUrl;
  final String apiKey;
  /// 附加请求头（如 OpenCode 需要 x-opencode-session）
  final Map<String, String> extraHeaders;

  const AiEndpoint({
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    this.extraHeaders = const {},
  });

  /// [extraHeadersJson] 为接口档案里存的 JSON 对象字符串（空串 = 无）
  /// L-12：兼容驼峰（AiConfig.toJson 的键）与 snake_case 两种写法
  factory AiEndpoint.fromJson(Map<String, dynamic> j, {String extraHeadersJson = ''}) =>
      AiEndpoint(
        name: (j['name'] ?? '') as String,
        baseUrl: '${j['base_url'] ?? j['baseUrl'] ?? ''}',
        apiKey: '${j['api_key'] ?? j['apiKey'] ?? ''}',
        extraHeaders: parseExtraHeaders(extraHeadersJson),
      );

  /// 解析档案中的额外请求头 JSON；非法内容返回空表（不致命）
  static Map<String, String> parseExtraHeaders(String json) {
    if (json.trim().isEmpty) return const {};
    try {
      final v = jsonDecode(json);
      if (v is Map) {
        return {
          for (final e in v.entries)
            if (e.value != null) '${e.key}': '${e.value}',
        };
      }
    } catch (_) {}
    return const {};
  }
}

/// 单条消息（content 为 String 或 part 列表）
class AiMessage {
  final String role;
  final dynamic content;

  AiMessage.system(String text) : this._('system', text);
  AiMessage.user(dynamic content) : this._('user', content);

  AiMessage._(this.role, this.content);

  /// 纯文本用户消息
  static AiMessage userText(String text) => AiMessage._('user', text);

  /// 图文混合消息（base64 图片，不带 data: 前缀）
  static AiMessage userWithImage(String text, String base64Image, {String mime = 'image/jpeg'}) {
    return AiMessage._('user', [
      {'type': 'text', 'text': text},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:$mime;base64,$base64Image'},
      },
    ]);
  }

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

/// AI 调用异常（带友好提示）
class AiException implements Exception {
  final String message;
  AiException(this.message);

  @override
  String toString() => message;

  static AiException fromDio(DioException e) {
    final code = e.response?.statusCode;
    final body = e.response?.data;
    String detail = '';
    if (body is Map) {
      final err = body['error'];
      if (err is Map) detail = '${err['message'] ?? ''}';
    } else if (body is String) {
      detail = body.length > 300 ? body.substring(0, 300) : body;
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return AiException('连接超时，请检查网络或稍后再试');
    }
    if (e.type == DioExceptionType.connectionError) {
      return AiException('无法连接到接口地址，请检查网络与 baseUrl');
    }
    switch (code) {
      case 401:
      case 403:
        return AiException('鉴权失败（$code）：请检查 API Key 是否正确$detail');
      case 402:
        return AiException('账户余额不足（402）$detail');
      case 404:
        return AiException('接口或模型不存在（404）：请检查 baseUrl 与模型名$detail');
      case 429:
        return AiException('请求过于频繁或额度受限（429），请稍后再试$detail');
      default:
        if (code != null && code >= 500) {
          return AiException('服务端错误（$code），请稍后再试$detail');
        }
        return AiException('请求失败${code != null ? '（$code）' : ''}$detail');
    }
  }
}

/// OpenAI 兼容客户端（覆盖 DeepSeek / 智谱 / OpenAI / 各类中转站）
class AiClient {
  AiClient(this._dio);

  final Dio _dio;

  Future<String> chat({
    required AiEndpoint endpoint,
    required String model,
    required List<AiMessage> messages,
    bool jsonMode = false,
    double temperature = 0.7,
    int? maxTokens,
    int timeoutSeconds = 120,
    /// 思考强度：null 不发送；'low'/'medium'/'high'/'max' 作为
    /// reasoning_effort 字段发送（OpenAI 兼容；供应商不支持时请设为不发送）
    String? reasoningEffort,
  }) async {
    final url = '${_trimSlash(endpoint.baseUrl)}/chat/completions';
    final body = <String, dynamic>{
      'model': model,
      'messages': messages.map((m) => m.toJson()).toList(),
      'stream': false,
      // M-05：reasoning 模型（o 系列等）常以 400 拒绝自定义 temperature，
      // 开思考强度时直接省略（使用服务端默认值），比注定失败的请求更省一次重试
      if (reasoningEffort == null) 'temperature': temperature,
      'max_tokens': ?maxTokens,
      'reasoning_effort': ?reasoningEffort,
    };
    if (jsonMode) body['response_format'] = {'type': 'json_object'};

    final options = Options(
      headers: {
        'Authorization': 'Bearer ${endpoint.apiKey}',
        'Content-Type': 'application/json',
        ...endpoint.extraHeaders,
      },
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 60),
      receiveTimeout: Duration(seconds: timeoutSeconds),
    );

    try {
      final resp = await _dio.post<Map<String, dynamic>>(url, data: body, options: options);
      return _extractContent(resp.data);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code != 400 && code != 422) throw AiException.fromDio(e);
      // 降级重试：仅当错误体明确点名某参数时，剥掉被点名的参数重试一次
      // （response_format / reasoning_effort 都可能不被服务端支持；
      //  两个都点名时一次性全剥，避免只降级一半）（A1）
      final detail = _errorBodyText(e).toLowerCase();
      final stripJson = jsonMode &&
          (detail.contains('response_format') ||
              detail.contains('json_object') ||
              detail.contains('json_schema') ||
              detail.contains('json mode'));
      final stripReasoning = reasoningEffort != null &&
          (detail.contains('reasoning_effort') ||
              detail.contains('reasoning') ||
              detail.contains('thinking'));
      // M-05：reasoning 模型也可能拒绝 temperature（请求里带了才需要剥离）
      final sentTemperature = reasoningEffort == null;
      final stripTemperature = sentTemperature && detail.contains('temperature');
      if (!stripJson && !stripReasoning && !stripTemperature) {
        throw AiException.fromDio(e);
      }
      if (stripJson) body.remove('response_format');
      if (stripReasoning) body.remove('reasoning_effort');
      if (stripTemperature) body.remove('temperature');
      try {
        final resp = await _dio.post<Map<String, dynamic>>(url, data: body, options: options);
        return _extractContent(resp.data);
      } catch (_) {
        throw AiException.fromDio(e); // 保留首次错误，更能反映真实原因（A1）
      }
    }
  }

  String _errorBodyText(DioException e) {
    final body = e.response?.data;
    if (body is Map) {
      final err = body['error'];
      if (err is Map && err['message'] != null) return '${err['message']}';
      if (body['message'] != null) return '${body['message']}';
      return '$body';
    }
    if (body is String) return body;
    return '';
  }

  /// 拉取供应商模型列表（OpenAI 兼容 GET /models）
  /// 返回模型 id 列表（已排序）
  Future<List<String>> fetchModels(AiEndpoint endpoint) async {
    final url = '${_trimSlash(endpoint.baseUrl)}/models';
    final options = Options(
      headers: {
        'Authorization': 'Bearer ${endpoint.apiKey}',
        'Content-Type': 'application/json',
        ...endpoint.extraHeaders,
      },
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    );
    try {
      final resp = await _dio.get<Map<String, dynamic>>(url, options: options);
      final data = resp.data?['data'];
      if (data is List) {
        // L-02：去重 —— 重复 id 会让 Dropdown 的 value 断言崩溃
        final ids = <String>{};
        for (final item in data) {
          if (item is Map && item['id'] != null) ids.add('${item['id']}');
        }
        return ids.toList()..sort();
      }
      throw AiException('模型列表格式无法解析');
    } on DioException catch (e) {
      throw AiException.fromDio(e);
    }
  }

  /// 测试连通性
  Future<String> ping(AiEndpoint endpoint, String model) async {
    return chat(
      endpoint: endpoint,
      model: model,
      messages: [AiMessage.userText('请只回复两个字符：OK')],
      maxTokens: 16,
      timeoutSeconds: 30,
    );
  }

  String _trimSlash(String s) => s.endsWith('/') ? s.substring(0, s.length - 1) : s;

  String _extractContent(Map<String, dynamic>? data) {
    if (data == null) throw AiException('接口返回为空');
    final choices = data['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final msg = (choices.first as Map)['message'];
      if (msg is Map) {
        final content = msg['content'];
        if (content is String && content.isNotEmpty) return content;
        // 部分视觉模型返回分段结构
        if (content is List) {
          final buf = StringBuffer();
          for (final part in content) {
            if (part is Map && part['text'] != null) buf.write(part['text']);
          }
          if (buf.isNotEmpty) return buf.toString();
        }
        // 推理模型（如 deepseek-reasoner）正文可能放在 reasoning_content
        final reasoning = msg['reasoning_content'];
        if (reasoning is String && reasoning.isNotEmpty) return reasoning;
      }
    }
    final raw = data.toString();
    throw AiException('接口返回格式无法解析：${raw.length > 200 ? raw.substring(0, 200) : raw}');
  }
}
