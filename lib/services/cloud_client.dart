import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/modes.dart';

const String kDefaultCloudBase = 'https://throbbing-grass-315c.claudebote8.workers.dev';

class CloudReply {
  final String text;
  final String? provider;
  final String? model;
  final int elapsedMs;

  CloudReply({
    required this.text,
    this.provider,
    this.model,
    required this.elapsedMs,
  });
}

class CloudClient {
  String baseUrl;
  String preferredModel;

  CloudClient({
    this.baseUrl = kDefaultCloudBase,
    this.preferredModel = 'openai/gpt-oss-120b',
  });

  Uri get _chatUri {
    final b = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$b/chat/completions');
  }

  Uri get _rootUri => Uri.parse(baseUrl.replaceAll(RegExp(r'/+$'), ''));

  Future<Map<String, dynamic>> status() async {
    try {
      final r = await http.get(_rootUri).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        return jsonDecode(r.body) as Map<String, dynamic>;
      }
      return {'ok': false, 'error': 'HTTP ${r.statusCode}'};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  /// OpenAI-compatible chat completions through the FREE_ONLY Worker.
  Future<CloudReply> chat({
    required List<Map<String, String>> messages,
    required String modeId,
    List<String> memories = const [],
    CancelToken? cancel,
  }) async {
    final mode = kModes[modeId] ?? kModes['fast']!;
    final sys = buildSystemPrompt(modeId, memories: memories);

    final fullMessages = <Map<String, String>>[
      {'role': 'system', 'content': sys},
      ...messages,
    ];

    final body = {
      'model': preferredModel,
      'temperature': mode.temperature,
      'max_tokens': mode.maxTokens,
      'messages': fullMessages,
    };

    final started = DateTime.now();
    http.Response resp;
    try {
      resp = await http
          .post(
            _chatUri,
            headers: {
              'content-type': 'application/json',
              'authorization': 'Bearer vektor',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      throw Exception('Таймаут: облако не ответило за 90 секунд');
    }
    if (cancel?.isCancelled == true) throw CancelledException();
    final elapsed = DateTime.now().difference(started).inMilliseconds;

    Map<String, dynamic> j = {};
    try {
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map<String, dynamic>) j = decoded;
    } catch (_) {
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      throw Exception('Облако вернуло не JSON');
    }
    if (resp.statusCode != 200) {
      final err = j['error'];
      final msg = err is Map
          ? (err['message'] ?? 'HTTP ${resp.statusCode}')
          : (err?.toString() ?? 'HTTP ${resp.statusCode}');
      throw Exception(msg);
    }

    final choices = j['choices'];
    if (choices is! List || choices.isEmpty) {
      throw Exception('Пустой ответ от модели');
    }
    final first = choices[0];
    final message = first is Map ? first['message'] : null;
    final content = (message is Map ? message['content'] : null) as String? ?? '';
    final vektor = j['vektor'] is Map ? j['vektor'] as Map : null;
    return CloudReply(
      text: content.trim(),
      provider: vektor?['provider']?.toString() ?? j['provider']?.toString(),
      model: vektor?['model']?.toString() ?? preferredModel,
      elapsedMs: elapsed,
    );
  }
}

class CancelledException implements Exception {
  @override
  String toString() => 'Отменено';
}

class CancelToken {
  bool isCancelled = false;
  void cancel() => isCancelled = true;
}
