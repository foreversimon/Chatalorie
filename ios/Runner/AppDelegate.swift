import AVFoundation
import Flutter
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let chatVoice = ChatVoiceRecognition()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    chatVoice.register(with: engineBridge.applicationRegistrar.messenger())
  }
}

private final class ChatVoiceRecognition {
  private var channel: FlutterMethodChannel?
  private var session: Int?
  private var engine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var recognizer: SFSpeechRecognizer?
  private var task: SFSpeechRecognitionTask?
  private var audioActive = false

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "chatalorie/chat_voice", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self,
            let args = call.arguments as? [String: Any],
            let id = args["session"] as? Int else {
        reply(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      switch call.method {
      case "start":
        self.close()
        self.session = id
        self.authorize(id, locale: args["locale"] as? String ?? "zh-CN")
      case "startOffline":
        self.close()
        self.session = id
        self.authorizeMicrophone(id, errorEvent: "offlineError") {
          self.startOffline(id)
        }
      case "cancel":
        if self.session == id { self.close() }
      case "finish":
        if self.session == id {
          self.stopCapture()
          self.request?.endAudio()
        }
      default:
        reply(FlutterMethodNotImplemented)
        return
      }
      reply(nil)
    }
  }

  private func authorize(_ id: Int, locale: String) {
    SFSpeechRecognizer.requestAuthorization { [weak self] status in
      DispatchQueue.main.async {
        guard let self = self, self.session == id else { return }
        guard status == .authorized else {
          self.complete(id, "error", ["code": "speechPermission"])
          return
        }
        self.authorizeMicrophone(id, errorEvent: "error") {
          self.start(id, locale: locale)
        }
      }
    }
  }

  private func authorizeMicrophone(_ id: Int, errorEvent: String, start: @escaping () -> Void) {
    AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
      DispatchQueue.main.async {
        guard let self = self, self.session == id else { return }
        if granted {
          start()
        } else {
          self.complete(id, errorEvent, ["code": "permission"])
        }
      }
    }
  }

  private func openAudioSession() throws {
    let audio = AVAudioSession.sharedInstance()
    try audio.setCategory(.record, mode: .measurement)
    try audio.setActive(true)
    audioActive = true
  }

  private func start(_ id: Int, locale: String) {
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
          recognizer.isAvailable else {
      complete(id, "error", ["code": "unavailable"])
      return
    }
    self.recognizer = recognizer
    let engine = AVAudioEngine()
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = true
    request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
    request.taskHint = .dictation
    do {
      try openAudioSession()
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        complete(id, "error", ["code": "unavailable"])
        return
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
        request.append(buffer)
        let level = Self.amplitude(buffer)
        DispatchQueue.main.async { [weak self] in
          self?.emit(id, "level", ["level": level])
        }
      }
      self.engine = engine
      self.request = request
      task = recognizer.recognitionTask(with: request) { [weak self] result, error in
        DispatchQueue.main.async {
          guard let self = self, self.session == id else { return }
          if let result = result {
            let text = result.bestTranscription.formattedString
            if result.isFinal {
              self.complete(id, "result", ["text": text])
              return
            }
            self.emit(id, "partial", ["text": text])
          }
          if let error = error as NSError? {
            let noSpeech = error.domain == "kAFAssistantErrorDomain" && error.code == 1110
            self.complete(id, "error", ["code": noSpeech ? "noSpeech" : "unavailable"])
          }
        }
      }
      engine.prepare()
      try engine.start()
      emit(id, "ready", ["clientEndpoint": true])
    } catch {
      complete(id, "error", ["code": "unavailable"])
    }
  }

  private func startOffline(_ id: Int) {
    let engine = AVAudioEngine()
    do {
      try openAudioSession()
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0,
            let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
                                    channels: 1, interleaved: true),
            let converter = AVAudioConverter(from: format, to: pcm) else {
        complete(id, "offlineError", ["code": "offlineUnavailable"])
        return
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / format.sampleRate)) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: capacity) else { return }
        var delivered = false
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, inputStatus in
          if delivered {
            inputStatus.pointee = .noDataNow
            return nil
          }
          delivered = true
          inputStatus.pointee = .haveData
          return buffer
        }
        if status == .error {
          DispatchQueue.main.async { [weak self] in
            self?.complete(id, "offlineError", ["code": "offlineUnavailable"])
          }
          return
        }
        guard let samples = converted.int16ChannelData?.pointee, converted.frameLength > 0 else { return }
        let data = Data(bytes: samples, count: Int(converted.frameLength) * MemoryLayout<Int16>.size)
        DispatchQueue.main.async { [weak self] in
          self?.emit(id, "audio", ["pcm": FlutterStandardTypedData(bytes: data)])
        }
      }
      self.engine = engine
      engine.prepare()
      try engine.start()
      emit(id, "offlineReady", [:])
    } catch {
      complete(id, "offlineError", ["code": "offlineUnavailable"])
    }
  }

  private static func amplitude(_ buffer: AVAudioPCMBuffer) -> Double {
    guard let samples = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else {
      return 0
    }
    let count = Int(buffer.frameLength)
    var squares = Double.zero
    for i in 0..<count {
      let sample = Double(samples[i])
      squares += sample * sample
    }
    let rms = sqrt(squares / Double(count))
    return min(1, max(0, (20 * log10(max(0.00001, rms)) + 52) / 42))
  }

  private func emit(_ id: Int, _ type: String, _ fields: [String: Any]) {
    guard session == id else { return }
    var event = fields
    event["session"] = id
    event["type"] = type
    channel?.invokeMethod("event", arguments: event)
  }

  private func complete(_ id: Int, _ type: String, _ fields: [String: Any]) {
    emit(id, type, fields)
    if session == id { close() }
  }

  private func stopCapture() {
    if let engine = engine {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
      self.engine = nil
    }
  }

  private func close() {
    session = nil
    stopCapture()
    task?.cancel()
    task = nil
    request = nil
    recognizer = nil
    if audioActive {
      audioActive = false
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
}
