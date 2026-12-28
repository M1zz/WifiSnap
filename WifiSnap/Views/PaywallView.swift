//
//  PaywallView.swift
//  WifiSnap
//
//  마이파이의 세 칸(무료 · Plus · Pro)을 파는 한 장.
//
//  **무료인 것을 먼저 말한다.** 비교표 맨 위가 '찍어서 연결'과 'QR 공유'다 — 이 화면을 닫고 나서도
//  사는 사람도 안 사는 사람도 앱을 계속 쓴다. 그다음 Plus · Pro 칸, 칸마다 연 구독(기본) · 평생,
//  펼치면 월 · 주. 첫 해 할인(App Store 첫 구독 할인)은 처음 구독하는 사람에게만 보인다.
//
//  무엇이 어느 칸인지는 `ProFeature.tier` 한 곳에 있다 (→ Store/Plan.swift).
//

import SwiftUI
import StoreKit
import LeeoKit

struct PaywallView: View {
    /// 어디서 들어왔는가. 그 기능의 줄과 그 기능이 든 칸을 짚는다.
    var highlight: ProFeature?
    /// 잠긴 기능을 눌러 온 것이 아닐 때의 자리 이름(예: 안내판을 내보낸 직후의 권유). 통계에만 쓴다.
    var source: String?

    @ObservedObject private var purchases = PurchaseManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// 결제 시트를 **이 페이월이 떠 있는 창**에 띄운다 (→ PurchaseManager.purchase).
    @Environment(\.purchase) private var purchaseAction

