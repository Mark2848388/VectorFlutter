/// VEKTOR Local Adaptive Model
/// Pure Dart. No servers. Learns from user interactions and feedback.
/// Uses bag-of-words + character n-grams similarity + growing knowledge base.
library;

import 'dart:convert';
import 'dart:math';
import 'package:collection/collection.dart';

class KnowledgeEntry {
  final String id;
  final String query;
  final String response;
  final List<String> tags;
  int score; // how often confirmed / liked
  final DateTime createdAt;
  DateTime lastUsed;

  KnowledgeEntry({
    required this.id,
    required this.query,
    required this.response,
    this.tags = const [],
    this.score = 1,
    DateTime? createdAt,
    DateTime? lastUsed,
  })  : createdAt = createdAt ?? DateTime.now(),
        lastUsed = lastUsed ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'query': query,
        'response': response,
        'tags': tags,
        'score': score,
        'createdAt': createdAt.toIso8601String(),
        'lastUsed': lastUsed.toIso8601String(),
      };

  factory KnowledgeEntry.fromJson(Map<String, dynamic> j) => KnowledgeEntry(
        id: j['id'] as String,
        query: j['query'] as String,
        response: j['response'] as String,
        tags: (j['tags'] as List?)?.cast<String>() ?? [],
        score: j['score'] as int? ?? 1,
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
        lastUsed: DateTime.tryParse(j['lastUsed'] as String? ?? '') ?? DateTime.now(),
      );
}

class LocalVektorModel {
  final List<KnowledgeEntry> _kb = [];
  final Map<String, int> _wordFreq = {}; // global for idf-ish
  final Random _rng = Random();

  // Base personality & templates (pure code)
  static const List<String> _greetings = [
    'Привет! Я Вектор — локальная модель. Учусь только на наших разговорах.',
    'Здравствуй. Я работаю полностью на устройстве и запоминаю то, чему ты меня учишь.',
    'Привет! Готов учиться у тебя. Что расскажешь?',
  ];

  static const List<String> _fallbacks = [
    'Интересно. Расскажи подробнее — так я лучше запомню.',
    'Пока у меня мало данных на эту тему. Можешь объяснить своими словами?',
    'Я ещё учусь. Если это важно — напиши правильный ответ, и я запомню.',
    'Хм. Давай разберёмся вместе. Что именно тебя интересует?',
  ];

  static const Map<String, List<String>> _rulePatterns = {
    r'(привет|здравствуй|хай|hello|hi)\b': [
      'Привет! Рад тебя видеть. Чем займёмся?',
      'Здравствуй! Я Вектор. Готов помочь или просто поболтать.',
    ],
    r'(как дела|как ты|что нового)': [
      'Отлично — учусь на каждом нашем сообщении. А у тебя как?',
      'Всё хорошо. Память растёт, модель становится умнее. Расскажи о себе.',
    ],
    r'(кто ты|что ты|представься)': [
      'Я Вектор 6.0 — полностью локальная адаптивная модель. '
          'Не хожу на серверы за ответами. Учусь только на том, что ты мне говоришь '
          'и как оцениваешь мои ответы.',
      'Меня зовут Вектор. Я живу прямо на твоём устройстве и запоминаю наши разговоры.',
    ],
    r'(спасибо|благодарю|thx|thanks)': [
      'Всегда пожалуйста! Это помогает мне становиться лучше.',
      'Рад помочь. Если что-то не так — поправь меня, я запомню.',
    ],
    r'(пока|до свидания|bye|exit)': [
      'До встречи! Я сохраню всё, чему ты меня научил.',
      'Пока. Возвращайся — память никуда не денется.',
    ],
  };

  List<KnowledgeEntry> get knowledgeBase => List.unmodifiable(_kb);
  int get size => _kb.length;

  void loadFromJson(String jsonStr) {
    try {
      final list = jsonDecode(jsonStr) as List;
      _kb.clear();
      for (final item in list) {
        _kb.add(KnowledgeEntry.fromJson(item as Map<String, dynamic>));
      }
      _rebuildFreq();
    } catch (_) {}
  }

  String exportJson() => jsonEncode(_kb.map((e) => e.toJson()).toList());

  void _rebuildFreq() {
    _wordFreq.clear();
    for (final e in _kb) {
      for (final w in _tokenize('${e.query} ${e.response}')) {
        _wordFreq[w] = (_wordFreq[w] ?? 0) + 1;
      }
    }
  }

  List<String> _tokenize(String text) {
    final lower = text.toLowerCase().replaceAll(RegExp(r'[^\wа-яё\s]'), ' ');
    return lower.split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
  }

  Set<String> _ngrams(String text, int n) {
    final cleaned = text.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final res = <String>{};
    for (var i = 0; i <= cleaned.length - n; i++) {
      res.add(cleaned.substring(i, i + n));
    }
    return res;
  }

