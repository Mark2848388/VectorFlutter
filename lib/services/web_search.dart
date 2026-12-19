import 'dart:convert';
import 'package:http/http.dart' as http;

class SearchHit {
  final String title;
  final String url;
  final String snippet;
  SearchHit(this.title, this.url, this.snippet);

  Map<String, String> toMap() => {'title': title, 'url': url, 'snippet': snippet};
}

/// Бесплатный поиск без ключей: DuckDuckGo (HTML) → запасной вариант Wikipedia.
class WebSearch {
  static const _ua =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36';

  static final _triggers = RegExp(
    r'(найди в интернете|найди в сети|поищи|погугли|загугли|в интернете|последние новости|курс (доллара|евро|биткоина)|погода в|погода на|что нового в)',
    caseSensitive: false,
  );

  static bool looksLikeSearch(String text) => _triggers.hasMatch(text);

  static String cleanQuery(String text) {
    return text
        .replaceAll(RegExp(r'(найди|поищи|погугли|загугли)( мне)?( в интернете| в сети)?', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<List<SearchHit>> search(String query, {int limit = 5}) async {
    final q = cleanQuery(query).isEmpty ? query : cleanQuery(query);
    try {
      final r = await _ddg(q, limit);
      if (r.isNotEmpty) return r;
    } catch (_) {}
    try {
      return await _wiki(q, limit);
    } catch (_) {
      return [];
    }
  }

  Future<List<SearchHit>> _ddg(String q, int limit) async {
    final resp = await http
        .post(
          Uri.parse('https://html.duckduckgo.com/html/'),
          headers: {'user-agent': _ua, 'content-type': 'application/x-www-form-urlencoded'},
          body: {'q': q, 'kl': 'ru-ru'},
        )
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return [];
    final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final out = <SearchHit>[];
    final block = RegExp(
      r'class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>.*?class="result__snippet"[^>]*>(.*?)</a>',
      dotAll: true,
    );
    for (final m in block.allMatches(html)) {
      var url = _decodeHtml(m.group(1) ?? '');
      final uddg = RegExp(r'uddg=([^&]+)').firstMatch(url);
      if (uddg != null) url = Uri.decodeComponent(uddg.group(1)!);
      if (url.startsWith('//')) url = 'https:$url';
      final title = _strip(m.group(2) ?? '');
      final snip = _strip(m.group(3) ?? '');
      if (title.isEmpty || !url.startsWith('http')) continue;
      out.add(SearchHit(title, url, snip));
      if (out.length >= limit) break;
    }
    return out;
  }

  Future<List<SearchHit>> _wiki(String q, int limit) async {
    final uri = Uri.https('ru.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': q,
      'srlimit': '$limit',
      'format': 'json',
      'origin': '*',
    });
    final resp = await http.get(uri).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final list = (j['query']?['search'] as List?) ?? [];
    return [
      for (final e in list)
        SearchHit(
          e['title'].toString(),
          'https://ru.wikipedia.org/wiki/${Uri.encodeComponent(e['title'].toString().replaceAll(' ', '_'))}',
          _strip(e['snippet'].toString()),
        )
    ];
  }

  static String _strip(String s) => _decodeHtml(s.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _decodeHtml(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');

  /// Текст для подстановки в запрос к модели
  static String toContext(List<SearchHit> hits) {
    final b = StringBuffer('Результаты поиска в интернете (используй их, ссылайся на номера [1], [2]…):\n');
    for (var i = 0; i < hits.length; i++) {
      b.writeln('[${i + 1}] ${hits[i].title} — ${hits[i].snippet} (${hits[i].url})');
    }
    return b.toString();
  }
}
