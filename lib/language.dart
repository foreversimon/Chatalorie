import 'package:flutter/material.dart';

enum AppLanguage {
  simplified(
    '简体中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    'Simplified Chinese',
  ),
  traditional(
    '繁體中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    'Traditional Chinese',
  ),
  english('English', Locale('en'), 'English');

  const AppLanguage(this.label, this.locale, this.promptName);
  final String label;
  final Locale locale;
  final String promptName;

  static AppLanguage of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppLanguageScope>()
          ?.language ??
      simplified;

  String translate(String value) => switch (this) {
    simplified => value,
    traditional =>
      _traditional[value] ??
          value.split('').map((char) => _traditionalChars[char] ?? char).join(),
    english => _english[value] ?? _englishDynamic(value),
  };
}

class AppLanguageScope extends InheritedWidget {
  const AppLanguageScope({
    super.key,
    required this.language,
    required super.child,
  });
  final AppLanguage language;

  @override
  bool updateShouldNotify(AppLanguageScope oldWidget) =>
      language != oldWidget.language;
}

extension AppTranslation on BuildContext {
  String tr(String value) => AppLanguage.of(this).translate(value);
}

class AppText extends StatelessWidget {
  const AppText(
    this.value, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });
  final String value;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(
    context.tr(value),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
  );
}

