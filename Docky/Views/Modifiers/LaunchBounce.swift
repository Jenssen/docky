//
//  LaunchBounce.swift
//  Docky
//
//  Bounces a tile icon while its app starts, as the macOS Dock does. When
//  the launch ends during a bounce, the bounce finishes first, so the icon
//  lands instead of a jump back to its place.
//

import SwiftUI

struct LaunchBounce: ViewModifier {
    let isActive: Bool
    /// Points to lift the icon. Without room for a bounce (no magnification,
    /// or Reduce Motion), the icon fades in and out instead.
    let height: CGFloat
    /// A unit vector from the dock edge into the screen.
    let direction: CGVector

    /// The macOS Dock bounces about once every 0.8 s.
    private static let period: TimeInterval = 0.8
    /// Below this height a bounce reads as a jitter, so the icon fades.
    private static let minimumHeight: CGFloat = 6

    @State private var start: Date?
    @State private var stop: Date?

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: start == nil)) { context in
            let lift = start.map { Self.lift(at: context.date, start: $0, stop: stop) } ?? 0
            if height >= Self.minimumHeight {
                content.offset(x: direction.dx * lift * height, y: direction.dy * lift * height)
            } else {
                content.opacity(1 - 0.5 * lift)
            }
        }
        .onAppear {
            if isActive { start = .now }
        }
        .onChange(of: isActive) { _, isActive in
            if isActive {
                start = .now
                stop = nil
            } else if let start {
                let remaining = Self.period - Date.now.timeIntervalSince(start).truncatingRemainder(dividingBy: Self.period)
                let end = Date.now.addingTimeInterval(remaining)
                stop = end
                Task {
                    try? await Task.sleep(for: .seconds(remaining))
                    guard stop == end else { return }
                    self.start = nil
                    self.stop = nil
                }
            }
        }
    }

    /// 0 at rest, 1 at the top: up with an ease-out, down with an ease-in,
    /// then a short rest on the dock.
    private static func lift(at date: Date, start: Date, stop: Date?) -> CGFloat {
        if let stop, date >= stop { return 0 }
        let phase = date.timeIntervalSince(start).truncatingRemainder(dividingBy: period) / period
        let rise = 0.42
        let fall = 0.42
        if phase < rise {
            let x = phase / rise
            return 1 - (1 - x) * (1 - x)
        }
        if phase < rise + fall {
            let x = (phase - rise) / fall
            return 1 - x * x
        }
        return 0
    }
}
