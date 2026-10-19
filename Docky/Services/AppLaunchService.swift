//
//  AppLaunchService.swift
//  Docky
//
//  Tracks apps from the start of a launch until their first window shows,
//  so a tile can animate while the app starts, as the macOS Dock does.
//  macOS reports an app as running long before its window appears, so the
//  running indicator alone shows nothing of the wait.
//

import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class AppLaunchService: ObservableObject {
    static let shared = AppLaunchService()
    private static let logger = Logger(subsystem: "gt.quintero.Docky", category: "AppLaunch")

    /// Bundle identifiers of the apps that start now.
    @Published private(set) var launching: Set<String> = []

    /// An app that never opens a window stops to count as starting this
    /// long after macOS reports that it finished its launch.
    private static let windowWait: Duration = .seconds(8)
    /// The longest time an app counts as starting.
    private static let maximumWait: Duration = .seconds(30)

    private var deadlines: [String: Task<Void, Never>] = [:]
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        subscribe()
    }

    func isLaunching(bundleIdentifier: String) -> Bool {
        launching.contains(bundleIdentifier)
    }

    /// Docky calls this before it asks macOS to open an app, so the tile
    /// animates at once. Launches from other places (Spotlight, Finder)
    /// arrive through `willLaunchApplicationNotification`.
    func begin(bundleIdentifier: String) {
        guard !launching.contains(bundleIdentifier),
              NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
        else { return }
        launching.insert(bundleIdentifier)
        Self.logger.debug("Launch from Docky: \(bundleIdentifier, privacy: .public)")
        schedule(end: bundleIdentifier, after: Self.maximumWait)
    }

    func end(bundleIdentifier: String) {
        deadlines.removeValue(forKey: bundleIdentifier)?.cancel()
        guard launching.remove(bundleIdentifier) != nil else { return }
        Self.logger.debug("Launch ended: \(bundleIdentifier, privacy: .public)")
    }

    private func schedule(end bundleIdentifier: String, after delay: Duration) {
        deadlines[bundleIdentifier]?.cancel()
        deadlines[bundleIdentifier] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.end(bundleIdentifier: bundleIdentifier)
        }
    }

    private func subscribe() {
        let center = NSWorkspace.shared.notificationCenter
        let handlers: [(NSNotification.Name, @MainActor (AppLaunchService, String) -> Void)] = [
            (NSWorkspace.willLaunchApplicationNotification, { service, id in
                guard !service.launching.contains(id) else { return }
                service.launching.insert(id)
                Self.logger.debug("Launch from macOS: \(id, privacy: .public)")
                service.schedule(end: id, after: Self.maximumWait)
            }),
            (NSWorkspace.didLaunchApplicationNotification, { service, id in
                guard service.launching.contains(id) else { return }
                service.schedule(end: id, after: Self.windowWait)
            }),
            (NSWorkspace.didTerminateApplicationNotification, { service, id in
                service.end(bundleIdentifier: id)
            }),
        ]
        for (name, handler) in handlers {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier else { return }
                MainActor.assumeIsolated {
                    guard let self else { return }
                    handler(self, id)
                }
            }
            observers.append(token)
        }

        // The first window ends the launch, and the running indicator
        // appears with it.
        WindowRegistry.shared.$windows
            .receive(on: DispatchQueue.main)
            .sink { [weak self] windows in
                guard let self, !self.launching.isEmpty else { return }
                let withWindows = Set(windows.map(\.bundleIdentifier))
                for id in self.launching.intersection(withWindows) {
                    Self.logger.debug("First window: \(id, privacy: .public)")
                    self.end(bundleIdentifier: id)
                }
            }
            .store(in: &cancellables)
    }
}