const _english = <String, String>{
  '离线语音': 'Offline voice',
  '离线模型已安装': 'Offline model installed',
  '下载约 241 MB。安装后，系统语音不可用时将自动使用手机转写。':
      'About 241 MB. After installation, your phone will transcribe speech when system recognition is unavailable.',
  '下载离线模型': 'Download offline model',
  '下载失败，请检查网络后重试': 'Download failed. Check your connection and try again.',
  '离线语音暂时不可用': 'Offline voice is unavailable',
  '语音输入': 'Voice input',
  '取消语音输入': 'Cancel voice input',
  '正在打开麦克风': 'Opening microphone',
  '正在聆听': 'Listening',
  '继续语音输入': 'Resume voice input',
  '语音输入已暂停': 'Voice input paused',
  '正在转写': 'Transcribing',
  '请在系统设置中允许麦克风和语音识别':
      'Allow microphone and speech recognition in system settings',
  '没听清，请再说一次': 'No speech recognized. Try again.',
  '系统语音识别暂时不可用': 'System speech recognition is unavailable',
  '无法导入备份': 'Could not import backup',
  '数据包已卸载': 'Data pack removed',
  '数据包已导入': 'Data pack imported',
  '认证失败，请检查 API Key 与模型权限。':
      'Authentication failed. Check your API key and model access.',
  '接口或模型不存在，请检查 Base URL、模型 ID 或手动填写模型。':
      'Endpoint or model not found. Check the base URL and model ID.',
  '请求受限，请检查 API 额度与限流设置。':
      'Request limited. Check your API quota and rate limits.',
  '接口拒绝请求，请检查模型是否支持 Chat Completions 和工具调用。':
      'Request rejected. Check whether the model supports Chat Completions and tool calling.',
  '连接失败，请检查网络与 API 地址。':
      'Connection failed. Check the network and API address.',
  '操作失败，请重试。': 'Something went wrong. Try again.',
  '请帮我记午餐。': 'Help me log lunch.',
  '我今天练了': 'My workout today was ',
  '怎么安排饮食和蛋白质？': 'How should I plan my meals and protein intake?',
  '清空失败': 'Could not clear chat',
  '无法保存引导进度': 'Could not save setup progress',
  '导入完成': 'Import complete',
  '浏览数据': 'Browse data',
  '更新数据包': 'Update pack',
  '搜索英文或常见中文名称': 'Search in English or common Chinese names',
  '上一页': 'Previous page',
  '下一页': 'Next page',
  '示范图加载失败': 'Could not load demonstration image',
  '无法读取数据包状态': 'Could not load data packs',
  '卸载': 'Uninstall',
  '下载并安装': 'Download and install',
  '日期（YYYY-MM-DD）': 'Date (YYYY-MM-DD)',
  '份量，例如 150 g': 'Portion, e.g. 150 g',
  '热量（kcal）': 'Calories (kcal)',
  '蛋白质（g）': 'Protein (g)',
  '碳水（g）': 'Carbs (g)',
  '脂肪（g）': 'Fat (g)',
  '负重（kg）': 'Load (kg)',
  '体重（kg）': 'Weight (kg)',
  '近 7 日训练容量': 'Training volume over 7 days',
  '还没有体重记录。': 'No weight entries yet.',
  '图片': 'Image',
  '无负重': 'Bodyweight',
  '每只手': 'Per hand',
  '总负重': 'Total load',
  '估算': 'Estimate',
  '男': 'Male',
  '女': 'Female',
  '追加记录': 'Add an entry',
  '当前体脂（选填）': 'Current body fat (optional)',
  '无法读取本地设置': 'Could not load local settings',
  '设置身体资料': 'Set up body profile',
  '配置模型连接': 'Connect a model',
  '保存连接，可返回对话。': 'Connection saved.',
  '正在生成…': 'Generating…',
  '小计': 'Subtotal',
  '估算合计': 'Estimated total',
  '暂无摄入记录': 'No intake logged',
  '设备本地数据包': 'Local data packs',
  '对话': 'Chat',
  '记录与趋势': 'Records & trends',
  '数据包': 'Data packs',
  '身体资料': 'Body profile',
  '摄入方案': 'Intake plans',
  '设置': 'Settings',
  '打开侧栏': 'Open sidebar',
  '今日记录': 'Today',
  '对话历史': 'Chat history',
  '新建对话': 'New chat',
  '新对话': 'New conversation',
  '照片记录': 'Photo log',
  '会话标题': 'Conversation title',
  '编辑标题': 'Edit title',
  '删除会话': 'Delete conversation',
  '删除会话？': 'Delete this conversation?',
  '暂无对话': 'No chats yet',
  '语言': 'Language',
  '本地备份': 'Local backup',
  '开源许可': 'Open-source licenses',
  'GitHub 仓库': 'GitHub repository',
  '已复制链接': 'Link copied',
  '无法打开浏览器，已复制链接': 'Could not open browser; link copied',
  '导出 JSON': 'Export JSON',
  '导入 JSON': 'Import JSON',
  '导入备份': 'Import backup',
  '导入': 'Import',
  '已导入备份': 'Backup imported',
  '无法导出备份': 'Could not export backup',
  '模型连接': 'Model connection',
  '供应商': 'Provider',
  '模型 ID': 'Model ID',
  '思考强度': 'Reasoning effort',
  '模型默认': 'Model default',
  '关闭思考': 'Off',
  '低': 'Low',
  '中': 'Medium',
  '高': 'High',
  '最高': 'Maximum',
  '可用强度取决于模型。若接口拒绝请求，可选「模型默认」。':
      'Available levels depend on the model. If the API rejects the request, select Model default.',
  '选择模型': 'Select a model',
  '测试连接': 'Test connection',
  '连接成功': 'Connected',
  '保存连接': 'Save connection',
  '显示 Key': 'Show key',
  '隐藏 Key': 'Hide key',
  '自定义 · OpenAI 兼容': 'Custom · OpenAI-compatible',
  '没有可选模型，请输入模型 ID': 'No models listed. Enter a model ID.',
  '重新加载': 'Reload',
  '身体资料已保存': 'Body profile saved',
  '开始使用 Chatalorie': 'Get started with Chatalorie',
  '上一步': 'Back',
  '连接模型': 'Connect a model',
  '选择数据包': 'Choose data packs',
  '稍后连接': 'Connect later',
  '暂不安装': 'Skip installation',
  '继续': 'Continue',
  '暂不下载': 'Skip download',
  '稍后设定': 'Set up later',
  '性别': 'Sex',
  '男性': 'Male',
  '女性': 'Female',
  '年龄': 'Age',
  '岁': 'years',
  '当前体重': 'Current weight',
  '体重': 'Weight',
  '身高': 'Height',
  '日常活动': 'Activity',
  '目标': 'Goal',
  '减脂': 'Fat loss',
  '维持': 'Maintain',
  '增肌': 'Build muscle',
  '基本久坐，很少运动': 'Mostly sedentary',
  '日常走动多，每周轻度运动 1–3 天': 'Light activity, 1–3 days per week',
  '每周中等强度运动约 3–5 天': 'Moderate activity, about 3–5 days per week',
  '体力劳动或几乎每天高强度训练': 'Physical work or frequent intense training',
  '体脂（选填）': 'Body fat (optional)',
  '当前体脂': 'Current body fat',
  '目标体脂': 'Target body fat',
  '保存资料': 'Save profile',
  '无法保存摄入目标': 'Could not save profile',
  '新建方案': 'New plan',
  '编辑方案': 'Edit plan',
  '方案名称': 'Plan name',
  '方案类型': 'Plan type',
  '每日相同': 'Same every day',
  '自定义': 'Custom',
  '已启用': 'Active',
  '启用': 'Activate',
  '编辑': 'Edit',
  '保存方案': 'Save plan',
  '无法保存方案': 'Could not save plan',
  '无法启用方案': 'Could not activate plan',
  '碳循环': 'Carb cycling',
  '训练日 / 休息日': 'Training / rest days',
  '热量': 'Calories',
  '碳水比例': 'Carbohydrates (%)',
  '蛋白质比例': 'Protein (%)',
  '脂肪比例': 'Fat (%)',
  '三项比例合计须为 100%': 'Percentages must add up to 100%',
  '热量须在 1200–10000 kcal 之间': 'Calories must be between 1,200 and 10,000 kcal',
  '自动': 'Auto',
  '周一': 'Monday',
  '周二': 'Tuesday',
  '周三': 'Wednesday',
  '周四': 'Thursday',
  '周五': 'Friday',
  '周六': 'Saturday',
  '周日': 'Sunday',
  '修改身体资料': 'Change body profile',
  '修改摄入方案': 'Change intake plan',
  '确认后启用此方案': 'Activate this plan on confirmation',
  '无法保存修改': 'Could not save changes',
  '资料已变更，请在对话中重新生成草稿': 'The settings changed. Ask for a new draft in chat.',
  '确认修改': 'Confirm changes',
  '已确认': 'Confirmed',
  '待确认': 'Needs confirmation',
  '确认记录': 'Confirm entry',
  '修改': 'Edit',
  '取消': 'Cancel',
  '确认保存': 'Save',
  '没有可选模型': 'No models available',
  '无法保存语言': 'Could not save language',
  '拍照': 'Take photo',
  '照片': 'Photo library',
  '技能': 'Skills',
  '移除照片': 'Remove photo',
  '添加到对话': 'Add to chat',
  '发送': 'Send',
  '停止生成': 'Stop response',
  '配置 API Key': 'Set up API key',
  '配置模型': 'Set up a model',
  '查看示例': 'View example',
  '今天怎么吃，怎么练？': 'What are you eating or training today?',
  '记录饮食、训练，或提问…': 'Log food, a workout, or ask a question…',
  '记午餐': 'Log lunch',
  '记饮食': 'Log food',
  '记训练': 'Log workout',
  '记体重': 'Log weight',
  '问营养': 'Ask about nutrition',
  '对话选项': 'Chat options',
  '清空对话': 'Clear chat',
  '清空对话？': 'Clear chat?',
  '清空': 'Clear',
  '聊天消息和未确认卡片将被删除。你仍可在记录页查看已保存的日志。':
      'Messages and unconfirmed drafts will be removed. Saved entries remain available in Records.',
  '无法读取照片': 'Could not read photo',
  '保存失败，请重试': 'Could not save. Try again.',
  '无法加载离线示例': 'Could not load the example',
  '本地记录读取失败，点击重试': 'Could not load records. Tap to retry.',
  '保存失败': 'Could not save',
  '删除记录': 'Delete entry',
  '删除': 'Delete',
  '删除失败': 'Could not delete',
  '无法读取本地记录，点击重试': 'Could not load records. Tap to retry.',
  '手动记录': 'Add entry',
  '当天还没有记录。': 'No entries for this day.',
  '记录操作': 'Entry actions',
  '今天': 'Today',
  '上个月': 'Previous month',
  '下个月': 'Next month',
  '上一周': 'Previous week',
  '下一周': 'Next week',
  '展开月历': 'Expand month view',
  '收起月历': 'Collapse month view',
  '绿色日期有记录': 'Green dates have entries',
  '近 7 日摄入': 'Intake over 7 days',
  '近 7 日训练量': 'Training volume over 7 days',
  '近 7 日宏量营养': 'Macros over 7 days',
  '单位 g': 'In grams',
  '最近体重': 'Recent weight',
  '还没有完整的宏量营养记录。': 'No complete macro entries yet.',
  '实际摄入': 'Actual',
  '当日目标': 'Daily target',
  '今日目标': 'Today’s target',
  '还没有记录。': 'No entries yet.',
  '尚无摄入记录': 'No intake logged',
  '高碳日': 'High-carb day',
  '低碳日': 'Low-carb day',
  '训练日': 'Training day',
  '休息日': 'Rest day',
  '碳水': 'Carbs',
  '蛋白质': 'Protein',
  '脂肪': 'Fat',
  '饮食': 'Meal',
  '训练': 'Workout',
  '早餐': 'Breakfast',
  '午餐': 'Lunch',
  '晚餐': 'Dinner',
  '加餐': 'Snack',
  '日期': 'Date',
  '餐次': 'Meal',
  '菜名或食物': 'Food',
  '食物名称': 'Food name',
  '份量': 'Portion',
  '营养素（选填）': 'Macros (optional)',
  '添加食物': 'Add food',
  '移除此项': 'Remove item',
  '动作': 'Exercise',
  '组数': 'Sets',
  '每组次数': 'Reps per set',
  '训练方式': 'Workout type',
  '食物与营养': 'Food & nutrition',
  '训练动作': 'Exercises',
  '已安装': 'Installed',
  '下载安装': 'Download',
  '更新': 'Update',
  '查看': 'View',
  '关闭': 'Close',
  '输入英文关键词': 'Search by English keyword',
  '读取失败': 'Could not load',
  '没有结果': 'No results',
  '早上好': 'Good morning',
  '中午好': 'Good afternoon',
  '下午好': 'Good afternoon',
  '晚上好': 'Good evening',
  '夜深了，早点休息': 'Late night, rest well',
  '拍照或说一句，就能记下这一餐': 'Snap a photo or say a word to log',
  '拍照记录': 'Snap food',
  '趋势': 'Trends',
  '7日均': '7-day avg',
  '记录': 'Records',
  '方案': 'Plans',
  '资料': 'Profile',
  '数据': 'Packs',
  '未填写': 'Not set',
  '返回': 'Back',
  '聊天': 'Chat',
  '会话': 'Sessions',
  '相册': 'Gallery',
  '连拍': 'Burst',
  '继续拍摄': 'Take another',
  '完成': 'Done',
  '添加照片': 'Add photos',
  '先连接一个模型，就可以开始对话。': 'Connect a model to start chatting.',
  '记饮食、训练、体重，或直接提问…': 'Log food, workouts, weight, or ask…',
  '今天还剩多少热量': 'Calories left today',
  '调整摄入方案': 'Adjust intake plan',
  '你好！发送文字、食物照片，或用 @记饮食 / @记训练 / @记体重 生成草稿。也可以直接问我「今天还剩多少热量」或「调整我的摄入方案」。':
      'Hi! Send text or food photos, or use @diet / @workout / @weight to draft entries. You can also ask "How many calories left today?" or "Adjust my intake plan".',
  '已发送照片': 'Photo attached',
  '当前使用': 'Active',
  '执行周期': 'Schedule',
  '周一到周日分别设置': 'Per weekday (Mon–Sun)',
  '应用到全周': 'Apply to all days',
  '已应用到周一至周日': 'Applied to all weekdays',
  '自动估算热量': 'Auto calories',
  '手动填写热量': 'Manual calories',
  '三大营养素比例': 'Macro split',
  '换算克数预览': 'Macro gram preview',
  '保存': 'Save',
  '删除方案': 'Delete plan',
  '方案已删除': 'Plan deleted',
  '方案已保存': 'Plan saved',
  '方案已创建并启用': 'Plan created and activated',
  '至少保留一个摄入方案': 'Keep at least one intake plan',
  '例如：高蛋白减脂方案': 'e.g. High-protein fat loss',
  '近 7 日热量与目标对比': '7-day calories vs target',
  '实际': 'Actual',
  '近 7 日宏量营养 (g)': '7-day macros (g)',
  '负重训练容量 (kg)': 'Training volume (kg)',
  '最近体重变化 (kg)': 'Recent weight (kg)',
  '还没有训练记录。': 'No workout entries yet.',
  '代谢估算': 'Metabolic estimate',
  '基础代谢': 'BMR',
  '日常消耗': 'TDEE',
  '建议摄入': 'Recommended',
  '未安装': 'Not installed',
  '模型连接已保存': 'Connection saved',
  '所有饮食、训练、体重和对话记录均保存在本机，可随时导出或合并恢复。':
      'All meals, workouts, weight logs, and chats stay on your device. Export or merge anytime.',
  '用量': 'Usage',
  '今日': 'Today',
  '7 天': '7 days',
  '30 天': '30 days',
  '全部': 'All',
  '总消耗': 'Total usage',
  '请求次数': 'Requests',
  '次请求': 'requests',
  '缓存命中率': 'Cache hit rate',
  '输入 · 缓存命中': 'Input · cached',
  '输入 · 未缓存': 'Input · uncached',
  '输入合计': 'Total input',
  '输入': 'Input',
  '输出': 'Output',
  '缓存': 'Cached',
  '未缓存': 'Uncached',
  '按模型': 'By model',
  '每日用量': 'Daily usage',
  '峰值': 'Peak',
  '这段时间还没有用量': 'No usage in this period',
  '发起对话后，这里会统计各模型消耗的 token。':
      'Token usage per model appears here after you chat.',
  '用量来自模型接口返回的统计，仅保存在本机。输入包含缓存命中和未缓存两部分；服务未返回缓存数据时，缓存命中计为 0。':
      'Usage comes from the counts returned by the model API and stays on this device. Input is split into cached and uncached tokens; if the provider reports no cache data, cached is counted as 0.',
  '清空用量统计': 'Clear usage stats',
  '将删除本机保存的全部 token 用量统计，对话和记录不受影响。':
      'All token usage stats on this device will be deleted. Chats and records are kept.',
  '无法读取用量统计，点击重试': 'Could not load usage. Tap to retry',
};

