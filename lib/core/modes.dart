/// Режимы мышления Вектора (как в оригинале)
class VektorMode {
  final String id;
  final String title;
  final double temperature;
  final int maxTokens;
  final String systemPrompt;

  const VektorMode({
    required this.id,
    required this.title,
    required this.temperature,
    required this.maxTokens,
    required this.systemPrompt,
  });
}

const String kBaseSystem =
    'Ты — Вектор, личный ИИ-ассистент. Отвечай по-русски, если не просят иначе. '
    'Используй корректную Markdown-разметку: заголовки, таблицы, списки и fenced code blocks. '
    'Не удаляй символы #, *, _, \$, %, <, > и другие спецсимволы из кода или данных.';

const Map<String, VektorMode> kModes = {
  'fast': VektorMode(
    id: 'fast',
    title: 'Быстрый',
    temperature: 0.6,
    maxTokens: 700,
    systemPrompt: 'Отвечай кратко и по делу.',
  ),
  'think': VektorMode(
    id: 'think',
    title: 'Думающий',
    temperature: 0.4,
    maxTokens: 2500,
    systemPrompt: 'Рассуждай по шагам, затем дай чёткий итог. Проверяй себя.',
  ),
  'voice': VektorMode(
    id: 'voice',
    title: 'Разговорный',
    temperature: 0.5,
    maxTokens: 500,
    systemPrompt:
        'Это голосовой диалог: отвечай как в живой беседе, 1–3 коротких предложения, без markdown, списков и кода.',
  ),
  'study': VektorMode(
    id: 'study',
    title: 'Учёба',
    temperature: 0.4,
    maxTokens: 3000,
    systemPrompt:
        'Ты — терпеливый репетитор: объясняй по шагам с примерами, затем задай 1–2 проверочных вопроса; '
        'тесты и карточки оформляй списками и таблицами.',
  ),
  'deep': VektorMode(
    id: 'deep',
    title: 'Глубокий',
    temperature: 0.3,
    maxTokens: 6000,
    systemPrompt: 'Сделай подробный разбор: допущения, варианты, риски, вывод.',
  ),
  'code': VektorMode(
    id: 'code',
    title: 'VKTR Code',
    temperature: 0.2,
    maxTokens: 6000,
    systemPrompt:
        'Ты — senior software engineer. Пиши production-quality код: корректная архитектура, '
        'читаемые имена, типизация где уместно, обработка ошибок, безопасность, тестируемость. '
        'Сначала краткий план, затем полный рабочий код, затем тесты и самопроверка. '
        'Не выдумывай результаты запуска тестов.',
  ),
};

String buildSystemPrompt(String modeId, {List<String> memories = const []}) {
  final m = kModes[modeId] ?? kModes['fast']!;
  final buf = StringBuffer(kBaseSystem);
  buf.write(' ');
  buf.write(m.systemPrompt);
  if (memories.isNotEmpty) {
    buf.write('\nИз долговременной памяти:\n');
    for (final t in memories) {
      buf.write('- $t\n');
    }
  }
  return buf.toString();
}
