import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../core/local_model.dart';
import '../core/memory.dart';
import '../core/modes.dart';
import 'cloud_client.dart';

enum EngineMode { cloud, local, hybrid }

/// Thinking step shown in UI (like original "Думаю" timeline)
class ThinkStep {
  final String title;
  final String? detail;
  final bool done;
  final bool active;

  ThinkStep({
    required this.title,
    this.detail,
    this.done = false,
    this.active = false,
  });

  ThinkStep copyWith({String? title, String? detail, bool? done, bool? active}) =>
      ThinkStep(
        title: title ?? this.title,
        detail: detail ?? this.detail,
        done: done ?? this.done,
        active: active ?? this.active,
      );
}

class VektorService {
  final VektorStore store = VektorStore();
  final LocalVektorModel localModel = LocalVektorModel();
  final CloudClient cloud = CloudClient();
  final _uuid = const Uuid();

  ChatSession? currentSession;
  List<ChatMessage> messages = [];
  bool ready = false;

  /// Primary = cloud (Worker), local is beta
  EngineMode engineMode = EngineMode.cloud;
  String currentModeId = 'think';

  // Live thinking UI
  List<ThinkStep> thinkingSteps = [];
  bool isThinking = false;
  CancelToken? _cancel;

  /// Вызывается при любом изменении состояния (для живого обновления UI)
  void Function()? onUpdate;
  void _notify() => onUpdate?.call();