String _englishDynamic(String value) {
  const prefixes = {
    '碳水 ': 'Carbs ',
    '蛋白质 ': 'Protein ',
    '脂肪 ': 'Fat ',
    '目标 ': 'Target ',
    '体重 ': 'Weight ',
    '自动 · ': 'Auto · ',
    '食物 ': 'Food ',
    '已保存到 ': 'Saved to ',
    '训练项数: ': 'Workouts: ',
    '记录条数: ': 'Entries: ',
    '饮食记录 (': 'Meals (',
    '训练记录 (': 'Workouts (',
    '体重记录 (': 'Weight (',
    '完成 (': 'Done (',
  };
  final captured = RegExp(r'^已拍 (\d+) 张$').firstMatch(value);
  if (captured != null) return 'Captured ${captured[1]}';
  final sentPhotos = RegExp(r'^已发送 (\d+) 张照片$').firstMatch(value);
  if (sentPhotos != null) return '${sentPhotos[1]} photos attached';
  final maxPhotos = RegExp(r'^最多添加 (\d+) 张照片$').firstMatch(value);
  if (maxPhotos != null) return 'Up to ${maxPhotos[1]} photos';
  final canTakeMore = RegExp(r'^可以继续拍下一道菜，最多 (\d+) 张$').firstMatch(value);
  if (canTakeMore != null) {
    return 'Keep shooting the next dish (up to ${canTakeMore[1]})';
  }
  final month = RegExp(r'^(\d+) 年 (\d+) 月$').firstMatch(value);
  if (month != null) return '${month[2]}/${month[1]}';
  if (value.startsWith('添加') ||
      value.startsWith('编辑') ||
      value.startsWith('记')) {
    for (final item in const {
      '饮食': 'meal',
      '训练': 'workout',
      '体重': 'weight',
    }.entries) {
      if (value.endsWith(item.key)) {
        return '${value.startsWith('编辑') ? 'Edit' : 'Add'} ${item.value}';
      }
    }
  }
  var result = value;
  for (final prefix in prefixes.entries) {
    result = result.replaceAll(prefix.key, prefix.value);
  }
  return result
      .replaceAll('日均 ', 'Daily avg. ')
      .replaceAll('训练 ', 'Workouts ')
      .replaceAll(' 次', '')
      .replaceAll('超出 ', 'Over ')
      .replaceAll('剩余 ', 'Remaining ');
}

