import SwiftUI
import AppIntents
import CoreLocation
import MapKit
import TipKit
import LeeoKit

struct ContentView: View {
    @StateObject private var store = NetworkStore()
    @StateObject private var currentNetwork = CurrentNetworkService()
    /// 사용자가 '설정 > Wi-Fi' 캡처에서 가져온 이름들
    @StateObject private var knownSSIDStore = KnownSSIDStore()
    /// 만들어 둔 손님용 안내판들
    @StateObject private var posterStore = PosterDesignStore()

    /// 새 디자인을 미리 써 보는가 (설정 ▸ 앞으로 만들 기능의 스위치). 꺼져 있으면 지금 홈을 그린다.
    @AppStorage(LeeoPreview.key("design.new")) private var newDesign = false

    // 기능 안내 팁
    private let rowActionsTip = SavedRowActionsTip()
    private let nearbyTip = NearbyWifiTip()

    // 스캔 & 편집 상태
    @State private var credentials = WifiCredentials()
    // 사진에서 읽은 SSID 후보들 — 파서의 추측이 틀렸을 때 탭 한 번으로 바꿀 수 있게
    @State private var ssidCandidates: [String] = []
    // 사진에서 읽은 값 조각들 — 아이디·비밀번호 칸으로 끌어다 놓는 퍼즐 조각
    @State private var scanTokens: [String] = []
    // 연결에 실패한 뒤 다시 해 볼 것 — 이름의 대소문자, 비밀번호의 헷갈리는 글자 (0·O, 1·l …)
    @State private var connectRetry = ConnectRetry()
    // 방금 읽은 안내판 사진 — 그 위를 문질러 아이디·비밀번호를 다시 고를 수 있게 남겨 둔다
    @State private var scanPhoto: UIImage?
    @State private var isRecognizing = false
    // 스캔을 시작하면 인식 실패해도 입력 카드를 열어둬 직접 입력할 수 있게 함
    @State private var showScanResult = false
    // '직접 입력'으로 열었는지 — 입력 카드 헤더 문구를 스캔과 구분
    @State private var manualEntry = false
    // 직접 입력 시 SSID 필드에 자동 포커스
    @FocusState private var focusSSID: Bool

    // 시트 상태 (한 뷰에 .sheet를 여러 개 붙이면 충돌하므로 enum 하나로 통합)
    @State private var activeSheet: ActiveSheet?

    // 연결 상태
    @State private var isConnecting = false
    // 연결이 여러 단계로 길어질 때(표기 바꿔 재시도 등) 버튼에 보여줄 진행 문구
    @State private var connectingNote: String?
    @State private var statusMessage: StatusMessage?
    // 친구가 링크로 보낸 와이파이 지도 — 더할지 물어보는 동안 들고 있는다
    @State private var incomingMap: IncomingMap?

    // 목록 팁은 보일 때만 줄을 차지한다 (빈 줄이 목록에 남지 않게 TipKit 의 표시 여부를 따라간다)
    @State private var showRowTip = false
    @State private var showNearbyTip = false
    // 직접 연결 시 SSID 입력 모드: false=목록에서 선택(기본), true=키보드 타이핑
    @State private var typingSSID = false

    // 지금 홈(새 디자인을 켜지 않았을 때)만 쓰는 상태 — 아래 "지금 홈" 묶음과 함께 지운다
    private let connectedTip = LegacyConnectedCardTip()
    // 저장된 네트워크 목록 접기 — 기본 접힘. 사용자가 헤더를 탭할 때만 펼친다.
    @State private var savedExpanded = false
    // '와이파이 추가' 섹션 접기 — 연결돼 있으면 접고, 없으면 펼친다.
    @State private var scanExpanded = true
    /// 글자 크기 배율 — 저장 목록 높이를 큰 글자에 맞춰 키운다
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1
    // 접힌 칸의 꺾쇠는 글 방향 쪽을 가리킨다 (아랍어에서는 왼쪽)
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var collapsedAngle: Double { layoutDirection == .rightToLeft ? 90 : -90 }

    // 첫 실행 안내 — 처음 연 사용자에게 한 번만 (설정에서 다시 볼 수 있다)
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false

    // 단축어·Siri 에서 들어온 요청 (→ Intents/WifiSnapShortcuts.swift)
    @ObservedObject private var router = AppRouter.shared
    // 무료 · Plus · Pro (→ Store/Plan.swift). 잠긴 자리에서 페이월을 낸다.
    @ObservedObject private var purchases = PurchaseManager.shared

    // 앱으로 돌아올 때 SSID를 다시 확인 — 위젯이 참조하는 '지금 연결됨'을 최신으로 유지한다
    @Environment(\.scenePhase) private var scenePhase

    /// 아이폰 듀오를 폈는가. 펴면 와이파이 상세(QR)가 결과 쪽 판에 늘 서 있다.
    @Environment(\.foldLayout) private var fold
    /// 펼친 화면에서 목록으로 고른 와이파이. 없으면 지금 연결된 것, 그다음 가장 최근 것.
    @State private var foldSelectedID: UUID?

    enum ActiveSheet: Identifiable {
        case picker(ImagePicker.Source)
        case liveScan
        case photoPick(UIImage)
        case detail(SavedNetwork)
        case poster(SavedNetwork)
        case share(SavedNetwork, UIImage)
        /// 지도. 짚어 열 와이파이가 있으면 그 핀에서 시작한다.
        case map(focus: UUID?)
        case importList
        case settings
        /// 요금제. 잠긴 기능에서 들어왔으면 그 기능을 짚는다.
        case paywall(ProFeature?)
        /// 구독 중인 사람에게 평생으로 옮겨 갈 졸업가 (→ LeeoGraduation)
        case graduation

        var id: String {
            switch self {
            case .picker(let source): return "picker-\(source.id)"
            case .liveScan: return "liveScan"
            case .photoPick: return "photoPick"
            case .detail(let network): return "detail-\(network.id)"
            case .poster(let network): return "poster-\(network.id)"
            case .share(let network, _): return "share-\(network.id)"
            case .map: return "map"
            case .importList: return "importList"
            case .settings: return "settings"
            case .paywall(let feature): return "paywall-\(feature?.rawValue ?? "")"
            case .graduation: return "graduation"
            }
        }
    }

    struct IncomingMap: Identifiable {
        let id = UUID()
        let spots: [SharedMap.Spot]
    }

    struct StatusMessage: Identifiable {
        let id = UUID()
        let text: String
        let isError: Bool
    }

    var body: some View {
        // 아이폰 듀오를 펴면 고르는 쪽(가로면 왼쪽, 세로면 아래)에 지금 화면, 결과 쪽(오른쪽, 위)에 고른 와이파이의 QR.
        // 접혀 있거나 보통 아이폰이면 고르는 쪽만 그린다. 지금 화면 그대로다.
        FoldSplitView {
            mainStack
                // 피사계 심도: 시트가 뜬 동안 홈이 뒤로 물러난다
                .leeoDepth(activeSheet != nil)
                .background(backgroundLayer)
        } result: {
            foldDetailPane
        }
        .onAppear {
            currentNetwork.refresh()
            scanExpanded = (connectedSaved == nil)
            // 앱 클립에서 받은 와이파이가 있으면 입력 칸에 그대로 넣어 둔다 (앱을 받아 처음 연 때)
            openInvite(ClipInvite.takeFromClip())
            #if DEBUG
            applyScreenshotScene()
            #endif
            // 이전 버전에서 저장한 네트워크만 있어도 목록 팁이 뜨도록 여기서도 도네이션.
            // (연결 시점에만 도네이션하면 이미 목록이 있는 사용자에게는 팁이 영영 안 뜬다)
            if !store.networks.isEmpty {
                Task { await WifiSnapTips.savedNetwork.donate() }
            }
            // 첫 실행 안내는 처음 온 사용자에게만. 이미 와이파이를 저장해 쓰던 사용자는
            // 이 기능이 생기기 전부터 쓰던 사람이라 다시 가르치지 않는다.
            if !hasSeenOnboarding {
                if store.networks.isEmpty {
                    showOnboarding = true
                } else {
                    hasSeenOnboarding = true
                }
            }
        }
        .onChange(of: connectedSaved?.id) { _, id in
            // 지금 홈: 연결되면 '와이파이 추가' 섹션을 접고, 끊기면 다시 펼친다
            withAnimation(.snappy) { scanExpanded = (id == nil) }
            anchorConnectedLocation()
        }
        // 위치가 뒤늦게 잡히는 경우(권한 승인 직후 등)에도 앵커를 남긴다
        .onChange(of: currentNetwork.currentLocation?.timestamp) { _, _ in
            anchorConnectedLocation()
        }
        .onChange(of: scenePhase) { _, phase in
            // 설정에서 와이파이를 바꾸고 돌아온 경우를 잡는다
            if phase == .active {
                currentNetwork.refresh()
                Task {
                    await purchases.refresh()
                    offerGraduationIfDue()
                }
            }
            // Spotlight · Siri 가 찾는 저장한 와이파이를 지금 목록에 맞춘다
            if phase != .inactive { Task { await SavedWifiEntity.reindex() } }
        }
        .sheet(item: $activeSheet, content: sheetContent)
        .alert(item: $statusMessage, content: alertContent)
        .alert("친구가 보낸 와이파이 지도",
               isPresented: Binding(get: { incomingMap != nil }, set: { if !$0 { incomingMap = nil } }),
               presenting: incomingMap) { incoming in
            Button("더하기") { addIncomingMap(incoming.spots) }
            Button("취소", role: .cancel) {}
        } message: { incoming in
            Text("받은 와이파이: \(incoming.spots.count)곳\n내 목록과 지도에 더할까요?")
        }
        .onOpenURL(perform: handleDeepLink)
        // 친구가 보낸 와이파이 링크 — 앱이 깔려 있으면 앱 클립 대신 여기로 온다 (→ ClipInvite.swift)
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { openInvite(ClipInvite(url: $0.webpageURL)) }
        // 할인 기간이면 앱을 연 뒤 한 번 할인 배너를 띄운다. 단추는 요금제를 연다 (LeeoKit).
        .leeoSaleBanner { if activeSheet == nil { activeSheet = .paywall(nil) } }
        .fullScreenCover(isPresented: $showOnboarding) {
            WifiSnapOnboardingView { skipped in
                LeeoAnalyticsCenter.track(.custom(name: skipped ? "onboarding_skipped" : "onboarding_completed", parameters: [:]))
                hasSeenOnboarding = true
                showOnboarding = false
            }
            .foldConfined()
        }
        // 단축어로 열린 경우, 앱이 막 켜졌어도 구독 즉시 남아 있던 요청을 받는다
        .onReceive(router.$pending.compactMap { $0 }) { route in
            router.pending = nil
            handleRoute(route)
        }
    }

