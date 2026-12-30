import WidgetKit
import SwiftUI
import AppIntents

/// 와이파이 QR 위젯 (홈 화면 + 잠금화면).
///
/// 친구에게 앱을 열지 않고 화면만 보여주면 연결되게 하는 것이 목적이다.
///
/// ⚠️ 잠금화면(accessory*) 제약:
///  - 잠금화면 위젯은 시스템이 vibrant 렌더링으로 강제 변환한다(밝기만 남기고 배경이 비쳐 보임).
///    QR은 흑백 대비로 읽히는 것이라 이 변환을 거치면 스캔이 안 될 수 있다.
///  - 크기도 작아(accessoryRectangular ≈ 160×72pt) 모듈이 잘게 뭉갠다.
///  그래서 잠금화면에서는 **탭하면 앱의 QR 화면이 열리는 지름길**을 함께 제공한다.
///  - 잠긴 폰에서도 보이므로, 폰을 집어든 누구나 와이파이 이름을 볼 수 있다는 점은 감수하는 설계다.
struct WifiQREntry: TimelineEntry {
    let date: Date
    let ssid: String
    /// 탭했을 때 앱에서 열 네트워크 id (없으면 앱이 최근 것을 연다)
    let networkID: String?
    /// 앱이 마지막으로 확인했을 때 이 와이파이에 연결돼 있었는지
    let isCurrent: Bool
    let qrImage: UIImage?
    /// QR 위젯은 Pro. 앱이 Pro 가 아니라고 확인해 둔 때만 잠긴다 (→ SharedDefaults.widgetLockedKey).
    var isLocked = false

    var hasNetwork: Bool { !ssid.isEmpty }

    /// 위젯을 탭하면 앱의 QR 상세로 간다. 잠겼으면 페이월로.
    var deepLink: URL? {
        if isLocked { return SharedDefaults.paywallDeepLink }
        guard let networkID else { return URL(string: "wifisnap://qr") }
        return URL(string: "wifisnap://qr?id=\(networkID)")
    }
}

struct WifiQRProvider: AppIntentTimelineProvider {

    func placeholder(in context: Context) -> WifiQREntry {
        WifiQREntry(date: Date(), ssid: "마이파이", networkID: nil, isCurrent: false, qrImage: nil)
    }

    func snapshot(for configuration: SelectWifiIntent, in context: Context) async -> WifiQREntry {
        makeEntry(for: configuration)
    }

    func timeline(for configuration: SelectWifiIntent, in context: Context) async -> Timeline<WifiQREntry> {
        // 시간이 지나서 바뀔 내용이 없다 — 목록이 바뀌면 앱이 reloadAllTimelines로 깨운다
        Timeline(entries: [makeEntry(for: configuration)], policy: .never)
    }

    private func makeEntry(for configuration: SelectWifiIntent) -> WifiQREntry {
        // 잠긴 위젯에는 와이파이 이름도 QR 도 싣지 않는다
        if SharedDefaults.store.bool(forKey: SharedDefaults.widgetLockedKey) {
            return WifiQREntry(date: Date(), ssid: "", networkID: nil, isCurrent: false, qrImage: nil, isLocked: true)
        }
        // 고정한 것 → 지금 연결된 것 → 가장 최근에 연결한 것
        guard let picked = WidgetNetworks.networkToShow(pinnedID: configuration.network?.id) else {
            return WifiQREntry(date: Date(), ssid: "", networkID: nil, isCurrent: false, qrImage: nil)
        }
        // 위젯 메모리 한도가 빡빡하므로 앱보다 낮은 배율로 만든다 (작은 위젯에서도 충분히 선명)
        let image = QRCodeGenerator.wifiQRImage(ssid: picked.network.ssid,
                                                password: picked.network.password,
                                                scale: 8)
        return WifiQREntry(date: Date(), ssid: picked.network.ssid,
                           networkID: picked.network.id.uuidString,
                           isCurrent: picked.isCurrent, qrImage: image)
    }
}

struct WifiQRWidgetView: View {
    var entry: WifiQREntry
    @Environment(\.widgetFamily) private var family

    /// 잠금화면 계열인지 — 배경·대비 처리를 달리해야 한다
    private var isAccessory: Bool {
        family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    }

    var body: some View {
        content
            // 탭하면 앱이 열려 이 위젯에 고정된 와이파이의 큰 QR을 보여준다.
            // 잠금화면에서는 vibrant 변환 탓에 위젯의 QR이 스캔되지 않을 수 있어 이 경로가 중요하다.
            .widgetURL(entry.deepLink)
            .containerBackground(for: .widget) {
                if !isAccessory { Color.paper }
            }
    }

    @ViewBuilder
    private var content: some View {
        if entry.isLocked {
            lockedState
        } else {
            unlockedContent
        }
    }

    /// Pro 가 아닐 때. 누르면 앱의 페이월이 위젯 줄을 짚어 열린다.
    @ViewBuilder
    private var lockedState: some View {
        switch family {
        case .accessoryInline:
            Label("QR 위젯은 Pro", systemImage: "lock.fill")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "lock.fill")
                    .font(.title3)
            }
            .accessibilityLabel(Text("QR 위젯은 Pro"))
        case .accessoryRectangular:
            Label("QR 위젯은 Pro", systemImage: "lock.fill")
                .font(.headline)
        default:
            VStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(Color.subInk)
                Text("QR 위젯은 Pro")
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("탭해서 알아보기")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                    .multilineTextAlignment(.center)
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private var unlockedContent: some View {
        switch family {
        case .accessoryInline:
            // 인라인은 한 줄 텍스트만 — 시각 요소를 넣을 수 없다
            Label(entry.hasNetwork ? entry.ssid : String(localized: "저장된 와이파이 없음"), systemImage: "wifi")

        case .accessoryCircular:
            // 원형은 QR을 넣어도 읽을 수 없는 크기다 — 앱으로 가는 지름길로 쓴다
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: entry.hasNetwork ? "qrcode" : "wifi.slash")
                    .font(.title2)
                    .accessibilityLabel(Text("와이파이"))
            }