    /// 칸마다 고른 길. 처음엔 연 구독.
    @State private var plusTerm: ProProduct.Term = .yearly
    @State private var proTerm: ProProduct.Term = .yearly
    /// 월 · 주 구독을 펼쳤는가.
    @State private var showsShortTerms = false
    /// 첫 구독 할인을 받을 수 있는 연 구독 상품.
    @State private var introEligible: Set<String> = []
    @State private var loadingProducts = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let reason { reasonLine(reason) }
                    PlanComparisonTable(highlight: highlight)
                    plansStatus
                    tierCard(.plus)
                    tierCard(.pro)
                    // 요금제를 못 불러온 것은 `plansStatus` 가 직접 말한다. 여기는 사다가 막힌 이유만.
                    if let message = purchases.failureMessage, !purchases.products.isEmpty {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.body)
                            .foregroundStyle(Color.warn)
                    }
                    legal
                }
                .padding(20)
            }
            .background(Color.paper)
            .navigationTitle("요금제")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("복원") {
                        Task {
                            await purchases.restore()
                            if purchases.tier >= (highlight?.tier ?? .plus) { dismiss() }
                        }
                    }
                    .disabled(purchases.isWorking)
                }
            }
            // ⚠️ `.onAppear` 가 아니라 `.task` 다. NavigationStack 안의 onAppear 는 여러 번 불려 조회수를 부풀린다.
            .task {
                LeeoAnalyticsCenter.track(.paywallShown(reason: source ?? highlight?.rawValue ?? "settings"))
                await loadPlans()
            }
            .task(id: purchases.products.count) { await checkIntroEligibility() }
        }
    }

    // MARK: 머리

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("마이파이 Plus · Pro")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("손님 안내판부터 잠금 화면 QR까지. 연 구독이나 평생 중에 고르세요.")
                .font(.body)
                .foregroundStyle(Color.subInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 한도에 부딪혀 들어왔을 때 무엇에 막혔는지 먼저 말한다.
    private var reason: String? {
        switch highlight {
        case .unlimitedNetworks:
            String(localized: "연결은 그대로 돼요. 무료로는 와이파이를 \(FreeLimit.savedNetworks)개까지 저장해요.", locale: .app)
        case .unlimitedSigns:
            String(localized: "무료로는 안내판을 한 장까지 만들어요.")   // FreeLimit.signs
        default:
            nil
        }
    }

    private func reasonLine(_ text: String) -> some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.body)
            .foregroundStyle(Color.signText)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 유료 칸

    private func tierCard(_ tier: ProTier) -> some View {
        let highlighted = highlight?.tier == tier && purchases.tier < tier
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(tier.title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                if purchases.isKnown && purchases.tier == tier {
                    Text("지금 쓰는 칸")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.signText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.chip, in: Capsule())
                }
                Spacer(minLength: 0)
            }
            Text(tier == .plus ? String(localized: "매장마다 자리마다, 우리 가게답게")
                               : String(localized: "찾기 전에 먼저 나타나게"))
                .font(.body)
                .foregroundStyle(Color.subInk)
            // 이미 이 칸 이상이면 살 것이 없다. 구독을 평생으로 바꾸는 길은 설정에 있다.
            if purchases.tier < tier && !purchases.products.isEmpty {
                terms(for: tier)
                buyButton(tier)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape.fill(Color.card)
            shape.strokeBorder(highlighted ? Color.signText : .clear, lineWidth: 2)
        }
    }

    private func term(for tier: ProTier) -> Binding<ProProduct.Term> {
        tier == .plus ? $plusTerm : $proTerm
    }

    private func productID(_ tier: ProTier, _ term: ProProduct.Term) -> String {
        ProProduct.id(tier, term, ownsPlusLifetime: purchases.ownsPlusLifetime)
    }

    @ViewBuilder
    private func terms(for tier: ProTier) -> some View {
        let shortTerms: [ProProduct.Term] = [.monthly, .weekly]
        VStack(spacing: 8) {
            termRow(tier, .yearly)
            termRow(tier, .lifetime)
            if showsShortTerms {
                ForEach(shortTerms, id: \.self) { termRow(tier, $0) }
            } else if shortTerms.contains(where: { purchases.product(productID(tier, $0)) != nil }) {
                Button {
                    withAnimation(.snappy) { showsShortTerms = true }
                } label: {
                    Label("주 · 월 구독도 보기", systemImage: "chevron.down")
                        .font(.body)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Color.subInk)
            }
        }
    }

    /// 길 하나. 불러온 상품만 그린다 — 스토어에 아직 없는 상품의 단추는 세우지 않는다.
    @ViewBuilder
    private func termRow(_ tier: ProTier, _ value: ProProduct.Term) -> some View {
        if let product = purchases.product(productID(tier, value)) {
            let selected = term(for: tier).wrappedValue == value
            Button {
                term(for: tier).wrappedValue = value
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? Color.signText : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(value))
                            .font(.body.weight(.semibold))
                        if let note = note(tier, value, product) {
                            Text(note)
                                .font(.body)
                                .foregroundStyle(Color.signText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(price(value, product))
                        .font(.body)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
                .padding(12)
                .frame(minHeight: 44)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.chip)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Color.signText : .clear, lineWidth: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
    }

    private func title(_ term: ProProduct.Term) -> String {
        switch term {
        case .yearly:   LeeoLadderText.yearly
        case .lifetime: LeeoLadderText.lifetime
        case .monthly:  String(localized: "월 구독")
        case .weekly:   String(localized: "주 구독")
        }
    }

    private func price(_ term: ProProduct.Term, _ product: Product) -> String {
        switch term {
        case .yearly:   String(format: LeeoLadderText.perYearFormat, product.displayPrice)
        case .lifetime: product.displayPrice
        case .monthly:  String(localized: "\(product.displayPrice) / 월")
        case .weekly:   String(localized: "\(product.displayPrice) / 주")
        }
    }

    /// 연 구독엔 첫 해 값(처음 구독하는 사람만), 평생엔 "연 구독 N년치".
    private func note(_ tier: ProTier, _ term: ProProduct.Term, _ product: Product) -> String? {
        switch term {
        case .yearly:
            guard introEligible.contains(product.id), let offer = product.subscription?.introductoryOffer,
                  offer.paymentMode == .payUpFront || offer.paymentMode == .payAsYouGo else { return nil }
            return String(format: LeeoLadderText.introFormat, offer.displayPrice)
        case .lifetime:
            // 올리기 상품은 이미 Plus 평생을 낸 사람의 차액이라 몇 년치로 말하지 않는다.
            guard product.id != ProProduct.upgrade,
                  let yearly = purchases.product(productID(tier, .yearly))?.price, yearly > 0 else { return nil }
            let years = Int(NSDecimalNumber(decimal: product.price / yearly).doubleValue.rounded(.down))
            return years >= 2 ? String(format: LeeoLadderText.lifetimeWorthFormat, years) : nil
        case .monthly, .weekly:
            return nil
        }
    }

    private func buyButton(_ tier: ProTier) -> some View {
        let chosen = term(for: tier).wrappedValue
        let product = purchases.product(productID(tier, chosen))
        let title: String = switch chosen {
        case .lifetime where product?.id == ProProduct.upgrade: String(localized: "Pro 평생으로 올리기")
        case .lifetime: String(localized: "평생으로 사기")
        case .yearly, .monthly, .weekly: String(localized: "구독하기")
        }
        return Button {
            guard let product else { return }
            Task {
                await purchases.purchase(product, using: purchaseAction)
                if purchases.tier >= tier { dismiss() }
            }
        } label: {
            Group {
                if purchases.isWorking {
                    ProgressView().tint(Color.signInk)
                } else {
                    Text(title)
                }
            }
        }
        .buttonStyle(.signboard)
        .disabled(purchases.isWorking || product == nil)
    }

    // MARK: 요금제를 못 불러왔을 때

    @ViewBuilder
    private var plansStatus: some View {
        if purchases.products.isEmpty && loadingProducts {
            HStack(spacing: 10) {
                ProgressView()
                Text("값을 불러오는 중…")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                Spacer()
            }
        } else if purchases.products.isEmpty {
            // 한 번 실패하면 영영 죽은 단추로 남지 않게, 그 자리에서 다시 청한다.
            VStack(alignment: .leading, spacing: 10) {
                Text("요금제를 불러오지 못했어요. 인터넷 연결을 확인하고 다시 불러와 주세요.")
                    .font(.body)
                    .foregroundStyle(Color.subInk)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await loadPlans() }
                } label: {
                    Label("다시 불러오기", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.chipCompact)
            }
        }
    }

    /// 첫 조회가 비어 오면 한 번 더 청한다. 샌드박스(심사 환경)는 첫 조회가 빈손으로 돌아오는 일이 잦다.
    private func loadPlans() async {
        loadingProducts = true
        await purchases.loadProducts()
        if purchases.products.isEmpty {
            try? await Task.sleep(for: .seconds(1.5))
            await purchases.loadProducts()
        }
        loadingProducts = false
    }

    private func checkIntroEligibility() async {
        var eligible: Set<String> = []
        for id in [ProProduct.plusYearly, ProProduct.proYearly] {
            if let subscription = purchases.product(id)?.subscription, await subscription.isEligibleForIntroOffer {
                eligible.insert(id)
            }
        }
        introEligible = eligible
    }

    // MARK: 약관 (구독을 파는 앱의 심사 필수 항목)

    private var legal: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("구독은 기간이 끝나기 24시간 전까지 해지하지 않으면 같은 요금으로 자동 갱신되며, Apple 계정으로 결제됩니다. 해지와 관리는 App Store 계정 설정에서 합니다. 평생은 구독이 아니라 한 번 결제입니다.")
                .font(.footnote)
                .foregroundStyle(Color.subInk)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                if let terms = WifiSnapSpec.monetization.subscriptionTermsURL {
                    Button("이용약관") { openURL(terms) }
                }
                Button("개인정보 처리방침") { openURL(WifiSnapSpec.legal.privacyURL) }
            }
            .font(.footnote)
        }
    }
}

