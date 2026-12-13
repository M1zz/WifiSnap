import SwiftUI
import MapKit

/// 저장된 와이파이를 '연결/공유했던 위치'에 핀으로 표시하는 지도.
/// 위치가 기록된 네트워크만 나오며, 핀을 탭하면 그 자리에서 QR 공유.
/// 핀은 비밀번호 상태로 색과 그림이 갈린다 — 있음 · 없음(그냥 쓰는 곳) · 모름(자리만 표시해 둔 곳).
struct MapSheet: View {
    let networks: [SavedNetwork]
    @Environment(\.dismiss) private var dismiss

    /// 지도에 찍을 수 있는(위치가 있는) 네트워크만
    private var located: [SavedNetwork] {
        networks.filter { $0.coordinate != nil }
    }

    @State private var selectedID: UUID?
    @State private var qrNetwork: SavedNetwork?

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
            }
            .sheet(item: $qrNetwork) { net in
                QRCodeSheet(ssid: net.ssid, password: net.password)
            }
        }
    }

    private var mapContent: some View {
        Map(selection: $selectedID) {
            UserAnnotation()
            ForEach(located) { net in
                Marker(net.ssid, systemImage: net.passwordState.pinSymbol, coordinate: net.coordinate!)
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

    /// 선택된 핀의 하단 카드 — SSID + 비밀번호 상태 + QR 공유
    private func selectionCard(_ net: SavedNetwork) -> some View {
        HStack(spacing: 12) {
            Image(systemName: net.passwordState.pinSymbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(net.passwordState.pinColor, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(net.ssid.bidiIsolated)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(net.passwordState.title)
                    .font(.caption)
                    .foregroundStyle(Color.subInk)
            }
            Spacer(minLength: 8)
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
