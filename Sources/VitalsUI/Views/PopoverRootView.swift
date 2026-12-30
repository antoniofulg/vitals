import AppKit
import SwiftUI
import VitalsCore

public struct PopoverRootView: View {
    @Bindable public var store: MetricsStore
    public var trackPopoverLifecycle: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: MetricsStore, trackPopoverLifecycle: Bool = true) {
        self.store = store
        self.trackPopoverLifecycle = trackPopoverLifecycle
    }

    private var maxPopoverContentHeight: CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 900
        return max(560, min(760, screenHeight - 96))
    }

    public var body: some View {
        let contentHeight = maxPopoverContentHeight

        VStack(spacing: 9) {
            TopControlBar(store: store)

            if store.isShowingSettings {
                ScrollView(.vertical, showsIndicators: false) {
                    SettingsTabView(store: store)
                        .padding(.bottom, 2)
                }
                .frame(height: min(640, contentHeight))
            } else {
                switch store.activeTab {
                case .overview:
                    ScrollView(.vertical, showsIndicators: false) {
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
                        .padding(.bottom, 2)
                    }
                    .frame(height: min(710, contentHeight))

                case .processes:
                    ProcessesTabView(store: store, listHeight: min(640, contentHeight - 40))
                }
            }
        }
        .padding(12)
        .frame(width: 368)
        .preferredColorScheme(store.settings.preferredColorScheme)
        .background {
            if trackPopoverLifecycle {
                WindowVisibilityBridge(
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

/// Bridges the hosting AppKit `NSWindow` lifecycle into SwiftUI so `isPopoverOpen` stays strictly
/// reconciled across outside dismissals, occlusion changes, active Space switches, and window close.
private struct WindowVisibilityBridge: NSViewRepresentable {
    let onVisibilityChanged: (Bool) -> Void
    let onWindowBecameKey: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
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
        context.coordinator.onVisibilityChanged = onVisibilityChanged
        context.coordinator.onWindowBecameKey = onWindowBecameKey
        context.coordinator.attach(to: nsView.window)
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
        var onVisibilityChanged: (Bool) -> Void
        var onWindowBecameKey: () -> Void

        private weak var observedWindow: NSWindow?
        private var windowObservers: [NSObjectProtocol] = []
        private var workspaceObservers: [NSObjectProtocol] = []
        private var visibilityObservation: NSKeyValueObservation?

        init(
            onVisibilityChanged: @escaping (Bool) -> Void,
            onWindowBecameKey: @escaping () -> Void
        ) {
            self.onVisibilityChanged = onVisibilityChanged
            self.onWindowBecameKey = onWindowBecameKey
        }

        func attach(to window: NSWindow?) {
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
