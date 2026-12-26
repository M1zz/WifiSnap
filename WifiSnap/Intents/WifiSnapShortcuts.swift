import AppIntents
import CoreSpotlight
import UIKit
import UniformTypeIdentifiers

// 마이파이를 Siri · 단축어가 부르는 길. 단축어 · Siri 는 Pro 칸이다(Plan.swift) — 화면 없이 답하는 인텐트도
// `WifiIntentGate.requirePro()` 로 같은 선을 지킨다. 비밀번호 · QR(비밀번호가 들어 있다)은 잠긴 폰에서 내주지 않는다.
//
//  - "마이파이 <와이파이> 비밀번호" → 비밀번호를 복사하고 글(String)로 돌려준다. 소리 내어 읽지 않는다.
//  - "마이파이 <와이파이> QR 이미지" → QR 그림 파일을 돌려준다(메시지 · 프린트로 이어진다).
//  - "마이파이 와이파이 QR 보여줘" / "마이파이로 와이파이 안내문 찍어줘" → 앱을 연다(화면이 필요한 일).

/// 와이파이 QR 보여주기 — 친구에게 비밀번호 대신 화면을 내미는, 이 앱의 가장 잦은 동작.
struct ShowWifiQRIntent: AppIntent {
    static var title: LocalizedStringResource = "와이파이 QR 보여주기"
    static var description = IntentDescription("지금 연결된 와이파이의 QR을 엽니다. 연결된 와이파이가 저장돼 있지 않으면 가장 최근에 저장한 와이파이를 엽니다.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .showWifiQR
        return .result()
    }
}

/// 와이파이 안내문 촬영 — 카페·숙소에서 안내문을 찍어 바로 연결.
struct ScanWifiPhotoIntent: AppIntent {
    static var title: LocalizedStringResource = "와이파이 안내문 촬영"
    static var description = IntentDescription("카메라를 열어 와이파이 안내문을 찍으면 이름과 비밀번호를 읽어 줍니다.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .scanWifiPhoto
        return .result()
    }
}

// MARK: - Pro · 잠금

enum WifiIntentError: Error, CustomLocalizedStringResourceConvertible {
    case needsPro
    case noNetwork

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .needsPro: "단축어와 Siri는 마이파이 Pro에서 쓸 수 있어요. 앱에서 Pro를 열어 주세요."
        case .noNetwork: "아직 저장한 와이파이가 없어요."
        }
    }
}

enum WifiIntentGate {
    /// 단축어 · Siri 칸(Pro)이 열려 있는지 영수증을 읽고 확인한다. 화면의 `unlocked(.shortcuts)` 와 같은 선.
    @MainActor
    static func requirePro() async throws {
        let purchases = PurchaseManager.shared
        if !purchases.isKnown { await purchases.refresh() }
        guard purchases.allows(.shortcuts) else { throw WifiIntentError.needsPro }
    }

    /// 고른 와이파이. 고르지 않았으면 지금 연결된 것(앱이 마지막으로 확인한 이름), 없으면 가장 최근에 저장한 것.
    static func network(_ chosen: SavedWifiEntity?) throws -> SavedNetwork {
        let current = SharedDefaults.store.string(forKey: SharedDefaults.currentSSIDKey)
        guard let found = pick(chosen?.id, from: SavedWifiEntity.networks(), currentSSID: current) else {
            throw WifiIntentError.noNetwork
        }
        return found
    }

    /// `all` 은 최근에 저장한 것부터. 고른 것이 그새 지워졌으면 다른 것으로 바꾸지 않는다(엉뚱한 비밀번호를 내주지 않게).
    static func pick(_ chosenID: String?, from all: [SavedNetwork], currentSSID: String?) -> SavedNetwork? {
        if let chosenID { return all.first { $0.id.uuidString == chosenID } }
        if let currentSSID, let found = all.first(where: { $0.matchKey == SavedNetwork.matchKey(currentSSID) }) {
            return found
        }
        return all.first
    }
}

// MARK: - 비밀번호 · QR 그림

/// "마이파이 <와이파이> 비밀번호" — 비밀번호를 복사하고 돌려준다. 말로는 읽지 않는다(옆 사람이 듣는다).
struct GetWifiPasswordIntent: AppIntent {
    static var title: LocalizedStringResource = "와이파이 비밀번호 가져오기"
    static var description = IntentDescription("저장한 와이파이의 비밀번호를 복사하고 다음 동작에 넘깁니다. 고르지 않으면 지금 연결된 와이파이입니다.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "와이파이", description: "비워 두면 지금 연결된 와이파이(없으면 가장 최근에 저장한 것)")
    var network: SavedWifiEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$network) 비밀번호 가져오기")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        try await WifiIntentGate.requirePro()
        let wifi = try WifiIntentGate.network(network)
        guard !wifi.password.isEmpty else {
            return .result(value: "", dialog: "‘\(wifi.ssid)’은 비밀번호가 없는 와이파이예요.")
        }
        UIPasteboard.general.string = wifi.password
        return .result(value: wifi.password, dialog: "‘\(wifi.ssid)’ 비밀번호를 복사했어요.")
    }
}

/// "마이파이 <와이파이> QR 이미지" — 카메라로 비추면 연결되는 QR 그림을 파일로 돌려준다.
struct GetWifiQRImageIntent: AppIntent {
    static var title: LocalizedStringResource = "와이파이 QR 이미지 만들기"
    static var description = IntentDescription("저장한 와이파이의 QR 그림을 만들어 다음 동작(메시지 · 프린트 · 사진 저장)에 넘깁니다. 고르지 않으면 지금 연결된 와이파이입니다.")
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "와이파이", description: "비워 두면 지금 연결된 와이파이(없으면 가장 최근에 저장한 것)")
    var network: SavedWifiEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$network) QR 이미지 만들기")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        try await WifiIntentGate.requirePro()
        let wifi = try WifiIntentGate.network(network)
        guard let data = QRCodeGenerator.wifiQRImage(ssid: wifi.ssid, password: wifi.password)?.pngData() else {
            throw WifiIntentError.noNetwork
        }
        let file = IntentFile(data: data, filename: "\(wifi.ssid) QR.png", type: .png)
        return .result(value: file, dialog: "‘\(wifi.ssid)’ QR을 만들었어요.")
    }
}

