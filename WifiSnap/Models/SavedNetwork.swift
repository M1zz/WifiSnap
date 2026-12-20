import Foundation
import CoreLocation
import WidgetKit

/// 앱에서 스캔했거나 직접 입력한 와이파이 정보
struct SavedNetwork: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var ssid: String
    var password: String
    var savedAt: Date = Date()
    // 연결/공유 당시의 위치 (근처 추천용). 기존 저장분은 nil로 호환됨.
    var latitude: Double?
    var longitude: Double?
    /// 내 기기의 핫스팟인지. 기존 저장분은 nil(=아님)로 호환됨.
    ///
    /// 핫스팟은 두 가지가 보통 와이파이와 다르다:
    /// 이 폰이 AP 자신이라 '이 폰 연결'이 성립하지 않고, 나를 따라 움직이니 위치 앵커가 거짓말이 된다.
    /// (Bool?인 것은 호환 때문이다 — 합성된 Decodable은 프로퍼티 기본값을 쓰지 않아서
    ///  非옵셔널로 두면 키가 없는 기존 저장분의 디코딩이 통째로 실패한다)
    var isHotspot: Bool?
    /// 비밀번호를 모르는 채로 자리만 표시해 둔 와이파이인지. 기존 저장분은 nil(=아님)로 호환됨.
    ///
    /// 빈 비밀번호는 원래 '비밀번호 없이 쓰는 곳'을 뜻했다. 그런데 "여기 와이파이 된다"만 지도에 남기려는
    /// 사람은 비밀번호가 있는 곳도 비운 채 저장한다 — 그걸 개방형 QR로 내주면 찍은 사람이 연결에 실패한다.
    var passwordUnknown: Bool?
    /// 사용자가 이 와이파이의 위치를 직접 지웠는지. 기존 저장분은 nil(=아님)로 호환됨.
    /// 지운 위치를 연결할 때마다 저절로 다시 채우면 지우기가 헛일이 된다 — 직접 다시 남길 때만 풀린다.
    var locationCleared: Bool?
    /// 사용자가 붙인 장소 이름("집", "단골 카페"). 기존 저장분은 nil(=없음)로 호환됨.
    /// 와이파이 이름만으로는 어디 것인지 알 수 없다("ipTIME", "KT_GiGA_2G_…") — 지도는 이 이름을 먼저 보인다.
    var label: String?

    /// 지도처럼 '어디인지'가 먼저인 자리에서 보일 이름. 장소 이름이 있으면 그것, 없으면 와이파이 이름.
    var placeName: String { label ?? ssid }

    /// 비밀번호를 아는가 · 없는 곳인가 · 모르는가. 지도 핀 색과 QR을 내줄지를 여기서 가른다.
    enum PasswordState: Equatable {
        case known, open, unknown
    }

    /// 비밀번호가 적혀 있으면 표시와 관계없이 '아는 것'이다 — 나중에 알게 돼 채우면 저절로 풀린다.
    var passwordState: PasswordState {
        if !password.isEmpty { return .known }
        return passwordUnknown == true ? .unknown : .open
    }

    /// 찍으면 연결되는 QR을 만들 수 있는가. 비밀번호를 모르는 곳의 QR은 거짓말이 된다.
    var canMakeQR: Bool { passwordState != .unknown }

    /// 저장된 위치에서 주어진 현재 위치까지의 거리(m). 위치가 없으면 nil.
    func distance(from location: CLLocation) -> CLLocationDistance? {
        guard let latitude, let longitude else { return nil }
        return location.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }

    /// 지도 표시용 좌표. 위치가 기록돼 있지 않으면 nil.
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// 같은 와이파이인지 비교할 때 쓰는 키.
    ///
    /// SSID 자체는 대소문자를 구분하지만, 사용자가 연결 전에 손으로 적어 만들어 둔 이름('iptime5g')과
    /// 실제로 연결한 뒤 iOS가 알려준 정식 표기('ipTIME5G')가 서로 다른 항목으로 쌓이면
    /// 위치·비밀번호가 엉뚱한 쪽에 붙는다. 화면 표시는 정식 표기로, 동일성 판단은 이 키로 한다.
    /// (이 파일은 위젯 타깃에서도 컴파일되므로 SSIDMatcher 같은 앱 전용 코드에 기대지 않는다)
    static func matchKey(_ ssid: String) -> String {
        ssid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var matchKey: String { Self.matchKey(ssid) }

    /// 이름만 보고 기기 핫스팟으로 짐작한다.
    ///
    /// 핫스팟 SSID는 기기 이름 그대로여서 패턴이 분명하다. 앱이 주변 와이파이 목록을 볼 수 없으니
    /// 이름 말고는 단서가 없고, 틀리면 상세 화면의 토글로 사용자가 바로잡을 수 있다.
    static func looksLikeHotspot(_ ssid: String) -> Bool {
        let lower = ssid.lowercased()
        return ["iphone", "ipad", "galaxy", "pixel", "androidap", "hotspot", "핫스팟"]
            .contains { lower.contains($0) }
    }
}

