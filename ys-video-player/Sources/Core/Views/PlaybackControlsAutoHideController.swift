import AVFoundation
import AVKit
import AppKit
import Foundation
import ObjectiveC

/// 决定视频播放时控件与鼠标指针在空闲超时后应采取的行为。
/// 纯函数实现，便于单元测试覆盖所有边界条件。
enum PlaybackControlsAutoHidePolicy {
    static let idleTimeout: TimeInterval = 3.0
    static let pointerMoveThreshold: CGFloat = 0.5
    
    struct Context: Equatable, Sendable {
        var isPlaying: Bool
        var isApplicationActive: Bool
        var isWindowKey: Bool
        var isFullScreen: Bool
        var isTransitioningFullScreen: Bool
        var isPointerInsideVideo: Bool
        var isTopmostWindowUnderPointer: Bool
        var isMouseButtonPressed: Bool
        var isMenuTracking: Bool
        var hasAttachedSheetOrPopover: Bool
        var isScrubbing: Bool
        var isVoiceOverEnabled: Bool
    }
    
    enum IdleAction: Equatable, Sendable {
        case none
        case hideControlsOnly
        case hideControlsAndCursor
    }
    
    static func idleAction(for context: Context) -> IdleAction {
        guard context.isPlaying,
              context.isApplicationActive,
              context.isWindowKey,
              !context.isTransitioningFullScreen,
              !context.isMouseButtonPressed,
              !context.isMenuTracking,
              !context.hasAttachedSheetOrPopover,
              !context.isScrubbing,
              !context.isVoiceOverEnabled
        else {
            return .none
        }
        
        if context.isPointerInsideVideo && context.isTopmostWindowUnderPointer {
            return .hideControlsAndCursor
        }
        
        if !context.isFullScreen && !context.isPointerInsideVideo {
            return .hideControlsOnly
        }
        
        return .none
    }
    
    static func shouldTreatAsPointerMovement(
        from previous: CGPoint?,
        to current: CGPoint,
        delta: CGVector,
        isCurrentlyHidden: Bool
    ) -> Bool {
        guard let previous else {
            return true
        }
        
        let distance = hypot(current.x - previous.x, current.y - previous.y)
        let deltaMagnitude = hypot(delta.dx, delta.dy)
        
        if isCurrentlyHidden {
            return distance > 0 || deltaMagnitude > 0
        }
        
        return distance >= pointerMoveThreshold || deltaMagnitude >= pointerMoveThreshold
    }
}

/// 隔离与 macOS `AVPlayerView` 内部状态机的交互，规避 AVKit 中
/// `AVDesktopPlayerViewContentView.updateTrackingAreas` 导致 `_mouseIsOverControlsView`
/// 永久卡在 `true`（尤其在全屏切换、窗口缩放、滚动及鼠标停留在浮层控件区域时）的问题。
///
/// 所有运行时访问都严格检查 selector 响应与 ObjC ivar 类型编码；
/// 如果未来系统版本调整了内部实现，则自动回退到公开 API（`controlsStyle` + `NSCursor`）。
@MainActor
enum AVPlayerViewControlsBridge {
    private static let mouseOverControlsIvarName = "_mouseIsOverControlsView"
    private static let showControlsCountIvarName = "_showControlsCount"
    private static let hideControlsSelector = NSSelectorFromString("_hideControlsWithTrigger:")
    private static let invalidateTemporaryTimerSelector = NSSelectorFromString("_invalidateTemporaryControlsTimer")
    private static let controlsViewControllerSelector = NSSelectorFromString("controlsViewController")
    private static let activeControlsViewControllerSelector = NSSelectorFromString("activeControlsViewController")
    private static let isPresentingPopoverSelector = NSSelectorFromString("isPresentingPopover")
    private static let playerControllerSelector = NSSelectorFromString("playerController")
    private static let isScrubbingSelector = NSSelectorFromString("isScrubbing")
    
    /// `AVPlayerView.contentOverlayView` 是公开 API；其 `superview` 就是实际承载视频与控件的
    /// 内容视图，即使进入分离式全屏（contentView 被迁移到全屏窗口）也始终指向正确的视图与窗口。
    static func activeContentView(for playerView: AVPlayerView) -> NSView? {
        playerView.contentOverlayView?.superview
    }
    
