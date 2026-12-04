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
        let palette = env.themeManager.palette(for: systemColorScheme)
        RootContainerView()
            .environment(\.svPalette, palette)
            .preferredColorScheme(env.themeManager.preferredColorScheme)
            .tint(palette.accent)
    }
}
