import SwiftUI
import LeeoKit

/// 저장된 네트워크 상세 — 연결용 QR을 크게 보여주고, 연결·안내판 인쇄·QR 공유를 한 곳에서 처리.
/// 목록 행에서는 이름이 잘리지 않는 것이 중요하므로 부가 정보는 모두 이 화면으로 모았다.
struct NetworkDetailSheet: View {
    let network: SavedNetwork
    @ObservedObject var posterStore: PosterDesignStore
    /// '이 폰 연결'을 눌렀을 때 — 시트를 닫고 호출 측에서 연결을 수행한다
    var onConnect: () -> Void
    /// 핫스팟 여부를 사용자가 고쳤을 때 (이름만으로 한 짐작이 틀릴 수 있다)
    var onSetHotspot: (Bool) -> Void
    /// 아이폰 듀오를 폈을 때 결과 쪽 판에 늘 서 있는가. 그때는 닫을 것이 없다.
    var isPane = false
    /// 이 폰이 지금 이 와이파이에 붙어 있는가. 그러면 '이 폰 연결'은 할 일이 아니다.
    var isConnected = false

    /// 새 디자인을 미리 써 보는가 (설정 ▸ 앞으로 만들 기능의 스위치). 꺼져 있으면 지금 짜임을 그린다.
    @AppStorage(LeeoPreview.key("design.new")) private var newDesign = false

    @Environment(\.dismiss) private var dismiss
    @State private var qrImage: UIImage?
    @State private var isGenerating = true
    @State private var showPoster = false
    @State private var revealPassword = false
    @State private var copied = false
    @State private var isHotspot: Bool

    init(network: SavedNetwork,
         posterStore: PosterDesignStore,
         isPane: Bool = false,
         isConnected: Bool = false,
         onSetHotspot: @escaping (Bool) -> Void,
         onConnect: @escaping () -> Void) {
        self.network = network
        self.isPane = isPane
        self.isConnected = isConnected
        self.posterStore = posterStore
        self.onSetHotspot = onSetHotspot
        self.onConnect = onConnect
        _isHotspot = State(initialValue: network.isHotspot == true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: newDesign ? 16 : 20) {
                    if newDesign {
                        // 이름이 먼저다. 어느 와이파이의 QR 인지 알고 내밀어야 한다.
                        VStack(spacing: 4) {
                            if isConnected {
                                Text("지금 연결됨")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(Color.signText)
                            }
                            // 이름은 어떤 길이여도 온전히 — 줄바꿈은 허용, 말줄임은 금지
                            Text(network.ssid.bidiIsolated)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(Color.ink)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        qrArea
                        passwordRow
                        hotspotRow
                        secondaryButtons
                    } else {
                        // 지금 짜임 (새 디자인을 켜지 않았을 때): QR 이 먼저, 단추는 모두 아래에 쌓는다.
                        // 새 디자인을 모두에게 내는 배포에서 이 갈래를 지운다.
                        qrArea
                        // 이름은 어떤 길이여도 온전히 — 줄바꿈은 허용, 말줄임은 금지
                        Text(network.ssid.bidiIsolated)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                        passwordRow
                        hotspotRow
                        // 내 핫스팟에는 이 폰이 붙을 수 없다 — 누르면 반드시 실패하는 버튼은 아예 두지 않는다
                        if !isHotspot {
                            Button {
                                dismiss()
                                onConnect()
                            } label: {
                                Label("이 폰 연결", systemImage: "wifi")
                            }
                            .buttonStyle(.signboard)
                        }
                        secondaryButtons
                    }
                }
                .padding(16)
            }
            .background(Color.paper.ignoresSafeArea())
            // 주요 단추는 엄지가 닿는 맨 아래에 붙여 둔다
            .safeAreaInset(edge: .bottom, spacing: 0) { connectBar }
            .navigationTitle("와이파이 상세")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isPane {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("닫기", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.large])
        // 손님에게 QR을 내밀 때 화면이 어두우면 잘 안 읽힌다. 펼친 듀오 화면에 늘 서 있는 판에서는 켜지 않는다.
        .brightensForQR(!isPane)
        // 인쇄는 안내판 편집 화면에서 수행 (테마·문구를 고른 뒤 AirPrint)
        .sheet(isPresented: $showPoster) {
            PosterListSheet(store: posterStore, ssid: network.ssid, password: network.password)
        }
        .task {
            let ssid = network.ssid
            let password = network.password
            // 무거운 QR 렌더링은 백그라운드에서 — 시트 애니메이션이 끊기지 않게
            qrImage = await Task.detached(priority: .userInitiated) {
                QRCodeGenerator.wifiQRImage(ssid: ssid, password: password)
            }.value
            isGenerating = false
        }
    }

