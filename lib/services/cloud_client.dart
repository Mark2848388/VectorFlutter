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

  /// Модель для запросов с фото (Worker должен направлять её на vision-провайдера)
  String visionModel;

  CloudClient({
    this.baseUrl = kDefaultCloudBase,
    this.preferredModel = 'openai/gpt-oss-120b',
    this.visionModel = 'google/gemma-3-27b-it:free',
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
    required List<Map<String, dynamic>> messages,
    required String modeId,
    List<String> memories = const [],
    String? extraContext,
    bool hasImage = false,
    CancelToken? cancel,
  }) async {
    final mode = kModes[modeId] ?? kModes['fast']!;
    var sys = buildSystemPrompt(modeId, memories: memories);
    if (extraContext != null && extraContext.isNotEmpty) sys = '$sys\n\n$extraContext';

    final fullMessages = <Map<String, dynamic>>[
      {'role': 'system', 'content': sys},
      ...messages,
    ];

    final body = {
      'model': hasImage ? visionModel : preferredModel,
      'temperature': mode.temperature,
      'max_tokens': mode.maxTokens,
      'messages': fullMessages,
      if (hasImage) 'vektor': {'vision': true},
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

extension CloudTools on CloudClient {
  /// Генерация картинки на Worker (Flux). Возвращает base64 PNG/JPEG.
  Future<String> generateImage(String prompt) async {
    final b = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final resp = await http
        .post(
          Uri.parse('$b/images/generations'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer vektor'},
          body: jsonEncode({'prompt': prompt, 'steps': 6}),
        )
        .timeout(const Duration(seconds: 90));
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    if (resp.statusCode != 200) {
      final err = j['error'];
      throw Exception(err is Map ? (err['message'] ?? 'HTTP ${resp.statusCode}') : 'HTTP ${resp.statusCode}');
    }
    final data = j['data'];
    final b64 = (data is List && data.isNotEmpty) ? data[0]['b64_json'] as String? : null;
    if (b64 == null || b64.isEmpty) throw Exception('Модель не вернула изображение');
    return b64;
  }

  /// Поиск через Worker (запасной вариант)
  Future<List<Map<String, String>>> searchViaWorker(String query) async {
    final b = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final resp = await http
        .post(
          Uri.parse('$b/search'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer vektor'},
          body: jsonEncode({'query': query}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final list = (j['results'] as List?) ?? [];
    return [
      for (final e in list)
        {
          'title': e['title'].toString(),
          'url': e['url'].toString(),
          'snippet': e['snippet'].toString(),
        }
    ];
  }
}

/// Короткий разовый запрос без системного промпта режима (перевод, подготовка промпта и т.п.)
extension CloudQuick on CloudClient {
  Future<String> quick(String instruction, String input, {int maxTokens = 200}) async {
    final b = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final resp = await http
        .post(
          Uri.parse('$b/chat/completions'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer vektor'},
          body: jsonEncode({
            'model': preferredModel,
            'temperature': 0.3,
            'max_tokens': maxTokens,
            'messages': [
              {'role': 'system', 'content': instruction},
              {'role': 'user', 'content': input},
            ],
          }),
        )
        .timeout(const Duration(seconds: 40));
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final choices = j['choices'];
    if (choices is List && choices.isNotEmpty) {
      return ((choices[0]['message']?['content']) as String? ?? '').trim();
    }
    throw Exception('Пустой ответ');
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
