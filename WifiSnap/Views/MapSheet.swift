import SwiftUI
import MapKit

/// 저장된 와이파이를 '연결/공유했던 위치'에 핀으로 표시하는 지도.
/// 위치가 기록된 네트워크만 나오며, 핀을 탭하면 그 자리에서 QR 공유.
/// 핀은 비밀번호 상태로 색과 그림이 갈린다 — 있음 · 없음(그냥 쓰는 곳) · 모름(자리만 표시해 둔 곳).
struct MapSheet: View {
    let networks: [SavedNetwork]
    /// 장소 이름을 붙이거나 뗀다 (빈 글이면 뗀다)
    var onSetLabel: (UUID, String) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 지도에 찍을 수 있는(위치가 있는) 네트워크만
    private var located: [SavedNetwork] {
        networks.filter { $0.coordinate != nil }
    }

    @State private var selectedID: UUID?
    @State private var qrNetwork: SavedNetwork?
    @State private var position: MapCameraPosition
    /// 장소 이름을 고치는 중인 와이파이와 적고 있는 글
    @State private var labeling: SavedNetwork?
    @State private var labelDraft = ""

    /// - Parameter focus: 열자마자 짚을 와이파이 (홈의 '근처 와이파이'에서 들어올 때)
    init(networks: [SavedNetwork], focus: UUID? = nil, onSetLabel: @escaping (UUID, String) -> Void) {
        self.networks = networks
        self.onSetLabel = onSetLabel
        _selectedID = State(initialValue: focus)
        let center = networks.first { $0.id == focus }?.coordinate
        _position = State(initialValue: center.map {
            .region(MKCoordinateRegion(center: $0, latitudinalMeters: 1200, longitudinalMeters: 1200))
        } ?? .automatic)
    }

    private var selected: SavedNetwork? {
        located.first { $0.id == selectedID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if located.isEmpty {
                    emptyState
                } else {
                    mapContent
                }
            }
            .navigationTitle("저장한 와이파이 지도")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
                if !located.isEmpty {
                    ToolbarItem(placement: .topBarLeading) { shareMenu }
                }
            }
            .alert("장소 이름", isPresented: Binding(get: { labeling != nil },
                                                 set: { if !$0 { labeling = nil } }),
                   presenting: labeling) { net in
                TextField("예) 집, 사무실, 단골 카페", text: $labelDraft)
                Button("저장") { onSetLabel(net.id, labelDraft) }
                Button("취소", role: .cancel) {}
            } message: { _ in
                Text("어디 와이파이인지 적어 두면 지도에 이 이름으로 보여요.")
            }
            .sheet(item: $qrNetwork) { net in
                QRCodeSheet(ssid: net.ssid, password: net.password)
            }
        }
    }

    private var mapContent: some View {
        Map(position: $position, selection: $selectedID) {
            UserAnnotation()
            ForEach(located) { net in
                Marker(net.placeName, systemImage: net.passwordState.pinSymbol, coordinate: net.coordinate!)
                    .tint(net.passwordState.pinColor)
                    .tag(net.id)
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
        .safeAreaInset(edge: .top) { legend }
        .safeAreaInset(edge: .bottom) {
            if let net = selected {
                selectionCard(net)
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selectedID)
    }

    /// 핀 색이 무엇을 뜻하는지 — 지도에 있는 상태만 보여 준다. 한 가지뿐이면 가를 것이 없으니 그리지 않는다.
    @ViewBuilder
    private var legend: some View {
        let states = SavedNetwork.PasswordState.allCases.filter { state in
            located.contains { $0.passwordState == state }
        }
        if states.count > 1 {
            HStack(spacing: 12) {
                ForEach(states, id: \.self) { state in
                    Label {
                        Text(state.title)
                    } icon: {
                        Image(systemName: state.pinSymbol)
                            .foregroundStyle(state.pinColor)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .padding(.top, 8)
        }
    }

    /// 이 앱을 쓰는 친구에게 지도를 통째로 보낸다. 비밀번호를 함께 보낼지는 보내는 사람이 고른다.
    private var shareMenu: some View {
        Menu {
            if let url = SharedMap.shareURL(SharedMap.spots(from: located, includePasswords: true)) {
                ShareLink(item: url, message: Text("마이파이에서 열면 내 와이파이 지도가 더해져요.")) {
                    Label("비밀번호까지 함께 보내기", systemImage: "key.fill")
                }
            }
            if let url = SharedMap.shareURL(SharedMap.spots(from: located, includePasswords: false)) {
                ShareLink(item: url, message: Text("마이파이에서 열면 내 와이파이 지도가 더해져요.")) {
                    Label("위치와 이름만 보내기", systemImage: "mappin.and.ellipse")
                }
            }
        } label: {
            Label("지도 공유", systemImage: "square.and.arrow.up")
        }
    }

    /// 선택된 핀의 하단 카드 — 장소 이름(없으면 SSID) + 비밀번호 상태 + 이름 붙이기 + QR 공유
    private func selectionCard(_ net: SavedNetwork) -> some View {
        HStack(spacing: 12) {
            Image(systemName: net.passwordState.pinSymbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(net.passwordState.pinColor, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(net.placeName.bidiIsolated)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // 장소 이름을 붙였으면 와이파이 이름은 아랫줄로 내려간다
                // (비밀번호 상태는 왼쪽 그림과 색이 이미 말한다)
                Text(net.label == nil ? net.passwordState.title : net.ssid.bidiIsolated)
                    .font(.caption)
                    .foregroundStyle(Color.subInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button {
                labelDraft = net.label ?? ""
                labeling = net
            } label: {
                Image(systemName: net.label == nil ? "tag" : "pencil")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.subInk)
            .accessibilityLabel(String(localized: "장소 이름"))
            // 비밀번호를 모르는 곳은 내줄 QR이 없다
            if net.canMakeQR {
                Button {
                    qrNetwork = net
                } label: {
                    Label("QR", systemImage: "qrcode")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.chipCompact)
                .fixedSize()
            }
        }
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "지도에 표시할 위치가 없어요",
            systemImage: "mappin.slash",
            description: Text("와이파이에 연결하면 그 위치가 기록돼요. 비밀번호를 몰라도 와이파이 상세에서 '지금 여기로 남기기'를 누르면 지도에 올라가요.")
        )
    }
}

// MARK: - 비밀번호 상태가 지도에서 보이는 모양

extension SavedNetwork.PasswordState: CaseIterable {
    static let allCases: [SavedNetwork.PasswordState] = [.known, .open, .unknown]

    var title: String {
        switch self {
        case .known:   String(localized: "비밀번호 있음")
        case .open:    String(localized: "비밀번호 없음")
        case .unknown: String(localized: "비밀번호 모름")
        }
    }

    /// 색만으로 가르지 않는다 — 색을 구분하기 어려운 사람도 그림으로 알아본다.
    var pinSymbol: String {
        switch self {
        case .known:   "lock.fill"
        case .open:    "wifi"
        case .unknown: "questionmark"
        }
    }

    var pinColor: Color {
        switch self {
        case .known:   .swipeConnect
        case .open:    Color(red: 0x1F / 255, green: 0x8A / 255, blue: 0x4C / 255)
        case .unknown: Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255)
        }
    }
}
