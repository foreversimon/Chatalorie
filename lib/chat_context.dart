import 'dart:math' as math;

import 'models.dart';

const chatInputBudget = 12000;
const _recentBudget = 4500;
const _summaryBudget = 1300;
const _batchBudget = 4600;

int estimateTokens(String text) {
  var ascii = 0;
  var other = 0;
  for (final rune in text.runes) {
    if (rune < 128) {
      ascii++;
    } else {
      other += rune > 0xffff ? 3 : 2;
    }
  }
  return (ascii / 3).ceil() + other + 6;
}

String clipTokens(String text, int budget) {
  if (estimateTokens(text) <= budget) return text;
  final result = StringBuffer();
  var units = 18;
  for (final rune in text.runes) {
    units += rune < 128
        ? 1
        : rune > 0xffff
            ? 9
            : 6;
    if (units > budget * 3 - 9) break;
    result.writeCharCode(rune);
  }
  return '$result…';
}

String _messageText(Message message) {
  if (message.settingsDraft case final draft?) {
    return '${message.text}\n[Settings proposal: ${draft.kind}; ${message.confirmed ? 'confirmed' : 'pending user confirmation'}]';
  }
  if (message.draft == null) return message.text;
  final draft = message.draft!;
  final status = message.confirmed ? '曾确认' : '待确认';
  return '${message.text}\n[$status的草稿：${draft.day} ${draft.title}]';
}

class ContextCheckpoint {
  const ContextCheckpoint(this.through, this.summary);
  final String through;
  final String summary;

  factory ContextCheckpoint.fromJson(Map<String, dynamic> json) =>
      ContextCheckpoint(json['through'] as String, json['summary'] as String);

  Map<String, String> toJson() => {'through': through, 'summary': summary};
}

class PreparedContext {
  const PreparedContext(this.recent, this.checkpoint,
      {required this.hasNewCheckpoint});
  final List<Map<String, Object?>> recent;
  final ContextCheckpoint? checkpoint;
  final bool hasNewCheckpoint;
}

Future<PreparedContext> prepareContext(
  List<Message> history, {
  required int requestTokens,
  required ContextCheckpoint? previous,
  required Future<String> Function(String oldSummary, String transcript)
      summarize,
}) async {
  final cursor = previous == null
      ? -1
      : history.indexWhere((item) => item.id == previous.through);
  final checkpoint = cursor < 0 ? null : previous;
  final pending = history
      .skip(cursor + 1)
      .where((message) => message.text.isNotEmpty || message.draft != null || message.settingsDraft != null)
      .toList();
  Map<String, Object?> asMessage(Message message, [int? budget]) => {
        'role': message.role,
        'content': budget == null
            ? _messageText(message)
            : clipTokens(_messageText(message), budget),
      };
  final measured = requestTokens +
      (checkpoint == null ? 0 : estimateTokens(checkpoint.summary)) +
      pending.fold(
          0, (total, message) => total + estimateTokens(_messageText(message)));
  if (measured <= chatInputBudget) {
    return PreparedContext(pending.map(asMessage).toList(), checkpoint,
        hasNewCheckpoint: false);
  }

  final capacity = math.min(_recentBudget,
      math.max(0, chatInputBudget - requestTokens - _summaryBudget));
  var keepFrom = pending.length;
  var cost = 0;
  while (keepFrom > 0) {
    final size = estimateTokens(_messageText(pending[keepFrom - 1]));
    if (cost + size > capacity) break;
    cost += size;
    keepFrom--;
  }
  // Keep recent turns coherent instead of starting with an orphaned reply.
  while (keepFrom < pending.length && pending[keepFrom].role == 'assistant') {
    keepFrom++;
  }
  final recent = pending.skip(keepFrom).map(asMessage).toList();
  if (keepFrom == 0) {
    return PreparedContext(recent, checkpoint, hasNewCheckpoint: false);
  }

  final older = pending.take(keepFrom).toList();
  final chunks = <String>[];
  var part = StringBuffer();
  var partCost = 0;
  for (final message in older) {
    final row = clipTokens(
        '${message.role}: ${_messageText(message)}', _batchBudget - 32);
    final rowCost = estimateTokens(row);
    if (partCost + rowCost > _batchBudget && part.isNotEmpty) {
      chunks.add(part.toString());
      part = StringBuffer();
      partCost = 0;
    }
    part.writeln(row);
    partCost += rowCost;
  }
  if (part.isNotEmpty) chunks.add(part.toString());

  var summary = checkpoint?.summary ?? '';
  // Compact very large imported backlogs locally before forwarding the last
  // four batches. The full original messages remain in the journal.
  final spill = math.max(0, chunks.length - 4);
  if (spill > 0) {
    final excerpts = chunks
        .take(spill)
        .map((chunk) => clipTokens(chunk.trim(), math.max(25, 650 ~/ spill)));
    summary = clipTokens(
        ['[早期消息摘录]', summary, ...excerpts].join('\n'), _summaryBudget);
  }
  for (final chunk in chunks.skip(spill)) {
    final compacted = (await summarize(summary, chunk)).trim();
    if (compacted.isEmpty) throw const FormatException('上下文摘要为空');
    summary = clipTokens(compacted, _summaryBudget);
  }
  return PreparedContext(recent, ContextCheckpoint(older.last.id, summary),
      hasNewCheckpoint: true);
}
