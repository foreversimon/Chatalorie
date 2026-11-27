import 'package:flutter/material.dart';

import 'language.dart';
import 'models.dart';
import 'records.dart';
import 'style.dart';

Future<Entry?> editEntry(
  BuildContext context, {
  Entry? entry,
  String kind = 'meal',
  String? day,
}) {
  final viewport = MediaQuery.sizeOf(context);
  final fullScreen = viewport.width < 600 || viewport.height < 540;
  final editor = _Editor(
    entry,
    entry?.kind ?? kind,
    day,
    fullScreen: fullScreen,
  );
  if (fullScreen) {
    return Navigator.of(context).push<Entry>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => editor),
    );
  }
  return showDialog<Entry>(context: context, builder: (_) => editor);
}

class _FoodFields {
  _FoodFields([Map<String, dynamic>? food])
    : initial = food,
      fields = {
        for (final key in ['name', 'portion', 'kcal', 'protein', 'carbs', 'fat'])
          key: TextEditingController(text: food?[key]?.toString() ?? ''),
      };

  final Map<String, dynamic>? initial;
  final Map<String, TextEditingController> fields;

  Map<String, dynamic> toJson() {
    final values = fields.map((key, field) => MapEntry(key, field.text.trim()));
    final changed = fields.keys.any(
      (key) => values[key] != (initial?[key]?.toString() ?? ''),
    );
    return {
      ...values,
      'source': changed || initial == null ? '手动输入' : initial!['source'],
      'estimated': initial?['estimated'] == true,
    };
  }

  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.entry, this.kind, this.day, {required this.fullScreen});
  final Entry? entry;
  final String kind;
  final String? day;
  final bool fullScreen;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _day = TextEditingController(
    text: widget.entry?.day ?? widget.day ?? dayKey(DateTime.now()),
  );
  late final _exercise = TextEditingController(
    text: widget.entry?.data['exercise'] as String? ?? '',
  );
  late final _sets = TextEditingController(
    text: widget.entry?.data['sets']?.toString() ?? '3',
  );
  late final _reps = TextEditingController(
    text: widget.entry?.data['reps']?.toString() ?? '10',
  );
  late final _kg = TextEditingController(
    text: widget.entry?.data['kg']?.toString() ?? '',
  );
  late final _foods = (widget.entry?.foods ?? []).map(_FoodFields.new).toList();
  late String _meal = widget.entry?.data['meal'] as String? ?? 'snack';
  late String _mode = widget.entry?.data['mode'] as String? ?? 'total';
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.kind == 'meal' && _foods.isEmpty) _foods.add(_FoodFields());
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final field in [_day, _exercise, _sets, _reps, _kg]) {
      field.dispose();
    }
    for (final food in _foods) {
      food.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: FloatingField(
      child: TextField(
        decoration: InputDecoration(label: AppText(label)),
        controller: controller,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
      ),
    ),
  );

  Widget _choice(
    Map<String, String> labels,
    String selected,
    String title,
    ValueChanged<String?> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FloatingField(
      child: DropdownButtonFormField<String>(
        decoration: InputDecoration(label: AppText(title)),
        initialValue: selected,
        isExpanded: true,
        items: [
          for (final item in labels.entries)
            DropdownMenuItem(value: item.key, child: AppText(item.value)),
        ],
        onChanged: change,
      ),
    ),
  );

  void _save() {
    try {
      final value = Entry.fromJson({
        'id': widget.entry?.id ?? newId(),
        'kind': widget.kind,
        'day': _day.text.trim(),
        'data': switch (widget.kind) {
          'meal' => {
            'meal': _meal,
            'foods': _foods.map((food) => food.toJson()).toList(),
          },
          'workout' => {
            'exercise': _exercise.text,
            'sets': _sets.text,
            'reps': _reps.text,
            'kg': _kg.text,
            'mode': _mode,
          },
          _ => {'kg': _kg.text},
        },
      });
      Navigator.pop(context, value);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleText = '${widget.entry == null ? '添加' : '编辑'}${entryLabels[widget.kind]}';
    final fields = Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: widget.fullScreen
            ? const EdgeInsets.fromLTRB(16, 10, 16, 16)
            : EdgeInsets.zero,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(_day, '日期（YYYY-MM-DD）'),
            if (widget.kind == 'meal') ...[
              _choice(
                mealLabels,
                _meal,
                '餐次',
                (value) => setState(() => _meal = value ?? _meal),
              ),
              for (final food in _foods)
                Padding(
                  key: ObjectKey(food),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AppText(
                                '食物 ${_foods.indexOf(food) + 1}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            if (_foods.length > 1)
                              IconButton(
                                tooltip: context.tr('移除此项'),
                                onPressed: () {
                                  setState(() => _foods.remove(food));
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) => food.dispose(),
                                  );
                                },
                                icon: const Icon(
                                  Icons.remove_circle_outline_rounded,
                                  color: rose,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _field(food.fields['name']!, '食物名称'),
                        _field(food.fields['portion']!, '份量，例如 150 g'),
                        _field(food.fields['kcal']!, '热量（kcal）', numeric: true),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const AppText('营养素（选填）'),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          children: [
                            _field(
                              food.fields['protein']!,
                              '蛋白质（g）',
                              numeric: true,
                            ),
                            _field(
                              food.fields['carbs']!,
                              '碳水（g）',
                              numeric: true,
                            ),
                            _field(
                              food.fields['fat']!,
                              '脂肪（g）',
                              numeric: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _foods.length < 30
                    ? () => setState(() => _foods.add(_FoodFields()))
                    : null,
                icon: const Icon(Icons.add_rounded),
                label: const AppText('添加食物'),
              ),
            ],
            if (widget.kind == 'workout') ...[
              _field(_exercise, '动作'),
              _field(_sets, '组数', numeric: true),
              _field(_reps, '每组次数', numeric: true),
              _choice(
                weightModes,
                _mode,
                '重量口径',
                (value) => setState(() => _mode = value ?? _mode),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _mode != 'bodyweight'
                    ? _field(_kg, '负重（kg）', numeric: true)
                    : const SizedBox(width: double.infinity),
              ),
            ],
            if (widget.kind == 'weight')
              _field(_kg, '体重（kg）', numeric: true),
          ],
        ),
      ),
    );
    final save = FilledButton(onPressed: _save, child: const AppText('确认保存'));
    final error = _error == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppText(_error!, style: const TextStyle(color: amber)),
          );
    if (widget.fullScreen) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              PageHeader(title: titleText),
              Expanded(child: fields),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [if (error != null) error, save],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return AlertDialog(
      title: AppText(titleText),
      content: SizedBox(width: 440, child: fields),
      actions: [
        if (error != null) error,
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const AppText('取消'),
        ),
        save,
      ],
    );
  }
}

Future<String?> chooseEntryType(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Wrap(
            children: [
              for (final item in entryLabels.entries)
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: entryColor(item.key).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      entryIcon(item.key),
                      color: entryColor(item.key),
                      size: 20,
                    ),
                  ),
                  title: AppText('记${item.value}'),
                  trailing: const Icon(Icons.chevron_right_rounded, color: muted),
                  onTap: () => Navigator.pop(context, item.key),
                ),
            ],
          ),
        ),
      ),
    );