    #if DEBUG
    /// App Store 스크린샷 장면을 연다 (→ Shared/ScreenshotMode.swift)
    private func applyScreenshotScene() {
        guard let scene = ScreenshotMode.scene else { return }
        savedExpanded = true
        // 시뮬레이터는 와이파이 이름을 주지 않는다. 장면에 맞춰 '지금 연결됨'을 흉내 낸다.
        switch scene {
        case "empty", "offline": break
        case "noperm": currentNetwork.debugDenied = true   // 위치 권한을 거절한 사람의 홈
        case "unsaved": currentNetwork.debugSSID = "Hotel_Guest_2F"
        default: currentNetwork.debugSSID = ScreenshotMode.loungeSSID
        }
        currentNetwork.refresh()
        scanExpanded = true
        let lounge = store.network(for: ScreenshotMode.loungeSSID)
        switch scene {
        case "scan":
            credentials = WifiCredentials(ssid: ScreenshotMode.scanSSID, password: ScreenshotMode.scanPassword)
            ssidCandidates = [ScreenshotMode.scanSSID]
            scanTokens = ["FREE WiFi", ScreenshotMode.scanSSID, ScreenshotMode.scanPassword, ScreenshotMode.demo.bakery]
            showScanResult = true
        case "qr":
            if let lounge { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .detail(lounge) } }
        case "poster-card", "poster-a4":
            if let lounge { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .poster(lounge) } }
        case "map":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .map(focus: lounge?.id) }
        case "settings":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .settings }
        case "paywall":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .paywall(nil) }
        case "onboarding":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showOnboarding = true }
        case "photopick":
            // 안내판 그림을 사진 삼아 '사진에서 고르기' 화면을 연다
            let sign = WifiPosterView(ssid: ScreenshotMode.scanSSID, password: ScreenshotMode.scanPassword,
                                      design: posterStore.current,
                                      qrImage: nil)
            let renderer = ImageRenderer(content: sign)
            renderer.scale = 3
            if let image = renderer.uiImage {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { activeSheet = .photoPick(image) }
            }
        default:
            break
        }
    }
    #endif

    /// 구독 6개월째 · 갱신 7일 전에 한 번씩 '구독 졸업' 평생가를 보인다. 다른 시트가 떠 있으면 다음 기회로.
    private func offerGraduationIfDue() {
        guard activeSheet == nil, !showOnboarding, purchases.graduationIsDue else { return }
        purchases.markGraduationOffered()
        activeSheet = .graduation
    }

    /// 잠긴 기능이면 페이월을 낸다. 열려 있으면 true.
    private func unlocked(_ feature: ProFeature) -> Bool {
        guard !purchases.allows(feature) else { return true }
        activeSheet = .paywall(feature)
        return false
    }

    /// 이 이름을 새로 저장하려면 무료 한도를 넘는가. 이미 저장한 것을 고치는 것은 언제나 된다.
    /// 친구가 보낸 지도를 내 목록에 더한다. 무료 칸은 와이파이 한도까지만 — 넘치면 요금제를 보인다.
    private func addIncomingMap(_ spots: [SharedMap.Spot]) {
        let room = purchases.allows(.unlimitedNetworks)
            ? nil : max(0, FreeLimit.savedNetworks - store.networks.count)
        let result = store.merge(spots, room: room)
        if result.leftOut > 0 {
            activeSheet = .paywall(.unlimitedNetworks)
        } else if purchases.allows(.map) {
            activeSheet = .map(focus: nil)
        } else {
            statusMessage = StatusMessage(
                text: result.added > 0 ? String(localized: "더한 와이파이: \(result.added)곳")
                                       : String(localized: "이미 모두 가지고 있는 와이파이예요."),
                isError: false)
        }
    }

    private func exceedsFreeSaves(_ ssid: String) -> Bool {
        !purchases.allows(.unlimitedNetworks)
            && store.network(for: ssid) == nil
            && store.networks.count >= FreeLimit.savedNetworks
    }

    /// 단축어·Siri 요청 처리
    private func handleRoute(_ route: AppRouter.Route) {
        switch route {
        case .showWifiQR:
            guard unlocked(.shortcuts) else { return }
            showCurrentQR()
        case .showNetwork(let id):
            // Spotlight 에서 고른 저장한 와이파이 — 내 데이터를 여는 길이라 잠그지 않는다
            if let network = store.networks.first(where: { $0.id.uuidString == id }) {
                showDetail(network)
            } else {
                showCurrentQR()   // 그새 지워졌다 — 지금 것(없으면 최근 것)으로
            }
        case .scanWifiPhoto:
            guard unlocked(.shortcuts) else { return }
            if ImagePicker.isCameraAvailable {
                openCamera()
            } else {
                activeSheet = .picker(.library)
            }
        }
    }

    /// 지금 연결된 와이파이가 우선, 없으면 가장 최근에 저장한 것의 QR 을 연다.
    private func showCurrentQR() {
        let latest = store.networks.max(by: { $0.savedAt < $1.savedAt })
        if let network = connectedSaved ?? latest {
            showDetail(network)
        } else {
            // 지금 홈: 보여 줄 QR이 아직 없다 — 와이파이를 추가하는 곳을 펼쳐 둔다
            withAnimation(.snappy) { scanExpanded = true }
        }
        // 새 홈: 보여 줄 QR이 아직 없으면 홈에 머문다. 맨 아래 단추가 와이파이를 더하는 길이다.
    }

    /// 위젯 탭 → wifisnap://qr?id=… → 그 위젯에 고정된 와이파이의 QR 상세를 연다.
    /// id가 없거나 이미 지워진 네트워크면 가장 최근 것으로 대체한다.
    /// 잠금화면 위젯은 QR이 vibrant 렌더링으로 변환돼 스캔이 어려우므로 이 경로가 실질적인 사용법이다.
    private func handleDeepLink(_ url: URL) {
        // 친구가 보낸 와이파이 지도 (→ SharedMap). 바로 더하지 않고 먼저 묻는다.
        if url.scheme == "wifisnap", url.host == "map" {
            activeSheet = nil
            if let spots = SharedMap.spots(from: url) {
                incomingMap = IncomingMap(spots: spots)
            } else {
                statusMessage = StatusMessage(text: String(localized: "열 수 없는 지도 링크예요."), isError: true)
            }
            return
        }
        // 잠긴 위젯을 누르면 wifisnap://paywall/widget 으로 온다
        if url.scheme == "wifisnap", url.host == "paywall" {
            activeSheet = .paywall(.widget)
            return
        }
        // 제어 센터 · 잠금 화면의 '안내문 촬영' 단추 (→ WifiSnapWidget 의 WifiCameraControl). 단축어와 같은 길 · 같은 Pro 선.
        if url.scheme == "wifisnap", url.host == "scan" {
            handleRoute(.scanWifiPhoto)
            return
        }
        guard url.scheme == "wifisnap", url.host == "qr" else { return }

        let requestedID = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "id" }?.value
        let pinned = requestedID.flatMap { id in
            store.networks.first { $0.id.uuidString == id }
        }
        guard let network = pinned ?? store.networks.max(by: { $0.savedAt < $1.savedAt }) else { return }
        showDetail(network)
    }

    // MARK: - 아이폰 듀오

    /// 와이파이 상세를 연다. 펼친 화면이면 시트 대신 결과 쪽 판이 그 와이파이로 바뀐다.
    private func showDetail(_ network: SavedNetwork) {
        // Siri 가 '이 와이파이 QR 열기'를 배우게 한다
        IntentDonationManager.shared.donate(intent: OpenSavedWifiIntent(target: SavedWifiEntity(network)))
        if fold.isUnfolded {
            foldSelectedID = network.id
        } else {
            activeSheet = .detail(network)
        }
    }

    private var foldNetwork: SavedNetwork? {
        store.networks.first { $0.id == foldSelectedID }
            ?? connectedSaved
            ?? store.networks.max(by: { $0.savedAt < $1.savedAt })
    }

    /// 펼친 화면의 결과 쪽: 시트로 열던 와이파이 상세(QR · 비밀번호 · 안내판)를 그대로 세운다.
    private var foldDetailPane: some View {
        Group {
            if let network = foldNetwork {
                NetworkDetailSheet(network: network,
                                   posterStore: posterStore,
                                   isPane: true,
                                   isConnected: isConnected(network),
                                   onSetHotspot: { store.setHotspot(id: network.id, $0) },
                                   onSetPasswordUnknown: { store.setPasswordUnknown(id: network.id, $0) },
                                   onPinHere: { pinHere(network) },
                                   onClearPin: { store.clearLocation(id: network.id) },
                               onEnterPassword: { startManualEntry(ssid: network.ssid) }) {
                    credentials = WifiCredentials(ssid: network.ssid, password: network.password)
                    connect()
                }
                // 다른 와이파이를 고르면 QR 을 새로 만든다.
                .id(network.id)
            } else {
                ContentUnavailableView("아직 저장한 와이파이가 없어요",
                                       systemImage: "qrcode",
                                       description: Text("이 폰을 연결하거나, 연결 없이 QR만 만들어요"))
            }
        }
        .background(Color.paper.ignoresSafeArea())
        // 이 판 안에서는 접히지 않은 화면처럼 선다.
        .environment(\.foldLayout, .single)
    }

    /// 와이파이를 읽어 왔거나 손으로 적는 중인가. 그동안은 그 카드 하나만 보인다.
    private var isEditing: Bool {
        isRecognizing || hasInput || showScanResult
    }

    /// 새 디자인은 "미리 써 보기" 스위치를 켠 사람만 본다. 기본은 지금 홈이다.
    @ViewBuilder
    private var mainStack: some View {
        if newDesign { newMainStack } else { legacyMainStack }
    }

    /// 홈 — 위에는 지금 연결된 와이파이, 가운데는 저장한 목록, 맨 아래에는 주요 단추 하나.
    /// 안내판을 찍었거나 직접 입력하는 동안에는 그 카드만 남겨 할 일을 하나로 줄인다.
    private var newMainStack: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
            if isEditing {
                ScrollView {
                    resultCard
                        .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                // 와이파이를 모아 둔 수가 문턱을 넘은 직후 — 목록 바로 위에 응원 부탁 한 장 (모달 아님)
                // 저장하면 상세 시트가 바로 덮으므로, 시트가 닫혀 보이는 때에만 세운다 (안 보일 때 '물었음'으로 남지 않게)
                // 응원 부탁은 이미 Pro 를 가진 사람에게만 한다.
                if activeSheet == nil, purchases.tier == .pro {
                    LeeoTipAskSlot<WifiSnapSpec>(tipJar: WifiSnapSpec.tipJar,
                                                 reached: WifiSnapTipMoments.reached(savedCount: store.networks.count))
                        .padding(.horizontal, 16)
                }
                homeList
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isEditing { captureBar }
        }
    }

    /// 맨 위 한 줄 — 설정 버튼 (앱 이름은 적지 않는다)
    private var header: some View {
        HStack {
            Spacer()
            Button {
                activeSheet = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Color.subInk)
            .accessibilityLabel("설정")
        }
        .padding(.leading, 4)
    }

    private var backgroundLayer: some View {
        Color.paper
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { dismissKeyboard() }
    }

    /// 지금 연결된 와이파이 카드와 저장한 목록.
    /// 목록은 진짜 List 라서 밀어서 연결 · 공유가 되고, 길어져도 화면 전체가 한 번에 스크롤된다.
    private var homeList: some View {
        List {
            if connection != .unknown {
                Section {
                    connectedCard
                        .listRowBackground(Color.card)
                        .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                }
            }

            // 목록 조작법(탭·스와이프) → 써 보고 나면 근처 추천 안내로 넘어간다
            if !store.networks.isEmpty, showRowTip || showNearbyTip {
                Section {
                    Group {
                        if showRowTip { TipView(rowActionsTip) }
                        if showNearbyTip { TipView(nearbyTip) }
                    }
                    .tipBackground(Color.card)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            Section {
                if store.networks.isEmpty {
                    emptySavedRow
                        .listRowBackground(Color.card)
                } else {
                    ForEach(sortedNetworks) { network in
                        savedRow(network)
                            .listRowBackground(Color.card)
                            .listRowSeparatorTint(Color.chip)
                            // 왼쪽으로 밀면 → QR 공유
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button {
                                    shareQR(network)
                                } label: {
                                    Label("공유", systemImage: "square.and.arrow.up")
                                }
                                .tint(Color.swipeShare)
                            }
                            // 오른쪽으로 밀면 → 이 폰 연결
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    connect(network)
                                } label: {
                                    Label("연결", systemImage: "wifi")
                                }
                                .tint(Color.swipeConnect)
                            }
                    }
                }
            } header: {
                savedHeader
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .listSectionSpacing(14)
        .contentMargins(.top, 8, for: .scrollContent)
        .task { for await shown in rowActionsTip.shouldDisplayUpdates { showRowTip = shown } }
        .task { for await shown in nearbyTip.shouldDisplayUpdates { showNearbyTip = shown } }
    }

    /// 맨 아래에 늘 서 있는 줄 — 이 앱의 주요 행동 하나와, 덜 쓰는 두 길.
    private var captureBar: some View {
        VStack(spacing: 8) {
            Button {
                // 카메라가 없는 기기(시뮬레이터 등)에서는 죽은 단추 대신 앨범을 연다
                if ImagePicker.isCameraAvailable {
                    openCamera()
                } else {
                    activeSheet = .picker(.library)
                }
            } label: {
                Label("안내판 찍어서 연결", systemImage: "camera.viewfinder")
            }
            .buttonStyle(.signboard)

            HStack(spacing: 8) {
                Button {
                    activeSheet = .picker(.library)
                } label: {
                    Label("앨범", systemImage: "photo.on.rectangle")
                }
                Button {
                    startManualEntry()
                } label: {
                    Label("직접 입력", systemImage: "keyboard")
                }
            }
            .buttonStyle(.chip)
            // 가장 큰 글자에서는 그림을 빼고 글자만 남겨 두 단추가 나란히 선다
            .labelStyle(CompactAtLargeTypeLabelStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background {
            Color.paper
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { Color.chip.frame(height: 1) }
        }
    }

    /// 친구가 링크로 보낸 와이파이 — 이름 · 비밀번호를 채운 입력 카드를 연다. '연결' 한 번이면 붙는다.
    private func openInvite(_ invite: ClipInvite?) {
        guard let invite else { return }
        activeSheet = nil
        startManualEntry(ssid: invite.ssid, password: invite.password)
        withAnimation(.snappy) { scanExpanded = true }
    }

    /// 손으로 아이디·비밀번호를 적는 카드를 연다. 이름을 알고 있으면(지금 연결된 와이파이) 채워 둔다.
    private func startManualEntry(ssid: String = "", password: String = "") {
        manualEntry = true
        credentials = WifiCredentials(ssid: ssid, password: password)
        ssidCandidates = []    // 스캔 후보는 직접 입력 모드와 무관
        scanTokens = []
        connectRetry = ConnectRetry()
        scanPhoto = nil
        typingSSID = true
        showScanResult = true
        focusSSID = ssid.isEmpty
    }

    /// 읽은 값 · 적던 값을 버리고 홈으로 돌아간다
    private func closeEditor() {
        dismissKeyboard()
        showScanResult = false
        isRecognizing = false
        connectRetry = ConnectRetry()
        scanPhoto = nil
        credentials = WifiCredentials()
        ssidCandidates = []
        scanTokens = []
    }

    @ViewBuilder
    private func sheetContent(_ sheet: ActiveSheet) -> some View {
        switch sheet {
        case .picker(let source):
            ImagePicker(source: source) { image in runOCR(on: image) }
                .ignoresSafeArea()
        case .liveScan:
            LiveScanView { result, photo in
                beginScanResult()
                scanPhoto = photo
                switch result {
                case .qr(let qr): applyWifiQR(qr)
                case .lines(let lines): applyLines(lines)
                }
            }
        case .photoPick(let image):
            PhotoTextPickerView(image: image, ssid: $credentials.ssid, password: $credentials.password)
        case .detail(let network):
            NetworkDetailSheet(network: network,
                               posterStore: posterStore,
                               isConnected: isConnected(network),
                               onSetHotspot: { store.setHotspot(id: network.id, $0) },
                               onSetPasswordUnknown: { store.setPasswordUnknown(id: network.id, $0) },
                               onPinHere: { pinHere(network) },
                               onClearPin: { store.clearLocation(id: network.id) },
                               onEnterPassword: { startManualEntry(ssid: network.ssid) }) {
                credentials = WifiCredentials(ssid: network.ssid, password: network.password)
                connect()
            }
        case .poster(let network):
            PosterListSheet(store: posterStore, ssid: network.ssid, password: network.password)
        case .share(let network, let image):
            ActivityShareSheet(image: image)
                .ignoresSafeArea()
                .presentationDetents([.medium, .large])
                .id(network.id)
        case .map(let focus):
            MapSheet(networks: store.networks, focus: focus) { store.setLabel(id: $0, $1) }
        case .importList:
            WifiListImportSheet(store: knownSSIDStore)
        case .settings:
            SettingsSheet()
        case .paywall(let feature):
            PaywallView(highlight: feature)
        case .graduation:
            LeeoGraduationOfferView(graduate: purchases.product(ProProduct.graduate)) {
                await purchases.refresh()
            }
            .presentationDragIndicator(.visible)
        }
    }

    private func alertContent(_ message: StatusMessage) -> Alert {
        Alert(title: Text(message.isError ? String(localized: "연결 실패") : String(localized: "완료")),
              message: Text(message.text),
              dismissButton: .default(Text("확인")))
    }

    private var hasInput: Bool {
        !credentials.ssid.isEmpty || !credentials.password.isEmpty
    }

    /// 선택 가능한 와이파이 한 줄
    private struct SSIDOption: Identifiable {
        let ssid: String
        let icon: String
        let detail: String?
        var id: String { ssid }
    }

    /// 이 폰이 '아는' 와이파이 — 지금 연결됨 + 앱에 저장됨(근처순) + 앱이 설정해 둠.
    /// iOS는 주변 와이파이 스캔을 앱에 허용하지 않으므로(NEHotspotHelper 특별 엔타이틀먼트 전용),
    /// 이 셋을 합친 것이 목록으로 제공할 수 있는 최대 범위다.
    private var knownOptions: [SSIDOption] {
        var seen = Set<String>()
        var result: [SSIDOption] = []
        func add(_ ssid: String, icon: String, detail: String?) {
            let name = ssid.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, seen.insert(name).inserted else { return }
            result.append(SSIDOption(ssid: name, icon: icon, detail: detail))
        }
        if let current = currentNetwork.currentSSID {
            add(current, icon: "wifi", detail: String(localized: "지금 연결됨"))
        }
        for network in sortedNetworks {
            add(network.ssid, icon: "clock.arrow.circlepath", detail: nearbyTag(for: network))
        }
        for ssid in currentNetwork.configuredSSIDs {
            add(ssid, icon: "gearshape", detail: String(localized: "이 폰에 설정됨"))
        }
        // 사용자가 '설정 > Wi-Fi' 캡처로 알려준 이름들
        for ssid in knownSSIDStore.ssids {
            add(ssid, icon: "text.viewfinder", detail: String(localized: "캡처에서 가져옴"))
        }
        return result
    }

    private var knownSSIDs: [String] { knownOptions.map(\.ssid) }

    /// SSID 입력. 기본은 '목록/후보에서 선택', 사용자가 원하면 키보드 입력.
    /// 고를 게 하나도 없어도 메뉴를 띄운다 — 거기에 '캡처에서 가져오기' 진입점이 있기 때문.
    @ViewBuilder
    private var ssidInput: some View {
        VStack(alignment: .leading, spacing: 8) {
            if typingSSID {
                HStack(spacing: 0) {
                    TextField("SSID (와이파이 이름)", text: $credentials.ssid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusSSID)

                    // 목록 선택으로 되돌아가기
                    Button {
                        typingSSID = false
                        focusSSID = false
                    } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(Color.subInk)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("목록에서 와이파이 고르기")
                }
                // 비밀번호 칸과 같은 모양의 칸
                .padding(.leading, 12)
                .frame(minHeight: 52)
                .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ssidMenu
            }

            // 사진에서 읽은 후보들 — 파서가 엉뚱한 줄을 골랐을 때 탭 한 번으로 교정
            if !ssidCandidates.isEmpty && !typingSSID {
                ssidCandidateChips
            }
        }
    }

    private var ssidMenu: some View {
        Menu {
            if !ssidCandidates.isEmpty {
                Section("사진에서 읽음") {
                    ForEach(ssidCandidates, id: \.self) { candidate in
                        Button { selectSSID(candidate) } label: {
                            Label(candidate, systemImage: "camera.viewfinder")
                        }
                    }
                }
            }
            if !knownOptions.isEmpty {
                Section("이 폰이 아는 와이파이") {
                    ForEach(knownOptions) { option in
                        Button { selectSSID(option.ssid) } label: {
                            Label(option.detail.map { "\(option.ssid) · \($0)" } ?? option.ssid,
                                  systemImage: option.icon)
                        }
                    }
                }
            }
            Divider()
            // iOS가 저장된 와이파이 목록을 안 주므로, 사용자가 설정 화면을 캡처해 알려주는 경로.
            // 설정 앱 화면 모양에 기대는 기능이라 원격 킬스위치로 내릴 수 있게 둔다.
            if LeeoRemoteFlags.isEnabled(WifiSnapFlag.settingsListImport) {
                Button {
                    if unlocked(.captureImport) { activeSheet = .importList }
                } label: {
                    Label("설정 캡처에서 목록 가져오기…",
                          systemImage: purchases.allows(.captureImport) ? "text.viewfinder" : "lock.fill")
                }
            }
            Button {
                credentials.ssid = ""
                typingSSID = true
                focusSSID = true
            } label: {
                Label("직접 입력…", systemImage: "keyboard")
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "wifi").foregroundStyle(Color.subInk)
                Text(credentials.ssid.isEmpty ? String(localized: "와이파이 선택") : credentials.ssid.bidiIsolated)
                    .foregroundStyle(credentials.ssid.isEmpty ? Color.subInk : Color.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundStyle(Color.subInk)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var ssidCandidateChips: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("사진에서 읽은 이름 중 맞는 걸 골라주세요")
                .font(.body)
                .foregroundStyle(Color.subInk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ssidCandidates, id: \.self) { candidate in
                        let isSelected = candidate == credentials.ssid
                        Button {
                            selectSSID(candidate)
                        } label: {
                            // 고른 이름은 색만이 아니라 체크 표시로도 구별한다
                            HStack(spacing: 4) {
                                if isSelected { Image(systemName: "checkmark").accessibilityHidden(true) }
                                Text(candidate).lineLimit(1)
                            }
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .padding(.vertical, 4)
                            .background(isSelected ? Color.ink : Color.chip, in: Capsule())
                            .foregroundStyle(isSelected ? Color.paper : Color.ink)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 1)   // 캡슐 테두리가 잘리지 않게
            }
        }
    }

    /// 후보를 고를 때, 이 폰이 아는 이름과 사실상 같으면 그 이름으로 교정한다.
    /// (OCR이 O↔0, l↔1 등을 헷갈려 실제로 없는 이름을 만들어내는 걸 막는다)
    private func selectSSID(_ ssid: String) {
        credentials.ssid = SSIDMatcher.bestMatch(for: ssid, in: knownSSIDs) ?? ssid
        typingSSID = false
        focusSSID = false
    }

    /// 지금 연결된 와이파이가 저장돼 있으면 그 네트워크(=여기).
    /// 미리 만들어 둔 이름과 iOS가 알려준 표기가 대소문자만 달라도 같은 것으로 본다.
    private var connectedSaved: SavedNetwork? {
        guard let ssid = currentNetwork.currentSSID else { return nil }
        return store.network(for: ssid)
    }

    /// 이 네트워크에 지금 연결돼 있는지
    private func isConnected(_ network: SavedNetwork) -> Bool {
        guard let current = currentNetwork.currentSSID else { return false }
        return SavedNetwork.matchKey(current) == network.matchKey
    }

    // MARK: - Cards

    /// 맨 위 카드가 말할 것
    private enum Connection: Equatable {
        /// 아직 모른다 (권한을 묻는 중) — 카드를 그리지 않는다
        case unknown
        /// 연결돼 있고 비밀번호도 안다 → QR 로 나눌 수 있다
        case saved(SavedNetwork)
        /// 연결돼 있지만 이 앱은 비밀번호를 모른다 → 한 번 적으면 QR 이 된다
        case unsaved(String)
        /// 위치 권한이 없어 이름을 읽지 못한다
        case needsPermission
        /// 와이파이에 연결돼 있지 않다
        case offline

        static func == (lhs: Connection, rhs: Connection) -> Bool {
            switch (lhs, rhs) {
            case (.unknown, .unknown), (.needsPermission, .needsPermission), (.offline, .offline): true
            case (.saved(let a), .saved(let b)): a.id == b.id
            case (.unsaved(let a), .unsaved(let b)): a == b
            default: false
            }
        }
    }

    private var connection: Connection {
        if let network = connectedSaved { return .saved(network) }
        if let ssid = currentNetwork.currentSSID { return .unsaved(ssid) }
        if currentNetwork.permissionDenied { return .needsPermission }
        return currentNetwork.ssidResolved ? .offline : .unknown
    }

    /// 지금 연결된 와이파이. QR 은 '카드에 늘 띄워 두기' 대신 단추 한 번으로 크게 연다 —
    /// 홈이 한 화면에 들어오고, 여는 순간 화면도 밝아진다.
    @ViewBuilder
    private var connectedCard: some View {
        switch connection {
        case .unknown:
            EmptyView()
        case .saved(let network):
            VStack(alignment: .leading, spacing: 12) {
                connectedTitle(network.ssid)
                Button {
                    showDetail(network)
                } label: {
                    Label("QR로 나누기", systemImage: "qrcode")
                }
                .buttonStyle(.chip)

                // 카페·매장용: 비치할 안내판을 여러 장 만들어 인쇄/공유. 덜 쓰는 길이라 단추가 아니라 작은 줄로 둔다.
                Button {
                    activeSheet = .poster(network)
                } label: {
                    HStack(spacing: 8) {
                        Label("내 안내판 (\(posterStore.designs.count))", systemImage: "doc.text.image")
                    .leeoRolling(posterStore.designs.count)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.ink)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.subInk)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, -8)
            }
        case .unsaved(let ssid):
            VStack(alignment: .leading, spacing: 12) {
                connectedTitle(ssid)
                // iOS 는 비밀번호를 앱에 알려 주지 않는다. 한 번 적어 두면 QR 이 된다.
                Button {
                    startManualEntry(ssid: ssid)
                } label: {
                    Label("QR 만들기", systemImage: "qrcode")
                }
                .buttonStyle(.chip)
            }
        case .needsPermission:
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    Text("와이파이 이름을 읽으려면 위치 접근을 허용해 주세요.")
                        .font(.body)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "location.slash")
                        .foregroundStyle(Color.subInk)
                }
                Button("허용하기") {
                    // 이미 거절한 권한은 설정에서만 다시 켤 수 있다
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.chip)
            }
        case .offline:
            VStack(alignment: .leading, spacing: 12) {
                Label("연결된 와이파이가 없어요", systemImage: "wifi.slash")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                if let near = nearestSaved { nearbyGuide(near.network, distance: near.distance, others: near.others) }
            }
        }
    }

    /// 연결이 없을 때 알려 줄 반경(m)
    private let guideRadius: CLLocationDistance = 1000

    /// 1 km 안에 저장해 둔 와이파이 가운데 가장 가까운 것과, 그 밖에 몇 곳이 더 있는지.
    private var nearestSaved: (network: SavedNetwork, distance: CLLocationDistance, others: Int)? {
        guard let here = currentNetwork.currentLocation else { return nil }
        let within = store.networks
            .compactMap { net in net.distance(from: here).map { (net, $0) } }
            .filter { $0.1 <= guideRadius }
            .sorted { $0.1 < $1.1 }
        return within.first.map { ($0.0, $0.1, within.count - 1) }
    }

    /// "근처에 저장한 와이파이가 있어요 — 단골 카페 · 320 m". 누르면 그 와이파이를 열고, 어디인지는 지도가 보여 준다.
    private func nearbyGuide(_ network: SavedNetwork, distance: CLLocationDistance, others: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showDetail(network)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "location.fill")
                        .foregroundStyle(Color.signText)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("근처에 저장한 와이파이가 있어요")
                            .font(.body.weight(.bold))
                            .foregroundStyle(Color.signText)
                        Text(verbatim: "\(network.placeName.bidiIsolated) · \(MKDistanceFormatter().string(fromDistance: distance))"
                             + (others > 0 ? " · +\(others)" : ""))
                            .font(.headline)
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.subInk)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if unlocked(.map) { activeSheet = .map(focus: network.id) }
            } label: {
                Label("지도에서 보기", systemImage: purchases.allows(.map) ? "map" : "lock.fill")
            }
            .buttonStyle(.chip)
        }
    }

    private func connectedTitle(_ ssid: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.signText)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text("지금 연결됨")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Color.signText)
            }
            Text(ssid.bidiIsolated)
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.ink)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: manualEntry ? "keyboard" : "camera.viewfinder")
                    .font(.headline)
                    .foregroundStyle(Color.signText)
                    .accessibilityHidden(true)
                Text(manualEntry ? String(localized: "직접 입력한 와이파이") : String(localized: "스캔한 와이파이"))
                    .font(.headline)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // 읽은 값이 쓸모없으면 그만두고 홈으로 돌아갈 수 있어야 한다
                Button {
                    closeEditor()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.subInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("닫기")
                .disabled(isConnecting)
            }

            if isRecognizing {
                HStack {
                    ProgressView()
                    Text("인식 중…").foregroundStyle(Color.subInk)
                }
            } else {
                if scanTokens.isEmpty {
                    ssidInput
                    PasswordField(placeholder: String(localized: "비밀번호"), text: $credentials.password)
                } else {
                    // 사진에서 읽은 게 있으면 조각을 끌어다 놓아 고치는 퍼즐로 편집한다
                    CredentialPuzzleView(groups: puzzleGroups,
                                         ssid: $credentials.ssid,
                                         password: $credentials.password)
                }

                // 읽은 값이 엉뚱하면 사진을 보고 사람이 직접 짚는 게 가장 빠르다
                if let scanPhoto {
                    Button {
                        activeSheet = .photoPick(scanPhoto)
                    } label: {
                        Label("사진에서 문질러 고르기", systemImage: "hand.draw")
                    }
                    .buttonStyle(.chip)
                }

                if !isConnecting {
                    retrySection
                }

                // 핫스팟 이름이면 두 버튼의 무게를 뒤집는다 — 내 폰은 내 핫스팟에 붙을 수 없어서
                // '이 폰 연결'은 반드시 실패하는 버튼이고, 정작 필요한 건 QR 쪽이다.
                VStack(spacing: 8) {
                    if inputLooksLikeHotspot {
                        qrOnlyButton(prominent: true)
                        connectButton(prominent: false)
                    } else {
                        connectButton(prominent: true)
                        qrOnlyButton(prominent: false)
                    }
                }
                .padding(.top, 4)

                Text(inputLooksLikeHotspot
                     ? String(localized: "핫스팟은 이 폰으로 연결할 수 없어요. QR을 만들어 상대에게 보여주세요.")
                     : String(localized: "QR만 만들면 이 폰은 연결하지 않고 저장만 해요. 비밀번호가 틀리면 QR도 연결되지 않으니 확인해 주세요."))
                    .font(.body)
                    .foregroundStyle(Color.subInk)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// 연결에 실패한 뒤 다시 해 볼 것들. iOS는 이름과 비밀번호 중 무엇이 틀렸는지 알려 주지 않아서 둘 다 낸다.
    /// - 이름: 대소문자만 다른 후보(안내판의 GIGA가 실제로는 GiGA인 경우)와, 글자를 눌러 대소문자를 바꾸는 칸
    /// - 비밀번호: 헷갈리는 글자(0·O, 1·l …)를 바꾼 후보
    /// 후보를 누르면 그 값으로 바로 다시 연결한다. 바뀐 글자는 색으로 짚어 안내판과 눈으로 맞춰 보게 한다.
    @ViewBuilder
    private var retrySection: some View {
        if let failedSSID = connectRetry.failedSSID {
            let names = connectRetry.nameSuggestions(current: credentials.ssid)
            let passwords = connectRetry.passwordSuggestions(current: credentials.password)
            VStack(alignment: .leading, spacing: 12) {
                if !names.isEmpty {
                    retryChips(title: String(localized: "이름의 대소문자가 다를 수 있어요"), icon: "textformat",
                               values: names, base: failedSSID,
                               hint: Text("이 이름으로 다시 연결")) { credentials.ssid = $0 }
                }
                caseToggle(original: failedSSID)
                if !passwords.isEmpty {
                    retryChips(title: String(localized: "비밀번호 글자를 잘못 읽었을 수도 있어요"), icon: "character.magnify",
                               values: passwords, base: credentials.password,
                               hint: Text("이 비밀번호로 다시 연결")) { credentials.password = $0 }
                }
            }
        }
    }

    private func retryChips(title: String, icon: String, values: [String], base: String,
                            hint: Text, apply: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.subInk)
            FlowLayout(spacing: 6) {
                ForEach(values, id: \.self) { value in
                    Button {
                        apply(value)
                        connect()
                    } label: {
                        Text(highlightingChange(from: base, to: value))
                            .font(.body.monospaced())
                            .foregroundStyle(Color.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Color.chip, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: value))
                    .accessibilityHint(hint)
                }
            }
        }
    }

    /// 이름을 한 글자씩 펼쳐 두고, 누른 글자의 대소문자를 바꾼다.
    /// 후보에 없는 표기(GIGA → GiGA처럼 한 글자만 다른 것)도 키보드 없이 몇 번 눌러 맞출 수 있다.
    private func caseToggle(original: String) -> some View {
        let originalChars = Array(original)
        return VStack(alignment: .leading, spacing: 6) {
            Label("글자를 눌러 대소문자를 바꿀 수 있어요", systemImage: "hand.tap")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.subInk)
            FlowLayout(spacing: 3) {
                ForEach(Array(credentials.ssid.enumerated()), id: \.offset) { index, character in
                    let changed = index < originalChars.count && originalChars[index] != character
                    Button {
                        flipCase(at: index)
                    } label: {
                        Text(String(character))
                            .font(.body.monospaced().weight(.semibold))
                            .foregroundStyle(changed ? Color.signText : character.isCased ? Color.ink : Color.subInk)
                            .underline(changed)
                            .frame(minWidth: 28, minHeight: 44)
                            .background(character.isCased ? Color.chip : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .disabled(!character.isCased)
                    .accessibilityLabel(Text(verbatim: String(character)))
                }
            }
        }
    }

    private func flipCase(at index: Int) {
        var characters = Array(credentials.ssid)
        guard characters.indices.contains(index) else { return }
        let character = characters[index]
        let flipped = character.isUppercase ? character.lowercased() : character.uppercased()
        // ß처럼 바꾸면 글자 수가 달라지는 글자는 건드리지 않는다
        guard flipped.count == 1, let replacement = flipped.first else { return }
        characters[index] = replacement
        credentials.ssid = String(characters)
    }

    /// 두 값에서 달라진 글자만 굵게, 색과 밑줄로 짚는다 (색만으로 알리지 않는다)
    private func highlightingChange(from old: String, to new: String) -> AttributedString {
        var text = AttributedString(new)
        let oldChars = Array(old)
        for (offset, character) in new.enumerated() where offset >= oldChars.count || oldChars[offset] != character {
            let start = text.index(text.startIndex, offsetByCharacters: offset)
            let end = text.index(start, offsetByCharacters: 1)
            text[start..<end].foregroundColor = .signText
            text[start..<end].font = .body.monospaced().bold()
            text[start..<end].underlineStyle = .single
        }
        return text
    }

    /// 지금 입력된 이름이 기기 핫스팟처럼 보이는지 — 버튼의 무게와 안내 문구를 여기에 맞춘다
    private var inputLooksLikeHotspot: Bool {
        SavedNetwork.looksLikeHotspot(credentials.ssid)
    }

    /// 주요 단추면 노란 안내판, 아니면 칩. 한 카드에 노란 단추는 하나뿐이다.
    @ViewBuilder
    private func connectButton(prominent: Bool) -> some View {
        let button = Button {
            connect()
        } label: {
            if isConnecting {
                HStack {
                    ProgressView().tint(prominent ? Color.signInk : Color.ink)
                    Text(connectingNote ?? String(localized: "연결 중…"))
                }
            } else {
                Label("이 폰 연결", systemImage: "wifi")
            }
        }
        .disabled(credentials.ssid.isEmpty || isConnecting)

        if prominent {
            button.buttonStyle(.signboard)
        } else {
            button.buttonStyle(.chip)
        }
    }

    /// 연결은 하지 않고 QR만 — 아직 그 자리에 없는 와이파이(다른 집·매장·예약한 숙소)와
    /// 애초에 이 폰이 붙을 수 없는 내 핫스팟은 이 경로로만 QR을 만들 수 있다.
    @ViewBuilder
    private func qrOnlyButton(prominent: Bool) -> some View {
        let button = Button {
            saveWithoutConnecting()
        } label: {
            Label(prominent ? String(localized: "QR 만들기") : String(localized: "연결 없이 QR 만들기"), systemImage: "qrcode")
        }
        .disabled(credentials.ssid.isEmpty || isConnecting)

        if prominent {
            button.buttonStyle(.signboard)
        } else {
            button.buttonStyle(.chip)
        }
    }

    /// 퍼즐에 올릴 조각 묶음 — 사진에서 읽은 값 + 이 폰이 아는 이름.
    /// 사진 인식이 통째로 틀렸을 때도 아는 이름을 끌어다 놓으면 되도록 함께 얹는다.
    private var puzzleGroups: [CredentialPuzzleView.TokenGroup] {
        [
            .init(id: "photo", title: String(localized: "사진에서 읽음"), icon: "camera.viewfinder", tokens: scanTokens),
            .init(id: "known", title: String(localized: "이 폰이 아는 이름"), icon: "wifi", tokens: knownSSIDs)
        ].filter { !$0.tokens.isEmpty }
    }

    /// 위치가 기록된(지도에 찍을 수 있는) 네트워크가 하나라도 있는지
    private var hasMappableNetworks: Bool {
        store.networks.contains { $0.coordinate != nil }
    }

    /// 저장한 목록의 머리줄 — 제목과 개수, 오른쪽에 지도.
    private var savedHeader: some View {
        HStack(spacing: 6) {
            Text("저장한 와이파이")
            if !store.networks.isEmpty {
                Text("\(store.networks.count)")
                    .leeoRolling(store.networks.count)
            }
            Spacer()
            // 지도에서 보기 (위치가 기록된 네트워크가 있을 때만)
            if hasMappableNetworks {
                Button {
                    if unlocked(.map) { activeSheet = .map(focus: nil) }
                } label: {
                    Label("지도", systemImage: purchases.allows(.map) ? "map" : "lock.fill")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.signText)
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Color.subInk)
        .textCase(nil)
    }

    /// 아직 저장한 것이 없을 때 — 무엇을 하면 채워지는지 말해 준다
    private var emptySavedRow: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.subInk)
                .frame(width: 56, height: 56)
                .background(Color.chip, in: Circle())
                .accessibilityHidden(true)
            Text("아직 저장한 와이파이가 없어요")
                .font(.headline)
                .foregroundStyle(Color.ink)
            Text("이 폰을 연결하거나, 연결 없이 QR만 만들어요")
                .font(.body)
                .foregroundStyle(Color.subInk)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .accessibilityElement(children: .combine)
    }

    /// 저장 목록 행 — 이름을 온전히 보여주는 것이 최우선이라 행에는 이름만 두고,
    /// 공유/연결은 스와이프, 나머지 기능은 탭 → 상세 화면으로 옮겼다.
    @ViewBuilder
    private func savedRow(_ network: SavedNetwork) -> some View {
        Button {
            markSavedRowUsed()
            showDetail(network)
        } label: {
            HStack(spacing: 10) {
                // 이름은 어떤 길이여도 잘리지 않는다 — 모자라면 여러 줄로 감싼다
                Text(network.ssid.bidiIsolated)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // 핫스팟은 위치 뱃지가 뜰 수 없으므로(앵커를 남기지 않는다) 자리를 다투지 않는다
                if let tag = network.isHotspot == true ? String(localized: "📶 핫스팟") : nearbyTag(for: network) {
                    Text(tag)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.chip, in: Capsule())
                        .fixedSize()   // 뱃지는 압축·줄바꿈 없이 항상 온전히
                }

                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.subInk)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                activeSheet = .poster(network)
            } label: {
                Label("안내판 만들기", systemImage: "printer")
            }
            Button(role: .destructive) {
                store.delete(ids: [network.id])
            } label: {
                Label("삭제", systemImage: "trash")
            }
        }
    }

    /// 스와이프 공유 — 스와이프 액션 안에서는 ShareLink가 제대로 동작하지 않아
    /// QR을 만들어 시스템 공유 시트를 직접 띄운다.
    private func shareQR(_ network: SavedNetwork) {
        // 비밀번호를 모르는 곳은 내줄 QR이 없다 — 상세를 열어 이유를 보여 준다
        guard network.canMakeQR else { return showDetail(network) }
        guard let image = QRCodeGenerator.wifiQRImage(ssid: network.ssid,
                                                      password: network.password) else {
            statusMessage = StatusMessage(text: String(localized: "QR을 만들지 못했어요."), isError: true)
            return
        }
        markSavedRowUsed()
        activeSheet = .share(network, image)
    }

    /// 저장된 네트워크로 바로 연결
    private func connect(_ network: SavedNetwork) {
        markSavedRowUsed()
        credentials = WifiCredentials(ssid: network.ssid, password: network.password)
        connect()
    }

    /// 목록 행을 한 번이라도 써 봤음 — 조작법 팁을 거두고 다음 팁(근처 추천)을 열어준다
    private func markSavedRowUsed() {
        rowActionsTip.invalidate(reason: .actionPerformed)
        Task { await WifiSnapTips.usedSavedRow.donate() }
    }

    // MARK: - 지금 홈 (새 디자인을 켜지 않았을 때)
    //
    // 디자인을 다시 짜기 전의 화면 짜임이다 — 연결 카드(QR 이 늘 보이고 뒤집으면 안내판),
    // 접는 '와이파이 추가', 접는 '저장된 네트워크'. 색 · 단추 모양은 새 것(안내판 노랑)을 쓴다.
    // 새 디자인을 모두에게 내는 배포에서 이 묶음과 파일 끝의 Legacy… 타입, 위의 "지금 홈만 쓰는 상태"를 지운다.

    private var legacyMainStack: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                legacyConnectedCard
                if isEditing {
                    resultCard
                }
                legacyScanCard
                // 와이파이를 모아 둔 수가 문턱을 넘은 직후 — 목록 바로 위에 응원 부탁 한 장 (모달 아님)
                // 응원 부탁은 이미 Pro 를 가진 사람에게만 한다.
                if activeSheet == nil, purchases.tier == .pro {
                    LeeoTipAskSlot<WifiSnapSpec>(tipJar: WifiSnapSpec.tipJar,
                                                 reached: WifiSnapTipMoments.reached(savedCount: store.networks.count))
                }
                legacySavedCard
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// 지금 연결된(로그인 정보 보유) 와이파이를 크게 보여주는 메인 카드.
    /// 카드 자체가 QR을 표시하므로 별도 '공유하기' 버튼은 없다 — 친구에게 화면만 보여주면 끝.
    @ViewBuilder
    private var legacyConnectedCard: some View {
        switch connection {
        case .saved(let network):
            legacyCard {
                HStack(spacing: 10) {
                    Image(systemName: "wifi")
                        .font(.title2)
                        .foregroundStyle(Color.signInk)
                        .frame(width: 44, height: 44)
                        .background(Color.signboard, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("📍 지금 연결됨")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.signText)
                        Text(network.ssid.bidiIsolated)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                }

                LegacyConnectedFlipCard(network: network, design: posterStore.current) {
                    // 카드를 뒤집어 봤으면 사용법을 익힌 것 — 팁을 거둔다
                    connectedTip.invalidate(reason: .actionPerformed)
                }

                TipView(connectedTip)
                    .tipBackground(Color.chip)

                // 카페·매장용: 비치할 안내판을 여러 장 만들어 인쇄/공유.
                // 가장 최근에 고친 안내판이 위 카드 뒷면에 보인다.
                Button {
                    activeSheet = .poster(network)
                } label: {
                    Label("내 안내판 (\(posterStore.designs.count))", systemImage: "doc.text.image")
                    .leeoRolling(posterStore.designs.count)
                }
                .buttonStyle(.chip)
            }
        case .unsaved, .needsPermission:
            // 연결돼 있지만 비밀번호를 모르거나, 위치 권한이 없어 이름을 못 읽는 때의 안내 (새로 더한 기능)
            legacyCard { connectedCard }
        case .offline:
            // 연결이 없을 때는 1 km 안에 저장해 둔 와이파이가 있을 때만 카드를 낸다
            if let near = nearestSaved {
                legacyCard { nearbyGuide(near.network, distance: near.distance, others: near.others) }
            }
        case .unknown:
            EmptyView()
        }
    }

    private var legacyScanCard: some View {
        legacyCard {
            // 헤더 탭으로 접기/펼치기 (연결돼 있으면 기본 접힘)
            Button {
                withAnimation(.snappy) { scanExpanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.headline)
                        .foregroundStyle(Color.ink)
                        .frame(width: 34, height: 34)
                        .background(Color.chip, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    Text("와이파이 추가")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Color.ink)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.subInk)
                        .rotationEffect(.degrees(scanExpanded ? 0 : collapsedAngle))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(scanExpanded ? String(localized: "펼쳐짐") : String(localized: "접힘"))

            if scanExpanded {
                // 가장 큰 글자에서는 두 단추를 나란히 두면 '촬/영'처럼 한 글자씩 꺾이므로 위아래로 쌓는다.
                let buttonStack = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                buttonStack {
                    legacyCameraButton

                    Button {
                        activeSheet = .picker(.library)
                    } label: {
                        // 옆의 노란 촬영 단추와 키를 맞춘다
                        Label("앨범", systemImage: "photo.on.rectangle")
                            .frame(minHeight: 38)
                    }
                    .buttonStyle(.chip)
                }

                // 스캔 없이 아이디·비밀번호를 손으로 쳐서 연결하거나, 연결 없이 QR만 만든다.
                Button {
                    startManualEntry()
                } label: {
                    Label("직접 입력", systemImage: "keyboard")
                }
                .buttonStyle(.chip)
            }
        }
    }

    /// 촬영 단추. 읽은 값을 고치는 카드가 떠 있으면 그 카드의 단추가 주인공이라 칩으로 물러난다
    /// (노란 단추는 화면에 하나만).
    @ViewBuilder
    private var legacyCameraButton: some View {
        let button = Button {
            openCamera()
        } label: {
            Label("촬영", systemImage: "camera.fill")
        }
        .disabled(!ImagePicker.isCameraAvailable)

        if isEditing {
            button.buttonStyle(.chip)
        } else {
            button.buttonStyle(.signboard)
        }
    }

    private var legacySavedCard: some View {
        legacyCard {
            // 섹션 헤더 — 제목/개수는 탭하면 접기, 오른쪽에 지도 버튼.
            // 가장 큰 글자에서는 지도 단추를 제목 아래로 내려 제목이 한 글자씩 꺾이지 않게 한다.
            let headerStack = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 6))
            headerStack {
                Button {
                    withAnimation(.snappy) { savedExpanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text("저장된 네트워크")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.ink)
                        if !store.networks.isEmpty {
                            Text("\(store.networks.count)")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.subInk)
                                .leeoRolling(store.networks.count)
                        }
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.subInk)
                            .rotationEffect(.degrees(savedExpanded ? 0 : collapsedAngle))
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(savedExpanded ? String(localized: "펼쳐짐") : String(localized: "접힘"))

                if !dynamicTypeSize.isAccessibilitySize { Spacer() }

                // 지도에서 보기 (위치가 기록된 네트워크가 있을 때만)
                if hasMappableNetworks {
                    Button {
                        if unlocked(.map) { activeSheet = .map(focus: nil) }
                    } label: {
                        Label("지도", systemImage: purchases.allows(.map) ? "map" : "lock.fill")
                    }
                    .buttonStyle(.chipCompact)
                }
            }

            if savedExpanded {
                // 목록 조작법(탭·스와이프) → 써 보고 나면 근처 추천 안내로 넘어간다
                Group {
                    TipView(rowActionsTip)
                    TipView(nearbyTip)
                }
                .tipBackground(Color.chip)

                if store.networks.isEmpty {
                    Text("저장된 네트워크 없음")
                        .font(.body)
                        .foregroundStyle(Color.subInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    // List로 구성해 스와이프 삭제 지원 (칩 디자인은 그대로 유지).
                    // 바깥이 ScrollView이므로 높이를 제한해 내부에서만 스크롤되게 한다.
                    List {
                        ForEach(sortedNetworks) { network in
                            savedRow(network)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .background(Color.chip, in: RoundedRectangle(cornerRadius: 10))
                                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                // 왼쪽으로 밀면 → QR 공유
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button {
                                        shareQR(network)
                                    } label: {
                                        Label("공유", systemImage: "square.and.arrow.up")
                                    }
                                    .tint(Color.swipeShare)
                                }
                                // 오른쪽으로 밀면 → 이 폰 연결
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        connect(network)
                                    } label: {
                                        Label("연결", systemImage: "wifi")
                                    }
                                    .tint(Color.swipeConnect)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .frame(height: legacySavedListHeight)
                }
            }
        }
    }

    /// 목록 높이 — 바깥이 ScrollView라 List에 명시적 높이가 필요하다.
    /// 이름이 길어 줄바꿈되는 행이 있으므로 글자 폭으로 줄 수를 어림한다. 넘치면 목록 안에서 스크롤.
    private var legacySavedListHeight: CGFloat {
        let nameWidth: CGFloat = 250   // 뱃지·화살표를 뺀 이름 영역의 대략적인 폭(pt)
        let total = sortedNetworks.reduce(CGFloat(8)) { sum, network in
            // 한글·CJK 한 글자는 라틴 문자의 약 두 배 폭을 차지한다
            let width = network.ssid.reduce(CGFloat(0)) { $0 + ($1.isASCII ? 9.5 : 17) } * textScale
            let lines = max(1, Int((width / nameWidth).rounded(.up)))
            // 한 줄의 최소 높이 36 + 칩 여백 8 + 행 간격 8, 줄이 늘면 줄 높이만큼 더
            return sum + (52 + CGFloat(lines - 1) * 21) * textScale
        }
        return min(total, 360 * textScale)
    }

    private func legacyCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Location helpers

    /// 근처로 볼 반경(m)
    private let nearbyRadius: CLLocationDistance = 150

    /// 현재 위치 기준: 반경 안의 네트워크를 거리순으로 맨 위에, 나머지는 최근 저장순
    private var sortedNetworks: [SavedNetwork] {
        // 지금 연결된 와이파이('여기')는 항상 맨 위로
        let ordered: [SavedNetwork]
        if let here = currentNetwork.currentLocation {
            let tagged = store.networks.map { (net: $0, dist: $0.distance(from: here)) }
            let nearby = tagged
                .filter { ($0.dist ?? .greatestFiniteMagnitude) <= nearbyRadius }
                .sorted { ($0.dist ?? 0) < ($1.dist ?? 0) }
            let rest = tagged
                .filter { ($0.dist ?? .greatestFiniteMagnitude) > nearbyRadius }
                .sorted { $0.net.savedAt > $1.net.savedAt }
            ordered = (nearby + rest).map(\.net)
        } else {
            ordered = store.networks
        }
        // 핫스팟은 위치 정렬로는 절대 위에 오지 못한다 — 앵커를 남기지 않으니
        // '근처'에 걸릴 수가 없어 쓸수록 아래로 밀린다. 늘 쓰는 것이므로 위로 고정한다.
        var result = ordered.filter { $0.isHotspot == true } + ordered.filter { $0.isHotspot != true }
        // 지금 연결된 와이파이('여기')는 그보다도 위
        if let idx = result.firstIndex(where: { isConnected($0) }) {
            result.insert(result.remove(at: idx), at: 0)
        }
        return result
    }

    /// '여기'로 볼 반경(m) — 연결했던 바로 그 지점
    private let hereRadius: CLLocationDistance = 40

    /// 뱃지 문구 반환. 위치 앵커는 '연결 성공 시점'에만 기록되므로,
    /// 그 연결 지점에 다시 왔을 때만 '여기'/'근처'가 뜬다 (단순 추가만 한 건 안 뜸).
    private func nearbyTag(for network: SavedNetwork) -> String? {
        // 지금 이 와이파이에 실제로 연결돼 있으면 확실히 '여기'
        if isConnected(network) { return String(localized: "📍 여기") }
        // 아니면, 연결했던 지점과의 거리로 판단
        guard let here = currentNetwork.currentLocation,
              let distance = network.distance(from: here),
              distance <= nearbyRadius else { return nil }
        return distance <= hereRadius ? String(localized: "📍 여기") : String(localized: "📍 근처")
    }

    // MARK: - Actions

    /// 카메라로 와이파이를 읽는다. 실시간 읽기가 되는 기기면 비추기만 하면 되고,
    /// 안 되는 기기(오래된 폰·카메라 권한 거절)는 예전처럼 사진을 찍는다.
    private func openCamera() {
        activeSheet = LiveScanView.isAvailable ? .liveScan : .picker(.camera)
    }

    /// 스캔 결과를 받을 입력 카드를 연다 — 사진이든 실시간 읽기든 같다
    private func beginScanResult() {
        manualEntry = false   // 스캔 경로 — 입력 카드 헤더를 '스캔' 문구로
        typingSSID = false    // 인식 결과는 후보 중에서 고르는 게 기본
        connectRetry = ConnectRetry()
        // 인식 결과가 비어도 직접 입력할 수 있도록 입력 카드를 열어둔다
        showScanResult = true
    }

    private func runOCR(on image: UIImage) {
        beginScanResult()
        scanPhoto = image
        isRecognizing = true

        // 안내판에 QR이 함께 인쇄돼 있으면 글자를 추측할 이유가 없다 —
        // 그 QR 안에 이름과 비밀번호가 오탈자 없이 그대로 들어 있다.
        TextRecognizer.decodeWifiQR(in: image) { qr in
            if let qr {
                applyWifiQR(qr)
                return
            }
            TextRecognizer.recognizeLines(in: image, completion: applyLines)
        }
    }

    private func applyWifiQR(_ qr: WifiCredentials) {
        credentials = qr
        ssidCandidates = [qr.ssid]
        scanTokens = [qr.ssid, qr.password].filter { !$0.isEmpty }
        isRecognizing = false
    }

    private func applyLines(_ lines: [String]) {
        let scan = WifiCredentialParser.parse(lines: lines)
        credentials = scan.credentials
        // OCR 오탈자 교정: 아는 이름과 사실상 같으면 그 이름으로 바꾼다 (후보도 같이 교정해야
        // 칩의 선택 표시가 어긋나지 않는다)
        let known = knownSSIDs
        var seen = Set<String>()
        ssidCandidates = scan.ssidCandidates
            .map { SSIDMatcher.bestMatch(for: $0, in: known) ?? $0 }
            .filter { seen.insert($0).inserted }
        // 퍼즐 조각은 사진에 나온 순서 그대로 (아는 이름으로의 교정만 적용)
        var seenTokens = Set<String>()
        scanTokens = scan.tokens
            .map { SSIDMatcher.bestMatch(for: $0, in: known) ?? $0 }
            .filter { seenTokens.insert($0).inserted }
        if let corrected = SSIDMatcher.bestMatch(for: credentials.ssid, in: known) {
            credentials.ssid = corrected
        }
        isRecognizing = false
        // 인식 결과는 저장하지 않는다 — 잘못 읽은 이름이 목록에 쌓이는 걸 막기 위해
        // 실제 연결에 성공한 뒤에만 저장한다(connect 참고).
        if credentials.ssid.isEmpty && credentials.password.isEmpty {
            statusMessage = StatusMessage(
                text: String(localized: "사진에서 ID/PW를 찾지 못했어요. 직접 입력하거나 더 가까이서 선명하게 찍어보세요."),
                isError: true
            )
        }
    }

    /// 상세 화면의 '지금 여기를 위치로 남기기'. 위치를 모르면(권한 없음 · 아직 못 잡음) false.
    private func pinHere(_ network: SavedNetwork) -> Bool {
        guard let here = currentNetwork.currentLocation else {
            currentNetwork.refresh()
            return false
        }
        return store.setLocation(id: network.id, to: here)
    }

    /// 지금 연결된 와이파이가 저장돼 있는데 위치가 비어 있으면 현재 위치를 앵커로 남긴다.
    /// 연결 없이 QR만 만들어 둔 것, 설정에서 직접 붙은 것도 이 경로로 '📍 여기/근처'를 갖게 된다.
    private func anchorConnectedLocation() {
        guard let ssid = currentNetwork.currentSSID,
              let here = currentNetwork.currentLocation else { return }
        store.anchorLocationIfMissing(ssid: ssid, at: here)
    }

    /// 연결하지 않고 입력한 이름·비밀번호만 저장하고, 바로 QR 상세를 연다.
    /// iOS는 '연결에 성공해야만' 와이파이 정보를 얻을 수 있게 하지만, QR을 만드는 데는
    /// 연결이 필요 없다 — 알고 있는 정보만으로 미리 만들어 둘 수 있어야 한다.
    private func saveWithoutConnecting() {
        // 붙여넣기·OCR로 섞여 들어온 제로폭 문자, 전각 영숫자를 걷어낸다.
        // 눈에는 똑같아 보여도 그대로 QR에 넣으면 스캔한 폰이 조용히 연결에 실패한다.
        //
        // 다만 직접 친 이름은 전각·스마트 따옴표까지 접지 않는다. 사진에서 읽은 값과 달리
        // 옮겨 적히며 변형된 게 아니라 그 자체가 정답이고, 아이폰 핫스팟 이름의
        // 스마트 어포스트로피(Leeo’s iPhone)를 ASCII '로 바꿔 버리면 실제 SSID와 달라진다.
        let ssid = SSIDMatcher.sanitize(credentials.ssid, foldLookalikes: !manualEntry)
        guard !ssid.isEmpty else { return }
        // 21번째부터는 Plus. 입력한 것은 그대로 두어 사고 나서 바로 다시 저장할 수 있게 한다.
        guard !exceedsFreeSaves(ssid) else {
            dismissKeyboard()
            activeSheet = .paywall(.unlimitedNetworks)
            return
        }
        let password = credentials.password
        dismissKeyboard()

        // 위치는 여기서 기록하지 않는다 — 아직 그 자리에 가 있지 않을 수 있다(다른 집·예약한 숙소).
        // 나중에 실제로 그 와이파이에 연결되면 anchorConnectedLocation()이 그때의 위치를 남긴다.
        store.upsert(ssid: ssid, password: password)

        // 입력 카드는 닫고 필드를 비운다 (연결 성공 시와 동일한 정리)
        showScanResult = false
        connectRetry = ConnectRetry()
        scanPhoto = nil
        credentials = WifiCredentials()
        ssidCandidates = []
        scanTokens = []
        Task { await WifiSnapTips.savedNetwork.donate() }
        // QR을 만들어 둔 것은 이 앱의 목적을 이룬 순간 — 만족도 질문의 근거로 센다
        LeeoEngagement.shared.registerSignificantEvent()

        guard let saved = store.network(for: ssid) else { return }
        showDetail(saved)
    }

    private func connect() {
        guard !credentials.ssid.isEmpty else { return }
        isConnecting = true
        connectingNote = nil
        // 연결에 실제로 쓰이는 값과 여기서 저장해 QR에 들어갈 값은 같아야 한다.
        // 그러지 않으면 보이지 않는 문자가 섞였을 때 연결은 되는데(WifiConnector가 걷어낸다)
        // 그 성공으로 저장된 QR만 조용히 안 되는, 가장 설명하기 어려운 상태가 된다.
        let password = SSIDMatcher.sanitize(credentials.password, foldLookalikes: false)
        WifiConnector.connect(ssid: credentials.ssid,
                              password: password,
                              // 붙었는지 이름으로 확인하려면 SSID 조회 권한이 필요하다
                              canReadSSID: currentNetwork.canReadSSID,
                              onProgress: { note in connectingNote = note }) { result in
            isConnecting = false
            connectingNote = nil
            switch result {
            case .success(let joined):
                // iOS가 알려준 표기를 저장한다 — OCR이 대소문자를 틀렸어도, 연결 전에 미리
                // 만들어 둔 QR의 이름이 달랐어도 여기서 그 항목의 이름이 정식 표기로 바로잡힌다.
                let here = currentNetwork.currentLocation?.coordinate
                if exceedsFreeSaves(joined.ssid) {
                    // 연결은 이미 됐다. 저장만 무료 한도에 걸렸다 — 그 말을 페이월 맨 위에서 한다.
                    activeSheet = .paywall(.unlimitedNetworks)
                } else {
                    store.upsert(ssid: joined.ssid, password: password,
                                 latitude: here?.latitude, longitude: here?.longitude,
                                 verifiedName: true)
                    // 붙은 것이 확인되면 맨 위 '지금 연결됨' 카드가 결과를 말한다. 확인하지 못한 때만 알린다.
                    if !joined.verified {
                        statusMessage = StatusMessage(
                            text: String(localized: "'\(joined.ssid)' 연결을 설정했어요.\n연결됐는지 확인하려면 위치 권한이 필요해요. (설정 > 마이파이 > 위치)"),
                            isError: false
                        )
                    }
                }
                // 연결됐으니 입력 카드는 닫고 필드를 비운다
                showScanResult = false
                connectRetry = ConnectRetry()
                scanPhoto = nil
                credentials = WifiCredentials()
                ssidCandidates = []
                scanTokens = []
                currentNetwork.refresh()
                Task { await WifiSnapTips.savedNetwork.donate() }
                // 연결에 성공한 순간 — 만족도 질문의 근거로 센다
                LeeoEngagement.shared.registerSignificantEvent()
                LeeoAnalyticsCenter.track(.custom(name: "wifi_connected", parameters: [:]))
            case .failure(let error):
                // 그 이름에 끝내 못 붙었다 = 이름의 대소문자나 비밀번호 글자를 잘못 읽었을 수 있다.
                // 입력 카드에 다시 해 볼 후보를 띄운다.
                if case WifiConnector.ConnectError.notFound(_, let names) = error {
                    connectRetry.recordFailure(ssid: credentials.ssid,
                                               password: credentials.password,
                                               nameSuggestions: names)
                }
                statusMessage = StatusMessage(text: error.localizedDescription, isError: true)
            }
        }
    }
}

