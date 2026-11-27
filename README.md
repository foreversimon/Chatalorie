# Chatalorie

Chatalorie 是一款以对话为入口的健身日志。你可以记录饮食、训练和体重，查看每日摄入与趋势，也可以手动补录。数据保存在设备本地，AI 模型由你自行配置。

## v0.1.0 源码预览

- 用文字或照片生成记录草稿，确认后才写入日志。支持用 `@` 选择记饮食、记训练或记体重。
- 在对话中查询指定日期或区间的日志，也可以提出身体资料和摄入方案修改。修改需要在应用内确认。
- 摄入方案支持为每天使用同一目标，或按星期设置不同目标。每天的营养素克数根据热量和比例计算。
- 支持简体中文、繁體中文和 English。设置页可导入和导出 JSON 备份。

## 从源码运行

使用 Flutter 3.50 或更新的稳定版。Android 需要 Android SDK 和设备或模拟器，iOS 需要 macOS 和 Xcode。

```sh
dart tool/bootstrap.dart
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run
```

初始化脚本会生成缺少的 Android 或 iOS 平台目录，并配置所需的平台权限。iOS 真机运行时需要在 Xcode 里配置签名。

## 模型连接

在 **设置 → 模型连接** 选择供应商，填入 API Key 和模型 ID。自定义供应商还需要 HTTPS Base URL。可以从模型 ID 右侧下拉选取服务返回的模型，也可以手动输入。测试连接通过后会显示勾。

记录草稿、历史查询和设置草稿需要模型支持 Chat Completions 工具调用。照片需要支持图像输入的模型。使用 AI 时，相关消息、所附照片及 AI 按需查询到的数据会发往所配置的服务。API Key 存在系统安全存储中，不随 JSON 备份导出。

## 可选数据包

数据包由用户主动下载安装。源码和安装包均不捆绑数据集。

- [USDA FoodData Central](https://fdc.nal.usda.gov/download-datasets/) 提供 Foundation Foods 数据，使用 CC0。
- [Free Exercise DB](https://github.com/yuhonas/free-exercise-db) 提供英文动作库，上游标注 Unlicense。

## 离线语音

Android 和 iOS 可以在 **设置 → 离线语音** 提前下载约 241 MB 的模型。系统语音识别不可用时，聊天会切换到手机本地转写。Silero 检测到停说后，转写结果会按正常聊天消息发送。离线模式只在设备上处理麦克风音频，后续 AI 回复仍取决于配置的聊天服务。

此功能使用 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)、[Silero VAD](https://github.com/snakers4/silero-vad) 和 FunASR 的 [SenseVoiceSmall int8](https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17)。权重按需下载并遵循 [FunASR 模型许可](https://github.com/modelscope/FunASR#license)。

## 摄入目标

身体资料用于估算自动热量目标。计算以 [Mifflin–St Jeor](https://pubmed.ncbi.nlm.nih.gov/2305711/) 静息代谢公式为基础，结合活动等级和目标调整。估算值可在摄入方案中改成手动热量。保存多个方案后，可切换当前启用的方案。