/// 저장소 (UserDefaults 기반 — 민감한 환경이라면 Keychain으로 교체 권장).
/// 위젯이 같은 목록을 읽어야 하므로 App Group 공유 저장소를 쓴다.
@MainActor
final class NetworkStore: ObservableObject {
    @Published private(set) var networks: [SavedNetwork] = []

    private let defaults = SharedDefaults.store
    private let storageKey = SharedDefaults.savedNetworksKey

    init() {
        load()
    }

    /// 네트워크를 저장/갱신. 위치가 주어지면 함께 기록(재연결 시 위치도 최신화).
    /// - Parameter verifiedName: ssid가 실제 연결로 iOS가 확인해 준 정식 표기인지.
    ///   true면 미리 만들어 둘 때 적었던 이름을 이 표기로 바로잡는다.
    func upsert(ssid: String, password: String,
                latitude: Double? = nil, longitude: Double? = nil,
                verifiedName: Bool = false) {
        let hotspot = SavedNetwork.looksLikeHotspot(ssid)
        if let idx = index(of: ssid) {
            if verifiedName { networks[idx].ssid = ssid }
            networks[idx].password = password
            networks[idx].savedAt = Date()
            // 이 기능이 생기기 전에 저장된 항목도 다시 저장될 때 한 번은 짐작해 준다.
            // 이미 값이 있으면 사용자가 토글로 정한 것일 수 있으므로 건드리지 않는다.
            if networks[idx].isHotspot == nil { networks[idx].isHotspot = hotspot }
            // 핫스팟에는 위치를 남기지 않는다 — 나를 따라 움직이니 앵커가 곧 거짓이 된다
            // 사용자가 지운 위치도 저절로 되살리지 않는다
            if let latitude, let longitude, networks[idx].isHotspot != true,
               networks[idx].locationCleared != true {
                networks[idx].latitude = latitude
                networks[idx].longitude = longitude
            }
        } else {
            networks.insert(
                SavedNetwork(ssid: ssid, password: password,
                             latitude: hotspot ? nil : latitude,
                             longitude: hotspot ? nil : longitude,
                             isHotspot: hotspot),
                at: 0
            )
        }
        persist()
    }

    /// 핫스팟 여부를 사용자가 직접 정한다 (이름만으로 한 짐작이 틀렸을 때).
    /// 핫스팟으로 표시하면 의미 없어진 위치 앵커도 함께 지운다.
    func setHotspot(id: UUID, _ isHotspot: Bool) {
        guard let idx = networks.firstIndex(where: { $0.id == id }) else { return }
        networks[idx].isHotspot = isHotspot
        if isHotspot {
            networks[idx].latitude = nil
            networks[idx].longitude = nil
        }
        persist()
    }

    /// 비밀번호가 없는 곳인지 모르는 곳인지를 사용자가 정한다 (빈 비밀번호로 저장한 것에만 뜻이 있다).
    func setPasswordUnknown(id: UUID, _ unknown: Bool) {
        guard let idx = networks.firstIndex(where: { $0.id == id }) else { return }
        networks[idx].passwordUnknown = unknown
        persist()
    }

    /// 사용자가 "지금 여기"를 이 와이파이의 자리로 정한다 — 연결하지 않아도 지도에 올릴 수 있게.
    /// 자동으로 남기는 앵커와 달리 이미 있는 위치도 덮어쓴다(잘못 찍힌 핀을 바로잡는 길이기도 하다).
    /// - Returns: 남겼는지. 핫스팟은 나를 따라 움직이므로 남기지 않는다.
    @discardableResult
    func setLocation(id: UUID, to location: CLLocation) -> Bool {
        guard location.horizontalAccuracy >= 0,
              let idx = networks.firstIndex(where: { $0.id == id }),
              networks[idx].isHotspot != true else { return false }
        networks[idx].latitude = location.coordinate.latitude
        networks[idx].longitude = location.coordinate.longitude
        networks[idx].locationCleared = nil
        persist()
        return true
    }

    /// 사용자가 이 와이파이를 지도에서 뺀다. 다시 연결해도 저절로 돌아오지 않는다.
    func clearLocation(id: UUID) {
        guard let idx = networks.firstIndex(where: { $0.id == id }) else { return }
        networks[idx].latitude = nil
        networks[idx].longitude = nil
        networks[idx].locationCleared = true
        persist()
    }