// MARK: - 지금 홈의 조각 (새 디자인을 모두에게 내는 배포에서 지운다)

/// 지금 연결된 와이파이 카드 사용법 — 보여주기만 하면 연결, 밀면 안내판
private struct LegacyConnectedCardTip: Tip {
    /// 이름을 바꾸기 전의 팁과 같은 것 — 이미 닫은 사람에게 다시 뜨지 않게 한다
    var id: String { "ConnectedCardTip" }
    var title: Text { Text("이 카드를 보여주세요") }
    var message: Text? {
        Text("친구가 QR을 카메라로 비추면 비밀번호 없이 바로 연결돼요. 카드를 밀거나 탭하면 손님용 안내판 미리보기로 뒤집혀요.")
    }
    var image: Image? { Image(systemName: "qrcode") }
}

/// 지금 연결된 와이파이 — 앞면은 연결용 QR, 뒷면은 손님용 안내판 미리보기.
/// 카드를 탭하거나 좌우로 밀면 뒤집힌다.
private struct LegacyConnectedFlipCard: View {
    let network: SavedNetwork
    /// 뒷면에 보여줄 안내판 — 가장 최근에 고친 것
    let design: PosterDesign
    /// 카드를 처음 뒤집었을 때 — 사용법 팁을 거두는 데 쓴다
    var onFlip: () -> Void = {}

