import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai.dart';
import 'models.dart';
import 'state.dart';
import 'language.dart';
import 'style.dart';

class ConfigForm extends ConsumerStatefulWidget {
  const ConfigForm({super.key, this.existing, this.onConnect});
  final AiConfig? existing;
  final VoidCallback? onConnect;

  @override
  ConsumerState<ConfigForm> createState() => _ConfigFormState();
}

class _ConfigFormState extends ConsumerState<ConfigForm> {
  static String _resolveProvider(String? provider) =>
      presets.any((preset) => preset.id == provider)
          ? provider!
          : (provider == null ? 'deepseek' : 'custom');

  late String _provider = _resolveProvider(widget.existing?.provider);
  late final _key = TextEditingController(text: widget.existing?.key ?? '');
  late final _url = TextEditingController(
    text: _provider == 'custom' ? widget.existing?.url ?? '' : '',
  );
  late final _model = TextEditingController(text: widget.existing?.model ?? '');
  late ReasoningEffort _reasoningEffort =
      widget.existing?.reasoningEffort ?? ReasoningEffort.low;
  List<String> _models = [];
  bool _busy = false;
  bool _tested = false;
  bool _loadingModels = false;
  int _modelRequest = 0;
  bool _showKey = false;
  String? _status;
  bool _failed = false;
  bool _startedEditing = false;

  Preset get _preset => presets.firstWhere((preset) => preset.id == _provider);

  @override
  void didUpdateWidget(covariant ConfigForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final existing = widget.existing;
    if (!_startedEditing && oldWidget.existing == null && existing != null) {
      _provider = _resolveProvider(existing.provider);
      _key.text = existing.key;
      _url.text = _provider == 'custom' ? existing.url : '';
      _model.text = existing.model;
      _reasoningEffort = existing.reasoningEffort;
    }
  }

  @override
  void dispose() {
    _key.dispose();
    _url.dispose();
    _model.dispose();
    super.dispose();
  }

  AiConfig _input({required bool needsModel}) {
    final key = requiredText(_key.text, 'API Key', max: 4000);
    final url = AiConfig.normalizeUrl(
      _provider == 'custom' ? _url.text : _preset.url,
    );
    final model = needsModel
        ? requiredText(_model.text, '模型 ID', max: 240)
        : _model.text.trim();
    return AiConfig(
      _provider,
      url,
      model,
      key,
      true,
      reasoningEffort: _selectedReasoningEffort,
    );
  }

  ReasoningEffort get _selectedReasoningEffort => _provider == 'deepseek'
      ? switch (_reasoningEffort) {
          ReasoningEffort.modelDefault => ReasoningEffort.none,
          ReasoningEffort.medium => ReasoningEffort.high,
          _ => _reasoningEffort,
        }
      : _reasoningEffort;