    static func isPointerOverControlsView(in playerView: AVPlayerView, screenPoint: NSPoint) -> Bool? {
        guard let contentView = activeContentView(for: playerView),
              let controlsVC = performObjectGetter(on: contentView, selector: controlsViewControllerSelector)
                as? NSViewController
        else {
            return nil
        }
        
        let controlsView = controlsVC.view
        guard let window = controlsView.window,
              !controlsView.isHiddenOrHasHiddenAncestor
        else {
            return false
        }
        
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let localPoint = controlsView.convert(windowPoint, from: nil)
        return controlsView.bounds.contains(localPoint)
    }
    
    /// 如果 AVKit 内部仍认为鼠标停留在控件区域，但实际指针已离开控件矩形，则立即修复该陈旧标记。
    static func repairStaleControlsHoverIfNeeded(for playerView: AVPlayerView, screenPoint: NSPoint) {
        guard let contentView = activeContentView(for: playerView),
              readBoolIvar(on: contentView, name: mouseOverControlsIvarName) == true
        else {
            return
        }
        
        if isPointerOverControlsView(in: playerView, screenPoint: screenPoint) == false {
            _ = writeBoolIvar(on: contentView, name: mouseOverControlsIvarName, value: false)
        }
    }
    
    static func isScrubbing(in playerView: AVPlayerView) -> Bool {
        guard let contentView = activeContentView(for: playerView),
              let playerController = performObjectGetter(on: contentView, selector: playerControllerSelector)
        else {
            return false
        }
        
        return performBoolGetter(on: playerController, selector: isScrubbingSelector) ?? false
    }
    
    static func isPresentingPopover(in playerView: AVPlayerView) -> Bool {
        guard let controlsVC = performObjectGetter(
            on: playerView,
            selector: activeControlsViewControllerSelector
        ) else {
            return false
        }
        
        return performBoolGetter(on: controlsVC, selector: isPresentingPopoverSelector) ?? false
    }
    
    /// 触发 AVKit 原生淡出动画隐藏播放控件（保留同一 controlsViewController 实例，无闪烁或位置重置）。
    /// 返回 `false` 表示当前系统版本不再匹配该内部入口，调用方应使用公开 API 回退方案。
    @discardableResult
    static func hideControlsNatively(for playerView: AVPlayerView, hidePointer: Bool) -> Bool {
        guard let contentView = activeContentView(for: playerView),
              contentView.responds(to: hideControlsSelector),
              let method = class_getInstanceMethod(type(of: contentView), hideControlsSelector)
        else {
            return false
        }
        
        _ = writeBoolIvar(on: contentView, name: mouseOverControlsIvarName, value: false)
        
        typealias HideControlsFn = @convention(c) (AnyObject, Selector, Int) -> Void
        let hideControls = unsafeBitCast(method_getImplementation(method), to: HideControlsFn.self)
        
        if hidePointer {
            // trigger 0: 清理 AVKit 的定时器和 _showControlsCount，标记隐藏指针并执行原生淡出动画
            hideControls(contentView, hideControlsSelector, 0)
        } else {
            // 鼠标已离开视频区域（窗口模式）：仅隐藏控件、不隐藏指针
            if contentView.responds(to: invalidateTemporaryTimerSelector),
               let invalidateMethod = class_getInstanceMethod(
                   type(of: contentView),
                   invalidateTemporaryTimerSelector
               )
            {
                typealias VoidFn = @convention(c) (AnyObject, Selector) -> Void
                let invalidate = unsafeBitCast(method_getImplementation(invalidateMethod), to: VoidFn.self)
                invalidate(contentView, invalidateTemporaryTimerSelector)
            }
            _ = writeIntIvar(on: contentView, name: showControlsCountIvarName, value: 0)
            hideControls(contentView, hideControlsSelector, 2)
        }
        
        return true
    }
    
    // MARK: - Runtime Helpers
    
    private static func performObjectGetter(on object: AnyObject, selector: Selector) -> AnyObject? {
        guard let nsObject = object as? NSObject,
              nsObject.responds(to: selector)
        else {
            return nil
        }
        
        return nsObject.perform(selector)?.takeUnretainedValue()
    }
    
