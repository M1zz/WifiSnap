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
    /// 빈 비밀번호가 '없는 곳'인지 '모르는 곳'인지 사용자가 정했을 때
    var onSetPasswordUnknown: (Bool) -> Void
    /// '지금 여기를 위치로 남기기'. 위치를 알 수 없어 남기지 못했으면 false.
    var onPinHere: () -> Bool
    /// 지도에서 빼기 (위치 지우기)
    var onClearPin: () -> Void
    /// 비밀번호를 알게 돼 넣으려 할 때 — 이름을 채운 입력 카드를 연다
    var onEnterPassword: () -> Void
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
    @State private var passwordUnknown: Bool
    @State private var hasLocation: Bool
    @State private var pinFailed = false

    /// 비밀번호를 모르는 채 자리만 표시해 둔 곳인가. 그러면 QR · 안내판 · 연결은 내줄 수 없다.
    private var isUnknown: Bool { network.password.isEmpty && passwordUnknown }

    init(network: SavedNetwork,
         posterStore: PosterDesignStore,
         isPane: Bool = false,
         isConnected: Bool = false,
         onSetHotspot: @escaping (Bool) -> Void,
         onSetPasswordUnknown: @escaping (Bool) -> Void,
         onPinHere: @escaping () -> Bool,
         onClearPin: @escaping () -> Void,
         onEnterPassword: @escaping () -> Void,
         onConnect: @escaping () -> Void) {
        self.network = network
        self.isPane = isPane
        self.isConnected = isConnected
        self.posterStore = posterStore
        self.onSetHotspot = onSetHotspot
        self.onSetPasswordUnknown = onSetPasswordUnknown
        self.onPinHere = onPinHere
        self.onClearPin = onClearPin
        self.onEnterPassword = onEnterPassword
        self.onConnect = onConnect
        _isHotspot = State(initialValue: network.isHotspot == true)
        _passwordUnknown = State(initialValue: network.passwordUnknown == true)
        _hasLocation = State(initialValue: network.coordinate != nil)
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
                                    .font(.body.weight(.bold))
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
                            .animation(.easeOut(duration: 0.45), value: isGenerating)
                        passwordRow
                        hotspotRow
                        locationRow
                        secondaryButtons
                    } else {
                        // 지금 짜임 (새 디자인을 켜지 않았을 때): QR 이 먼저, 단추는 모두 아래에 쌓는다.
                        // 새 디자인을 모두에게 내는 배포에서 이 갈래를 지운다.
                        qrArea
                            .animation(.easeOut(duration: 0.45), value: isGenerating)
                        // 이름은 어떤 길이여도 온전히 — 줄바꿈은 허용, 말줄임은 금지
                        Text(network.ssid.bidiIsolated)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                        passwordRow
                        hotspotRow
                        locationRow
                        // 내 핫스팟에는 이 폰이 붙을 수 없다 — 누르면 반드시 실패하는 버튼은 아예 두지 않는다
                        if !isHotspot { primaryButton }
                        secondaryButtons
                    }
                }
                .padding(16)
            }
            // 피사계 심도: 안내판 목록이 뜬 동안 상세가 뒤로 물러난다
            .leeoDepth(showPoster)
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
        if isUnknown {
            // 비밀번호를 모르는 곳의 QR은 찍어도 연결되지 않는다 — 그리지 않고 이유를 말한다
            ContentUnavailableView("비밀번호를 몰라 QR을 만들 수 없어요",
                                   systemImage: "questionmark.circle",
                                   description: Text("비밀번호를 알게 되면 넣어 주세요. 그때부터 QR로 나눌 수 있어요."))
                .frame(minHeight: 220)
        } else if isGenerating {
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text("QR 만드는 중…")
                    .font(.body)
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
                    .font(.body)
                    .foregroundStyle(Color.subInk)
            }
            .transition(.leeoBlur)
        } else {
            ContentUnavailableView("QR 생성 실패",
                                   systemImage: "qrcode",
                                   description: Text("네트워크 정보를 확인해 주세요."))
        }
    }

    @ViewBuilder
    private var passwordRow: some View {
        if network.password.isEmpty {
            // 빈 비밀번호의 두 뜻을 가른다. 지도 핀 색도 이 선택을 따른다.
            Picker("비밀번호", selection: $passwordUnknown) {
                Text("비밀번호 없음").tag(false)
                Text("비밀번호 모름").tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: passwordUnknown) { _, value in onSetPasswordUnknown(value) }
        } else {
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
                    .font(.body.weight(.semibold))
            }
            .tint(Color.signText)
            .onChange(of: isHotspot) { _, value in onSetHotspot(value) }

            if isHotspot {
                Text("보여주기 전에 설정 > 개인용 핫스팟에서 ‘다른 사람의 연결 허용’을 켜 주세요. 꺼져 있으면 QR을 찍어도 네트워크를 찾지 못해요.")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// 이 와이파이의 자리. 연결하지 않아도(비밀번호를 몰라도) 지금 서 있는 곳을 지도에 올릴 수 있다.
    /// 핫스팟은 나를 따라 움직이니 자리가 없다.
    @ViewBuilder
    private var locationRow: some View {
        if !isHotspot {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Label(hasLocation ? String(localized: "지도에 표시됨") : String(localized: "지도에 없음"),
                          systemImage: hasLocation ? "mappin.circle.fill" : "mappin.slash")
                        .font(.body.weight(.semibold))
                    Spacer(minLength: 8)
                    Button(hasLocation ? String(localized: "여기로 바꾸기") : String(localized: "지금 여기로 남기기")) {
                        let pinned = onPinHere()
                        withAnimation {
                            if pinned { hasLocation = true }
                            pinFailed = !pinned
                        }
                    }
                    .buttonStyle(.chipCompact)
                    .fixedSize()
                    if hasLocation {
                        Button {
                            onClearPin()
                            withAnimation {
                                hasLocation = false
                                pinFailed = false
                            }
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.subInk)
                        .accessibilityLabel(String(localized: "위치 지우기"))
                    }
                }
                if pinFailed {
                    Text("지금 위치를 알 수 없어요. 설정에서 위치 접근을 허용했는지 확인해 주세요.")
                        .font(.body)
                        .foregroundStyle(Color.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// 맨 앞에 서는 단추 — 보통은 이 폰 연결, 비밀번호를 모르는 곳이면 비밀번호 넣기.
    private var primaryButton: some View {
        Button {
            dismiss()
            if isUnknown { onEnterPassword() } else { onConnect() }
        } label: {
            if isUnknown {
                Label("비밀번호 넣기", systemImage: "key.fill")
            } else {
                Label("이 폰 연결", systemImage: "wifi")
            }
        }
        .buttonStyle(.signboard)
    }

    /// 덜 쓰는 두 길 — 안내판과 QR 그림 보내기. 비밀번호를 모르는 곳에는 내줄 것이 없다.
    @ViewBuilder
    private var secondaryButtons: some View {
        if !isUnknown { secondaryButtonStack }
    }

    private var secondaryButtonStack: some View {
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

            // 친구에게 링크로 — 앱 없이 열려 한 번 눌러 붙는다 (→ ClipInvite.swift). QR 처럼 비밀번호가 담긴다.
            if let invite = ClipInvite(ssid: network.ssid, password: network.password) {
                ShareLink(item: invite.url, message: Text("누르면 앱 없이 바로 이 와이파이에 붙어요.")) {
                    Label("친구에게 링크로 보내기", systemImage: "link")
                }
            }
        }
        .buttonStyle(.chip)
    }

    /// 이 폰을 붙이는 단추. 이미 붙어 있거나(할 일이 없다) 내 핫스팟이면(붙을 수 없다) 두지 않는다 —
    /// 누르면 반드시 헛도는 단추는 아예 그리지 않는다.
    @ViewBuilder
    private var connectBar: some View {
        if newDesign && !isHotspot && (!isConnected || isUnknown) {
            primaryButton
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.paper)
        }
    }
}