// MARK: - 카메라 자리

/// 시스템이 '카메라 앱' 으로 부르는 자리(동작 버튼 · 카메라 컨트롤)에 안내문 카메라를 알린다.
/// 단축어 목록에는 위 '와이파이 안내문 촬영' 하나만 보이게 숨긴다. 앱 안 단축어 길과 같은 Pro 선을 지난다.
/// Apple 의 카메라 스키마(.camera.startCapture)는 촬영 모드 · 렌즈를 받아야 해서 맞지 않아 쓰지 않는다.
@available(iOS 18.0, *)
struct StartWifiSignCaptureIntent: CameraCaptureIntent {
    static var title: LocalizedStringResource = "와이파이 안내문 촬영"
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .scanWifiPhoto
        return .result()
    }
}

/// 설치만 하면 단축어 앱 · Spotlight · Siri 에 나타나는 앱 단축어.
struct WifiSnapShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowWifiQRIntent(),
            phrases: [
                "\(.applicationName)에서 와이파이 QR 보여 줘",
                "\(.applicationName) 와이파이 QR 보여줘",
                "\(.applicationName)에서 와이파이 QR 열어줘",
                "\(.applicationName) QR"
            ],
            shortTitle: "와이파이 QR",
            systemImageName: "qrcode"
        )
        AppShortcut(
            intent: ScanWifiPhotoIntent(),
            phrases: [
                "\(.applicationName)에서 와이파이 안내문 찍을래",
                "\(.applicationName)로 와이파이 안내문 찍어줘",
                "\(.applicationName) 와이파이 촬영"
            ],
            shortTitle: "안내문 촬영",
            systemImageName: "camera.viewfinder"
        )
        AppShortcut(
            intent: GetWifiPasswordIntent(),
            phrases: [
                "\(.applicationName)에서 와이파이 비밀번호 복사해 줘",
                "\(.applicationName) \(\.$network) 비밀번호",
                "\(.applicationName)에서 \(\.$network) 비밀번호 알려줘",
                "\(.applicationName) 와이파이 비밀번호 복사해줘"
            ],
            shortTitle: "비밀번호 복사",
            systemImageName: "key"
        )
        AppShortcut(
            intent: GetWifiQRImageIntent(),
            phrases: [
                "\(.applicationName)에서 와이파이 QR 이미지 만들어 줘",
                "\(.applicationName) \(\.$network) QR 이미지 만들어줘",
                "\(.applicationName)로 와이파이 QR 이미지 만들어줘"
            ],
            shortTitle: "QR 이미지",
            systemImageName: "qrcode.viewfinder"
        )
    }
}

// MARK: - 저장한 와이파이 (Spotlight · Siri 가 이름으로 찾는다)

/// 저장한 와이파이 하나. Spotlight 에는 이름만 싣는다 — 비밀번호는 색인하지 않는다.
struct SavedWifiEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "와이파이" }
    static var defaultQuery = SavedWifiQuery()

    let id: String        // SavedNetwork.id.uuidString
    let ssid: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(ssid)")
    }

    init(_ network: SavedNetwork) {
        id = network.id.uuidString
        ssid = network.ssid
    }

    /// 앱이 저장한 목록 — 최근에 저장한 것부터 (App Group 공유 저장소, NetworkStore 와 같은 키)
    static func networks() -> [SavedNetwork] {
        guard let data = SharedDefaults.store.data(forKey: SharedDefaults.savedNetworksKey),
              let networks = try? JSONDecoder().decode([SavedNetwork].self, from: data)
        else { return [] }
        // 비밀번호를 모르는 채 자리만 표시해 둔 곳은 뺀다 — 내줄 비밀번호도 QR도 없다
        return networks.filter(\.canMakeQR).sorted { $0.savedAt > $1.savedAt }
    }

    static func all() -> [SavedWifiEntity] { networks().map(SavedWifiEntity.init) }

    /// Spotlight 에 싣는 와이파이를 지금 목록에 맞춘다. 앱을 열 때와 뒤로 보낼 때 부른다.
    static func reindex() async {
        guard #available(iOS 18.0, *) else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: SavedWifiEntity.self)
        try? await index.indexAppEntities(all())
    }
}

@available(iOS 18.0, *)
extension SavedWifiEntity: IndexedEntity {}

struct SavedWifiQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SavedWifiEntity] {
        let wanted = Set(identifiers)
        return SavedWifiEntity.all().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [SavedWifiEntity] {
        SavedWifiEntity.all().filter { $0.ssid.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [SavedWifiEntity] {
        SavedWifiEntity.all()
    }
}

/// 저장한 와이파이의 QR 을 연다. Spotlight · Siri 결과를 누르면 여기로 온다.
struct OpenSavedWifiIntent: OpenIntent {
    static var title: LocalizedStringResource = "와이파이 QR 열기"
    static var description = IntentDescription("저장한 와이파이 하나를 골라 그 QR 화면을 엽니다.")

    @Parameter(title: "와이파이", description: "QR을 열 저장한 와이파이")
    var target: SavedWifiEntity

    init() {}

    init(target: SavedWifiEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .showNetwork(target.id)
        return .result()
    }
}