    @State private var qrImage: UIImage?
    @State private var posterImage: UIImage?
    @State private var flipped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale
    /// 카드 실제 폭 — 뒷면 안내판을 축소 없이 보여주려면 필요하다
    @State private var cardWidth: CGFloat = 330

    /// 앞면(QR) 높이
    private let frontHeight: CGFloat = 340

    /// 뒷면 높이 — 안내판 원본 비율 그대로 잡는다.
    /// 예전처럼 고정 높이에 밀어 넣으면 절반 크기로 축소돼 글자가 작아 보였다.
    private var backHeight: CGFloat {
        guard let posterImage, posterImage.size.width > 0 else { return frontHeight }
        return cardWidth * posterImage.size.height / posterImage.size.width
    }

    /// 안내판 내용이 바뀌면 다시 렌더한다 (updatedAt이 편집 때마다 갱신됨)
    private var renderKey: String {
        "\(network.id)|\(design.id)|\(design.updatedAt.timeIntervalSince1970)"
    }

    var body: some View {
        ZStack {
            front.opacity(flipped ? 0 : 1)
            back
                .opacity(flipped ? 1 : 0)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
        }
        .frame(maxWidth: .infinity)
        .frame(height: flipped ? backHeight : frontHeight)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { cardWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in cardWidth = width }
            }
        }
        // 동작 줄이기: 뒤집는 회전 없이 겹쳐 바뀐다
        .rotation3DEffect(.degrees(flipped && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.85), value: flipped)
        .contentShape(Rectangle())
        .onTapGesture { flip() }
        // ScrollView 세로 스크롤을 막지 않도록 simultaneous, 가로가 우세할 때만 뒤집기
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        flip()
                    }
                }
        )
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.subInk)
                .padding(8)
                .background(.ultraThinMaterial, in: Circle())
                .padding(6)
                .rotation3DEffect(.degrees(flipped && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                .accessibilityHidden(true)
        }
        // VoiceOver: 카드 한 장으로 읽고, 두 번 탭하면 뒤집는다 (밀기 제스처는 VoiceOver 로 할 수 없다)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flipped ? String(localized: "\(network.ssid) 손님용 안내판 미리보기") : String(localized: "\(network.ssid) 연결용 QR 코드"))
        .accessibilityHint(flipped ? String(localized: "두 번 탭하면 QR 코드로 돌아갑니다.") : String(localized: "카메라로 비추면 비밀번호 없이 연결됩니다. 두 번 탭하면 안내판 미리보기로 뒤집습니다."))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { flip() }
        .task(id: renderKey) { await generate() }
    }

    private func flip() {
        flipped.toggle()
        onFlip()
    }

    private var front: some View {
        Group {
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 264, height: 264)
                    .padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .transition(.leeoBlur)
            } else {
                ProgressView().frame(width: 264, height: 264)
            }
        }
        .animation(.easeOut(duration: 0.45), value: qrImage != nil)
    }

    /// 뒷면 — 안내판을 카드 폭에 꽉 채워 원본 크기로 보여준다
    private var back: some View {
        Group {
            if let posterImage {
                Image(uiImage: posterImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                    .transition(.leeoBlur)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(.easeOut(duration: 0.45), value: posterImage != nil)
    }

    /// 앞면 QR과 뒷면 안내판 이미지를 만든다. 안내판은 저장된 문구·테마로 렌더한다.
    @MainActor
    private func generate() async {
        let ssid = network.ssid
        let password = network.password
        let qr = await Task.detached(priority: .userInitiated) {
            QRCodeGenerator.wifiQRImage(ssid: ssid, password: password)
        }.value
        qrImage = qr

        // 미리보기는 항상 카드 형태로 (A4로 만든 안내판도 카드 뒷면에는 카드로 보여준다)
        var cardDesign = design
        cardDesign.layoutID = PosterLayout.card.rawValue
        let poster = WifiPosterView(ssid: ssid, password: password,
                                    design: cardDesign, qrImage: qr)
        // 렌더러는 화면의 환경을 물려받지 않는다 — 아랍어 안내판도 오른쪽에서 왼쪽으로 그리게 넘겨 준다
        let renderer = ImageRenderer(content: poster
            .environment(\.layoutDirection, layoutDirection)
            .environment(\.locale, locale))
        renderer.scale = 3
        posterImage = renderer.uiImage
    }
}

extension View {
    /// 현재 편집 중인 텍스트 필드의 키보드를 내린다
    func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
    }
}

extension ImagePicker.Source: Identifiable {
    var id: String {
        switch self {
        case .camera: return "camera"
        case .library: return "library"
        }
    }
}

#Preview {
    ContentView()
}
