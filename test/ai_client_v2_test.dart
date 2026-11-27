import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmate/ai/ai_client.dart';

/// 捕获请求头与请求体并按脚本返回响应的假适配器
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<Map<String, dynamic>> bodies = [];
  final List<Map<String, dynamic>> headers = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = options.data;
    if (body is Map) bodies.add(Map<String, dynamic>.from(body));
    headers.add(Map<String, dynamic>.from(options.headers));
    return handler(options);
  }
}

ResponseBody _json(Object? payload, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Future<(AiClient, _FakeAdapter)> _client(ResponseBody Function(RequestOptions) handler) async {
  final dio = Dio();
  final adapter = _FakeAdapter(handler);
  dio.httpClientAdapter = adapter;
  return (AiClient(dio), adapter);
}

void main() {
  test('额外请求头（如 x-opencode-session）合并进 chat 请求', () async {
    final (client, adapter) = await _client((o) => _json({
          'choices': [
            {'message': {'content': 'ok'}}
          ],
        }));
    const ep = AiEndpoint(
      name: 'OpenCode',
      baseUrl: 'https://opencode.ai/zen/go/v1',
      apiKey: 'oc_sk_x',
      extraHeaders: {'x-opencode-session': 'abc-123'},
    );
    await client.chat(endpoint: ep, model: 'm', messages: [AiMessage.userText('hi')]);
    expect(adapter.headers.last['x-opencode-session'], 'abc-123');
    expect(adapter.headers.last['Authorization'], 'Bearer oc_sk_x');
  });

  test('fromJson 解析档案里的 extra_headers JSON；非法内容返回空表', () {
    final ok = AiEndpoint.fromJson({'name': 'a', 'base_url': 'u', 'api_key': 'k'},
        extraHeadersJson: '{"x-opencode-session":"sid"}');
    expect(ok.extraHeaders['x-opencode-session'], 'sid');
    final bad = AiEndpoint.fromJson({'name': 'a', 'base_url': 'u', 'api_key': 'k'},
        extraHeadersJson: 'not-json');
    expect(bad.extraHeaders, isEmpty);
    expect(AiEndpoint.parseExtraHeaders('').isEmpty, isTrue);
  });

  test('reasoning_effort 被服务端 400 拒绝 → 自动去掉后重试成功', () async {
    final (client, adapter) = await _client((o) {
      final body = o.data as Map;
      if (body.containsKey('reasoning_effort')) {
        return _json({
          'error': {'message': 'unsupported field reasoning_effort'}
        }, 400);
      }
      return _json({
        'choices': [
          {'message': {'content': 'done'}}
        ],
      });
    });
    final out = await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
      reasoningEffort: 'high',
    );
    expect(out, 'done');
    expect(adapter.bodies, hasLength(2));
    expect(adapter.bodies.last.containsKey('reasoning_effort'), isFalse,
        reason: '重试必须已去掉 reasoning_effort');
    expect(adapter.bodies.first['reasoning_effort'], 'high');
  });

  test('reasoning_effort 正常接受 → 单次请求携带该参数', () async {
    final (client, adapter) = await _client((o) => _json({
          'choices': [
            {'message': {'content': 'ok'}}
          ],
        }));
    await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
      reasoningEffort: 'medium',
    );
    expect(adapter.bodies.single['reasoning_effort'], 'medium');
  });

  test('不发送思考强度时请求体不含该字段', () async {
    final (client, adapter) = await _client((o) => _json({
          'choices': [
            {'message': {'content': 'ok'}}
          ],
        }));
    await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
    );
    expect(adapter.bodies.single.containsKey('reasoning_effort'), isFalse);
  });

  test('response_format 与 reasoning_effort 同时被拒 → 一次剥离两者重试成功', () async {
    final (client, adapter) = await _client((o) {
      final body = o.data as Map;
      if (body.containsKey('response_format') || body.containsKey('reasoning_effort')) {
        return _json({
          'error': {'message': 'unsupported fields: response_format, reasoning_effort'}
        }, 400);
      }
      return _json({
        'choices': [
          {'message': {'content': 'ok'}}
        ],
      });
    });
    final out = await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
      jsonMode: true,
      reasoningEffort: 'high',
    );
    expect(out, 'ok');
    expect(adapter.bodies, hasLength(2));
    expect(adapter.bodies.last.containsKey('response_format'), isFalse);
    expect(adapter.bodies.last.containsKey('reasoning_effort'), isFalse);
  });

  test('M-05：开思考强度时不发送 temperature（reasoning 模型兼容）', () async {
    final (client, adapter) = await _client((o) => _json({
          'choices': [
            {'message': {'content': 'ok'}}
          ],
        }));
    await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
      temperature: 0.7,
      reasoningEffort: 'high',
    );
    expect(adapter.bodies.single.containsKey('temperature'), isFalse);
  });

  test('M-05：错误点名 temperature → 剥离后重试成功', () async {
    final (client, adapter) = await _client((o) {
      final body = o.data as Map;
      if (body.containsKey('temperature')) {
        return _json({
          'error': {'message': 'temperature is not supported for this model'}
        }, 400);
      }
      return _json({
        'choices': [
          {'message': {'content': 'ok'}}
        ],
      });
    });
    final out = await client.chat(
      endpoint: const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'),
      model: 'm',
      messages: [AiMessage.userText('hi')],
      temperature: 0.7,
    );
    expect(out, 'ok');
    expect(adapter.bodies, hasLength(2));
    expect(adapter.bodies.last.containsKey('temperature'), isFalse);
  });

  test('fetchModels 解析 OpenAI 格式并排序', () async {
    final (client, _) = await _client((o) => _json({
          'data': [
            {'id': 'glm-5.3'},
            {'id': 'deepseek-v4'},
            {'id': 'kimi-k3'},
          ],
        }));
    final ep = const AiEndpoint(
      name: 'OpenCode',
      baseUrl: 'https://opencode.ai/zen/go/v1/',
      apiKey: 'k',
      extraHeaders: {'x-opencode-session': 'sid'},
    );
    final models = await client.fetchModels(ep);
    expect(models, ['deepseek-v4', 'glm-5.3', 'kimi-k3']);
  });

  test('L-02：重复模型 id 去重（Dropdown value 断言保护）', () async {
    final (client, _) = await _client((o) => _json({
          'data': [
            {'id': 'glm-5.3'},
            {'id': 'glm-5.3'},
            {'id': 'deepseek-v4'},
          ],
        }));
    final models = await client.fetchModels(
        const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k'));
    expect(models, ['deepseek-v4', 'glm-5.3']);
  });

  test('fetchModels 返回畸形数据 → 抛 AiException', () async {
    final (client, _) = await _client((o) => _json({'unexpected': true}));
    await expectLater(
      client.fetchModels(
          const AiEndpoint(name: 't', baseUrl: 'https://api.test', apiKey: 'k')),
      throwsA(isA<AiException>()),
    );
  });
}