    // MARK: - Parts

    @ViewBuilder
    private var qrArea: some View {
        if isGenerating {
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text("QR 만드는 중…")
                    .font(.subheadline)
                    .foregroundStyle(Color.subInk)
            }
            .frame(maxWidth: .infinity, minHeight: 300)
        } else if let qrImage {
            VStack(spacing: 10) {
                Image(uiImage: qrImage)
                    .interpolation(.none)   // QR은 픽셀이 뭉개지면 안 됨
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260)
                    .padding(14)
                    // QR 은 어두운 화면에서도 흰 종이 위 검은 잉크 그대로 (읽히는 것이 먼저다)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel(String(localized: "\(network.ssid) 연결용 QR 코드"))

                Text("카메라로 비추면 바로 연결돼요")
                    .font(.footnote)
                    .foregroundStyle(Color.subInk)
            }
        } else {
            ContentUnavailableView("QR 생성 실패",
                                   systemImage: "qrcode",
                                   description: Text("네트워크 정보를 확인해 주세요."))
        }
    }

    @ViewBuilder
    private var passwordRow: some View {
        if !network.password.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.subInk)
                    .accessibilityHidden(true)
                Text(revealPassword ? network.password.bidiIsolated : String(repeating: "•", count: min(network.password.count, 12)))
                    .font(.body.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    // 가려 둔 점을 하나씩 읽지 않게 한다
                    .accessibilityLabel(revealPassword ? network.password : String(localized: "비밀번호"))
                Spacer(minLength: 4)

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.subInk)
                .accessibilityLabel(revealPassword ? String(localized: "비밀번호 숨기기") : String(localized: "비밀번호 보기"))

                Button {
                    UIPasteboard.general.string = network.password
                    withAnimation { copied = true }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? Color.signText : Color.subInk)
                .accessibilityLabel(copied ? String(localized: "비밀번호 복사됨") : String(localized: "비밀번호 복사"))
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .frame(minHeight: 52)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// 핫스팟 표시 + 그때만 필요한 안내.
    ///
    /// QR이 멀쩡해도 핫스팟이 꺼져 있으면 상대 폰에는 그냥 '네트워크를 찾을 수 없음'이 뜬다.
    /// 원인이 QR이 아니라는 걸 알려 줄 곳이 QR 바로 옆 말고는 없다.
    private var hotspotRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $isHotspot) {
                Label("내 핫스팟", systemImage: "personalhotspot")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(Color.signText)
            .onChange(of: isHotspot) { _, value in onSetHotspot(value) }

            if isHotspot {
                Text("보여주기 전에 설정 > 개인용 핫스팟에서 ‘다른 사람의 연결 허용’을 켜 주세요. 꺼져 있으면 QR을 찍어도 네트워크를 찾지 못해요.")
                    .font(.caption)
                    .foregroundStyle(Color.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// 덜 쓰는 두 길 — 안내판과 QR 그림 보내기
    private var secondaryButtons: some View {
        VStack(spacing: 8) {
            Button {
                showPoster = true
            } label: {
                Label("손님용 안내판 인쇄·공유", systemImage: "printer.fill")
            }

            if let qrImage {
                ShareLink(
                    item: Image(uiImage: qrImage),
                    preview: SharePreview("\(network.ssid) 와이파이 QR", image: Image(uiImage: qrImage))
                ) {
                    Label("QR 이미지 공유", systemImage: "square.and.arrow.up")
                }
            }
        }
        .buttonStyle(.chip)
    }

    /// 이 폰을 붙이는 단추. 이미 붙어 있거나(할 일이 없다) 내 핫스팟이면(붙을 수 없다) 두지 않는다 —
    /// 누르면 반드시 헛도는 단추는 아예 그리지 않는다.
    @ViewBuilder
    private var connectBar: some View {
        if newDesign && !isHotspot && !isConnected {
            Button {
                dismiss()
                onConnect()
            } label: {
                Label("이 폰 연결", systemImage: "wifi")
            }
            .buttonStyle(.signboard)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.paper)
        }
    }
}
