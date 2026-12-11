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
    final req = http.Request('POST', _chatUri)
      ..headers.addAll({
        'content-type': 'application/json',
        'authorization': 'Bearer vektor',
      })
      ..body = jsonEncode(body);

    final client = http.Client();
    try {
      final streamed = await client.send(req).timeout(const Duration(seconds: 90));
      if (cancel?.isCancelled == true) throw Exception('Отменено');

      final resp = await http.Response.fromStream(streamed);
      final elapsed = DateTime.now().difference(started).inMilliseconds;

      final j = jsonDecode(resp.body) as Map<String, dynamic>? ?? {};
      if (resp.statusCode != 200) {
        final msg = (j['error'] is Map)
            ? (j['error']['message'] ?? 'HTTP ${resp.statusCode}')
            : (j['error']?.toString() ?? 'HTTP ${resp.statusCode}');
        throw Exception(msg);
      }

      final choices = j['choices'] as List?;
      if (choices == null || choices.isEmpty) {
        throw Exception('Пустой ответ от модели');
      }
      final content = choices[0]['message']?['content'] as String? ?? '';
      final vektor = j['vektor'] as Map<String, dynamic>?;
      return CloudReply(
        text: content.trim(),
        provider: vektor?['provider']?.toString() ?? j['provider']?.toString(),
        model: vektor?['model']?.toString() ?? preferredModel,
        elapsedMs: elapsed,
      );
    } finally {
      client.close();
    }
  }
}

class CancelToken {
  bool isCancelled = false;
  void cancel() => isCancelled = true;
}