    /// 장소 이름을 붙이거나(빈 글이면) 뗀다.
    func setLabel(id: UUID, _ label: String) {
        guard let idx = networks.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        networks[idx].label = trimmed.isEmpty ? nil : String(trimmed.prefix(SharedMap.maxLabelLength))
        persist()
    }

    /// 친구가 보낸 지도를 내 목록에 더한다. **내가 가진 것은 덮어쓰지 않는다** — 비어 있는 칸만 채운다.
    /// - Parameter room: 새로 더할 수 있는 수(무료 한도). nil 이면 제한 없음.
    /// - Returns: 새로 더한 수와, 자리가 없어 더하지 못한 수.
    @discardableResult
    func merge(_ spots: [SharedMap.Spot], room: Int? = nil) -> (added: Int, leftOut: Int) {
        var added = 0, leftOut = 0
        for spot in spots {
            if let idx = index(of: spot.ssid) {
                if networks[idx].coordinate == nil, networks[idx].isHotspot != true,
                   networks[idx].locationCleared != true {
                    networks[idx].latitude = spot.latitude
                    networks[idx].longitude = spot.longitude
                }
                if networks[idx].password.isEmpty, let password = spot.password, !password.isEmpty {
                    networks[idx].password = password
                }
                if networks[idx].label == nil { networks[idx].label = spot.label }
            } else if let room, added >= room {
                leftOut += 1
            } else {
                // 친구가 자리를 찍어 보낸 것이니 이름이 핫스팟 같아도 위치를 버리지 않는다
                networks.insert(
                    SavedNetwork(ssid: spot.ssid, password: spot.password ?? "",
                                 latitude: spot.latitude, longitude: spot.longitude,
                                 isHotspot: false,
                                 passwordUnknown: spot.password == nil ? true : nil,
                                 label: spot.label),
                    at: 0
                )
                added += 1
            }
        }
        if !spots.isEmpty { persist() }
        return (added, leftOut)
    }

    /// 이 와이파이에 위치가 아직 없으면 지금 위치를 앵커로 남긴다.
    ///
    /// 위치는 원래 '앱으로 연결에 성공한 순간'에만 기록됐다. 그러면 설정에서 직접 연결했거나,
    /// 연결 없이 QR만 미리 만들어 둔 와이파이에는 앵커가 영영 생기지 않아 '📍 여기/근처'가 뜨지 않는다.
    /// 지금 그 와이파이에 실제로 붙어 있다는 건 그 자리에 있다는 뜻이므로 앵커로 삼아도 된다.
    ///
    /// 이미 기록된 위치는 덮어쓰지 않는다 — 신호가 겨우 닿는 가장자리에서 갱신되면 앵커가 나빠진다.
    func anchorLocationIfMissing(ssid: String, at location: CLLocation) {
        // 오차가 '근처' 반경보다 큰 위치는 앵커로 쓸 수 없다
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 150,
              let idx = index(of: ssid),
              // 핫스팟은 나를 따라 움직인다 — 지금 위치를 앵커로 박으면 다음 자리에서 곧 거짓이 된다
              networks[idx].isHotspot != true,
              // 사용자가 직접 지운 위치는 다시 채우지 않는다
              networks[idx].locationCleared != true,
              networks[idx].latitude == nil || networks[idx].longitude == nil else { return }
        networks[idx].latitude = location.coordinate.latitude
        networks[idx].longitude = location.coordinate.longitude
        persist()
    }

    /// 이름으로 저장된 네트워크 찾기 (대소문자·앞뒤 공백 차이는 같은 것으로 본다)
    func network(for ssid: String) -> SavedNetwork? {
        index(of: ssid).map { networks[$0] }
    }

    /// 같은 와이파이로 볼 항목의 위치 — 정확히 같은 이름이 우선, 없으면 표기만 다른 것
    private func index(of ssid: String) -> Int? {
        if let exact = networks.firstIndex(where: { $0.ssid == ssid }) { return exact }
        let key = SavedNetwork.matchKey(ssid)
        guard !key.isEmpty else { return nil }
        return networks.firstIndex { $0.matchKey == key }
    }

    func delete(ids: [UUID]) {
        networks.removeAll { ids.contains($0.id) }
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SavedNetwork].self, from: data) else { return }
        networks = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(networks) else { return }
        defaults.set(data, forKey: storageKey)
        // 목록이 바뀌면 위젯의 QR도 다시 그려야 한다
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - 지도 나누기

