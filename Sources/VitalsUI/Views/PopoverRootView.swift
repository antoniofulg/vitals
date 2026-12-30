import AppKit
import SwiftUI
import VitalsCore

public struct PopoverRootView: View {
    @Bindable public var store: MetricsStore
    public var trackPopoverLifecycle: Bool
    @Environment(\.colorScheme) private var inheritedColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: MetricsStore, trackPopoverLifecycle: Bool = true) {
        self.store = store
        self.trackPopoverLifecycle = trackPopoverLifecycle
    }

    private var effectiveColorScheme: ColorScheme {
        store.settings.preferredColorScheme ?? inheritedColorScheme
    }

    private var maxPopoverContentHeight: CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 900
        return max(520, min(760, screenHeight - 96))
    }

    public var body: some View {
        let maxContentHeight = maxPopoverContentHeight
        let resolvedScheme = effectiveColorScheme

        VStack(spacing: 9) {
            TopControlBar(store: store)

            if store.isShowingSettings {
                FittingScrollView(maxHeight: maxContentHeight) {
                    SettingsTabView(store: store)
                }
            } else {
                switch store.activeTab {
                case .overview:
                    FittingScrollView(maxHeight: maxContentHeight) {
                        GlassEffectContainer(spacing: 8) {
                            VStack(spacing: 8) {
                                CPUCardView(
                                    cpu: store.snapshot.cpu,
                                    history: store.cpuHistory
                                )

                                MemoryCardView(memory: store.snapshot.memory)

                                StorageCardView(
                                    storage: store.snapshot.storage,
                                    showDiskIO: store.settings.showDiskIO
                                )

                                TopProcessesCardView(
                                    rows: store.overviewTopProcesses,
                                    totalCount: store.snapshot.processes.totalCount,
                                    onSelectAll: {
                                        if reduceMotion {
                                            store.jumpToProcesses(filter: "")
                                        } else {
                                            withAnimation(.snappy(duration: 0.25)) {
                                                store.jumpToProcesses(filter: "")
                                            }
                                        }
                                    },
                                    onSelectProcess: { proc in
                                        if reduceMotion {
                                            store.jumpToProcesses(filter: proc.name)
                                        } else {
                                            withAnimation(.snappy(duration: 0.25)) {
                                                store.jumpToProcesses(filter: proc.name)
                                            }
                                        }
                                    }
                                )
                            }
                        }
                    }

                case .processes:
                    ProcessesTabView(store: store, listHeight: min(540, maxContentHeight - 40))
                }
            }
        }
        .padding(12)
        .frame(width: 368)
        .background {
            if trackPopoverLifecycle {
                // Subtle adaptive Liquid Glass substrate so switching Dark/Light visibly transforms
                // the popover regardless of the desktop wallpaper behind it.
                (resolvedScheme == .dark
                    ? Color(hex: 0x0C1018, alpha: 0.42)
                    : Color(hex: 0xF5F7FC, alpha: 0.52))
                .ignoresSafeArea()
            }
        }
        .environment(\.colorScheme, resolvedScheme)
        .preferredColorScheme(store.settings.preferredColorScheme)
        .background {
            if trackPopoverLifecycle {
                WindowVisibilityBridge(
                    appearance: store.settings.appearance,
                    onVisibilityChanged: { visible in
                        store.isPopoverOpen = visible
                    },
                    onWindowBecameKey: {
                        if store.isShowingSettings {
                            store.settings.syncLaunchAtLoginStatus()
                        }
                    }
                )
            }
        }
        .onAppear {
            if trackPopoverLifecycle {
                store.isPopoverOpen = true
            }
        }
        .onDisappear {
            if trackPopoverLifecycle {
                store.isPopoverOpen = false
            }
        }
    }
}

/// Sizes a `ScrollView` to the exact intrinsic height of its content (zero dead space in `MenuBarExtra`),
/// while smoothly clamping and enabling scrolling if content exceeds `maxHeight`.
private struct FittingScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    let rounded = ceil(newHeight)
                    if abs(contentHeight - rounded) > 0.5 {
                        contentHeight = rounded
                    }
                }
        }
        .scrollDisabled(contentHeight > 0 && contentHeight <= maxHeight)
        .frame(height: contentHeight > 0 ? min(contentHeight, maxHeight) : nil)
    }
}