  Future<void> _run(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
      _failed = false;
      if (action == 'test') _tested = false;
    });
    try {
      final config = _input(needsModel: true);
      final api = ref.read(apiProvider);
      final store = ref.read(storeProvider);
      if (action == 'test') {
        await api.test(config);
        if (mounted) setState(() => _tested = true);
      } else {
        await store.saveConfig(config);
        if (!mounted) return;
        ref.invalidate(configProvider);
        setState(() => _status = '连接已保存，可以返回对话。');
        widget.onConnect?.call();
      }
    } catch (error) {
      if (mounted)
        setState(() {
          _failed = true;
          _status = apiError(error);
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _invalidateModels() {
    setState(() {
      _startedEditing = true;
      _models = [];
      _modelRequest++;
      _loadingModels = false;
      _tested = false;
      _status = null;
    });
  }

  Future<void> _showModels(MenuController menu) async {
    if (menu.isOpen) {
      menu.close();
      return;
    }
    if (_models.isNotEmpty) {
      menu.open();
      return;
    }
    final request = ++_modelRequest;
    setState(() {
      _loadingModels = true;
      _status = null;
    });
    try {
      final models = await ref
          .read(apiProvider)
          .models(_input(needsModel: false));
      if (!mounted || request != _modelRequest) return;
      setState(() {
        _models = models;
      });
      if (models.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && request == _modelRequest) menu.open();
        });
      } else {
        setState(() {
          _failed = false;
          _status = '没有可选模型，请输入模型 ID';
        });
      }
    } catch (error) {
      if (mounted && request == _modelRequest) {
        setState(() {
          _failed = true;
          _status = apiError(error);
        });
      }
    } finally {
      if (mounted && request == _modelRequest)
        setState(() => _loadingModels = false);
    }
  }

  void _modelChanged(String value) => setState(() {
    _startedEditing = true;
    _tested = false;
    _status = null;
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Icon(Icons.hub_rounded, size: 20, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: AppText(
              '模型连接',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      FloatingField(
        child: DropdownButtonFormField<String>(
          initialValue: _provider,
          decoration: const InputDecoration(label: AppText('供应商')),
          isExpanded: true,
          items: [
            for (final preset in presets)
              DropdownMenuItem(value: preset.id, child: AppText(preset.label)),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value == null || value == _provider) return;
                  _invalidateModels();
                  setState(() {
                    _provider = value;
                    _reasoningEffort = ReasoningEffort.low;
                    _key.clear();
                    _model.clear();
                  });
                },
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _provider == 'custom'
            ? Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FloatingField(
                  child: TextField(
                    controller: _url,
                    enabled: !_busy,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    onChanged: (_) => _invalidateModels(),
                    decoration: const InputDecoration(
                      label: AppText('Base URL'),
                      hintText: 'https://example.com/v1',
                    ),
                  ),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      const SizedBox(height: 12),
      FloatingField(
        child: TextField(
          controller: _key,
          obscureText: !_showKey,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => _invalidateModels(),
          decoration: InputDecoration(
            label: AppText('API Key'),
            suffixIcon: IconButton(
              tooltip: context.tr(_showKey ? '隐藏 Key' : '显示 Key'),
              onPressed: _busy
                  ? null
                  : () => setState(() => _showKey = !_showKey),
              icon: Icon(
                _showKey
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, constraints) => MenuAnchor(
          style: MenuStyle(
            maximumSize: WidgetStatePropertyAll(
              Size(constraints.maxWidth, 280),
            ),
          ),
          menuChildren: [
            for (final model in _models)
              MenuItemButton(
                onPressed: () {
                  _model.text = model;
                  _modelChanged(model);
                },
                child: Text(
                  model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          builder: (context, menu, child) => FloatingField(
            child: TextField(
              controller: _model,
              enabled: !_busy,
              autocorrect: false,
              onChanged: _modelChanged,
              decoration: InputDecoration(
                label: AppText('模型 ID'),
                suffixIcon: IconButton(
                  tooltip: context.tr('选择模型'),
                  onPressed: _busy || _loadingModels
                      ? null
                      : () => _showModels(menu),
                  icon: _loadingModels
                      ? const SizedBox.square(
                          dimension: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.arrow_drop_down),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      FloatingField(
        child: DropdownButtonFormField<ReasoningEffort>(
          key: ValueKey((_provider, _selectedReasoningEffort)),
          initialValue: _selectedReasoningEffort,
          decoration: const InputDecoration(label: AppText('思考强度')),
          isExpanded: true,
          items: [
            for (final effort in ReasoningEffort.values)
              if (_provider != 'deepseek' ||
                  effort != ReasoningEffort.modelDefault &&
                      effort != ReasoningEffort.medium)
                DropdownMenuItem(
                  value: effort,
                  child: AppText(switch (effort) {
                    ReasoningEffort.modelDefault => '模型默认',
                    ReasoningEffort.none => '关闭思考',
                    ReasoningEffort.low => '低',
                    ReasoningEffort.medium => '中',
                    ReasoningEffort.high => '高',
                    ReasoningEffort.max => '最高',
                  }),
                ),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value == null || value == _selectedReasoningEffort) return;
                  setState(() {
                    _reasoningEffort = value;
                    _startedEditing = true;
                    _tested = false;
                    _status = null;
                  });
                },
        ),
      ),
      if (_provider == 'custom')
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: AppText(
            '可用强度取决于模型。若接口拒绝请求，可选「模型默认」。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
      if (_status != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: AppText(
            _status!,
            style: TextStyle(color: _failed ? amber : muted),
          ),
        ),
      if (_busy)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: LinearProgressIndicator(),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: _busy ? null : () => _run('save'),
            child: const AppText('保存连接'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => _run('test'),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Visibility.maintain(
                  visible: !_tested,
                  child: const AppText('测试连接'),
                ),
                if (_tested)
                  Icon(
                    Icons.check,
                    semanticLabel: context.tr('连接成功'),
                    color: accent,
                  ),
              ],
            ),
          ),
        ],
      ),
    ],
  );
}
