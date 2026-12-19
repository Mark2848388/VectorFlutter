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
import 'image_gen.dart';
import 'web_search.dart';
import 'voice_service.dart';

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
  final WebSearch _search = WebSearch();
  final VoiceService voice = VoiceService();
  bool webSearchOn = false;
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
    engineMode = EngineMode.cloud;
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
    messages = _visible(await store.getMessages(currentSession!.id));

    if (messages.isEmpty) {
      final welcome = ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: 'Привет! Я **Vektor**. Спрашивай о чём угодно, пришли фото, попроси нарисовать картинку или найти что-то в интернете.',
        ts: DateTime.now(),
        meta: {'source': 'system'},
      );
      await store.addMessage(currentSession!.id, welcome);
      messages.add(welcome);
    }
    ready = true;
  }

  /// Скрываем старые служебные сообщения прошлых версий
  List<ChatMessage> _visible(List<ChatMessage> list) => list
      .where((m) => !(m.meta?['source'] == 'system' &&
          (m.content.contains('Cloudflare') || m.content.contains('бета'))))
      .toList();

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

  /// Фото-вложения, ожидающие отправки (base64 JPEG)
  Future<ChatMessage> send(
    String text, {
    List<String> imagesB64 = const [],
    bool webSearch = false,
    String? modeOverride,
  }) async {
    final session = currentSession!;
    final modeId = modeOverride ?? currentModeId;
    final userMsg = ChatMessage(
      id: _uuid.v4(),
      role: 'user',
      content: text,
      ts: DateTime.now(),
      meta: imagesB64.isEmpty ? null : {'images': imagesB64},
    );
    await store.addMessage(session.id, userMsg);
    messages.add(userMsg);
    _notify();

    if (imagesB64.isEmpty && localModel.tryLearnFromCommand(text)) {
      final reply = ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: '✅ Запомнил.',
        ts: DateTime.now(),
        meta: {'source': 'local_teach'},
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

    try {
      ChatMessage assistantMsg;

      if (imagesB64.isEmpty && ImageGen.isImageRequest(text)) {
        assistantMsg = await _generateImage(text, cancelToken);
      } else {
        assistantMsg = await _answer(
          text,
          modeId: modeId,
          imagesB64: imagesB64,
          webSearch: webSearch,
          cancelToken: cancelToken,
        );
      }

      if (cancelToken.isCancelled) throw CancelledException();
      await store.addMessage(session.id, assistantMsg);
      messages.add(assistantMsg);

      if (session.title == 'Новый чат' || session.title == 'Главный чат') {
        final t = text.isEmpty ? 'Фото' : text;
        session.title = t.length > 40 ? '${t.substring(0, 37)}…' : t;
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

  Future<ChatMessage> _generateImage(String text, CancelToken cancel) async {
    final raw = ImageGen.extractPrompt(text);
    if (raw.isEmpty) {
      return ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: 'Опиши, что нарисовать. Например: «нарисуй кота-астронавта в стиле аниме».',
        ts: DateTime.now(),
        meta: {'source': 'image'},
      );
    }
    _setSteps([
      ThinkStep(title: 'Придумываю композицию', detail: raw, active: true),
      ThinkStep(title: 'Рисую изображение'),
    ]);
    var prompt = raw;
    try {
      final en = await cloud.quick(
        'Ты помогаешь генерировать изображения. Переведи и улучши описание картинки для нейросети: '
        'ответ — только один английский промпт (до 60 слов) с деталями стиля, света и композиции, без кавычек и пояснений.',
        raw,
      );
      if (en.isNotEmpty && en.length < 700) prompt = en;
    } catch (_) {}
    if (cancel.isCancelled) throw CancelledException();
    _setSteps([
      ThinkStep(title: 'Придумываю композицию', done: true),
      ThinkStep(title: 'Рисую изображение', detail: 'Это займёт несколько секунд…', active: true),
    ]);
    String b64;
    try {
      final bytes = await ImageGen.download(ImageGen.buildUrl(prompt));
      b64 = base64Encode(bytes);
    } catch (_) {
      // запасной вариант — Worker (Flux)
      b64 = await cloud.generateImage(prompt);
    }
    if (cancel.isCancelled) throw CancelledException();
    return ChatMessage(
      id: _uuid.v4(),
      role: 'assistant',
      content: 'Готово. Если хочешь другой вариант — нажми «Ещё раз» или уточни описание.',
      ts: DateTime.now(),
      meta: {'source': 'image', 'image_b64': b64, 'image_prompt': raw},
    );
  }

  Future<ChatMessage> _answer(
    String text, {
    required String modeId,
    required List<String> imagesB64,
    required bool webSearch,
    required CancelToken cancelToken,
  }) async {
    final useSearch = imagesB64.isEmpty && (webSearch || WebSearch.looksLikeSearch(text));

    // история диалога: фото отправляем только из последнего сообщения
    final history = <Map<String, dynamic>>[];
    for (final m in imagesB64.isNotEmpty ? const <ChatMessage>[] : messages) {
      if (m.role != 'user' && m.role != 'assistant') continue;
      final src = m.meta?['source'];
      if (src == 'system' || src == 'zip' || src == 'image') continue;
      if (identical(m, messages.last) && m.role == 'user' && imagesB64.isNotEmpty) continue;
      final hadImages = m.meta?['images'] is List;
      history.add({
        'role': m.role,
        'content': hadImages ? '[фото] ${m.content}' : m.content,
      });
    }
    if (imagesB64.isNotEmpty) {
      history.add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': '${text.isEmpty ? 'Опиши, что на фото.' : text} (Отвечай по-русски.)'},
          for (final b in imagesB64)
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/jpeg;base64,$b'},
            },
        ],
      });
    } else if (history.isEmpty || history.last['content'] != text) {
      history.add({'role': 'user', 'content': text});
    }

    _setSteps([
      ThinkStep(title: 'Читаю запрос', detail: 'Режим: ${kModes[modeId]?.title ?? modeId}', active: true),
      if (imagesB64.isNotEmpty) ThinkStep(title: 'Разглядываю фото'),
      if (useSearch) ThinkStep(title: 'Ищу в интернете'),
      ThinkStep(title: 'Пишу ответ'),
    ]);
    await Future.delayed(const Duration(milliseconds: 200));
    if (cancelToken.isCancelled) throw CancelledException();

    final memHits = await store.searchMemory(text, k: 5);
    final memTexts = memHits.map((e) => e.text).toList();

    List<SearchHit> hits = [];
    if (useSearch) {
      _setSteps([
        ThinkStep(title: 'Читаю запрос', done: true),
        ThinkStep(title: 'Ищу в интернете', detail: WebSearch.cleanQuery(text), active: true),
        ThinkStep(title: 'Пишу ответ'),
      ]);
      hits = await _search.search(text);
      if (hits.isEmpty) {
        try {
          hits = [
            for (final m in await cloud.searchViaWorker(WebSearch.cleanQuery(text)))
              SearchHit(m['title']!, m['url']!, m['snippet']!)
          ];
        } catch (_) {}
      }
      if (cancelToken.isCancelled) throw CancelledException();
    }

    _setSteps([
      ThinkStep(title: 'Читаю запрос', done: true),
      if (useSearch)
        ThinkStep(
          title: 'Ищу в интернете',
          detail: hits.isEmpty ? 'Ничего не нашёл' : 'Найдено: ${hits.length}',
          done: true,
        ),
      ThinkStep(title: 'Пишу ответ', active: true),
    ]);

    final reply = await cloud.chat(
      messages: history,
      modeId: modeId,
      memories: memTexts,
      extraContext: hits.isEmpty ? null : WebSearch.toContext(hits),
      hasImage: imagesB64.isNotEmpty,
      cancel: cancelToken,
    );
    if (reply.text.length > 40 && imagesB64.isEmpty) {
      localModel.observeTurn(text, reply.text);
      await _persistKb();
    }
    return ChatMessage(
      id: _uuid.v4(),
      role: 'assistant',
      content: reply.text,
      ts: DateTime.now(),
      meta: {
        'source': 'cloud',
        'model': reply.model,
        if (hits.isNotEmpty) 'sources': hits.map((h) => h.toMap()).toList(),
      },
    );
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
    messages = _visible(await store.getMessages(s.id));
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
