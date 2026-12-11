import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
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

    final dir = await getApplicationDocumentsDirectory();
    final kbFile = File(p.join(dir.path, 'vektor_kb.json'));
    if (await kbFile.exists()) {
      localModel.loadFromJson(await kbFile.readAsString());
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
        content: 'Привет! Я **Vektor**. Основной движок — бесплатные модели через Cloudflare Worker.\n\n'
            'Локальная модель пока в **бета**-режиме (учится на твоих ответах).\n\n'
            'Выбери режим внизу и спрашивай о чём угодно.',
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
    final dir = await getApplicationDocumentsDirectory();
    final f = File(p.join(dir.path, 'vektor_kb.json'));
    await f.writeAsString(localModel.exportJson());
  }

  void cancel() {
    _cancel?.cancel();
    isThinking = false;
    thinkingSteps = [];
  }

  void _setSteps(List<ThinkStep> steps) {
    thinkingSteps = steps;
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
    _cancel = CancelToken();

    final history = <Map<String, String>>[];
    for (final m in messages) {
      if (m.role == 'user' || m.role == 'assistant') {
        if (m.meta?['source'] == 'system') continue;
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
      if (_cancel?.isCancelled == true) throw Exception('Отменено');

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
            cancel: _cancel,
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
    }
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

  Future<File> createExportZip() async {
    final archive = Archive();
    final now = DateTime.now().toIso8601String().replaceAll(':', '-');

    final kbJson = localModel.exportJson();
    archive.addFile(ArchiveFile('knowledge_base.json', kbJson.length, utf8.encode(kbJson)));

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
    archive.addFile(ArchiveFile('sessions_summary.json', summaryStr.length, utf8.encode(summaryStr)));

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
      archive.addFile(ArchiveFile('current_chat.json', chatStr.length, utf8.encode(chatStr)));
    }

    final readme = 'VEKTOR Export\nДата: $now\nДвижок: ${engineMode.name}\nЛокальных знаний: ${localModel.size}\n';
    archive.addFile(ArchiveFile('README.txt', readme.length, utf8.encode(readme)));

    final zipData = ZipEncoder().encode(archive)!;
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'vektor_export_$now.zip'));
    await file.writeAsBytes(zipData);
    return file;
  }

  Future<void> shareZip(File file) async {
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Экспорт Вектор',
    );
  }
}
