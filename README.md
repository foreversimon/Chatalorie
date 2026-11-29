# Chatalorie

Chatalorie 是一款本地优先的对话式健身与营养日志。用文字、照片或语音记录饮食、训练和体重，查看每日摄入与趋势。日志保存在设备上，AI 模型由你自行配置。

[官方网站](https://foreversimon.github.io/chatalorie-site/) · [下载 Android APK](https://github.com/foreversimon/Chatalorie/releases/latest)

## 下载与上手

1. 在最新 Release 的 **Assets** 中下载带有 `android-arm64` 的 APK。安装包适用于 ARM64 设备，要求 Android 7.0 或更高版本。首次安装时，按系统提示允许当前来源安装应用。
2. 打开 **设置 → 模型连接**，选择供应商，填写 API Key 和模型 ID，再测试连接。模型 ID 可手动填写，也可从供应商返回的列表中选择。自定义供应商需要填写 HTTPS Base URL。
3. 在聊天中输入文字、附上照片或使用语音。可用 `@` 指定记饮食、记训练或记体重，核对草稿后再保存。也可以直接手动补录。

从早期测试包升级时，如果遇到签名冲突，请先在 **设置 → 本地备份** 导出 JSON，再卸载旧版、安装正式版并导入备份。导入后需要重新填写模型连接的 API Key。

## 主要功能

- **查询和调整**。在对话中查询某一天或一段时间的日志，也可以让 AI 起草身体资料或摄入方案的修改。设置变更在应用内确认后才生效。
- **摄入方案**。可保存多个方案并切换当前方案，设置每日统一目标或按星期指定目标。应用根据热量和营养素比例计算每天的克数。
- **本地备份**。在设置中导出和导入 JSON 备份。界面支持简体中文、繁體中文和 English。

自动热量目标根据静息代谢、活动等级和目标估算，也可手动设定。静息代谢采用 [Mifflin–St Jeor 公式](https://pubmed.ncbi.nlm.nih.gov/2305711/)。

## 数据与隐私

- **AI 请求**。记录草稿、历史查询和设置草稿需要模型支持 Chat Completions 工具调用，照片分析还需要图像输入支持。使用 AI 时，相关消息、附加照片及 AI 按需查询到的数据会发送给你配置的服务。API Key 保存在系统安全存储中，且不会包含在 JSON 备份里。
- **离线语音**。Android 和 iOS 可在 **设置 → 离线语音** 下载约 241 MB 的模型。应用优先使用国内镜像，单个文件下载或校验失败时会自动改用 Hugging Face。系统语音识别不可用时，应用会在设备上转写音频。检测到停说后，转写文本会作为聊天消息发送，AI 回复仍由你配置的服务处理。
- **可选数据包**。食物和动作数据按需下载。Foundation Foods 食品数据采用 CC0，英文动作库采用 Unlicense。[USDA FoodData Central](https://fdc.nal.usda.gov/download-datasets/) · [Free Exercise DB](https://github.com/yuhonas/free-exercise-db)

## 本地开发

使用 Flutter 3.50 或更新的稳定版。Android 需要 Android SDK 和真机或模拟器。iOS 需要 macOS 和 Xcode，真机运行还需在 Xcode 配置签名。

```sh
flutter pub get
flutter devices
flutter run
```

如需补齐缺失的 Android 或 iOS 平台目录，先运行 `dart tool/bootstrap.dart`。静态检查和测试可用 `flutter analyze --no-fatal-infos` 和 `flutter test`。

### 构建 Android 发布包

在本机的 `android/key.properties` 中配置 `storeFile`、`storePassword`、`keyAlias` 和 `keyPassword`。密钥文件和配置仅保存在本机。

```sh
flutter build apk --release --target-platform android-arm64 --split-per-abi --android-project-arg=force-version-code-ignoring-abi=true
```

生成的签名包位于 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`，版本号沿用 `pubspec.yaml`。

## 开源许可与品牌

Chatalorie 的自研代码采用 Apache License 2.0。[项目许可证](LICENSE)

第三方字体、依赖、数据和语音模型适用各自的上游条款。在应用的 **设置 → 开源许可** 中也可以查看随安装包提供的许可与声明。[第三方声明](NOTICE)

Chatalorie 的项目名称和官方 Logo 用于识别官方版本。提及项目来源时可以使用项目名称。发布衍生版本时，请使用自己的应用名称和图标，并清楚标明与官方版本的关系。

## 联系与交流

如果你在使用中有任何问题、功能建议，或者想交流 AI / 健身控卡相关想法，欢迎通过以下方式联系我：

- **微信**：`windsyouarethehero`（添加时可备注 `Chatalorie`）
- **GitHub Issues**：[https://github.com/foreversimon/Chatalorie/issues](https://github.com/foreversimon/Chatalorie/issues)

## 请作者喝杯咖啡

如果 Chatalorie 对你有帮助，欢迎请我喝杯咖啡。谢谢你的支持！

可以用支付宝或微信扫码，点击图片可查看原图。

<p>
  <a href="docs/images/support-alipay.jpg"><img src="docs/images/support-alipay.jpg" alt="支付宝收款码" width="250"></a>
  <a href="docs/images/support-wechat-pay.png"><img src="docs/images/support-wechat-pay.png" alt="微信支付收款码" width="250"></a>
</p>
