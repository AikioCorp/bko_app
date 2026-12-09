import Flutter
import UIKit
import UserNotifications
import AVFoundation
import AVKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BkoHostedVideo") {
      registrar.register(BkoHostedVideoFactory(messenger: registrar.messenger()),
                         withId: "studio.bamakopodcast.app/hosted-video")
    }
  }
}


// Hosted MP4/HLS only. YouTube continues to use its official iframe player.
private final class BkoHostedVideoFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    BkoHostedVideo(frame: frame, id: viewId, args: args, messenger: messenger)
  }
}

private final class BkoPlayerSurface: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private final class BkoHostedVideo: NSObject, FlutterPlatformView,
    AVPictureInPictureControllerDelegate {
  private let surface: BkoPlayerSurface
  private let channel: FlutterMethodChannel
  private let player = AVPlayer()
  private var pip: AVPictureInPictureController?
  private var timeObserver: Any?
  private var statusObserver: NSKeyValueObservation?
  private var playingObserver: NSKeyValueObservation?
  private var notifications: [NSObjectProtocol] = []
  private var desiredPlaying = false
  private var speed: Float = 1
  private var disposed = false

  init(frame: CGRect, id: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    surface = BkoPlayerSurface(frame: frame)
    channel = FlutterMethodChannel(name: "studio.bamakopodcast.app/hosted-video/\(id)",
                                   binaryMessenger: messenger)
    super.init()
    guard let data = args as? [String: Any], let raw = data["url"] as? String,
          let url = URL(string: raw), ["https", "http"].contains(url.scheme ?? ""),
          let host = url.host?.lowercased(),
          !["youtube.com", "youtube-nocookie.com", "youtu.be"].contains(where: {
            host == $0 || host.hasSuffix("." + $0)
          }) else { return }
    surface.playerLayer.player = player
    surface.playerLayer.videoGravity = .resizeAspect
    if #available(iOS 15.0, *) {
      player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    }
    if AVPictureInPictureController.isPictureInPictureSupported() {
      pip = AVPictureInPictureController(playerLayer: surface.playerLayer)
      pip?.delegate = self
      if #available(iOS 14.2, *) {
        pip?.canStartPictureInPictureAutomaticallyFromInline = true
      }
    }
    desiredPlaying = data["playing"] as? Bool ?? false
    speed = (data["speed"] as? NSNumber)?.floatValue ?? 1
    let item = AVPlayerItem(url: url)
    player.replaceCurrentItem(with: item)
    statusObserver = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self = self, !self.disposed else { return }
        if item.status == .failed { self.channel.invokeMethod("error", arguments: nil) }
      }
    }
    let position = (data["position"] as? NSNumber)?.doubleValue ?? 0
    player.seek(to: CMTime(seconds: position / 1000, preferredTimescale: 1000))
    playingObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
      guard player.timeControlStatus != .waitingToPlayAtSpecifiedRate else { return }
      DispatchQueue.main.async {
        self?.channel.invokeMethod("playing", arguments: player.timeControlStatus == .playing)
      }
    }
    timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5,
      preferredTimescale: 1000), queue: .main) { [weak self] time in
      guard let self = self, !self.disposed else { return }
      let duration = self.player.currentItem?.duration.seconds ?? 0
      self.channel.invokeMethod("progress", arguments: [
        "position": time.seconds.isFinite ? Int(time.seconds * 1000) : 0,
        "duration": duration.isFinite ? Int(duration * 1000) : 0])
    }
    notifications.append(NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
        self?.channel.invokeMethod("ended", arguments: nil)
    })
    notifications.append(NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
        guard let self = self else { return }
        // Detach only the visual output when PiP is unavailable; audio keeps playing.
        if self.pip?.isPictureInPictureActive != true {
          self.surface.playerLayer.player = nil
        }
    })
    notifications.append(NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
        guard let self = self else { return }
        self.surface.playerLayer.player = self.player
    })
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, !self.disposed else { result(nil); return }
      switch call.method {
      case "playback":
        if let data = call.arguments as? [String: Any] {
          self.desiredPlaying = data["playing"] as? Bool ?? false
          self.speed = (data["speed"] as? NSNumber)?.floatValue ?? 1
          self.applyPlayback()
        }
      case "seek":
        if let ms = call.arguments as? NSNumber {
          self.player.seek(to: CMTime(seconds: ms.doubleValue / 1000, preferredTimescale: 1000))
        }
      case "pip":
        if self.pip?.isPictureInPicturePossible == true {
          self.pip?.startPictureInPicture()
        }
      case "dispose": self.cleanup()
      default: result(FlutterMethodNotImplemented); return
      }
      result(nil)
    }
    applyPlayback()
  }

  private func applyPlayback() {
    if desiredPlaying {
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback)
        try session.setActive(true)
        player.playImmediately(atRate: speed)
      } catch { channel.invokeMethod("error", arguments: nil) }
    } else { player.pause() }
  }

  func view() -> UIView { surface }

  func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    surface.playerLayer.player = player
    completionHandler(true)
  }

  private func cleanup() {
    if disposed { return }
    disposed = true
    channel.setMethodCallHandler(nil)
    pip?.stopPictureInPicture()
    pip?.delegate = nil
    pip = nil
    player.pause()
    if let token = timeObserver { player.removeTimeObserver(token) }
    timeObserver = nil
    statusObserver = nil
    playingObserver = nil
    notifications.forEach { NotificationCenter.default.removeObserver($0) }
    notifications.removeAll()
    surface.playerLayer.player = nil
    player.replaceCurrentItem(with: nil)
  }
  deinit { cleanup() }
}