        case .accessoryRectangular:
            if entry.hasNetwork {
                HStack(spacing: 8) {
                    accessoryQR
                    // 잠금 화면 칸은 좁아 본문 크기로는 이름만 들어간다. 이름을 두 줄까지 보인다.
                    Text(entry.ssid.bidiIsolated)
                        .font(.headline)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
            } else {
                Label("저장된 와이파이 없음", systemImage: "wifi.slash")
                    .font(.body)
            }

        case .systemMedium:
            if entry.hasNetwork {
                HStack(spacing: 14) {
                    qr
                    // 글이 본문 크기라, 이름이 길어 다 들어가지 않으면 안내 글부터 뺀다.
                    ViewThatFits(in: .vertical) {
                        mediumText(hint: true)
                        mediumText(hint: false)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                emptyState
            }

        default:
            if entry.hasNetwork {
                VStack(spacing: 6) {
                    qr
                    Text(entry.ssid.bidiIsolated)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                emptyState
            }
        }
    }

    /// 홈 화면용 QR — 흰 배경 위 검정으로 고정해 어떤 위젯 배경에서도 스캔되게 한다
    @ViewBuilder
    private var qr: some View {
        if let image = entry.qrImage {
            Image(uiImage: image)
                .interpolation(.none)   // QR은 픽셀이 뭉개지면 안 됨
                .resizable()
                .scaledToFit()
                .padding(6)
                .background(.white, in: RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    Image(systemName: "qrcode")
                        .font(.title)
                        .foregroundStyle(Color.subInk)
                }
        }
    }

    /// 잠금화면용 QR — vibrant 렌더링에서 흰 카드는 통째로 밝아져 대비가 사라지므로 배경 없이 얹는다
    @ViewBuilder
    private var accessoryQR: some View {
        if let image = entry.qrImage {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode")
                .font(.title2)
        }
    }

    /// 중간 위젯의 글 칸. 안내 글은 자리가 있을 때만 넣는다.
    private func mediumText(hint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(entry.isCurrent ? String(localized: "지금 연결됨") : String(localized: "와이파이"), systemImage: "wifi")
                .font(.body.weight(.semibold))
                .foregroundStyle(entry.isCurrent ? Color.signText : Color.subInk)
                .lineLimit(1)
            Text(entry.ssid.bidiIsolated)
                .font(.headline)
                .lineLimit(hint ? 2 : 3)
                .fixedSize(horizontal: false, vertical: true)
            if hint {
                Text("카메라로 비추면 바로 연결")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 글이 본문 크기라 작은 위젯에는 설명까지 들어가지 않는다. 들어갈 때만 설명을 붙인다.
    private var emptyState: some View {
        ViewThatFits(in: .vertical) {
            emptyText(detail: true)
            emptyText(detail: false)
        }
        .padding(4)
    }

    private func emptyText(detail: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "wifi.slash")
                .font(.title2)
                .foregroundStyle(Color.subInk)
            Text("저장된 와이파이 없음")
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if detail {
                Text("앱에서 한 번 연결하면 여기에 QR이 떠요")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct WifiQRWidget: Widget {
    var body: some WidgetConfiguration {
        // 위젯을 길게 눌러 '위젯 편집'에서 고정할 와이파이를 고를 수 있다
        AppIntentConfiguration(kind: "WifiSnapQRWidget",
                               intent: SelectWifiIntent.self,
                               provider: WifiQRProvider()) { entry in
            WifiQRWidgetView(entry: entry)
        }
        .configurationDisplayName("와이파이 QR")
        .description("지금 연결된 와이파이의 QR을 보여줍니다. 길게 눌러 '위젯 편집'에서 특정 와이파이로 고정할 수도 있어요.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryRectangular, .accessoryCircular, .accessoryInline
        ])
    }
}

// MARK: - 제어 센터 · 잠금 화면 단추

/// 한 번 누르면 마이파이가 안내문 카메라로 열린다. 앱의 단축어 길과 같아서 Pro 가 아니면 앱이 페이월을 보인다.
@available(iOS 18.0, *)
struct OpenWifiCameraIntent: AppIntent {
    static var title: LocalizedStringResource = "와이파이 안내문 촬영"
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "wifisnap://scan")!))
    }
}

@available(iOS 18.0, *)
struct WifiCameraControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.leeo.wifisnap.ScanSign") {
            ControlWidgetButton(action: OpenWifiCameraIntent()) {
                Label("안내문 촬영", systemImage: "camera.viewfinder")
            }
        }
        .displayName("안내문 촬영")
        .description("카메라를 열어 와이파이 안내문을 찍습니다.")
    }
}

@main
struct WifiSnapWidgetBundle: WidgetBundle {
    var body: some Widget {
        WifiQRWidget()
        if #available(iOS 18.0, *) {
            WifiCameraControl()
        }
    }
}
