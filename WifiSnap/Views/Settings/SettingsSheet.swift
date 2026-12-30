import SwiftUI
import LeeoKit

/// 설정 — 내 버전(요금제) · 도움말 · 의견 보내기 · 리뷰 · 문의 · 정책 링크.
/// 피드백·리뷰·정책 행은 LeeoKit(LeeoSupportSection)이 계약(WifiSnapSpec)을 보고 채운다.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showOnboarding = false
    @ObservedObject private var purchases = PurchaseManager.shared
    @State private var showPaywall = false
    /// 구독 중인 사람이 평생으로 옮겨 가는 시트 (→ LeeoGraduation)
    @State private var showGraduation = false
    @State private var managingSubscription = false
    @State private var restoring = false
    /// 복원을 눌렀는데 찾지 못한 이유. 누르기 전에는 아무 말도 하지 않는다.
    @State private var restoreMessage: String?

    // MARK: 내 버전

    /// 무료인가 열려 있는가. ⚠️ 영수증을 아직 못 읽었으면 '무료'라고 단정하지 않는다.
    private var planTitle: String {
        if purchases.tier > .free { return purchases.tier.title }
        return purchases.isKnown ? ProTier.free.title : String(localized: "확인 중…")
    }

    private var planNote: String {
        switch purchases.tier {
        case .pro:
            purchases.isGrandfathered
                ? String(localized: "처음부터 함께해 주셔서 고마워요. Pro를 평생 그대로 쓰세요.")
                : String(localized: "모든 기능이 열려 있어요.")
        case .plus:
            String(localized: "위젯 · 지도 · 단축어 · 캡처로 가져오기는 Pro에서 열려요.")
        case .free:
            String(localized: "찍어서 연결하고 QR로 나누는 일은 계속 무료예요.")
        }
    }

    /// 요금제를 팔기 시작한 뒤에만(상품을 한 번이라도 불러온 기기) 요금제 줄이 선다. 산 것이 있으면 언제나.
    private var showsPlan: Bool {
        purchases.sellsPaid || purchases.tier > .free
    }

    /// 설정 맨 위 '요금제와 응원'. 내 버전 · 요금제 줄 → 내 회원 카드 → 개발자 응원하기 → 선물하기 → 구매 복원.
    private var planSection: some View {
        Section {
            if showsPlan { planRows }
            // 개발자 응원하기(팁): 판매 중인 팁이 없으면 그리지 않는다
            LeeoTipJarLink<WifiSnapSpec>(tipJar: WifiSnapSpec.tipJar)
            if let first = purchases.store.gifts.first, let last = purchases.store.gifts.last {
                GiftLink(first: first, last: last, gifts: purchases.store.gifts)
            }
            if showsPlan { restoreRows }
        } header: {
            Text(LeeoTipText.planSection)
        }
        .listRowBackground(Color.card)
    }

    @ViewBuilder
    private var planRows: some View {
        // 산 사람은 눌러서 내 회원 카드로 들어간다
        LeeoPlanLink<WifiSnapSpec>(purchases.tier.plan) {
            VStack(alignment: .leading, spacing: 4) {
                Text(planTitle)
                    .font(.headline)
                    .foregroundStyle(Color.ink)
                Text(planNote)
                    .font(.body)
                    .foregroundStyle(Color.subInk)
            }
            .padding(.vertical, 2)
        } plans: {
            PaywallView()
        }
        .accessibilityElement(children: .combine)

        if purchases.tier < .pro {
            Button {
                showPaywall = true
            } label: {
                Label("요금제 보기", systemImage: "sparkles")
            }
        }
        // 구독 중이면 구독 관리 바로 아래에 평생으로 옮겨 가는 길을 늘 둔다.
        if purchases.subscription != nil {
            Button {
                managingSubscription = true
            } label: {
                Label("구독 관리", systemImage: "creditcard")
            }
            Button {
                showGraduation = true
            } label: {
                Label(LeeoLadderText.switchToLifetimeEntry, systemImage: "infinity")
            }
        }
    }

    @ViewBuilder
    private var restoreRows: some View {
        Button {
            Task {
                restoring = true
                restoreMessage = nil
                await purchases.restore()
                restoreMessage = purchases.tier == .free ? purchases.failureMessage : nil
                restoring = false
            }
        } label: {
            HStack {
                Label("구매 복원", systemImage: "arrow.clockwise")
                if restoring {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(restoring)
        if let message = restoreMessage {
            Text(message)
                .font(.body)
                .foregroundStyle(Color.subInk)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                planSection

                Section {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("처음 안내 다시 보기", systemImage: "sparkles")
                    }
                } header: {
                    Text("도움말")
                }
                .listRowBackground(Color.card)

                Section {
                    LeeoSupportSection<WifiSnapSpec>()
                    // 앞으로 만들 기능 — 원본은 WifiSnapRoadmap.swift
                    NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                    // 친구에게 소개하기 — App Store ID 가 없으면 그리지 않는다
                    LeeoShareAppLink<WifiSnapSpec>()
                } header: {
                    Text("의견 · 리뷰")
                }
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            // 피사계 심도: 요금제 · 졸업가가 뜬 동안 설정이 뒤로 물러난다
            .leeoDepth(showPaywall || showGraduation)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료", systemImage: "checkmark") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                WifiSnapOnboardingView { _ in showOnboarding = false }
                    .foldConfined()
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(isPresented: $showGraduation) {
                LeeoGraduationOfferView(graduate: purchases.product(ProProduct.graduate)) {
                    await purchases.refresh()
                }
                .presentationDragIndicator(.visible)
            }
            .manageSubscriptionsSheet(isPresented: $managingSubscription)
        }
    }
}

// MARK: - 선물하기

/// 설정 ▸ 선물하기. 들어가면 칸 · 기간(Plus · Pro 1개월 · 1년)을 고르고 선물하는 한 화면이다(LeeoKit `LeeoGiftPickerView`).
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`). 이미 보냈거나 결제만 되고 코드를 못 받은 선물이 있으면 늘 선다.
/// ⚠️ 선물 엔진은 따로 지켜본다 — 상품은 앱이 뜬 뒤에 온다. 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
/// ⚠️ 선물 화면 문구는 LeeoKit 카탈로그(`LeeoGiftText`)에 있다. 설정 줄 "선물하기" 만 앱 카탈로그에 있다.
private struct GiftLink: View {
    @ObservedObject var first: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    @State private var showSupport = false

    private var senders: [LeeoGiftStore] {
        gifts.filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty {
            NavigationLink {
                LeeoGiftPickerView<WifiSnapSpec>(gifts: senders, showsRedeemLink: false,
                                                 onContactSupport: { showSupport = true })
                    .sheet(isPresented: $showSupport) {
                        NavigationStack {
                            LeeoFeedbackView<WifiSnapSpec>(initialType: .bug,
                                                           extraInfo: gifts.flatMap(\.supportLines),
                                                           initialCategory: .purchase)
                        }
                    }
            } label: {
                Label("선물하기", systemImage: "gift")
            }
        }
    }
}
