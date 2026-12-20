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

    // MARK: - 장소 이름

    func testPlaceNamePrefersLabel() {
        XCTAssertEqual(SavedNetwork(ssid: "ipTIME", password: "").placeName, "ipTIME")
        XCTAssertEqual(SavedNetwork(ssid: "ipTIME", password: "", label: "집").placeName, "집")
    }

    // MARK: - 지도 나누기

    private let mine = [
        SavedNetwork(ssid: "Cafe 5G", password: "momo1234!", latitude: 37.5665351, longitude: 126.9779692, label: "단골 카페"),
        SavedNetwork(ssid: "Free", password: "", latitude: -33.86, longitude: 151.21),
        SavedNetwork(ssid: "Gym", password: "", latitude: 35.1, longitude: 129.0, passwordUnknown: true),
        SavedNetwork(ssid: "NoPlace", password: "abc"),
    ]

    func testSharedMapRoundTripsThroughLink() throws {
        let spots = SharedMap.spots(from: mine, includePasswords: true)
        // 위치가 없는 것은 지도에 없으니 보내지 않는다
        XCTAssertEqual(spots.map(\.ssid), ["Cafe 5G", "Free", "Gym"])
        let url = try XCTUnwrap(SharedMap.shareURL(spots))
        let payload = try XCTUnwrap(url.fragment)
        // 웹 페이지가 그대로 앱 링크에 붙인다 — 주소에 안전한 글자만 있어야 한다
        XCTAssertNil(payload.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
        let back = try XCTUnwrap(SharedMap.spots(from: XCTUnwrap(URL(string: "wifisnap://map?d=\(payload)"))))
        XCTAssertEqual(back.count, 3)
        XCTAssertEqual(back[0].password, "momo1234!")
        XCTAssertEqual(back[0].label, "단골 카페")
        XCTAssertEqual(back[0].latitude, 37.56654, accuracy: 0.00001)
        XCTAssertEqual(back[1].password, "")   // 비밀번호 없이 쓰는 곳
        XCTAssertNil(back[2].password)          // 모르는 곳
    }

    func testSharingWithoutPasswordsLeavesThemOut() {
        let spots = SharedMap.spots(from: mine, includePasswords: false)
        XCTAssertNil(spots[0].password)
        XCTAssertEqual(spots[1].password, "")
        XCTAssertFalse(SharedMap.payload(spots)!.isEmpty)
    }

    func testBrokenLinksAreRejected() {
        XCTAssertNil(SharedMap.spots(fromPayload: ""))
        XCTAssertNil(SharedMap.spots(fromPayload: "not-a-map"))
        XCTAssertNil(SharedMap.spots(fromPayload: String(repeating: "A", count: 40_000)))
        XCTAssertNil(SharedMap.spots(from: URL(string: "wifisnap://qr?d=abc")!))
        // 자리가 말이 안 되는 것은 버린다
        let bad = [SharedMap.Spot(ssid: "X", password: nil, latitude: 123, longitude: 0, label: nil)]
        XCTAssertNil(SharedMap.payload(bad).flatMap(SharedMap.spots(fromPayload:)))
    }

    @MainActor
    func testMergeAddsNewAndNeverOverwritesMine() {
        let store = NetworkStore()
        let before = store.networks
        defer {
            store.delete(ids: store.networks.map(\.id).filter { id in !before.contains { $0.id == id } })
        }
        let name = "T-\(UUID().uuidString.prefix(8))"
        store.upsert(ssid: name, password: "mine")
        let incoming = [
            SharedMap.Spot(ssid: name.lowercased(), password: "theirs", latitude: 1, longitude: 2, label: "친구네"),
            SharedMap.Spot(ssid: name + "-new", password: nil, latitude: 3, longitude: 4, label: nil),
            SharedMap.Spot(ssid: name + "-over", password: "", latitude: 5, longitude: 6, label: nil),
        ]
        let result = store.merge(incoming, room: 1)
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.leftOut, 1)
        let kept = store.network(for: name)
        XCTAssertEqual(kept?.password, "mine")          // 내 비밀번호는 그대로
        XCTAssertEqual(kept?.latitude, 1)               // 비어 있던 자리는 채운다
        XCTAssertEqual(kept?.label, "친구네")
        XCTAssertEqual(store.network(for: name + "-new")?.passwordState, .unknown)
        XCTAssertNil(store.network(for: name + "-over"))
    }
}
