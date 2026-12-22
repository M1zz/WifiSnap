import XCTest

/// 친구에게 보내는 앱 클립 링크 — 보낸 와이파이가 그대로 돌아오고, 이상한 링크는 버린다.
final class ClipInviteTests: XCTestCase {

    /// 이름 · 비밀번호가 링크를 거쳐 그대로 돌아온다. 쿼리에서 뜻이 있는 글자도 깨지지 않는다.
    func testLinkRoundTripsNameAndPassword() throws {
        for (ssid, password) in [("Cafe_Momo", "12345678"), ("우리집 5G", "a&b=c+d;e #?/%"), ("Free WiFi", ""), ("Old", "abcde")] {
            let invite = try XCTUnwrap(ClipInvite(ssid: ssid, password: password), ssid)
            let url = invite.url
            XCTAssertEqual(url.host, "appclip.apple.com")
            XCTAssertTrue(url.absoluteString.hasPrefix("https://appclip.apple.com/id?p=com.leeo.wifisnap.Clip&"))
            XCTAssertEqual(ClipInvite(url: url), invite, ssid)
        }
    }

    /// 남의 주소 · 이름 없는 링크 · 와이파이 규칙에 맞지 않는 값은 받지 않는다.
    func testRejectsOddLinks() {
        let base = "https://appclip.apple.com/id?p=com.leeo.wifisnap.Clip"
        XCTAssertNil(ClipInvite(url: URL(string: "https://example.com/id?p=x&s=Cafe&w=12345678")))
        XCTAssertNil(ClipInvite(url: URL(string: base)))
        XCTAssertNil(ClipInvite(url: URL(string: base + "&s=")))
        XCTAssertNil(ClipInvite(url: URL(string: base + "&s=Cafe&w=1234567")))                        // WPA 는 8자부터
        XCTAssertNil(ClipInvite(url: URL(string: base + "&s=Cafe&w=" + String(repeating: "a", count: 64))))
        XCTAssertNil(ClipInvite(url: URL(string: base + "&s=" + String(repeating: "a", count: 33))))  // 이름은 32바이트까지
        XCTAssertNil(ClipInvite(url: URL(string: base + "&s=Ca%0Afe&w=12345678")))                     // 줄바꿈 같은 제어 글자
        XCTAssertNil(ClipInvite(url: nil))
    }

    func testWEPKeyLengths() {
        XCTAssertTrue(ClipInvite(ssid: "Old", password: "abcde")!.isWEP)
        XCTAssertFalse(ClipInvite(ssid: "New", password: "abcdefgh")!.isWEP)
    }
}
