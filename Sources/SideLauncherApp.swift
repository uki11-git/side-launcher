import SwiftUI

@main
struct SideLauncherApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("SideLauncher")
                .font(.largeTitle.bold())
            Text("ビルドとインストールの通し確認用です")
                .foregroundStyle(.secondary)
            Text("バージョン \(version)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
