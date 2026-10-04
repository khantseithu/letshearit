import Combine
import Sparkle
import SwiftUI

@MainActor
final class AppUpdater: ObservableObject {
    private let controller: SPUStandardUpdaterController
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = false
    @Published private(set) var automaticallyDownloadsUpdates = false

    init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: Bundle.main.bundleURL.pathExtension == "app",
            updaterDelegate: nil, userDriverDelegate: nil
        )
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticallyChecksForUpdates)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticallyDownloadsUpdates)
    }

    private var updater: SPUUpdater { controller.updater }

    func checkForUpdates() { updater.checkForUpdates() }
    func setAutomaticChecks(_ value: Bool) { updater.automaticallyChecksForUpdates = value }
    func setAutomaticDownloads(_ value: Bool) { updater.automaticallyDownloadsUpdates = value }
}

struct UpdateSettingsView: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        Form {
            Section {
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates }, set: { updater.setAutomaticChecks($0) }
                ))
                Toggle("Automatically download updates", isOn: Binding(
                    get: { updater.automaticallyDownloadsUpdates }, set: { updater.setAutomaticDownloads($0) }
                ))
                .disabled(!updater.automaticallyChecksForUpdates)
                Text("Updates are checked daily. You’ll be asked to install and relaunch when an update is ready.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Software Updates")
            }
            Section {
                HStack {
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