    private static func performBoolGetter(on object: AnyObject, selector: Selector) -> Bool? {
        guard let nsObject = object as? NSObject,
              nsObject.responds(to: selector),
              let method = class_getInstanceMethod(type(of: nsObject), selector)
        else {
            return nil
        }
        
        typealias BoolGetterFn = @convention(c) (AnyObject, Selector) -> ObjCBool
        let getter = unsafeBitCast(method_getImplementation(method), to: BoolGetterFn.self)
        return getter(nsObject, selector).boolValue
    }
    
    private static func readBoolIvar(on object: AnyObject, name: String) -> Bool? {
        guard let ivar = class_getInstanceVariable(type(of: object), name),
              let encodingPtr = ivar_getTypeEncoding(ivar)
        else {
            return nil
        }
        
        let encoding = String(cString: encodingPtr)
        guard encoding == "B" || encoding == "c" else {
            return nil
        }
        
        let address = Unmanaged.passUnretained(object).toOpaque().advanced(by: ivar_getOffset(ivar))
        return address.load(as: UInt8.self) != 0
    }
    
    private static func writeBoolIvar(on object: AnyObject, name: String, value: Bool) -> Bool {
        guard let ivar = class_getInstanceVariable(type(of: object), name),
              let encodingPtr = ivar_getTypeEncoding(ivar)
        else {
            return false
        }
        
        let encoding = String(cString: encodingPtr)
        guard encoding == "B" || encoding == "c" else {
            return false
        }
        
        let address = Unmanaged.passUnretained(object).toOpaque().advanced(by: ivar_getOffset(ivar))
        address.storeBytes(of: UInt8(value ? 1 : 0), as: UInt8.self)
        return true
    }
    
    private static func writeIntIvar(on object: AnyObject, name: String, value: Int) -> Bool {
        guard let ivar = class_getInstanceVariable(type(of: object), name),
              let encodingPtr = ivar_getTypeEncoding(ivar)
        else {
            return false
        }
        
        let encoding = String(cString: encodingPtr)
        guard encoding == "q" || encoding == "Q" else {
            return false
        }
        
        let address = Unmanaged.passUnretained(object).toOpaque().advanced(by: ivar_getOffset(ivar))
        address.storeBytes(of: value, as: Int.self)
        return true
    }
}

/// 监听播放状态、全屏生命周期、局部鼠标与菜单事件，确保视频播放时只要鼠标静止超过阈值，
/// 窗口模式与全屏模式下都能稳定自动隐藏播放控件与鼠标指针。
@MainActor
final class PlaybackControlsAutoHideController {
    private weak var playerView: AVPlayerView?
    private weak var player: AVPlayer?
    
    private var playerStatusObservation: NSKeyValueObservation?
    private var localEventMonitor: Any?
    private var notificationTokens: [NSObjectProtocol] = []
    private var idleTimer: Timer?
    private var postTransitionRepairTask: Task<Void, Never>?
    
    private var isFullScreen = false
    private var isTransitioningFullScreen = false
    private var activeMenuTrackingCount = 0
    private var wasPointerInsideVideo = false
    private var isHiddenByAutoHide = false
    private var didHideUsingStyleFallback = false
    private var lastPointerScreenLocation: NSPoint?
    
    private let idleTimeout: TimeInterval
    
    init(idleTimeout: TimeInterval = PlaybackControlsAutoHidePolicy.idleTimeout) {
        self.idleTimeout = idleTimeout
    }
    
    isolated deinit {
        teardown()
    }
    
    func attach(playerView: AVPlayerView, player: AVPlayer) {
        let playerViewChanged = self.playerView !== playerView
        let playerChanged = self.player !== player
        
        self.playerView = playerView
        self.player = player
        
        if localEventMonitor == nil {
            installEventMonitor()
        }
        if notificationTokens.isEmpty {
            installNotificationObservers()
        }
        if playerChanged || playerStatusObservation == nil {
            observePlaybackStatus(of: player)
        }
        if playerViewChanged || playerChanged {
            lastPointerScreenLocation = NSEvent.mouseLocation
            wasPointerInsideVideo = isPointerInsideActiveVideo(screenPoint: NSEvent.mouseLocation)
            scheduleAutoHideIfEligible()
        }
    }
    