  double _similarity(String a, String b) {
    final ta = _tokenize(a);
    final tb = _tokenize(b);
    if (ta.isEmpty || tb.isEmpty) return 0.0;

    // Jaccard on words
    final setA = ta.toSet();
    final setB = tb.toSet();
    final inter = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    double jaccard = union == 0 ? 0.0 : inter / union;

    // Character 3-grams
    final ngA = _ngrams(a, 3);
    final ngB = _ngrams(b, 3);
    final ngInter = ngA.intersection(ngB).length;
    final ngUnion = ngA.union(ngB).length;
    double ngramSim = ngUnion == 0 ? 0.0 : ngInter / ngUnion;

    // Weighted
    return 0.55 * jaccard + 0.45 * ngramSim;
  }

  /// Main generation entry point.
  Future<ModelReply> generate(String userText, {String? mode}) async {
    final text = userText.trim();
    if (text.isEmpty) {
      return ModelReply(reply: 'Напиши что-нибудь — я отвечу и, возможно, чему-то научусь.');
    }

    // 1. Hard rules first
    for (final entry in _rulePatterns.entries) {
      if (RegExp(entry.key, caseSensitive: false).hasMatch(text)) {
        final variants = entry.value;
        return ModelReply(
          reply: variants[_rng.nextInt(variants.length)],
          source: 'rule',
          confidence: 0.95,
        );
      }
    }

    // 2. Retrieval from knowledge base
    if (_kb.isNotEmpty) {
      final scored = <({KnowledgeEntry e, double s})>[];
      for (final e in _kb) {
        final s = _similarity(text, e.query) * (1.0 + log(1 + e.score) * 0.15);
        if (s > 0.18) scored.add((e: e, s: s));
      }
      scored.sort((a, b) => b.s.compareTo(a.s));

      if (scored.isNotEmpty && scored.first.s > 0.28) {
        final best = scored.first.e;
        best.lastUsed = DateTime.now();
        best.score += 1;
        // Soft paraphrase feel
        final reply = _maybeVary(best.response);
        return ModelReply(
          reply: reply,
          source: 'memory',
          confidence: scored.first.s.clamp(0.0, 0.99),
          matchedId: best.id,
        );
      }
    }

    // 3. Mode-specific short answers
    if (mode == 'voice') {
      return ModelReply(
        reply: _fallbacks[_rng.nextInt(_fallbacks.length)],
        source: 'fallback',
        confidence: 0.3,
      );
    }

    // 4. Teachable fallback — invite learning
    final invite = _fallbacks[_rng.nextInt(_fallbacks.length)];
    return ModelReply(
      reply: '$invite\n\n'
          '💡 Подсказка: если хочешь, чтобы я запомнил правильный ответ — '
          'напиши его в формате:\n'
          '«Запомни: [твой вопрос] → [правильный ответ]»',
      source: 'fallback',
      confidence: 0.25,
    );
  }

  String _maybeVary(String response) {
    // Very light variation to feel less robotic
    if (response.length < 40 || _rng.nextDouble() > 0.3) return response;
    return response;
  }

  /// Explicit teaching: user says "Запомни: вопрос → ответ"
  bool tryLearnFromCommand(String text) {
    final m = RegExp(
      r'запомни[:\s]+(.+?)\s*(?:→|->|=>|=)\s*(.+)',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (m == null) return false;
    final q = m.group(1)!.trim();
    final a = m.group(2)!.trim();
    if (q.isEmpty || a.isEmpty) return false;
    teach(q, a);
    return true;
  }

  void teach(String query, String response, {List<String> tags = const []}) {
    // Avoid exact duplicates
    final existing = _kb.firstWhereOrNull(
      (e) => e.query.toLowerCase() == query.toLowerCase(),
    );
    if (existing != null) {
      existing.score += 2;
      return;
    }
    final id = 'k_${DateTime.now().millisecondsSinceEpoch}_${_rng.nextInt(9999)}';
    _kb.add(KnowledgeEntry(
      id: id,
      query: query,
      response: response,
      tags: tags,
      score: 3,
    ));
    _rebuildFreq();
  }

  /// Positive / negative feedback on previous answer
  void feedback(String? matchedId, {required bool positive}) {
    if (matchedId == null) return;
    final e = _kb.firstWhereOrNull((x) => x.id == matchedId);
    if (e == null) return;
    if (positive) {
      e.score += 2;
    } else {
      e.score = max(0, e.score - 3);
      if (e.score <= 0) _kb.remove(e);
    }
  }

  /// Learn from a full turn when user continues the conversation naturally
  void observeTurn(String user, String assistant) {
    if (user.length < 8 || assistant.length < 12) return;
    // Only store if it looks like a useful pair
    if (_similarity(user, assistant) > 0.7) return; // too similar = not useful
    teach(user, assistant, tags: ['auto']);
  }

  String greeting() => _greetings[_rng.nextInt(_greetings.length)];
}

class ModelReply {
  final String reply;
  final String source; // rule | memory | fallback
  final double confidence;
  final String? matchedId;

  ModelReply({
    required this.reply,
    this.source = 'fallback',
    this.confidence = 0.0,
    this.matchedId,
  });
}