  Future<void> init() async {
    await store.init();
    final prefs = await SharedPreferences.getInstance();
    currentModeId = prefs.getString('vk_mode') ?? 'think';
    final eng = prefs.getString('vk_engine') ?? 'cloud';
    engineMode = EngineMode.values.firstWhere(
      (e) => e.name == eng,
      orElse: () => EngineMode.cloud,
    );
    final base = prefs.getString('vk_cloud_base');
    if (base != null && base.isNotEmpty) cloud.baseUrl = base;

    final savedKb = prefs.getString('vk_kb');
    if (savedKb != null && savedKb.isNotEmpty) {
      localModel.loadFromJson(savedKb);
    }

    final sessions = await store.listSessions();
    if (sessions.isEmpty) {
      currentSession = await store.createSession(title: 'Главный чат', mode: currentModeId);
    } else {
      currentSession = sessions.first;
      currentModeId = currentSession!.mode;
    }
    messages = await store.getMessages(currentSession!.id);

    if (messages.isEmpty) {
      final welcome = ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: 'Привет! Я **Vektor**. Чем займёмся?',
        ts: DateTime.now(),
        meta: {'source': 'system', 'provider': 'Vektor'},
      );
      await store.addMessage(currentSession!.id, welcome);
      messages.add(welcome);
    }
    ready = true;
  }

  Future<void> setMode(String modeId) async {
    if (!kModes.containsKey(modeId)) return;
    currentModeId = modeId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vk_mode', modeId);
    if (currentSession != null) {
      currentSession!.mode = modeId;
      await store.updateSession(currentSession!);
    }
  }

  Future<void> setEngineMode(EngineMode m) async {
    engineMode = m;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vk_engine', m.name);
  }

  Future<void> _persistKb() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vk_kb', localModel.exportJson());
  }

  void cancel() {
    _cancel?.cancel();
    isThinking = false;
    thinkingSteps = [];
    _notify();
  }

  void _setSteps(List<ThinkStep> steps) {
    thinkingSteps = steps;
    _notify();
  }

  /// Добавляет сообщение в текущий чат и сохраняет в БД
  Future<void> addLocalMessage(ChatMessage msg) async {
    final s = currentSession;
    if (s != null) await store.addMessage(s.id, msg);
    messages.add(msg);
    _notify();
  }

  Future<ChatMessage> send(String text) async {
    final session = currentSession!;
    final userMsg = ChatMessage(
      id: _uuid.v4(),
      role: 'user',
      content: text,
      ts: DateTime.now(),
    );
    await store.addMessage(session.id, userMsg);
    messages.add(userMsg);
    _notify();

    if (localModel.tryLearnFromCommand(text)) {
      final reply = ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: '✅ Запомнил в локальную модель (бета).',
        ts: DateTime.now(),
        meta: {'source': 'local_teach', 'provider': 'LocalBeta'},
      );
      await store.addMessage(session.id, reply);
      messages.add(reply);
      await _persistKb();
      return reply;
    }

    isThinking = true;
    final cancelToken = CancelToken();
    _cancel = cancelToken;
    _notify();

    final history = <Map<String, String>>[];
    for (final m in messages) {
      if (m.role == 'user' || m.role == 'assistant') {
        final src = m.meta?['source'];
        if (src == 'system' || src == 'zip' || src == 'image') continue;
        history.add({'role': m.role, 'content': m.content});
      }
    }
    if (history.isEmpty || history.last['content'] != text) {
      history.add({'role': 'user', 'content': text});
    }

    try {
      _setSteps([
        ThinkStep(title: 'Читаю запрос', detail: 'Подбираю объяснение под ${kModes[currentModeId]?.title ?? currentModeId}', active: true),
        ThinkStep(title: 'Смотрю в памяти', detail: 'Ищу релевантное…'),
        ThinkStep(title: 'Выбираю бесплатную модель и пишу ответ', detail: 'Отправляю запрос…'),
      ]);

      await Future.delayed(const Duration(milliseconds: 280));
      if (cancelToken.isCancelled) throw CancelledException();

      final memHits = await store.searchMemory(text, k: 5);
      final memTexts = memHits.map((e) => e.text).toList();

      _setSteps([
        ThinkStep(title: 'Читаю запрос', detail: 'Готово', done: true),
        ThinkStep(
          title: 'Смотрю в памяти',
          detail: memTexts.isEmpty ? 'Ничего подходящего' : 'Нашёл ${memTexts.length}',
          done: true,
        ),
        ThinkStep(title: 'Выбираю бесплатную модель и пишу ответ', detail: 'Отправляю запрос…', active: true),
      ]);

      ChatMessage assistantMsg;

      if (engineMode == EngineMode.local) {
        final r = await localModel.generate(text, mode: currentModeId);
        assistantMsg = ChatMessage(
          id: _uuid.v4(),
          role: 'assistant',
          content: r.reply,
          ts: DateTime.now(),
          meta: {
            'source': 'local',
            'provider': 'LocalBeta',
            'confidence': r.confidence,
            'matchedId': r.matchedId,
            'elapsed_ms': 0,
          },
        );
      } else {
        try {
          final reply = await cloud.chat(
            messages: history,
            modeId: currentModeId,
            memories: memTexts,
            cancel: cancelToken,
          );
          assistantMsg = ChatMessage(
            id: _uuid.v4(),
            role: 'assistant',
            content: reply.text,
            ts: DateTime.now(),
            meta: {
              'source': 'cloud',
              'provider': reply.provider ?? 'Cloud',
              'model': reply.model,
              'elapsed_ms': reply.elapsedMs,
            },
          );
          if (reply.text.length > 40) {
            localModel.observeTurn(text, reply.text);
            await _persistKb();
          }
        } on CancelledException {
          rethrow;
        } catch (e) {
          if (engineMode == EngineMode.hybrid) {
            _setSteps([
              ThinkStep(title: 'Читаю запрос', done: true),
              ThinkStep(title: 'Смотрю в памяти', done: true),
              ThinkStep(title: 'Облако недоступно', detail: '$e', done: true),
              ThinkStep(title: 'Локальная бета-модель', detail: 'Отвечаю офлайн…', active: true),
            ]);
            final r = await localModel.generate(text, mode: currentModeId);
            assistantMsg = ChatMessage(
              id: _uuid.v4(),
              role: 'assistant',
              content: '⚠️ Облако недоступно, ответила локальная бета:\n\n${r.reply}',
              ts: DateTime.now(),
              meta: {
                'source': 'local_fallback',
                'provider': 'LocalBeta',
                'error': e.toString(),
              },
            );
          } else {
            rethrow;
          }
        }
      }

      if (cancelToken.isCancelled) throw CancelledException();
      await store.addMessage(session.id, assistantMsg);
      messages.add(assistantMsg);

      if (session.title == 'Новый чат' || session.title == 'Главный чат') {
        session.title = text.length > 40 ? '${text.substring(0, 37)}…' : text;
        await store.updateSession(session);
      }

      return assistantMsg;
    } finally {
      isThinking = false;
      thinkingSteps = [];
      _cancel = null;
      _notify();
    }
  }


  Future<ChatMessage> analyzeImage(Uint8List bytes, {String mimeType = 'image/jpeg', String prompt = 'Опиши изображение и помоги мне с ним.'}) async {
    final session = currentSession!;
    final encoded = base64Encode(bytes);
    final user = ChatMessage(id: _uuid.v4(), role: 'user', content: '![Прикреплённое фото](data:$mimeType;base64,$encoded)\n\n$prompt', ts: DateTime.now(), meta: {'source': 'image'});
    await store.addMessage(session.id, user); messages.add(user); _notify();
    isThinking = true; _notify();
    try {
      final answer = await cloud.analyzeImage(bytes: bytes, mimeType: mimeType, prompt: prompt);
      final reply = ChatMessage(id: _uuid.v4(), role: 'assistant', content: answer, ts: DateTime.now(), meta: {'source': 'vision', 'provider': 'Cloudflare Workers AI'});
      await store.addMessage(session.id, reply); messages.add(reply); return reply;
    } finally { isThinking = false; _notify(); }
  }

  Future<ChatMessage> generateImage(String prompt) async {
    final session = currentSession!;
    final user = ChatMessage(id: _uuid.v4(), role: 'user', content: 'Создай изображение: $prompt', ts: DateTime.now());
    await store.addMessage(session.id, user); messages.add(user); isThinking = true; _notify();
    try {
      final dataUrl = await cloud.generateImage(prompt);
      final reply = ChatMessage(id: _uuid.v4(), role: 'assistant', content: '![Сгенерированное изображение]($dataUrl)', ts: DateTime.now(), meta: {'source': 'image_generation', 'provider': 'Cloudflare Workers AI'});
      await store.addMessage(session.id, reply); messages.add(reply); return reply;
    } finally { isThinking = false; _notify(); }
  }

  Future<ChatMessage> searchWeb(String query) async {
    final session = currentSession!;
    final user = ChatMessage(id: _uuid.v4(), role: 'user', content: 'Найди в интернете: $query', ts: DateTime.now());
    await store.addMessage(session.id, user); messages.add(user); isThinking = true; _notify();
    try {
      final results = await cloud.searchWeb(query);
      final text = results.isEmpty ? 'По запросу ничего не найдено.' : results.asMap().entries.map((e) => '**${e.key + 1}. ${e.value['title'] ?? 'Без названия'}**\n\n${e.value['snippet'] ?? ''}\n\n[Открыть источник](${e.value['url']})').join('\n\n---\n\n');
      final reply = ChatMessage(id: _uuid.v4(), role: 'assistant', content: text, ts: DateTime.now(), meta: {'source': 'web_search', 'provider': 'DuckDuckGo'});
      await store.addMessage(session.id, reply); messages.add(reply); return reply;
    } finally { isThinking = false; _notify(); }
  }

  Future<void> feedbackOnLast({required bool positive}) async {
    final last = messages.lastWhere(
      (m) => m.role == 'assistant',
      orElse: () => messages.last,
    );
    final matchedId = last.meta?['matchedId'] as String?;
    localModel.feedback(matchedId, positive: positive);
    await _persistKb();
  }

  Future<ChatSession> newChat({String? mode}) async {
    final m = mode ?? currentModeId;
    currentSession = await store.createSession(
      title: kModes[m]?.title ?? 'Новый чат',
      mode: m,
    );
    currentModeId = m;
    messages = [];
    final welcome = ChatMessage(
      id: _uuid.v4(),
      role: 'assistant',
      content: m == 'code'
          ? 'Режим **VKTR Code**. Пиши задачу — дам план, код и самопроверку.'
          : m == 'study'
              ? 'Режим **Учёба**. Объясню по шагам и проверю вопросами.'
              : 'Новый чат. Режим: **${kModes[m]?.title ?? m}**.',
      ts: DateTime.now(),
      meta: {'source': 'system'},
    );
    await store.addMessage(currentSession!.id, welcome);
    messages.add(welcome);
    return currentSession!;
  }

  Future<void> switchSession(ChatSession s) async {
    currentSession = s;
    currentModeId = s.mode;
    messages = await store.getMessages(s.id);
  }

  Future<List<ChatSession>> listSessions() => store.listSessions();

  Future<void> deleteSession(String id) async {
    await store.deleteSession(id);
    if (currentSession?.id == id) {
      final list = await store.listSessions();
      if (list.isEmpty) {
        await newChat();
      } else {
        await switchSession(list.first);
      }
    }
  }

  Future<XFile> createExportZip() async {
    final archive = Archive();
    final now = DateTime.now().toIso8601String().replaceAll(':', '-');

    final kbJson = localModel.exportJson();
    final kbBytes = utf8.encode(kbJson);
    archive.addFile(ArchiveFile('knowledge_base.json', kbBytes.length, kbBytes));

    final sessions = await store.listSessions();
    final summary = {
      'exportedAt': DateTime.now().toIso8601String(),
      'engine': engineMode.name,
      'mode': currentModeId,
      'localModelSize': localModel.size,
      'cloud': cloud.baseUrl,
      'sessions': sessions.map((s) => s.toMap()).toList(),
    };
    final summaryStr = const JsonEncoder.withIndent('  ').convert(summary);
    final summaryBytes = utf8.encode(summaryStr);
    archive.addFile(ArchiveFile('sessions_summary.json', summaryBytes.length, summaryBytes));

    if (currentSession != null) {
      final msgs = messages.map((m) => {
            'role': m.role,
            'content': m.content,
            'ts': m.ts.toIso8601String(),
            'meta': m.meta,
          }).toList();
      final chatStr = const JsonEncoder.withIndent('  ').convert({
        'session': currentSession!.toMap(),
        'messages': msgs,
      });
      final chatBytes = utf8.encode(chatStr);
      archive.addFile(ArchiveFile('current_chat.json', chatBytes.length, chatBytes));
    }

    final readme = 'VEKTOR Export\nДата: $now\nДвижок: ${engineMode.name}\nЛокальных знаний: ${localModel.size}\n';
    final readmeBytes = utf8.encode(readme);
    archive.addFile(ArchiveFile('README.txt', readmeBytes.length, readmeBytes));

    final zipData = Uint8List.fromList(ZipEncoder().encode(archive)!);
    return XFile.fromData(
      zipData,
      mimeType: 'application/zip',
      name: 'vektor_export_$now.zip',
    );
  }

  Future<void> shareZip(XFile file) async {
    await Share.shareXFiles(
      [file],
      fileNameOverrides: [file.name],
      text: 'Экспорт Вектор',
    );
  }
}