const _traditional = <String, String>{
  '离线语音': '離線語音',
  '开源许可': '開源授權',
  'GitHub 仓库': 'GitHub 倉庫',
  '已复制链接': '已複製連結',
  '无法打开浏览器，已复制链接': '無法開啟瀏覽器，已複製連結',
  '离线模型已安装': '離線模型已安裝',
  '下载约 241 MB。安装后，系统语音不可用时将自动使用手机转写。':
      '下載約 241 MB。安裝後，系統語音無法使用時將自動使用手機轉寫。',
  '下载离线模型': '下載離線模型',
  '下载失败，请检查网络后重试': '下載失敗，請檢查網路後再試一次',
  '离线语音暂时不可用': '離線語音暫時無法使用',
  '语音输入': '語音輸入',
  '取消语音输入': '取消語音輸入',
  '正在打开麦克风': '正在開啟麥克風',
  '正在聆听': '正在聆聽',
  '继续语音输入': '繼續語音輸入',
  '语音输入已暂停': '語音輸入已暫停',
  '正在转写': '正在轉寫',
  '请在系统设置中允许麦克风和语音识别':
      '請在系統設定中允許麥克風與語音辨識',
  '没听清，请再说一次': '沒聽清楚，請再說一次',
  '系统语音识别暂时不可用': '系統語音辨識暫時無法使用',
  '会话标题': '對話標題',
  '编辑标题': '編輯標題',
  '摄入方案': '攝取方案',
  '模型连接': '模型連線',
  '思考强度': '思考強度',
  '模型默认': '模型預設',
  '可用强度取决于模型。若接口拒绝请求，可选「模型默认」。':
      '可用強度取決於模型。若介面拒絕請求，可選「模型預設」。',
  '测试连接': '測試連線',
  '保存连接': '儲存連線',
  '连接成功': '連線成功',
  '身体资料': '身體資料',
  '保持不变': '維持不變',
  '体脂（选填）': '體脂（選填）',
  '数据包': '資料包',
  '添加到对话': '加入對話',
  '对话历史': '對話記錄',
};

