import SwiftUI

// 마이파이의 색 — "안내판 노랑".
//
// 주인공은 벽에 붙은 노란 와이파이 안내판이다. 노랑이 보이는 곳이 곧 "여기를 누르세요"이고,
// 글자는 QR 과 같은 먹색이다. 색 값은 Shared/Palette.xcassets 에 네 모양(기본 · 고대비 · 다크 · 다크 고대비)으로 있다.
//
// 지키는 것
// - 노랑(signboard)은 바탕으로만 쓴다. 그 위 글자는 언제나 먹색(signInk). 흰 글자를 올리지 않는다.
// - 색 글자는 signText 로 쓴다 (밝은 화면에서는 호박색, 어두운 화면에서는 노랑).
// - 화면 하나에 노란 단추는 하나만 둔다 (SignboardButtonStyle).
extension Color {
    /// 안내판 노랑. 주요 단추의 바탕.
    static let signboard = Color("Signboard")
    /// 노랑 위에 올리는 먹색 글자.
    static let signInk = Color("SignInk")
    /// 색 글자 · 색 아이콘 ("지금 연결됨" 처럼 작은 강조).
    static let signText = Color("SignText")
    /// 화면 바탕 (미색 종이).
    static let paper = Color("Paper")
    /// 카드 바탕.
    static let card = Color("Card")
    /// 보조 단추 · 칩 · 입력 칸 바탕.
    static let chip = Color("Chip")
    /// 본문 글자.
    static let ink = Color("Ink")
    /// 보조 글자.
    static let subInk = Color("SubInk")
    /// 경고 · 삭제 글자.
    static let warn = Color("Warn")

    // 목록을 밀면 나오는 단추는 글자가 늘 흰색이라, 밝고 어두운 화면에서 같은 짙은 색을 쓴다 (흰 글자 5.8:1 · 9.6:1).
    static let swipeConnect = Color(red: 0x7A / 255, green: 0x5C / 255, blue: 0x00 / 255)
    static let swipeShare = Color(red: 0x4A / 255, green: 0x44 / 255, blue: 0x34 / 255)
}

/// 화면의 주요 단추. 노란 바탕에 먹색 글자, 화면 하나에 하나만 쓴다.
struct SignboardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Color.signInk : Color.subInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isEnabled ? Color.signboard : Color.chip,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// 보조 단추. 종이색 칩 바탕에 본문 글자.
struct ChipButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// 가로를 꽉 채우는가 (나란히 둔 단추는 채우고, 줄 끝의 작은 단추는 채우지 않는다)
    var fills = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Color.ink : Color.subInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
            .background(Color.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.6)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == SignboardButtonStyle {
    static var signboard: SignboardButtonStyle { SignboardButtonStyle() }
}

extension ButtonStyle where Self == ChipButtonStyle {
    static var chip: ChipButtonStyle { ChipButtonStyle() }
    static var chipCompact: ChipButtonStyle { ChipButtonStyle(fills: false) }
}

/// 가장 큰 글자에서는 그림을 빼고 글자만 남긴다. 나란히 둔 단추가 한 글자씩 꺾이지 않게.
struct CompactAtLargeTypeLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            configuration.title
        } else {
            HStack(spacing: 6) {
                configuration.icon
                configuration.title
            }
        }
    }
}

#if os(macOS)
/// 맥의 주요 단추. 아이폰과 같은 노란 안내판을 맥 단추 크기로.
struct MacSignboardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Color.signInk : Color.subInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(isEnabled ? Color.signboard : Color.chip,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
#endif
