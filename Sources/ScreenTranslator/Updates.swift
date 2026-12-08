import AppKit
import Observation

/// 등대(Lighthouse) 연동: 새 버전 알림 · 크래시 수집 · 익명 사용 통계.
/// SDK 소스는 Vendor/LighthouseSDK (Tools/update-lighthouse.sh 로 복사).
/// 화면 내용·인식한 글·번역 결과는 보내지 않아요. 무엇을 보내는지는 README의 "새 버전 알림과 익명 사용 통계".
@MainActor
@Observable
final class Updates {
    /// 수집용 키는 앱 안에 들어가는 값이라 비밀이 아니에요 (앱 구분과 요청 수 제한용).
    static let configuration = Lighthouse.Configuration(
        endpoint: URL(string: "https://deungdae-server-latest.onrender.com")!,
        ingestKey: "lh_6e6bafe284ec612bf22acc0af0167f21eb29f2267f1e0d7f"
    )

    /// 실행할 때 조용히 확인해서 찾은 새 버전 (있으면 메뉴 맨 위에 보여 줘요)
    private(set) var availableRelease: ReleaseInfo?

    /// 메뉴의 "익명 사용 통계 보내기" 토글
    var isCollectionEnabled: Bool = Lighthouse.isCollectionEnabled {
        didSet { Lighthouse.isCollectionEnabled = isCollectionEnabled }
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    func start() {
        do {
            try Lighthouse.start(Self.configuration)
        } catch {
            NSLog("Lighthouse 설정 오류: \(error)")
        }
        Task {
            availableRelease = try? await Lighthouse.checkForUpdate()
        }
    }

    /// 메뉴의 "업데이트 확인…"
    func checkNow() {
        Task {
            do {
                if let release = try await Lighthouse.checkForUpdate() {
                    availableRelease = release
                    presentNewVersion(release)
                } else {
                    availableRelease = nil
                    presentUpToDate()
                }
            } catch {
                presentCheckFailed(error)
            }
        }
    }

    func presentAvailableRelease() {
        if let availableRelease { presentNewVersion(availableRelease) }
    }

    private func presentNewVersion(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = "베일 \(release.version)이 나왔어요"
        var text = "지금 버전: \(currentVersion)"
        if let notes = release.notes, !notes.isEmpty { text += "\n\n\(notes)" }
        alert.informativeText = text
        alert.addButton(withTitle: "내려받기")
        alert.addButton(withTitle: "나중에")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.downloadURL)
        }
    }

    private func presentUpToDate() {
        let alert = NSAlert()
        alert.messageText = "최신 버전이에요"
        alert.informativeText = "베일 \(currentVersion)"
        NSApp.activate()
        alert.runModal()
    }

    private func presentCheckFailed(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "새 버전을 확인하지 못했어요"
        alert.informativeText = "잠시 뒤에 다시 시도해 주세요. 서버가 쉬고 있었다면 깨어나는 데 30초쯤 걸려요.\n(\(error.localizedDescription))"
        NSApp.activate()
        alert.runModal()
    }
}
