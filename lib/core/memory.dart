import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class MemoryItem {
  final String id;
  final String kind; // fact, conversation, preference, note
  final String text;
  final DateTime ts;
  final bool pinned;

  MemoryItem({
    required this.id,
    required this.kind,
    required this.text,
    required this.ts,
    this.pinned = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind,
        'text': text,
        'ts': ts.millisecondsSinceEpoch,
        'pinned': pinned ? 1 : 0,
      };

  factory MemoryItem.fromMap(Map<String, dynamic> m) => MemoryItem(
        id: m['id'] as String,
        kind: m['kind'] as String,
        text: m['text'] as String,
        ts: DateTime.fromMillisecondsSinceEpoch(m['ts'] as int),
        pinned: (m['pinned'] as int) == 1,
      );
}

class ChatMessage {
  final String id;
  final String role; // user | assistant
  final String content;
  final DateTime ts;
  final Map<String, dynamic>? meta; // source, confidence, elapsed, matchedId...

  ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.ts,
    this.meta,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'role': role,
        'content': content,
        'ts': ts.millisecondsSinceEpoch,
        'meta': meta == null ? null : jsonEncode(meta),
      };

  factory ChatMessage.fromMap(Map<String, dynamic> m) => ChatMessage(
        id: m['id'] as String,
        role: m['role'] as String,
        content: m['content'] as String,
        ts: DateTime.fromMillisecondsSinceEpoch(m['ts'] as int),
        meta: m['meta'] == null
            ? null
            : jsonDecode(m['meta'] as String) as Map<String, dynamic>,
      );
}

class ChatSession {
  final String id;
  String title;
  String mode; // fast | think | code | study | voice | deep
  final DateTime createdAt;
  DateTime updatedAt;

  ChatSession({
    required this.id,
    required this.title,
    this.mode = 'chat',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'mode': mode,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory ChatSession.fromMap(Map<String, dynamic> m) => ChatSession(
        id: m['id'] as String,
        title: m['title'] as String,
        mode: m['mode'] as String? ?? 'chat',
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
      );
}

class VektorStore {
  Database? _db;
  final _uuid = const Uuid();

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'vektor.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE memory (
            id TEXT PRIMARY KEY,
            kind TEXT,
            text TEXT,
            ts INTEGER,
            pinned INTEGER DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE sessions (
            id TEXT PRIMARY KEY,
            title TEXT,
            mode TEXT,
            createdAt INTEGER,
            updatedAt INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            sessionId TEXT,
            role TEXT,
            content TEXT,
            ts INTEGER,
            meta TEXT,
            FOREIGN KEY(sessionId) REFERENCES sessions(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('CREATE INDEX idx_msg_session ON messages(sessionId)');
      },
    );
  }

  // ——— Memory ———
  Future<String> addMemory(String text, {String kind = 'fact', bool pinned = false}) async {
    final id = _uuid.v4();
    final item = MemoryItem(id: id, kind: kind, text: text, ts: DateTime.now(), pinned: pinned);
    await _db!.insert('memory', item.toMap());
    return id;
  }

  Future<List<MemoryItem>> searchMemory(String q, {int k = 8}) async {
    // Simple LIKE for now (pure SQLite, no external vector DB)
    final rows = await _db!.query(
      'memory',
      orderBy: 'pinned DESC, ts DESC',
      limit: 200,
    );
    final items = rows.map(MemoryItem.fromMap).toList();
    if (q.trim().isEmpty) return items.take(k).toList();
    final lower = q.toLowerCase();
    items.sort((a, b) {
      final sa = a.text.toLowerCase().contains(lower) ? 1 : 0;
      final sb = b.text.toLowerCase().contains(lower) ? 1 : 0;
      return sb.compareTo(sa);
    });
    return items.take(k).toList();
  }

  Future<List<MemoryItem>> allMemory() async {
    final rows = await _db!.query('memory', orderBy: 'ts DESC');
    return rows.map(MemoryItem.fromMap).toList();
  }

  Future<void> forgetMemory(String id) async {
    await _db!.delete('memory', where: 'id = ?', whereArgs: [id]);
  }

  // ——— Sessions ———
  Future<ChatSession> createSession({String title = 'Новый чат', String mode = 'chat'}) async {
    final s = ChatSession(id: _uuid.v4(), title: title, mode: mode);
    await _db!.insert('sessions', s.toMap());
    return s;
  }

  Future<List<ChatSession>> listSessions() async {
    final rows = await _db!.query('sessions', orderBy: 'updatedAt DESC');
    return rows.map(ChatSession.fromMap).toList();
  }

  Future<void> updateSession(ChatSession s) async {
    s.updatedAt = DateTime.now();
    await _db!.update('sessions', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
  }

  Future<void> deleteSession(String id) async {
    await _db!.delete('messages', where: 'sessionId = ?', whereArgs: [id]);
    await _db!.delete('sessions', where: 'id = ?', whereArgs: [id]);
  }

  // ——— Messages ———
  Future<void> addMessage(String sessionId, ChatMessage msg) async {
    final map = msg.toMap();
    map['sessionId'] = sessionId;
    await _db!.insert('messages', map);
    // bump session
    await _db!.rawUpdate(
      'UPDATE sessions SET updatedAt = ? WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, sessionId],
    );
  }

  Future<List<ChatMessage>> getMessages(String sessionId) async {
    final rows = await _db!.query(
      'messages',
      where: 'sessionId = ?',
      whereArgs: [sessionId],
      orderBy: 'ts ASC',
    );
    return rows.map(ChatMessage.fromMap).toList();
  }

  Future<void> close() async => _db?.close();
}
