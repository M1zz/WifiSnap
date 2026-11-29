import SwiftUI
import CoreWLAN
import CoreLocation

/// 맥이 지금 붙어 있는 와이파이 이름.
///
/// macOS 도 와이파이 이름을 위치 정보로 보아, 위치 권한이 있어야 CoreWLAN 이 이름을 준다.
/// 비밀번호는 어떤 앱에도 주지 않는다 — 그래서 사용자가 한 번 넣어 두면 앱이 기억한다(→ NetworkStore).
@MainActor
final class MacWifiReader: NSObject, ObservableObject {
    @Published private(set) var ssid: String?
    /// 위치 권한이 없어 이름을 읽을 수 없다.
    @Published private(set) var needsPermission = false

    private let location = CLLocationManager()

    override init() {
        super.init()
        location.delegate = self
        refresh()
    }

    func refresh() {
        #if DEBUG
        // 스크린샷 장면에서는 예시 카페 와이파이에 붙어 있는 것으로 (→ Shared/ScreenshotMode.swift)
        if ScreenshotMode.isActive {
            needsPermission = false
            ssid = ScreenshotMode.loungeSSID
            return
        }
        #endif
        switch location.authorizationStatus {
        case .notDetermined, .denied, .restricted:
            needsPermission = true
        default:
            needsPermission = false
        }
        ssid = CWWiFiClient.shared().interface()?.ssid()
    }

    /// 처음이면 권한을 묻고, 이미 거절했으면 시스템 설정의 위치 서비스를 연다.
    func requestPermission() {
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension MacWifiReader: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }
}

#if DEBUG
/// 스크린샷 장면(`-ScreenshotScene mac-menu | mac-qr | mac-print`)을 앱을 켜자마자 연다.
/// 메뉴 막대 앱은 켤 때 창이 없어서, 늘 그려지는 메뉴 막대 아이콘에 걸어 둔다 (→ WifiSnapApp).
struct MacScreenshotScene: ViewModifier {
    static let panelID = "screenshot-panel"
    let store: NetworkStore
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.task {
            switch ScreenshotMode.scene {
            case "mac-menu":
                openWindow(id: Self.panelID)
            case "mac-qr", "mac-print":
                if let lounge = store.network(for: ScreenshotMode.loungeSSID) {
                    openWindow(id: MacQRWindow.id, value: lounge.id)
                }
            default:
                return
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
#endif