final _traditionalChars = Map<String, String>.fromEntries([
  for (final pair
      in '对對 话話 记記 录錄 趋趨 势勢 数數 据據 体體 资資 摄攝 设設 置置 开開 栏欄 历歷 暂暫 无無 语語 备備 份份 导導 进進 连連 应應 显顯 隐隱 选選 测測 试試 验驗 过過 存儲 读讀 码碼 选選 项項 别別 龄齡 标標 维維 练練 规規 计計 启啟 编編 辑輯 类類 热熱 碳碳 总總 预預 览覽 动動 确確 认認 改改 复復 错錯 拍拍 传傳 图圖 片片 除除 关關 闭閉 发發 问問 营營 养養 训訓 写寫 清清 还還 删刪 绿綠 颜顏 实實 当當 单單 词詞 载載 装裝 运運 换換 轻輕 强強 减減 增增 脂脂 个個 缺缺 变變 现現 误誤 仅僅 务務 晚晚 餐餐 饮飲 食食 组組 负負 结結 余餘 边邊 级級 继繼 续續 双雙 弹彈 达達 转轉 处處 长長 觉覺 线線 释釋 统統 为為 与與 会會 从從 么麼 让讓 吗嗎 电電 这這 简簡 复複 终終'
          .split(' '))
    MapEntry(pair[0], pair[1]),
]);
