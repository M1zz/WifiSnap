import XCTest

/// 빈 비밀번호의 두 뜻 — 없는 곳과 모르는 곳. 모르는 곳의 QR을 내주면 찍은 사람이 연결에 실패한다.
final class SavedNetworkTests: XCTestCase {

    func testEmptyPasswordIsOpenUnlessMarkedUnknown() {
        XCTAssertEqual(SavedNetwork(ssid: "Free", password: "").passwordState, .open)
        XCTAssertEqual(SavedNetwork(ssid: "Cafe", password: "", passwordUnknown: true).passwordState, .unknown)
        XCTAssertEqual(SavedNetwork(ssid: "Cafe", password: "", passwordUnknown: false).passwordState, .open)
    }

    func testFilledPasswordWinsOverUnknownMark() {
        // 나중에 비밀번호를 알게 돼 채우면 표시가 남아 있어도 '아는 것'이다
        let net = SavedNetwork(ssid: "Cafe", password: "momo1234", passwordUnknown: true)
        XCTAssertEqual(net.passwordState, .known)
        XCTAssertTrue(net.canMakeQR)
    }

    func testUnknownPasswordCannotMakeQR() {
        XCTAssertFalse(SavedNetwork(ssid: "Cafe", password: "", passwordUnknown: true).canMakeQR)
        XCTAssertTrue(SavedNetwork(ssid: "Free", password: "").canMakeQR)
    }

    func testOldSavedDataDecodesAsNotUnknown() throws {
        // 이 표시가 생기기 전에 저장된 것 — 키가 없어도 읽혀야 하고, 빈 비밀번호는 예전 뜻(없음) 그대로다
        let json = #"[{"id":"7B0E5C3A-1D2F-4A6B-9C8D-0E1F2A3B4C5D","ssid":"Old","password":"","savedAt":0}]"#
        let decoded = try JSONDecoder().decode([SavedNetwork].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.first?.passwordState, .open)
        XCTAssertNil(decoded.first?.locationCleared)
    }
}
