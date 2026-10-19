//
//  LaunchPulse.swift
//  Docky
//
//  Fades the running indicator in and out while its app starts, as the
//  macOS Dock does when "Animate opening applications" is off. The icon
//  stays still; the pulse only shows that the app is not stuck.
//

import SwiftUI

struct LaunchPulse: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if !isActive {
            content
        } else if reduceMotion {
            content.opacity(0.5)
        } else {
            content.keyframeAnimator(initialValue: 0.25, repeating: true) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.6)
                CubicKeyframe(0.25, duration: 0.6)
            }
        }
    }
}
