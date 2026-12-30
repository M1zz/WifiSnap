import SwiftUI
import LeeoKit

/// 만들어 둔 안내판 목록. 매장·자리마다 다른 안내판을 여러 장 두고 골라 쓴다.
///
/// 안내판이 문서 단위라야 공들여 맞춘 문구를 잃을 걱정 없이 새 디자인을 시험할 수 있고,
/// "비밀번호 바꿨으니 다시 뽑자"로 다시 열 이유도 생긴다.
struct PosterListSheet: View {
    @ObservedObject var store: PosterDesignStore
    let ssid: String
    let password: String

    @Environment(\.dismiss) private var dismiss
    @State private var editing: PosterDesign?
    @ObservedObject private var purchases = PurchaseManager.shared
    /// 두 번째 안내판부터는 Plus — 만들거나 복제하려 하면 페이월을 낸다.
    @State private var paywall: ProFeature?

    /// 안내판을 한 장 더 둘 수 있는가. 이미 만든 안내판은 몇 장이든 열고 고치고 지울 수 있다.
    private var canAddSign: Bool {
        purchases.allows(.unlimitedSigns) || store.designs.count < FreeLimit.signs
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.designs) { design in
                        Button { editing = design } label: { row(design) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.delete(id: design.id)
                                } label: {
                                    Label("삭제", systemImage: "trash")
                                }
                                Button {
                                    if canAddSign { editing = store.duplicate(design) } else { paywall = .unlimitedSigns }
                                } label: {
                                    Label("복제", systemImage: "doc.on.doc")
                                }
                                .tint(Color.swipeShare)
                            }
                    }
                } footer: {
                    Text("왼쪽으로 밀면 복제·삭제할 수 있어요.")
                }
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            // 피사계 심도: 안내판 편집 · 요금제가 뜬 동안 목록이 뒤로 물러난다
            .leeoDepth(editing != nil || paywall != nil)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("내 안내판")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if canAddSign { editing = store.addNew() } else { paywall = .unlimitedSigns }
                    } label: {
                        Label("새 안내판", systemImage: "plus")
                    }
                }
            }
            #if DEBUG
            // 스크린샷 장면에서는 안내판 편집 화면까지 바로 연다
            .onAppear {
                if ScreenshotMode.scene?.hasPrefix("poster") == true, editing == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { editing = store.designs.first }
                }
            }
            #endif
            .sheet(item: $editing) { design in
                WifiPosterSheet(ssid: ssid, password: password, store: store, design: design)
            }
            .sheet(item: $paywall) { PaywallView(highlight: $0) }
        }
    }

    private func row(_ design: PosterDesign) -> some View {
        HStack(spacing: 12) {
            // 테마 색으로 어떤 디자인인지 한눈에
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(design.theme.gradient)
                .frame(width: 40, height: 52)
                .overlay {
                    Image(systemName: "wifi")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(design.theme.foreground)
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(design.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if !design.summary.isEmpty {
                    Text(design.summary)
                        .font(.body)
                        .foregroundStyle(Color.subInk)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(design.layout.label)
                    if !design.visibleExtraLines.isEmpty {
                        Text("직접 쓴 줄 \(design.visibleExtraLines.count)개")
                    }
                }
                .font(.body)
                .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
