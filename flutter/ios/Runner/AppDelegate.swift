import UIKit
import Flutter
import AVFoundation
import GameController

class RustDeskFlutterViewController: FlutterViewController {
  private var pointerLocked: Bool = false
  private var inRemoteSession: Bool = false
  var captureHardwareKeyboard: Bool = false

  override var prefersPointerLocked: Bool {
    return pointerLocked
  }

  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
    return inRemoteSession ? .all : []
  }

  override var prefersHomeIndicatorAutoHidden: Bool {
    return inRemoteSession
  }

  override var canBecomeFirstResponder: Bool {
    return true
  }

  private lazy var capturedKeyCommands: [UIKeyCommand] = {
    let pairs: [(String, UIKeyModifierFlags)] = [
      (".", [.command]),
      (UIKeyCommand.inputEscape, [.control, .shift]),
      (UIKeyCommand.inputEscape, [.control]),
      (UIKeyCommand.inputEscape, [.command]),
      (UIKeyCommand.inputEscape, []),
      ("v", [.command]),
      ("c", [.command]),
      ("x", [.command]),
      ("a", [.command]),
      ("z", [.command]),
      ("z", [.command, .shift]),
      ("d", [.command]),
      ("e", [.command]),
      ("r", [.command]),
      ("l", [.command]),
      (" ", [.command]),
      ("\t", [.command]),
      ("\t", [.command, .shift]),
      ("\t", [.alternate]),
      ("\t", [.alternate, .shift]),
    ]
    return pairs.map { input, flags in
      let cmd = UIKeyCommand(
        input: input,
        modifierFlags: flags,
        action: #selector(handleCapturedKeyCommand(_:))
      )
      if #available(iOS 15.0, *) {
        cmd.wantsPriorityOverSystemBehavior = true
      }
      return cmd
    }
  }()

  override var keyCommands: [UIKeyCommand]? {
    if captureHardwareKeyboard {
      return capturedKeyCommands
    }
    return super.keyCommands
  }

  @objc private func handleCapturedKeyCommand(_ sender: UIKeyCommand) {
    // Raw USB HID key events are already forwarded via GCKeyboard.coalesced.
    // Claiming these commands with wantsPriorityOverSystemBehavior prevents
    // iPadOS UIKit from hijacking Cmd+. (cancelOperation:), Ctrl+Shift+Esc, etc.
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if captureHardwareKeyboard {
      return
    }
    super.pressesBegan(presses, with: event)
  }

  override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if captureHardwareKeyboard {
      return
    }
    super.pressesChanged(presses, with: event)
  }

  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if captureHardwareKeyboard {
      return
    }
    super.pressesEnded(presses, with: event)
  }

  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    if captureHardwareKeyboard {
      return
    }
    super.pressesCancelled(presses, with: event)
  }

  func updatePointerLock(inSession: Bool, locked: Bool, captureKeyboard: Bool) {
    DispatchQueue.main.async {
      let sessionChanged = self.inRemoteSession != inSession
      let lockChanged = self.pointerLocked != locked
      self.inRemoteSession = inSession
      self.pointerLocked = locked
      self.captureHardwareKeyboard = captureKeyboard
      if captureKeyboard && !self.isFirstResponder {
        self.becomeFirstResponder()
      }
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
  private var softKeyboardOpen: Bool = false
  private var isLocked: Bool = false
  private var isKeyboardCaptured: Bool = false
  private var heldKeys: Set<Int> = []
  private var repeatKeyCode: Int? = nil
  private var repeatDelayWorkItem: DispatchWorkItem? = nil
  private var repeatTimer: Timer? = nil
  private var observers: [NSObjectProtocol] = []
  private let deltaLock = NSLock()
  private var pendingDeltaX: Double = 0
  private var pendingDeltaY: Double = 0
  private var deltaDispatchScheduled: Bool = false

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
    detachKeyboard()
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
        if !active {
          self.softKeyboardOpen = false
        }
        self.refreshState()
        result([
          "locked": self.isLocked,
          "hasMouse": self.hasConnectedMouse(),
          "keyboardCaptured": self.isKeyboardCaptured,
        ])
      case "setSoftKeyboardOpen":
        let open = (call.arguments as? Bool) ?? false
        self.softKeyboardOpen = open
        self.refreshState()
        result(self.isKeyboardCaptured)
      case "getStatus":
        result([
          "locked": self.isLocked,
          "hasMouse": self.hasConnectedMouse(),
          "keyboardCaptured": self.isKeyboardCaptured,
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
        forName: .GCKeyboardDidConnect,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.refreshState()
      }
    )
    observers.append(
      nc.addObserver(
        forName: .GCKeyboardDidDisconnect,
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

  private func hasConnectedKeyboard() -> Bool {
    return GCKeyboard.coalesced != nil
  }

  private func isModifierHid(_ hid: Int) -> Bool {
    return (hid >= 0xE0 && hid <= 0xE7) || hid == 0x39
  }

  private func stopKeyRepeat() {
    repeatDelayWorkItem?.cancel()
    repeatDelayWorkItem = nil
    repeatTimer?.invalidate()
    repeatTimer = nil
    repeatKeyCode = nil
  }

  private func startKeyRepeat(for hid: Int) {
    stopKeyRepeat()
    if isModifierHid(hid) {
      return
    }
    repeatKeyCode = hid
    let work = DispatchWorkItem { [weak self] in
      guard let self = self, self.isKeyboardCaptured, self.repeatKeyCode == hid, self.heldKeys.contains(hid) else {
        return
      }
      self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.045, repeats: true) { [weak self] _ in
        guard let self = self, self.isKeyboardCaptured, self.repeatKeyCode == hid, self.heldKeys.contains(hid) else {
          self?.stopKeyRepeat()
          return
        }
        self.channel.invokeMethod("onRawKey", arguments: [
          "usbHid": hid,
          "pressed": true,
        ])
      }
    }
    repeatDelayWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: work)
  }

  private func releaseAllHeldKeys() {
    stopKeyRepeat()
    if heldKeys.isEmpty {
      return
    }
    let keysToRelease = Array(heldKeys)
    heldKeys.removeAll()
    for hid in keysToRelease {
      channel.invokeMethod("onRawKey", arguments: [
        "usbHid": hid,
        "pressed": false,
      ])
    }
  }

  private func attachKeyboard() {
    guard let input = GCKeyboard.coalesced?.keyboardInput else { return }
    input.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
      let hid = Int(keyCode.rawValue)
      if hid <= 0 { return }
      DispatchQueue.main.async {
        guard let self = self, self.isKeyboardCaptured else { return }
        if pressed {
          self.heldKeys.insert(hid)
          self.startKeyRepeat(for: hid)
        } else {
          self.heldKeys.remove(hid)
          if self.repeatKeyCode == hid {
            self.stopKeyRepeat()
          }
        }
        self.channel.invokeMethod("onRawKey", arguments: [
          "usbHid": hid,
          "pressed": pressed,
        ])
      }
    }
  }

  private func detachKeyboard() {
    GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = nil
    releaseAllHeldKeys()
  }

  private func refreshState() {
    let hasMouse = hasConnectedMouse()
    let hasKeyboard = hasConnectedKeyboard()
    let shouldLock = inRemoteSession && isAppActive && hasMouse
    let shouldCaptureKeyboard = inRemoteSession && isAppActive && !softKeyboardOpen && hasKeyboard

    if shouldLock {
      attachAllMice()
    } else {
      detachAllMice()
    }

    if shouldCaptureKeyboard {
      attachKeyboard()
    } else {
      detachKeyboard()
    }

    let stateChanged = (isLocked != shouldLock) || (isKeyboardCaptured != shouldCaptureKeyboard)
    isLocked = shouldLock
    isKeyboardCaptured = shouldCaptureKeyboard
    viewController?.updatePointerLock(
      inSession: inRemoteSession,
      locked: shouldLock,
      captureKeyboard: shouldCaptureKeyboard
    )
    if stateChanged {
      DispatchQueue.main.async { [weak self] in
        self?.channel.invokeMethod("onPointerLockChanged", arguments: [
          "locked": shouldLock,
          "hasMouse": hasMouse,
          "keyboardCaptured": shouldCaptureKeyboard,
        ])
      }
    }
  }

  private func enqueueMouseDelta(dx: Double, dy: Double) {
    var shouldDispatch = false
    deltaLock.lock()
    pendingDeltaX += dx
    pendingDeltaY += dy
    if !deltaDispatchScheduled {
      deltaDispatchScheduled = true
      shouldDispatch = true
    }
    deltaLock.unlock()
    if shouldDispatch {
      DispatchQueue.main.async { [weak self] in
        self?.flushPendingMouseDelta()
      }
    }
  }

  private func flushPendingMouseDelta() {
    deltaLock.lock()
    let dx = pendingDeltaX
    let dy = pendingDeltaY
    pendingDeltaX = 0
    pendingDeltaY = 0
    deltaDispatchScheduled = false
    deltaLock.unlock()
    guard isLocked, (dx != 0 || dy != 0) else { return }
    channel.invokeMethod("onMouseDelta", arguments: [
      "dx": dx,
      "dy": dy,
    ])
  }

  private func clearPendingMouseDelta() {
    deltaLock.lock()
    pendingDeltaX = 0
    pendingDeltaY = 0
    deltaDispatchScheduled = false
    deltaLock.unlock()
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
        self.enqueueMouseDelta(dx: Double(deltaX), dy: Double(-deltaY))
      }
      input.leftButton.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.flushPendingMouseDelta()
          self.channel.invokeMethod("onMouseButton", arguments: [
            "button": "left",
            "pressed": pressed,
          ])
        }
      }
      input.rightButton?.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.flushPendingMouseDelta()
          self.channel.invokeMethod("onMouseButton", arguments: [
            "button": "right",
            "pressed": pressed,
          ])
        }
      }
      input.middleButton?.pressedChangedHandler = { [weak self] _, _, pressed in
        guard let self = self, self.isLocked else { return }
        DispatchQueue.main.async {
          self.flushPendingMouseDelta()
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
              self.flushPendingMouseDelta()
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
              self.flushPendingMouseDelta()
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
          self.flushPendingMouseDelta()
          self.channel.invokeMethod("onMouseScroll", arguments: [
            "dx": Double(xValue),
            "dy": Double(yValue),
          ])
        }
      }
    }
  }

  private func detachAllMice() {
    clearPendingMouseDelta()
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
