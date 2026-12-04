import SwiftUI
import TipKit

/// 사진에서 읽은 조각을 아이디·비밀번호 칸에 끌어다 놓는 퍼즐형 편집기.
///
/// OCR이 아이디와 비밀번호를 바꿔 읽는 일이 흔한데, 그때 지우고 다시 타이핑하는 대신
/// 맞는 조각을 칸으로 끌어다 놓으면 끝나게 한다. 칸끼리도 서로 끌어 옮길 수 있어
/// 둘이 뒤바뀐 경우를 두 번의 드래그로 고칠 수 있다.
struct CredentialPuzzleView: View {

    /// 조각 묶음 (사진에서 읽은 값 / 이 폰이 아는 이름 …)
    struct TokenGroup: Identifiable {
        let id: String
        let title: String
        let icon: String
        let tokens: [String]
    }

    let groups: [TokenGroup]
    @Binding var ssid: String
    @Binding var password: String

    private enum Slot { case ssid, password }

    @State private var targeted: Slot?
    /// 지금 직접 타이핑 중인 칸. 이 칸만 입력칸이 되고, 나머지는 글자로만 보인다.
    @State private var editing: Slot?
    @FocusState private var focused: Slot?
    private let puzzleTip = CredentialPuzzleTip()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TipView(puzzleTip)

            slot(.ssid)
            slot(.password)

