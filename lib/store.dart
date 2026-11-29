import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'models.dart';
import 'nutrition.dart';
import 'packs.dart';
import 'token_usage.dart';

class JournalStore {
  final _secrets = const FlutterSecureStorage();
  late final Future<Database> database = _open();

  Future<Database> _open() async {
    final dir = await getApplicationSupportDirectory();
    return openDatabase(path.join(dir.path, 'chatalorie.sqlite'), version: 2, onCreate: (db, _) async {
      await db.execute('CREATE TABLE entries (id TEXT PRIMARY KEY, day TEXT NOT NULL, json TEXT NOT NULL)');
      await db.execute('CREATE INDEX entries_day ON entries (day)');
      await db.execute('CREATE TABLE messages (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE, json TEXT NOT NULL)');
      await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await db.execute('CREATE TABLE pack_items (pack TEXT NOT NULL, name TEXT NOT NULL, json TEXT NOT NULL)');
      await db.execute('CREATE INDEX pack_names ON pack_items (pack, name COLLATE NOCASE)');
      await _createUsageTable(db);
    }, onUpgrade: (db, oldVersion, _) async {
      if (oldVersion < 2) await _createUsageTable(db);
    });
  }

  static Future<void> _createUsageTable(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS token_usage (day TEXT NOT NULL, model TEXT NOT NULL, '
    'requests INTEGER NOT NULL DEFAULT 0, input INTEGER NOT NULL DEFAULT 0, '
    'cached INTEGER NOT NULL DEFAULT 0, output INTEGER NOT NULL DEFAULT 0, '
    'PRIMARY KEY (day, model))',
  );

  /// Adds one response's token usage to the local daily per-model totals.
  Future<void> addUsage(String model, TokenUsage usage, {DateTime? at}) async {
    final day = dayKey(at ?? DateTime.now());
    final name = model.trim().isEmpty ? 'unknown' : model.trim();
    await (await database).transaction((tx) async {
      final updated = await tx.rawUpdate(
        'UPDATE token_usage SET requests = requests + ?, input = input + ?, '
        'cached = cached + ?, output = output + ? WHERE day = ? AND model = ?',
        [usage.requests, usage.input, usage.cached, usage.output, day, name],
      );
      if (updated == 0) {
        await tx.insert('token_usage', {
          'day': day, 'model': name, 'requests': usage.requests,
          'input': usage.input, 'cached': usage.cached, 'output': usage.output,
        });
      }
    });
  }

  Future<List<UsageRecord>> readUsage() async {
    final rows = await (await database).query('token_usage', orderBy: 'day DESC, model');
    int read(Object? value) => value is int ? value : 0;
    return [
      for (final row in rows)
        UsageRecord(row['day'] as String, row['model'] as String, TokenUsage(
          requests: read(row['requests']), input: read(row['input']),
          cached: read(row['cached']), output: read(row['output']),
        )),
    ];
  }

  Future<void> clearUsage() async {
    await (await database).delete('token_usage');
  }

  Future<String?> setting(String key) async {
    final rows = await (await database).query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    await (await database).insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> saveNutrition(NutritionProfile profile) async =>
      (await database).transaction((tx) => _saveNutrition(tx, profile));

  Future<void> _saveNutrition(Transaction tx, NutritionProfile profile) async {
      final rows = await tx.query('settings', where: 'key IN (?, ?)', whereArgs: ['nutrition', 'intakePlans']);
      final settings = {for (final row in rows) row['key']: row['value'] as String};
      final previous = settings['nutrition'];
      if (previous != null && !settings.containsKey('intakePlans')) {
        final plans = IntakePlans.fromLegacy(NutritionProfile.fromJson(object(jsonDecode(previous))));
        await tx.insert('settings', {'key': 'intakePlans', 'value': jsonEncode(plans.toJson())});
      }
      await tx.insert('settings', {'key': 'nutrition', 'value': jsonEncode(profile.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> confirmSettingsDraft(String messageId) async {
    await (await database).transaction((tx) async {
      final messages = await tx.query('messages', where: 'id = ?', whereArgs: [messageId]);
      if (messages.isEmpty) return;
      final message = _message(messages.single);
      final draft = message.settingsDraft;
      if (message.confirmed || message.role != 'assistant' || draft == null) return;
      final rows = await tx.query('settings', where: 'key IN (?, ?)', whereArgs: ['nutrition', 'intakePlans']);
      final settings = {for (final row in rows) row['key']: row['value'] as String};
      final profile = settings['nutrition'] == null ? null :
        NutritionProfile.fromJson(object(jsonDecode(settings['nutrition']!)));
      final plans = settings['intakePlans'] == null ? IntakePlans.fromLegacy(profile) :
        IntakePlans.fromJson(object(jsonDecode(settings['intakePlans']!)));
      final current = draft.kind == 'profile' ? profile?.toJson() : plans.toJson();
      if (jsonEncode(current) != jsonEncode(draft.before)) {
        throw const FormatException('资料已变更，请在对话中重新生成草稿');
      }
      if (draft.kind == 'profile') {
        await _saveNutrition(tx, draft.profile);
      } else {
        await tx.insert('settings', {'key': 'intakePlans', 'value': jsonEncode(draft.plans.toJson())},
          conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await tx.update('messages', {'json': jsonEncode(
        Message(message.id, message.role, message.text, settingsDraft: draft, confirmed: true, thread: message.thread).toJson(),
      )}, where: 'id = ?', whereArgs: [messageId]);
    });
  }

  Future<void> updateIntakePlans(IntakePlans Function(IntakePlans) update) async {
    await (await database).transaction((tx) async {
      final rows = await tx.query('settings', where: 'key IN (?, ?)', whereArgs: ['nutrition', 'intakePlans']);
      final settings = {for (final row in rows) row['key']: row['value'] as String};
      final current = settings['intakePlans'];
      final nutrition = settings['nutrition'];
      final plans = current == null
          ? IntakePlans.fromLegacy(nutrition == null ? null : NutritionProfile.fromJson(object(jsonDecode(nutrition))))
          : IntakePlans.fromJson(object(jsonDecode(current)));
      await tx.insert('settings', {'key': 'intakePlans', 'value': jsonEncode(update(plans).toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<AiConfig?> readConfig() async {
    final raw = await setting('ai');
    if (raw == null) return null;
    final config = object(jsonDecode(raw));
    final key = await _secrets.read(key: config['credential'] as String);
    if (key == null) return null;
    final effort = ReasoningEffort.values.where((value) => value.name == config['reasoningEffort']).firstOrNull;
    return AiConfig(config['provider'] as String, config['url'] as String, config['model'] as String,
        key, true, reasoningEffort: effort ?? ReasoningEffort.modelDefault);
  }

  Future<void> saveConfig(AiConfig config) async {
    final previous = await setting('ai');
    final oldCredential = previous == null ? null : object(jsonDecode(previous))['credential'] as String;
    final credential = 'ai.${newId()}';
    await _secrets.write(key: credential, value: config.key);
    try {
      await setSetting('ai', jsonEncode({
        'provider': config.provider, 'url': config.url, 'model': config.model,
        'tools': config.tools, 'credential': credential,
        'reasoningEffort': config.reasoningEffort.name,
      }));
    } catch (_) {
      await _secrets.delete(key: credential);
      rethrow;
    }
    if (oldCredential != null) {
      await _secrets.delete(key: oldCredential);
    }
  }

  Future<Journal> readJournal() async {
    final db = await database;
    return db.transaction((tx) async {
      final entries = await tx.query('entries', orderBy: 'day DESC, rowid DESC');
      final messages = await tx.query('messages', orderBy: 'seq');
      final rows = await tx.query('settings', where: 'key IN (?, ?, ?)', whereArgs: ['goal', 'nutrition', 'intakePlans']);
      final settings = {for (final row in rows) row['key']: row['value'] as String};
      final titles = await tx.query('settings', where: 'key LIKE ?', whereArgs: ['title:%']);
      return Journal(
        entries: entries.map(_entry).toList(),
        messages: messages.map(_message).toList(),
        conversationTitles: {for (final row in titles) (row['key'] as String).substring(6): row['value'] as String},
        legacyGoal: double.tryParse(settings['goal'] ?? '') ?? 2000,
        nutrition: settings['nutrition'] == null ? null : NutritionProfile.fromJson(object(jsonDecode(settings['nutrition']!))),
        intakePlans: settings['intakePlans'] == null ? null : IntakePlans.fromJson(object(jsonDecode(settings['intakePlans']!))),
      );
    });
  }

  Entry _entry(Map<String, Object?> row) => Entry.fromJson(object(jsonDecode(row['json'] as String)));
  Message _message(Map<String, Object?> row) => Message.fromJson(object(jsonDecode(row['json'] as String)));

  Future<void> addMessage(Message message) async {
    await (await database).insert('messages', {'id': message.id, 'json': jsonEncode(message.toJson())},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> renameConversation(String thread, String title) =>
      setSetting('title:$thread', requiredText(title, '会话标题', max: maxConversationTitleLength));

  Future<void> clearChat(String thread) async {
    await (await database).transaction((tx) async {
      final rows = await tx.query('messages');
      final batch = tx.batch();
      batch.delete('settings', where: 'key IN (?, ?)', whereArgs: ['context:$thread', 'title:$thread']);
      for (final row in rows) {
        if (_message(row).thread == thread) batch.delete('messages', where: 'id = ?', whereArgs: [row['id']]);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> saveEntry(Entry entry, {String? messageId}) async {
    await (await database).transaction((tx) async {
      if (messageId != null) {
        final rows = await tx.query('messages', where: 'id = ?', whereArgs: [messageId]);
        if (rows.isEmpty) return;
        final message = _message(rows.single);
        if (message.confirmed || message.draft?.id != entry.id) return;
        await tx.update('messages', {'json': jsonEncode(
          Message(message.id, message.role, message.text, draft: entry, confirmed: true, thread: message.thread).toJson(),
        )}, where: 'id = ?', whereArgs: [message.id]);
      }
      await _upsertEntry(tx, entry);
    });
  }

  Future<void> _upsertEntry(DatabaseExecutor db, Entry entry) async {
    final values = {'id': entry.id, 'day': entry.day, 'json': jsonEncode(entry.toJson())};
    final updated = await db.update('entries', values, where: 'id = ?', whereArgs: [entry.id]);
    if (updated == 0) await db.insert('entries', values);
  }

  Future<void> deleteEntry(String id) async {
    await (await database).delete('entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<Set<String>> installedPacks() async {
    final rows = await (await database).rawQuery('SELECT DISTINCT pack FROM pack_items');
    return rows.map((row) => row['pack'] as String).toSet();
  }

  Future<void> replacePack(String id, List<Map<String, dynamic>> items,
      {bool upgradeLegacyExercise = false}) async {
    await (await database).transaction((tx) async {
      if (upgradeLegacyExercise) {
        final current = await tx.query('pack_items', columns: ['json'],
          where: 'pack = ?', whereArgs: [id], limit: 1);
        if (current.isEmpty || object(jsonDecode(current.single['json'] as String)).containsKey('images')) return;
      }
      final batch = tx.batch();
      batch.delete('pack_items', where: 'pack = ?', whereArgs: [id]);
      for (final item in items) {
        batch.insert('pack_items', {'pack': id, 'name': item['name'], 'json': jsonEncode(item)});
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> removePack(String id) async {
    await (await database).delete('pack_items', where: 'pack = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> searchPack(String pack, String term,
      {int limit = 20, int offset = 0}) async {
    final query = packSearchName(pack, term).toLowerCase();
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true)
        .allMatches(query).map((match) => match.group(0)!).take(12).toSet();
    final db = await database;
    final rows = query.isEmpty
        ? await db.query('pack_items', columns: ['json'], where: 'pack = ?',
            whereArgs: [pack], orderBy: 'name COLLATE NOCASE, rowid', limit: limit, offset: offset)
        : words.isEmpty ? <Map<String, Object?>>[] : await db.rawQuery(
            'SELECT json FROM pack_items WHERE pack = ? '
            '${words.map((_) => 'AND instr(lower(name), ?) > 0').join(' ')} '
            'ORDER BY lower(name) = ? DESC, instr(lower(name), ?) > 0 DESC, '
            'length(name), name COLLATE NOCASE, rowid LIMIT ? OFFSET ?',
            [pack, ...words, query, query, limit, offset],
          );
    return rows.map((row) => object(jsonDecode(row['json'] as String))).toList();
  }

  Future<Map<String, dynamic>?> findFood(String name, {String? source}) async {
    final rows = await (await database).query('pack_items',
        where: 'pack = ? AND name = ? COLLATE NOCASE', whereArgs: ['usda', name],
        limit: source == null ? 2 : null);
    final matches = rows.map((row) => object(jsonDecode(row['json'] as String)))
        .where((row) => source == null || row['source'] == source);
    return matches.length == 1 ? matches.single : null;
  }

  Future<String> exportJson() async {
    final journal = await readJournal();
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'chatalorie', 'version': 1, 'goal': journal.goal, 'nutrition': journal.nutrition?.toJson(),
      'intakePlans': journal.intakePlans?.toJson(),
      if (journal.intakePlans != null) 'automaticCalories': journal.legacyGoal,
      'entries': journal.entries.map((entry) => entry.toJson()).toList().reversed.toList(),
      'messages': journal.messages.map((message) => message.toJson()).toList(),
      if (journal.conversationTitles.isNotEmpty) 'conversationTitles': journal.conversationTitles,
    });
  }

  Future<void> mergeBackup(Journal journal) async {
    await (await database).transaction((tx) async {
      final batch = tx.batch();
      for (final entry in journal.entries) {
        batch.insert('entries', {'id': entry.id, 'day': entry.day, 'json': jsonEncode(entry.toJson())},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final message in journal.messages) {
        batch.insert('messages', {'id': message.id, 'json': jsonEncode(message.toJson())},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final title in journal.conversationTitles.entries) {
        batch.insert('settings', {'key': 'title:${title.key}', 'value': title.value},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      batch.insert('settings', {'key': 'goal', 'value': journal.legacyGoal.toString()},
          conflictAlgorithm: ConflictAlgorithm.replace);
      if (journal.nutrition != null) {
        batch.insert('settings', {'key': 'nutrition', 'value': jsonEncode(journal.nutrition!.toJson())},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (journal.intakePlans != null) {
        batch.insert('settings', {'key': 'intakePlans', 'value': jsonEncode(journal.intakePlans!.toJson())},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }
}

Journal decodeBackup(String raw) {
  final json = object(jsonDecode(raw));
  if (json['format'] != 'chatalorie' || json['version'] != 1) {
    throw const FormatException('这不是受支持的 Chatalorie 备份');
  }
  final entries = json['entries'];
  final messages = json['messages'];
  final titles = json['conversationTitles'] == null ? const <String, dynamic>{} : object(json['conversationTitles']);
  if (entries is! List || messages is! List || entries.length > 100000 || messages.length > 100000) {
    throw const FormatException('备份内容无效');
  }
  return Journal(
    entries: entries.map((item) => Entry.fromJson(object(item))).toList(),
    messages: messages.map((item) => Message.fromJson(object(item))).toList(),
    conversationTitles: {
      for (final title in titles.entries)
        requiredText(title.key, '对话 ID'): requiredText(title.value, '会话标题', max: maxConversationTitleLength),
    },
    legacyGoal: number(json['automaticCalories'] ?? json['goal'], '每日目标', min: 1),
    nutrition: json['nutrition'] == null ? null : NutritionProfile.fromJson(object(json['nutrition'])),
    intakePlans: json['intakePlans'] == null ? null : IntakePlans.fromJson(object(json['intakePlans'])),
  );
}
