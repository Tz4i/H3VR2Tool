import SwiftUI

struct SplashView: View {
    /// 0 = hidden, 1 = fully revealed
    let phase: Double

    var body: some View {
        ZStack {
            Theme.base
            RadialGradient(colors: [Theme.panel.opacity(0.9), Theme.base], center: .center, startRadius: 10, endRadius: 520)
            VStack(spacing: 0) {
                Text("Powered by")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Theme.khakiDim)
                    .opacity(phase)
                    .padding(.bottom, 10)
                Text("PF Academy")
                    .font(Theme.display(78))
                    .tracking(2 + (1 - phase) * 14)
                    .foregroundStyle(Theme.khaki)
                    .opacity(phase)
                    .padding(.bottom, -10)
                Rectangle()
                    .fill(Theme.mustard)
                    .frame(width: 260, height: 3)
                    .scaleEffect(x: phase, y: 1, anchor: .center)
                    .padding(.vertical, 12)
                Text("College of Movement")
                    .font(.system(size: 20, weight: .light))
                    .tracking(1.5)
                    .foregroundStyle(Theme.khaki.opacity(0.85))
                    .opacity(phase)
                    .offset(y: (1 - phase) * 8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Powered by PF Academy College of Movement")
        }
        .ignoresSafeArea()
    }
}

struct AppRoot: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RootView()
                .opacity(model.splashDone ? 1 : 0)
            if !model.splashDone {
                SplashView(phase: model.splashPhase)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .background(Theme.base)
        .task { await model.runSplash(reduceMotion: reduceMotion) }
    }
}

extension Model {
    func runSplash(reduceMotion: Bool) async {
        guard !splashDone else { return }
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 1.1)) { splashPhase = 1 }
        try? await Task.sleep(for: .seconds(reduceMotion ? 1.0 : 2.1))
        withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 0.8)) { splashDone = true }
    }
}
