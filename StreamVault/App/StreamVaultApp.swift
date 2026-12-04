import SwiftData
import SwiftUI

@main
public struct StreamVaultApp: App {
    @State private var environment = AppEnvironment()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            ThemedRootHost()
                .environment(environment)
                .modelContainer(environment.profileStore.container)
        }
    }
}

private struct ThemedRootHost: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    var body: some View {
        let mode = env.playback.currentMode
        let palette = env.themeManager.palette(for: systemColorScheme, mode: mode)
        RootContainerView()
            .environment(\.svPalette, palette)
            .preferredColorScheme(env.themeManager.effectiveColorScheme(for: mode))
            .tint(palette.accent)
    }
}
