//
//  ClipInvite.swift
//  WifiSnap · WifiSnapClip
//
//  친구에게 와이파이 보내기 — 링크 하나로 앱 없이 와이파이 이름을 보고 한 번 눌러 붙는다.
//  링크는 Apple 이 앱 클립마다 주는 기본 주소다. 앱이 깔려 있으면 앱이, 없으면 앱 클립이 열린다.
//
//  ⚠️ 링크에는 와이파이 이름과 **비밀번호가 그대로** 들어 있다 — 앱이 만드는 와이파이 QR 과 같은 내용이다.
//     로그 · 통계 · 오류 보고에 링크나 그 값을 남기지 않는다.
//

import Foundation

struct ClipInvite: Equatable {
    var ssid: String
    /// 비어 있으면 비밀번호 없이 쓰는 와이파이.
    var password: String

    private static let base = "https://appclip.apple.com/id?p=com.leeo.wifisnap.Clip"
    private static let group = "group.com.leeo.wifisnap"
    private static let handoffKey = "clipInvite"

    init?(ssid: String, password: String) {
        guard Self.isValid(ssid: ssid, password: password) else { return nil }
        self.ssid = ssid
        self.password = password
    }

    /// 링크에서 꺼낸다. 남의 주소 · 와이파이 규칙에 맞지 않는 값은 버린다.
    init?(url: URL?) {
        guard let url, url.host == "appclip.apple.com",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let ssid = items.first(where: { $0.name == "s" })?.value else { return nil }
        self.init(ssid: ssid, password: items.first { $0.name == "w" }?.value ?? "")
    }

    var url: URL {
        // `+ & = ;` 같은 글자도 비밀번호에 흔하다 — 쿼리에서 뜻이 바뀌지 않게 글자 · 숫자 말고는 모두 감싼다.
        let plain = CharacterSet.alphanumerics.intersection(.urlQueryAllowed).union(CharacterSet(charactersIn: "-._~"))
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        var link = Self.base + "&s=" + encode(ssid)
        if !password.isEmpty { link += "&w=" + encode(password) }
        return URL(string: link)!
    }

    /// 구형 WEP 키 길이(5 · 13자). WPA 와 길이가 겹치지 않는다.
    var isWEP: Bool { [5, 13].contains(password.count) }

    /// 이름은 1~32바이트, 비밀번호는 없음 · WEP(5 · 13자) · WPA(8~63자). 보이지 않는 제어 글자는 받지 않는다.
    static func isValid(ssid: String, password: String) -> Bool {
        let clean: (String) -> Bool = { !$0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
        let lengthOK = password.isEmpty || [5, 13].contains(password.count) || (8...63).contains(password.count)
        return !ssid.isEmpty && ssid.utf8.count <= 32 && clean(ssid) && clean(password) && lengthOK
    }

    // MARK: 앱 클립 → 앱

    /// 앱 클립이 담아 둔다 — 앱을 받아 처음 열면 친구의 와이파이가 입력 칸에 그대로 들어 있다.
    func keepForApp() {
        UserDefaults(suiteName: Self.group)?.set(url.absoluteString, forKey: Self.handoffKey)
    }

    /// 앱이 한 번 꺼내 간다.
    static func takeFromClip() -> ClipInvite? {
        guard let defaults = UserDefaults(suiteName: group), let text = defaults.string(forKey: handoffKey) else { return nil }
        defaults.removeObject(forKey: handoffKey)
        return ClipInvite(url: URL(string: text))
    }
}
