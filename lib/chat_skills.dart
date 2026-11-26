import 'package:flutter/services.dart';
import 'language.dart';

enum ChatSkill {
  diet('记饮食', 'meal', 'diet'),
  workout('记训练', 'workout', 'workout'),
  weight('记体重', 'weight', 'weight');

  const ChatSkill(this.label, this.kind, this.asset);
  final String label;
  final String kind;
  final String asset;

  String get mention => '@$label';
  String mentionIn(AppLanguage language) => language == AppLanguage.english
      ? '@$asset'
      : '@${language.translate(label)}';

  Future<String> instruction() async {
    final source = await rootBundle.loadString('assets/skills/$asset/SKILL.md');
    return source
        .replaceFirst(RegExp(r'^---\r?\n[\s\S]*?\r?\n---\r?\n'), '')
        .trim();
  }

  static ChatSkill? fromText(String text) {
    for (final skill in values) {
      final aliases = AppLanguage.values
          .map(skill.mentionIn)
          .toSet()
          .map(RegExp.escape)
          .join('|');
      if (RegExp(
        '(?:^|\\s)(?:$aliases)(?=\\s|\$)',
        caseSensitive: false,
      ).hasMatch(text)) {
        return skill;
      }
    }
    return null;
  }
}
