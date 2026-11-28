# Chatalorie

Chatalorie 是一款以对话为入口的健身日志。你可以记录饮食、训练和体重，查看每日摄入与趋势，也可以手动补录。数据保存在设备本地，AI 模型由你自行配置。

## 功能

- 用文字或照片生成记录草稿，确认后才写入日志。支持用 `@` 选择记饮食、记训练或记体重。
- 在对话中查询指定日期或区间的日志，也可以提出身体资料和摄入方案修改。修改需要在应用内确认。
- 摄入方案支持为每天使用同一目标，或按星期设置不同目标。每天的营养素克数根据热量和比例计算。
- 支持简体中文、繁體中文和 English。设置页可导入和导出 JSON 备份。

## 下载 Android

前往 [GitHub Releases](https://github.com/foreversimon/Chatalorie/releases) 下载 Android ARM64 APK。首次从浏览器安装时，按系统提示允许该来源安装应用。

如果手机装过早期测试包，而且系统提示签名冲突，请先在 App 的 **设置 → 本地备份** 导出 JSON，再卸载测试包、安装正式版并导入备份。模型连接的 API Key 需要重新填写。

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

Android 发布包使用本机的 `android/key.properties`，设置 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`。密钥文件和此配置应保存在本地。配置完成后，可用 `flutter build apk --release --target-platform android-arm64` 构建发布包。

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

## 开源许可与品牌

Chatalorie 的自研代码采用 [Apache License 2.0](LICENSE)。第三方字体、依赖、数据和语音模型适用各自的上游条款，具体来源见 [NOTICE](NOTICE)。

Chatalorie 的项目名称和官方 Logo 用于识别官方版本。提及项目来源时可以使用项目名称。发布衍生版本时，请使用自己的应用名称和图标，并清楚标明与官方版本的关系。

在 App 的 **设置 → 开源许可** 中可以查看随安装包提供的许可与声明。