// MARK: - 비교표

/// 무료 · Plus · Pro 가 무엇을 여는지 한 장에. 무료로 되는 줄부터 위에 둔다.
struct PlanComparisonTable: View {
    var highlight: ProFeature?

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 52

    private enum Cell {
        case yes, no, unlimited
        case count(Int)
    }

    private struct Row: Identifiable {
        let title: String
        var feature: ProFeature?
        let free: Cell, plus: Cell, pro: Cell
        var id: String { title }
    }

    private var rows: [Row] {
        let themes = PosterTheme.all.count
        return [
            Row(title: String(localized: "찍어서 연결"), free: .yes, plus: .yes, pro: .yes),
            Row(title: String(localized: "QR 공유 · 핫스팟"), free: .yes, plus: .yes, pro: .yes),
            Row(title: ProFeature.unlimitedNetworks.title, feature: .unlimitedNetworks,
                free: .count(FreeLimit.savedNetworks), plus: .unlimited, pro: .unlimited),
            Row(title: ProFeature.unlimitedSigns.title, feature: .unlimitedSigns,
                free: .count(FreeLimit.signs), plus: .unlimited, pro: .unlimited),
            Row(title: ProFeature.allThemes.title, feature: .allThemes,
                free: .count(FreeLimit.themeIDs.count), plus: .count(themes), pro: .count(themes)),
            Row(title: ProFeature.signText.title, feature: .signText, free: .no, plus: .yes, pro: .yes),
            Row(title: ProFeature.a4Poster.title, feature: .a4Poster, free: .no, plus: .yes, pro: .yes),
            Row(title: String(localized: "이미지 저장 · 인쇄"), free: .yes, plus: .yes, pro: .yes),
            Row(title: ProFeature.widget.title, feature: .widget, free: .no, plus: .no, pro: .yes),
            Row(title: ProFeature.map.title, feature: .map, free: .no, plus: .no, pro: .yes),
            Row(title: ProFeature.shortcuts.title, feature: .shortcuts, free: .no, plus: .no, pro: .yes),
            Row(title: ProFeature.captureImport.title, feature: .captureImport, free: .no, plus: .no, pro: .yes),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                columnHeader(ProTier.free.title)
                columnHeader("Plus")
                columnHeader("Pro")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityHidden(true)

            ForEach(rows) { row in
                rowView(row)
                if row.id != rows.last?.id { Divider().padding(.leading, 12) }
            }
        }
        .padding(.vertical, 4)
        .background(Color.card,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func columnHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.subInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: columnWidth)
    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {
        let highlighted = row.feature != nil && row.feature == highlight
        let values = HStack(spacing: 0) {
            cell(row.free)
            cell(row.plus)
            cell(row.pro)
        }
        Group {
            // 아주 큰 글자에서는 이름을 위에, 값을 아래에 둔다. 나란히 두면 이름이 몇 줄로 꺾인다.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.title).font(.body)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        values
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Text(row.title)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    values
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(highlighted ? Color.chip : .clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
        .accessibilityValue(Text(verbatim: "\(ProTier.free.title): \(spoken(row.free)), Plus: \(spoken(row.plus)), Pro: \(spoken(row.pro))"))
    }

    @ViewBuilder
    private func cell(_ value: Cell) -> some View {
        Group {
            switch value {
            case .yes:
                Image(systemName: "checkmark").foregroundStyle(Color.signText)
            case .no:
                Text(verbatim: "–").foregroundStyle(.tertiary)
            case .unlimited:
                Image(systemName: "infinity").foregroundStyle(Color.signText)
            case .count(let n):
                Text(n, format: .number).monospacedDigit()
            }
        }
        .font(.body.weight(.semibold))
        .frame(width: columnWidth)
    }

    private func spoken(_ value: Cell) -> String {
        switch value {
        case .yes:          String(localized: "포함")
        case .no:           String(localized: "없음")
        case .unlimited:    String(localized: "무제한")
        case .count(let n): n.formatted(.number.locale(.app))
        }
    }
}

// MARK: - 잠긴 자리

/// 잠긴 단추 옆의 작은 자물쇠. 눌러 보기 전에 잠긴 걸 알 수 있어야 한다.
struct ProLockBadge: View {
    let feature: ProFeature

    var body: some View {
        Image(systemName: "lock.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.subInk)
            .accessibilityLabel(Self.spoken(feature))
    }

    /// "잠김, Plus에서 열려요" — 잠긴 단추의 VoiceOver 안내.
    static func spoken(_ feature: ProFeature) -> String {
        String(localized: "잠김, \(feature.tier == .pro ? "Pro" : "Plus")에서 열려요")
    }
}

// MARK: - 회원 카드 화면에 넘길 지금 요금제 (→ LeeoPlanLink)

extension ProFeature {
    /// 페이월 비교표와 회원 카드 화면이 함께 읽는 이름.
    var title: String {
        switch self {
        case .unlimitedNetworks: String(localized: "저장한 와이파이")
        case .unlimitedSigns: String(localized: "손님 안내판")
        case .allThemes: String(localized: "안내판 테마")
        case .signText: String(localized: "직접 쓰는 문구 · 라벨")
        case .a4Poster: String(localized: "A4 포스터")
        case .widget: String(localized: "QR 위젯")
        case .map: String(localized: "연결했던 곳 지도")
        case .shortcuts: String(localized: "단축어 · Siri")
        case .captureImport: String(localized: "캡처로 목록 가져오기")
        }
    }

    var systemImage: String {
        switch self {
        case .unlimitedNetworks: "wifi"
        case .unlimitedSigns: "doc.on.doc"
        case .allThemes: "paintpalette"
        case .signText: "textformat"
        case .a4Poster: "printer"
        case .widget: "qrcode"
        case .map: "map"
        case .shortcuts: "mic.fill"
        case .captureImport: "text.viewfinder"
        }
    }
}

extension ProTier {
    /// 무료면 nil. 새로 열린 것부터, 아래 칸에서 열린 것까지 적는다.
    var plan: LeeoPlan? {
        guard self > .free else { return nil }
        return LeeoPlan(id: self == .pro ? "pro" : "plus", name: self == .pro ? "Pro" : "Plus",
                        features: ProFeature.allCases.filter { $0.tier <= self }
                            .sorted { $0.tier > $1.tier }
                            .map { .init(icon: $0.systemImage, title: $0.title) })
    }
}