    func willEnterFullScreen() {
        isTransitioningFullScreen = true
        cancelTimers()
        restoreFallbackControlsIfNeeded()
        unhideCursorIfHiddenByController()
    }
    
    func didEnterFullScreen() {
        isFullScreen = true
        isTransitioningFullScreen = false
        isHiddenByAutoHide = false
        lastPointerScreenLocation = NSEvent.mouseLocation
        wasPointerInsideVideo = true
        repairHoverAndScheduleAfterTransition()
    }
    
    func willExitFullScreen() {
        isTransitioningFullScreen = true
        cancelTimers()
        restoreFallbackControlsIfNeeded()
        unhideCursorIfHiddenByController()
    }
    
    func didExitFullScreen() {
        isFullScreen = false
        isTransitioningFullScreen = false
        isHiddenByAutoHide = false
        let screenPoint = NSEvent.mouseLocation
        lastPointerScreenLocation = screenPoint
        wasPointerInsideVideo = isPointerInsideActiveVideo(screenPoint: screenPoint)
        repairHoverAndScheduleAfterTransition()
    }
    
    func teardown() {
        cancelTimers()
        
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        
        playerStatusObservation = nil
        restoreFallbackControlsIfNeeded()
        unhideCursorIfHiddenByController()
        
        isFullScreen = false
        isTransitioningFullScreen = false
        activeMenuTrackingCount = 0
        wasPointerInsideVideo = false
        lastPointerScreenLocation = nil
        playerView = nil
        player = nil
    }
    
    // MARK: - Observers
    