/// Bridges the hosting AppKit `NSWindow` lifecycle & appearance into SwiftUI so `isPopoverOpen`
/// stays strictly reconciled and `NSWindow.appearance` immediately reflects System / Dark / Light.
private struct WindowVisibilityBridge: NSViewRepresentable {
    let appearance: AppAppearance
    let onVisibilityChanged: (Bool) -> Void
    let onWindowBecameKey: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            appearance: appearance,
            onVisibilityChanged: onVisibilityChanged,
            onWindowBecameKey: onWindowBecameKey
        )
    }

    func makeNSView(context: Context) -> ObserverNSView {
        let view = ObserverNSView()
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: ObserverNSView, context: Context) {
        context.coordinator.appearance = appearance
        context.coordinator.onVisibilityChanged = onVisibilityChanged
        context.coordinator.onWindowBecameKey = onWindowBecameKey
        context.coordinator.attach(to: nsView.window)
        context.coordinator.applyAppearance(to: nsView.window, view: nsView)
    }

    static func dismantleNSView(_ nsView: ObserverNSView, coordinator: Coordinator) {
        nsView.onWindowChange = nil
        coordinator.detach()
    }

    final class ObserverNSView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?(window)
        }
    }

    @MainActor
    final class Coordinator {
        var appearance: AppAppearance
        var onVisibilityChanged: (Bool) -> Void
        var onWindowBecameKey: () -> Void

        private weak var observedWindow: NSWindow?
        private var windowObservers: [NSObjectProtocol] = []
        private var workspaceObservers: [NSObjectProtocol] = []
        private var visibilityObservation: NSKeyValueObservation?

        init(
            appearance: AppAppearance,
            onVisibilityChanged: @escaping (Bool) -> Void,
            onWindowBecameKey: @escaping () -> Void
        ) {
            self.appearance = appearance
            self.onVisibilityChanged = onVisibilityChanged
            self.onWindowBecameKey = onWindowBecameKey
        }

        func applyAppearance(to window: NSWindow?, view: NSView? = nil) {
            let target: NSAppearance?
            switch appearance {
            case .system:
                target = nil
            case .dark:
                target = NSAppearance(named: .darkAqua)
            case .light:
                target = NSAppearance(named: .aqua)
            }
            if window?.appearance?.name != target?.name {
                window?.appearance = target
                window?.contentView?.needsDisplay = true
                window?.invalidateShadow()
            }
            if let view, view.appearance?.name != target?.name {
                view.appearance = target
            }
        }

        func attach(to window: NSWindow?) {
            applyAppearance(to: window)
            if observedWindow === window {
                reconcileVisibility(for: window)
                return
            }

            removeAllObservers()
            observedWindow = window

            guard let window else {
                onVisibilityChanged(false)
                return
            }

            let nc = NotificationCenter.default
            let occlusionObs = nc.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileVisibility(for: self?.observedWindow)
                }
            }
            let closeObs = nc.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onVisibilityChanged(false)
                }
            }
            let keyObs = nc.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileVisibility(for: self?.observedWindow)
                    self?.onWindowBecameKey()
                }
            }
            let resignObs = nc.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileVisibility(for: self?.observedWindow)
                }
            }
            windowObservers = [occlusionObs, closeObs, keyObs, resignObs]

            // KVO `NSWindow.isVisible` catches `orderOut(nil)` immediately (used by MenuBarExtra windows)
            visibilityObservation = window.observe(\.isVisible, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.reconcileVisibility(for: self?.observedWindow)
                }
            }

            let spaceObs = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reconcileVisibility(for: self?.observedWindow)
                }
            }
            workspaceObservers = [spaceObs]

            reconcileVisibility(for: window)
        }

        func detach() {
            removeAllObservers()
            observedWindow = nil
            onVisibilityChanged(false)
        }

        private func reconcileVisibility(for window: NSWindow?) {
            guard let window else {
                onVisibilityChanged(false)
                return
            }
            let visible = window.isVisible && window.occlusionState.contains(.visible)
            onVisibilityChanged(visible)
        }

        private func removeAllObservers() {
            visibilityObservation?.invalidate()
            visibilityObservation = nil

            let nc = NotificationCenter.default
            for obs in windowObservers {
                nc.removeObserver(obs)
            }
            windowObservers.removeAll()

            let wnc = NSWorkspace.shared.notificationCenter
            for obs in workspaceObservers {
                wnc.removeObserver(obs)
            }
            workspaceObservers.removeAll()
        }
    }
}
