import SwiftUI

/// Tek pencereli uygulama: pencere kapanınca çıkılır, böylece penceresiz ve yeniden açılamayan bir uygulama kalmaz.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct UploaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @State private var showSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(model)
                    .opacity(showSplash ? 0 : 1)
                if showSplash {
                    SplashView { withAnimation(.easeInOut(duration: 0.6)) { showSplash = false } }
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                }
            }
            .frame(minWidth: 1180, minHeight: 760)
            .task {
                #if DEBUG
                DebugSnapshot.scheduleIfRequested()
                #endif
                await model.restore()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.saveNow() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) { Button("Klasör Aç…") { model.chooseFolder() }.keyboardShortcut("o") }
            // Yardım kitabı yok; boş "Yardım kullanılamıyor" uyarısı yerine çalışan bağlantılar.
            CommandGroup(replacing: .help) {
                Link("Kullanım Kılavuzu", destination: URL(string: "https://github.com/HakanIST/commons-diversified-uploader-macos#readme")!)
                Link("Gizlilik Politikası", destination: URL(string: "https://github.com/HakanIST/commons-diversified-uploader-macos/blob/main/PRIVACY.md")!)
                Link("Sorun Bildir", destination: URL(string: "https://github.com/HakanIST/commons-diversified-uploader-macos/issues")!)
            }
        }
    }
}