            ForEach(groups) { group in
                tokenGroup(group)
            }
        }
        // 키보드를 내리면 다시 글자로 돌아가 드롭을 받을 수 있게 한다
        // (다른 칸을 탭해 옮겨 가는 중이면 그 칸은 그대로 둔다)
        .onChange(of: focused) { old, now in
            if now == nil, editing == old { editing = nil }
        }
    }

    // MARK: - 칸

    @ViewBuilder
    private func slot(_ slot: Slot) -> some View {
        let value = binding(for: slot)
        let isTargeted = targeted == slot

        HStack(spacing: 10) {
            Image(systemName: slot == .ssid ? "wifi" : "key.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(isTargeted ? Color.signText : Color.subInk)
                .frame(width: 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(slot == .ssid ? String(localized: "아이디") : String(localized: "비밀번호"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.subInk)
                // 직접 고칠 수도 있어야 하지만, 입력칸은 끌어 온 글을 놓은 자리에 끼워 넣어
                // 칸 전체를 바꾸는 드롭을 가로챈다. 그래서 탭해서 고칠 때만 입력칸으로 바꾼다.
                if editing == slot {
                    TextField("아래 조각을 탭하거나 직접 입력", text: value)
                        .font(.body.weight(.medium))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: slot)
                        .onAppear { focused = slot }
                        .onSubmit { editing = nil }
                } else {
                    Text(value.wrappedValue.isEmpty
                         ? String(localized: "아래 조각을 탭하거나 직접 입력")
                         : value.wrappedValue.bidiIsolated)
                        .font(.body.weight(.medium))
                        .foregroundStyle(value.wrappedValue.isEmpty ? Color.subInk : Color.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = slot }
                        .accessibilityAddTraits(.isButton)
                }
            }

            if !value.wrappedValue.isEmpty {
                Button {
                    value.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.subInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(slot == .ssid ? String(localized: "아이디 지우기") : String(localized: "비밀번호 지우기"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, value.wrappedValue.isEmpty ? 12 : 0)
        .frame(minHeight: 56)
        .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isTargeted ? Color.signText : .clear, lineWidth: 2)
        }
        .animation(.snappy(duration: 0.15), value: isTargeted)
        // 칸에 있는 값도 다른 칸으로 끌어 옮길 수 있게 (아이디↔비밀번호 뒤바뀜 교정)
        .ifLet(value.wrappedValue.isEmpty ? nil : value.wrappedValue) { view, text in
            view.draggable(text)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let dropped = items.first else { return false }
            drop(dropped, into: slot)
            return true
        } isTargeted: { hovering in
            targeted = hovering ? slot : (targeted == slot ? nil : targeted)
        }
    }

    private func binding(for slot: Slot) -> Binding<String> {
        slot == .ssid ? $ssid : $password
    }

    /// 조각을 칸에 넣는다. 다른 칸에 있던 값을 끌어 온 경우 두 값을 맞바꾼다.
    private func drop(_ value: String, into slot: Slot) {
        let previous = binding(for: slot).wrappedValue
        switch slot {
        case .ssid:
            if password == value { password = previous }
            ssid = value
        case .password:
            if ssid == value { ssid = previous }
            password = value
        }
        puzzleTip.invalidate(reason: .actionPerformed)
    }

    // MARK: - 조각 풀

    private func tokenGroup(_ group: TokenGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(group.title, systemImage: group.icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.subInk)
                .accessibilityAddTraits(.isHeader)

            FlowLayout(spacing: 6) {
                ForEach(group.tokens, id: \.self) { token in
                    tokenChip(token)
                }
            }
        }
    }

    /// 조각 하나. 탭이 기본 조작이고, 끌어다 놓기는 그대로 남는다.
    ///
    /// 원래는 끌어다 놓기만 있었는데, 스크롤되는 카드 안에서 작은 칩을 집어 옮기는 건
    /// 한 손으로는 사실상 안 되는 조작이었다. 그래서 탭 한 번으로 빈 칸이 채워지게 하고,
    /// 어디에 넣을지 정해야 할 때만 길게 눌러 고르게 한다.
    private func tokenChip(_ token: String) -> some View {
        let isUsed = token == ssid || token == password
        return Button {
            fill(token)
        } label: {
            // 넣은 조각은 색만이 아니라 체크 표시로도 구별한다 (색맹·흑백 화면)
            HStack(spacing: 4) {
                if isUsed { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(token.bidiIsolated).lineLimit(1)
            }
            // 넣은 조각은 먹색으로 뒤집는다. 노랑은 주요 단추에만 쓴다.
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(isUsed ? Color.ink : Color.chip, in: Capsule())
            .foregroundStyle(isUsed ? Color.paper : Color.ink)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                drop(token, into: .ssid)
            } label: {
                Label("아이디로 넣기", systemImage: "wifi")
            }
            Button {
                drop(token, into: .password)
            } label: {
                Label("비밀번호로 넣기", systemImage: "key.fill")
            }
        }
        .draggable(token)
        .accessibilityLabel(Text("\(token) 조각"))
        .accessibilityHint(Text("탭하면 빈 칸에 넣습니다. 길게 누르면 넣을 칸을 고릅니다."))
        .accessibilityAddTraits(isUsed ? .isSelected : [])
        // 끌어다 놓기·길게 누르기 대신 VoiceOver 동작으로 칸을 고른다
        .accessibilityAction(named: Text("아이디로 넣기")) { drop(token, into: .ssid) }
        .accessibilityAction(named: Text("비밀번호로 넣기")) { drop(token, into: .password) }
    }

    /// 탭했을 때 조각이 갈 자리 — 빈 칸을 아이디부터 채우고, 둘 다 차 있으면 아이디를 바꾼다.
    /// (사진에서 이름을 잘못 읽는 경우가 대부분이라 다시 누르는 쪽도 아이디가 자연스럽다)
    private func fill(_ token: String) {
        if ssid.isEmpty {
            drop(token, into: .ssid)
        } else if password.isEmpty {
            drop(token, into: .password)
        } else if password == token {
            drop(token, into: .ssid)
        } else {
            drop(token, into: ssid == token ? .password : .ssid)
        }
    }
}

// MARK: - 흐름 레이아웃

/// 폭이 제각각인 칩을 줄바꿈하며 채우는 레이아웃.
/// 퍼즐 조각은 전부 한눈에 보여야 해서 가로 스크롤 대신 여러 줄로 편다.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

extension View {
    /// 값이 있을 때만 모디파이어를 붙인다 (빈 칸은 끌 수 없어야 하므로)
    @ViewBuilder
    func ifLet<T, Content: View>(_ value: T?,
                                 @ViewBuilder transform: (Self, T) -> Content) -> some View {
        if let value {
            transform(self, value)
        } else {
            self
        }
    }
}