    private func observePlaybackStatus(of player: AVPlayer) {
        playerStatusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) {
            [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackStatusChange()
            }
        }
    }
    
    private func installEventMonitor() {
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .scrollWheel,
        ]
        
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleLocalEvent(event)
            }
            return event
        }
    }
    
    private func installNotificationObservers() {
        let center = NotificationCenter.default
        
        notificationTokens = [
            center.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.activeMenuTrackingCount = 0
                    self.cancelTimers()
                    self.unhideCursorIfHiddenByController()
                }
            },
            center.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleAutoHideIfEligible()
                }
            },
            center.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.activeMenuTrackingCount += 1
                    self.cancelIdleTimer()
                }
            },
            center.addObserver(
                forName: NSMenu.didEndTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.activeMenuTrackingCount = max(0, self.activeMenuTrackingCount - 1)
                    self.scheduleAutoHideIfEligible()
                }
            },
            center.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let windowID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self,
                          let activeWindow = self.activeWindow(),
                          windowID == ObjectIdentifier(activeWindow)
                    else {
                        return
                    }
                    self.cancelIdleTimer()
                    self.unhideCursorIfHiddenByController()
                }
            },
            center.addObserver(
                forName: NSPopover.didCloseNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.scheduleAutoHideIfEligible()
                }
            },
            center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let windowID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self,
                          let activeWindow = self.activeWindow(),
                          windowID == ObjectIdentifier(activeWindow)
                    else {
                        return
                    }
                    self.scheduleAutoHideIfEligible()
                }
            },
        ]
    }
    
    // MARK: - Event Handling
    
    private func handlePlaybackStatusChange() {
        guard let player else {
            cancelTimers()
            return
        }
        
        if player.timeControlStatus == .playing {
            scheduleAutoHideIfEligible()
        } else {
            cancelIdleTimer()
            restoreFallbackControlsIfNeeded()
            unhideCursorIfHiddenByController()
        }
    }
    
    private func handleLocalEvent(_ event: NSEvent) {
        guard let playerView else { return }
        
        let screenPoint = NSEvent.mouseLocation
        
        switch event.type {
        case .mouseMoved:
            AVPlayerViewControlsBridge.repairStaleControlsHoverIfNeeded(
                for: playerView,
                screenPoint: screenPoint
            )
            
            let isInside = isPointerInsideActiveVideo(screenPoint: screenPoint)
            defer { wasPointerInsideVideo = isInside }
            
            if isInside {
                let moved = !wasPointerInsideVideo
                    || PlaybackControlsAutoHidePolicy.shouldTreatAsPointerMovement(
                        from: lastPointerScreenLocation,
                        to: screenPoint,
                        delta: CGVector(dx: event.deltaX, dy: event.deltaY),
                        isCurrentlyHidden: isHiddenByAutoHide
                    )
                
                guard moved else { return }
                
                lastPointerScreenLocation = screenPoint
                isHiddenByAutoHide = false
                restoreFallbackControlsIfNeeded()
                scheduleAutoHideIfEligible()
            } else {
                cancelIdleTimer()
                if wasPointerInsideVideo {
                    lastPointerScreenLocation = nil
                    isHiddenByAutoHide = false
                    if shouldHideControlsOnPointerExit() {
                        hideControls(hidePointer: false)
                    }
                }
            }
            
        case .leftMouseDown, .rightMouseDown:
            cancelIdleTimer()
            if isPointerInsideActiveVideo(screenPoint: screenPoint) {
                AVPlayerViewControlsBridge.repairStaleControlsHoverIfNeeded(
                    for: playerView,
                    screenPoint: screenPoint
                )
                isHiddenByAutoHide = false
                restoreFallbackControlsIfNeeded()
            }
            
        case .leftMouseUp, .rightMouseUp:
            if NSEvent.pressedMouseButtons == 0 {
                lastPointerScreenLocation = screenPoint
                scheduleAutoHideIfEligible()
            }
            
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            cancelIdleTimer()
            if isPointerInsideActiveVideo(screenPoint: screenPoint) {
                lastPointerScreenLocation = screenPoint
                isHiddenByAutoHide = false
                restoreFallbackControlsIfNeeded()
            }
            
        case .scrollWheel:
            let isInside = isPointerInsideActiveVideo(screenPoint: screenPoint)
            wasPointerInsideVideo = isInside
            if !isInside {
                cancelIdleTimer()
                unhideCursorIfHiddenByController()
                if shouldHideControlsOnPointerExit() {
                    hideControls(hidePointer: false)
                }
            }
            
        default:
            break
        }
    }
    
    // MARK: - Scheduling & Execution
    
    private func repairHoverAndScheduleAfterTransition() {
        postTransitionRepairTask?.cancel()
        if let playerView {
            AVPlayerViewControlsBridge.repairStaleControlsHoverIfNeeded(
                for: playerView,
                screenPoint: NSEvent.mouseLocation
            )
        }
        
        // AVKit 在全屏切换完成后的下一帧可能再执行一次 updateTrackingAreas，补做一次校验
        postTransitionRepairTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled, let playerView = self.playerView else { return }
            let point = NSEvent.mouseLocation
            AVPlayerViewControlsBridge.repairStaleControlsHoverIfNeeded(
                for: playerView,
                screenPoint: point
            )
            if !self.isFullScreen && !self.isPointerInsideActiveVideo(screenPoint: point) {
                if self.shouldHideControlsOnPointerExit() {
                    self.hideControls(hidePointer: false)
                }
            } else {
                self.scheduleAutoHideIfEligible()
            }
        }
        
        scheduleAutoHideIfEligible()
    }
    
    private func scheduleAutoHideIfEligible() {
        cancelIdleTimer()
        
        guard let player,
              player.timeControlStatus == .playing,
              !isTransitioningFullScreen,
              NSEvent.pressedMouseButtons == 0,
              activeMenuTrackingCount == 0
        else {
            return
        }
        
        idleTimer = Timer.scheduledTimer(withTimeInterval: idleTimeout, repeats: false) {
            [weak self] _ in
            MainActor.assumeIsolated {
                self?.evaluateIdleTimeout()
            }
        }
    }
    
    private func evaluateIdleTimeout() {
        idleTimer = nil
        
        let action = PlaybackControlsAutoHidePolicy.idleAction(for: currentPolicyContext())
        switch action {
        case .none:
            break
            
        case .hideControlsOnly:
            hideControls(hidePointer: false)
            
        case .hideControlsAndCursor:
            hideControls(hidePointer: true)
            NSCursor.setHiddenUntilMouseMoves(true)
            isHiddenByAutoHide = true
        }
    }
    
    private func shouldHideControlsOnPointerExit() -> Bool {
        let context = currentPolicyContext()
        return PlaybackControlsAutoHidePolicy.idleAction(for: context) == .hideControlsOnly
    }
    
    private func hideControls(hidePointer: Bool) {
        guard let playerView else { return }
        
        if AVPlayerViewControlsBridge.hideControlsNatively(for: playerView, hidePointer: hidePointer) {
            return
        }
        
        if playerView.controlsStyle != .none {
            playerView.controlsStyle = .none
            didHideUsingStyleFallback = true
        }
    }
    
    private func restoreFallbackControlsIfNeeded() {
        guard didHideUsingStyleFallback, let playerView else { return }
        didHideUsingStyleFallback = false
        if playerView.controlsStyle == .none {
            playerView.controlsStyle = .floating
        }
    }
    
    private func unhideCursorIfHiddenByController() {
        guard isHiddenByAutoHide else { return }
        isHiddenByAutoHide = false
        NSCursor.setHiddenUntilMouseMoves(false)
    }
    
    private func cancelIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
    }
    
    private func cancelTimers() {
        cancelIdleTimer()
        postTransitionRepairTask?.cancel()
        postTransitionRepairTask = nil
    }
    
    // MARK: - Window / Pointer Geometry
    
    private func activeVideoView() -> NSView? {
        guard let playerView else { return nil }
        if let contentView = AVPlayerViewControlsBridge.activeContentView(for: playerView),
           contentView.window != nil
        {
            return contentView
        }
        if isFullScreen,
           let keyWindow = NSApp.keyWindow,
           keyWindow.styleMask.contains(.fullScreen),
           let contentView = keyWindow.contentView
        {
            return contentView
        }
        return playerView
    }
    
    private func activeWindow() -> NSWindow? {
        activeVideoView()?.window
    }
    
    private func isPointerInsideActiveVideo(screenPoint: NSPoint) -> Bool {
        guard let view = activeVideoView(),
              let window = view.window,
              window.isVisible
        else {
            return false
        }
        
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let localPoint = view.convert(windowPoint, from: nil)
        return view.visibleRect.contains(localPoint)
    }
    
    private func currentPolicyContext() -> PlaybackControlsAutoHidePolicy.Context {
        let screenPoint = NSEvent.mouseLocation
        let window = activeWindow()
        let isInside = isPointerInsideActiveVideo(screenPoint: screenPoint)
        let isTopmost: Bool
        if let window {
            isTopmost = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
                == window.windowNumber
        } else {
            isTopmost = false
        }
        
        let hasPopoverOrSheet: Bool
        if let window {
            let hasVisiblePopoverChild = (window.childWindows ?? []).contains { child in
                child.isVisible
                    && String(describing: type(of: child)).localizedCaseInsensitiveContains("Popover")
            }
            let avKitPopover = playerView.map {
                AVPlayerViewControlsBridge.isPresentingPopover(in: $0)
            } ?? false
            hasPopoverOrSheet = window.attachedSheet != nil || hasVisiblePopoverChild || avKitPopover
        } else {
            hasPopoverOrSheet = false
        }
        
        let isScrubbing = playerView.map { AVPlayerViewControlsBridge.isScrubbing(in: $0) } ?? false
        
        return PlaybackControlsAutoHidePolicy.Context(
            isPlaying: player?.timeControlStatus == .playing,
            isApplicationActive: NSApp.isActive,
            isWindowKey: window?.isKeyWindow ?? false,
            isFullScreen: isFullScreen || (window?.styleMask.contains(.fullScreen) ?? false),
            isTransitioningFullScreen: isTransitioningFullScreen,
            isPointerInsideVideo: isInside,
            isTopmostWindowUnderPointer: isTopmost,
            isMouseButtonPressed: NSEvent.pressedMouseButtons != 0,
            isMenuTracking: activeMenuTrackingCount > 0,
            hasAttachedSheetOrPopover: hasPopoverOrSheet,
            isScrubbing: isScrubbing,
            isVoiceOverEnabled: NSWorkspace.shared.isVoiceOverEnabled
        )
    }
}
