import UIKit
import Flutter
import AVFoundation
import GameController

class RustDeskFlutterViewController: FlutterViewController {
  private var pointerLocked: Bool = false
  private var inRemoteSession: Bool = false

  override var prefersPointerLocked: Bool {
    return pointerLocked
  }

  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
    return inRemoteSession ? .all : []
  }

  override var prefersHomeIndicatorAutoHidden: Bool {
    return inRemoteSession
  }

  func updatePointerLock(inSession: Bool, locked: Bool) {
    DispatchQueue.main.async {
      let sessionChanged = self.inRemoteSession != inSession
      let lockChanged = self.pointerLocked != locked
      self.inRemoteSession = inSession
      self.pointerLocked = locked
      if sessionChanged {
        self.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        self.setNeedsUpdateOfHomeIndicatorAutoHidden()
      }
      if lockChanged {
        self.setNeedsUpdateOfPrefersPointerLocked()
      }
    }
  }
}

final class IosPointerLockManager {
  private weak var viewController: RustDeskFlutterViewController?
  private let channel: FlutterMethodChannel
  private var inRemoteSession: Bool = false
  private var isAppActive: Bool = true
  private var isLocked: Bool = false
  private var observers: [NSObjectProtocol] = []

  init(viewController: RustDeskFlutterViewController) {
    self.viewController = viewController
    self.channel = FlutterMethodChannel(
      name: "org.rustdesk.rustdesk/ios_pointer",
      binaryMessenger: viewController.binaryMessenger
    )
    setupChannel()
    setupObservers()
  }

  deinit {
    detachAllMice()
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func setupChannel() {
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "setInRemoteSession":
        let active = (call.arguments as? Bool) ?? false
        self.inRemoteSession = active
        self.refreshState()
        result(self.isLocked)
      case "getStatus":
        result([
          "locked": self.isLocked,
          "hasMouse": self.hasConnectedMouse(),
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupObservers() {
    let nc = NotificationCenter.default
    observers.append(
      nc.addObserver(
        forName: .GCMouseDidConnect,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.refreshState()
      }
    )
    observers.append(
      nc.addObserver(
        forName: .GCMouseDidDisconnect,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.refreshState()
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIApplication.willResignActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.isAppActive = false
        self?.refreshState()
      }
    )
    observers.append(
      nc.addObserver(
        forName: UIApplication.didBecomeActiveNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.isAppActive = true
        self?.refreshState()
      }
    )
  }

  private func hasConnectedMouse() -> Bool {
    return !GCMouse.mice().isEmpty || GCMouse.current != nil
  }

  private func refreshState() {
    let hasMouse = hasConnectedMouse()
    let shouldLock = inRemoteSession && isAppActive && hasMouse
    if shouldLock {
      attachAllMice()
    } else {
      detachAllMice()
    }
    let lockChanged = (isLocked != shouldLock)
    isLocked = shouldLock
    viewController?.updatePointerLock(inSession: inRemoteSession, locked: shouldLock)
    if lockChanged {
      DispatchQueue.main.async { [weak self] in
        self?.channel.invokeMethod("onPointerLockChanged", arguments: [
          "locked": shouldLock,
          "hasMouse": hasMouse,
        ])
      }
    }
  }

  private func attachAllMice() {
    var mice = GCMouse.mice()
    if let current = GCMouse.current, !mice.contains(where: { $0 === current }) {
      mice.append(current)
    }
    for mouse in mice {
      guard let input = mouse.mouseInput else { continue }
      input.mouseMovedHandler = { [weak self] _, deltaX, deltaY in
        guard let self = self, self.isLocked else { return }
        if deltaX == 0 && deltaY == 0 { return }
        DispatchQueue.main.async {
          self.channel.invokeMethod("onMouseDelta", arguments: [
            "dx": Double(deltaX),
            "dy": Double(-deltaY),
          ])
        }
      }
      input.leftButton.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.channel.invokeMethod("onMouseButton", arguments: [
            "button": "left",
            "pressed": pressed,
          ])
        }
      }
      input.rightButton?.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.channel.invokeMethod("onMouseButton", arguments: [
            "button": "right",
            "pressed": pressed,
          ])
        }
      }
      input.middleButton?.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.channel.invokeMethod("onMouseButton", arguments: [
            "button": "wheel",
            "pressed": pressed,
          ])
        }
      }
      if let aux = input.auxiliaryButtons {
        if aux.count > 0 {
          aux[0].pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self = self, self.isLocked else { return }
            DispatchQueue.main.async {
              self.channel.invokeMethod("onMouseButton", arguments: [
                "button": "back",
                "pressed": pressed,
              ])
            }
          }
        }
        if aux.count > 1 {
          aux[1].pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self = self, self.isLocked else { return }
            DispatchQueue.main.async {
              self.channel.invokeMethod("onMouseButton", arguments: [
                "button": "forward",
                "pressed": pressed,
              ])
            }
          }
        }
      }
      input.scroll.valueChangedHandler = { [weak self] _, xValue, yValue in
        guard let self = self, self.isLocked else { return }
        if xValue == 0 && yValue == 0 { return }
        DispatchQueue.main.async {
          self.channel.invokeMethod("onMouseScroll", arguments: [
            "dx": Double(xValue),
            "dy": Double(yValue),
          ])
        }
      }
    }
  }

  private func detachAllMice() {
    var mice = GCMouse.mice()
    if let current = GCMouse.current, !mice.contains(where: { $0 === current }) {
      mice.append(current)
    }
    for mouse in mice {
      guard let input = mouse.mouseInput else { continue }
      input.mouseMovedHandler = nil
      input.leftButton.pressedChangedHandler = nil
      input.rightButton?.pressedChangedHandler = nil
      input.middleButton?.pressedChangedHandler = nil
      input.scroll.valueChangedHandler = nil
      if let aux = input.auxiliaryButtons {
        for btn in aux {
          btn.pressedChangedHandler = nil
        }
      }
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var pointerLockManager: IosPointerLockManager?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      // Mix remote audio with other apps while still respecting silent mode.
      try AVAudioSession.sharedInstance().setCategory(.ambient)
    } catch {
      NSLog("Failed to configure audio mixing: %@", error.localizedDescription)
    }
    dummyMethodToEnforceBundling();
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // With the UIScene life cycle, the FlutterViewController only exists once the scene
  // connects, and FlutterAppDelegate reaches its engine through `window`. A launch URL
  // also arrives with the scene instead of in launchOptions, so forward it to plugins here.
  func sceneWillConnect(window: UIWindow?, launchURL: URL?) {
    self.window = window
    GeneratedPluginRegistrant.register(with: self)
    if pointerLockManager == nil,
       let controller = window?.rootViewController as? RustDeskFlutterViewController {
      pointerLockManager = IosPointerLockManager(viewController: controller)
    }
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let launchURL = launchURL {
      launchOptions[.url] = launchURL
    }
    _ = super.application(UIApplication.shared, didFinishLaunchingWithOptions: launchOptions)
  }
    
  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}