/// 친구에게 보내는 와이파이 지도. 링크 한 줄에 통째로 담긴다 — 서버에 올리지 않는다.
///
/// 링크는 `https://…/map/#<담긴 것>` 이다. `#` 뒤는 브라우저가 서버로 보내지 않으므로 비밀번호가 밖에 남지 않고,
/// 그 페이지는 `wifisnap://map?d=<담긴 것>` 으로 앱을 열어 주기만 한다. 담긴 것은 JSON → zlib → base64url.
enum SharedMap {
    struct Spot: Equatable {
        var ssid: String
        /// nil = 알려 주지 않음(받는 쪽에서는 '비밀번호 모름'), "" = 비밀번호 없이 쓰는 곳.
        var password: String?
        var latitude: Double
        var longitude: Double
        var label: String?
    }

    static let maxLabelLength = 40
    /// 받는 링크는 남이 만든 글이다 — 크기부터 막는다.
    private static let maxPayloadLength = 32_000
    private static let maxDecodedBytes = 1_000_000
    private static let maxSpots = 500

    /// 위치가 있는 와이파이만 담는다.
    /// - Parameter includePasswords: false 면 어디에 있는지만 보낸다.
    static func spots(from networks: [SavedNetwork], includePasswords: Bool) -> [Spot] {
        networks.compactMap { net in
            guard let latitude = net.latitude, let longitude = net.longitude else { return nil }
            let password: String? = switch net.passwordState {
            case .known:   includePasswords ? net.password : nil
            case .open:    ""
            case .unknown: nil
            }
            return Spot(ssid: net.ssid, password: password,
                        latitude: latitude, longitude: longitude, label: net.label)
        }
    }

    static func payload(_ spots: [Spot]) -> String? {
        // 자리는 소수 다섯째 자리(약 1 m)까지만 — 링크가 짧아진다
        let rows: [[Any]] = spots.map { spot in
            [spot.ssid, spot.password as Any? ?? NSNull(),
             (spot.latitude * 1e5).rounded() / 1e5, (spot.longitude * 1e5).rounded() / 1e5,
             spot.label as Any? ?? NSNull()]
        }
        guard let json = try? JSONSerialization.data(withJSONObject: ["v": 1, "w": rows]),
              let packed = try? (json as NSData).compressed(using: .zlib) as Data else { return nil }
        return packed.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func spots(fromPayload payload: String) -> [Spot]? {
        guard !payload.isEmpty, payload.count <= maxPayloadLength else { return nil }
        var base64 = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let packed = Data(base64Encoded: base64),
              let json = try? (packed as NSData).decompressed(using: .zlib) as Data,
              json.count <= maxDecodedBytes,
              let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let rows = root["w"] as? [[Any]] else { return nil }
        var seen = Set<String>()
        let spots: [Spot] = rows.prefix(maxSpots).compactMap { row in
            guard row.count >= 4,
                  let ssid = (row[0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !ssid.isEmpty, ssid.utf8.count <= 32,
                  let latitude = (row[2] as? NSNumber)?.doubleValue, abs(latitude) <= 90,
                  let longitude = (row[3] as? NSNumber)?.doubleValue, abs(longitude) <= 180,
                  seen.insert(SavedNetwork.matchKey(ssid)).inserted else { return nil }
            let password = (row[1] as? String).flatMap { $0.utf8.count <= 63 ? $0 : nil }
            let label = (row.count > 4 ? row[4] as? String : nil)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Spot(ssid: ssid, password: password, latitude: latitude, longitude: longitude,
                        label: label.flatMap { $0.isEmpty ? nil : String($0.prefix(maxLabelLength)) })
        }
        return spots.isEmpty ? nil : spots
    }

    /// 친구에게 보내는 링크. 어느 메신저에서나 눌리도록 https 로 보낸다.
    static func shareURL(_ spots: [Spot]) -> URL? {
        payload(spots).flatMap { URL(string: "https://m1zz.github.io/WifiSnap/map/#\($0)") }
    }

    /// 앱이 받은 `wifisnap://map?d=…` 에서 지도를 꺼낸다.
    static func spots(from url: URL) -> [Spot]? {
        guard url.scheme == "wifisnap", url.host == "map" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "d" }?.value
            .flatMap(spots(fromPayload:))
    }
}

// MARK: - 값은 글 방향에 휩쓸리지 않게

extension String {
    /// 와이파이 이름 · 비밀번호처럼 사용자가 적은 값을 화면에 그릴 때 쓴다.
    /// 아랍어(오른쪽에서 왼쪽) 화면에서는 값 끝의 기호가 앞으로 튀어 "lounge2026!" 이 "!lounge2026" 으로 보였다.
    /// 앞뒤를 방향 격리 문자(FSI … PDI)로 감싸면 값은 제 글자 방향 그대로 놓인다. 저장 · 복사 · QR 에는 쓰지 않는다.
    var bidiIsolated: String { "\u{2068}\(self)\u{2069}" }
}
