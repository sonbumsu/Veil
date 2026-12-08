import SwiftUI
import Carbon.HIToolbox

@main
struct VeilApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: appDelegate.controller, updates: appDelegate.updates)
        } label: {
            Image(nsImage: appDelegate.controller.isLive ? MenuBarIcon.on : MenuBarIcon.off)
        }

        Window("언어 팩", id: "languages") {
            LanguageSetupView()
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = TranslationController()
    let updates = Updates()
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // ⌃⌥T
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.controller.toggle()
        }
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        // 등대: 실행 기록·크래시 수집을 시작하고, 새 버전이 있는지 조용히 확인해요.
        updates.start()
    }
}

struct MenuContent: View {
    let controller: TranslationController
    @Bindable var updates: Updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let release = updates.availableRelease {
            Button("⬆️ 새 버전 \(release.version) 내려받기…") { updates.presentAvailableRelease() }
            Divider()
        }
        Text("베일")
        Button(controller.isLive ? "실시간 번역 끄기  ⌃⌥T" : "실시간 번역 켜기  ⌃⌥T") { controller.toggle() }
        Divider()
        Button("언어 팩 관리…") {
            NSApp.activate()
            openWindow(id: "languages")
        }
        Divider()
        Button("업데이트 확인…") { updates.checkNow() }
        Toggle("익명 사용 통계 보내기", isOn: $updates.isCollectionEnabled)
        Divider()
        Button("종료") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
