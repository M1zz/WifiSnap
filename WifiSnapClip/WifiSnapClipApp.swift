//
//  WifiSnapClipApp.swift
//  WifiSnapClip
//
//  친구가 보낸 링크(또는 안내판의 앱 클립 코드)를 누르면 앱 없이 열린다.
//  와이파이 이름이 크게 보이고, 한 번 눌러 붙는다. 앱 클립도 핫스팟 설정 권한을 쓸 수 있다
//  (Apple: "App Clips may configure Wi-Fi networks using com.apple.developer.networking.HotspotConfiguration").
//  못 붙을 때를 위해 비밀번호 복사도 둔다. 받은 와이파이는 앱을 받으면 그대로 들어 있다 (→ ClipInvite.swift).
//
//  ⚠️ 링크에 비밀번호가 들어 있다. 여기서 print · 로그로 남기지 않는다.
//

import NetworkExtension
import StoreKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct WifiSnapClipApp: App {
    @State private var invite: ClipInvite?

    var body: some Scene {
        WindowGroup {
            ClipView(invite: invite)
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { open($0.webpageURL) }
                .onOpenURL { open($0) }
                #if DEBUG
                // 시뮬레이터에서 `simctl launch` 로 띄울 때는 링크가 실행 환경 변수로만 온다 (Xcode 의 _XCAppClipURL 과 같은 이름)
                .onAppear { if invite == nil { open(ProcessInfo.processInfo.environment["_XCAppClipURL"].flatMap(URL.init(string:))) } }
                #endif
        }
    }

    private func open(_ url: URL?) {
        guard let found = ClipInvite(url: url) else { return }
        invite = found
        found.keepForApp()
    }
}

struct ClipView: View {
    let invite: ClipInvite?
    @State private var joining = false
    @State private var result: JoinResult?
    @State private var copied = false
    @State private var showsStore = false

    enum JoinResult: Equatable {
        case added
        case failed(LocalizedStringKey)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let invite { network(invite) } else { empty }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if let invite {
                    Button { join(invite) } label: {
                        Label(joining ? "연결하는 중…" : "연결하기", systemImage: "wifi")
                    }
                    .buttonStyle(.signboard)
                    .disabled(joining)
                }
                Button { showsStore = true } label: {
                    Label("앱 받기", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.chip)
            }
            .frame(maxWidth: 480)
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Color.paper.ignoresSafeArea())
        }
        .appStoreOverlay(isPresented: $showsStore) { SKOverlay.AppClipConfiguration(position: .bottom) }
    }

    private func network(_ invite: ClipInvite) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Color.signInk)
                .frame(width: 120, height: 120)
                .background(Color.signboard, in: .circle)
                .padding(.top, 24)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("친구가 와이파이를 보냈어요")
                    .font(.headline)
                    .foregroundStyle(Color.subInk)
                Text(verbatim: invite.ssid)
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
            }

            if invite.password.isEmpty {
                Text("비밀번호 없이 쓰는 와이파이예요")
                    .foregroundStyle(Color.subInk)
            } else {
                VStack(spacing: 12) {
                    VStack(spacing: 4) {
                        Text("비밀번호")
                            .font(.caption)
                            .foregroundStyle(Color.subInk)
                        Text(verbatim: invite.password)
                            .font(.title3.monospaced())
                            .foregroundStyle(Color.ink)
                            .textSelection(.enabled)
                    }
                    Button { copy(invite.password) } label: {
                        Label(copied ? "복사했어요" : "비밀번호 복사", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.chipCompact)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(Color.card, in: .rect(cornerRadius: 16))
            }

            switch result {
            case .added:
                Label("와이파이를 넣었어요", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.signText)
            case .failed(let message):
                Text(message).foregroundStyle(Color.warn)
            case nil:
                EmptyView()
            }

            if !invite.password.isEmpty {
                Text("안 붙으면 비밀번호를 복사해 설정 › Wi-Fi 에서 이 이름을 골라 붙여 넣어 주세요.")
                    .font(.footnote)
                    .foregroundStyle(Color.subInk)
            }
        }
    }

    private var empty: some View {
        ContentUnavailableView("받은 와이파이가 없어요", systemImage: "wifi.exclamationmark",
                               description: Text("친구가 보낸 링크를 다시 열어 주세요."))
            .padding(.top, 80)
    }

    private func join(_ invite: ClipInvite) {
        joining = true
        result = nil
        let configuration = invite.password.isEmpty
            ? NEHotspotConfiguration(ssid: invite.ssid)
            : NEHotspotConfiguration(ssid: invite.ssid, passphrase: invite.password, isWEP: invite.isWEP)
        configuration.joinOnce = false   // 설정에 남아 다음에도 저절로 붙는다
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            // 에러 없이 끝나도 '붙었다' 는 뜻은 아니다 (이름 · 비밀번호가 틀려도 통과한다) — 그래서 '넣었어요' 라고만 말한다.
            let code = (error as NSError?).flatMap {
                $0.domain == NEHotspotConfigurationErrorDomain ? NEHotspotConfigurationError(rawValue: $0.code) : nil
            }
            DispatchQueue.main.async {
                joining = false
                switch (error, code) {
                case (nil, _), (_, .alreadyAssociated?): result = .added
                case (_, .userDenied?): result = .failed("연결 확인 창에서 '연결'을 눌러 주세요.")
                default: result = .failed("붙지 못했어요. 신호가 닿는 곳인지 확인해 주세요.")
                }
            }
        }
    }

    /// 이 기기에만, 10분 뒤 지워지게 — 다른 기기의 클립보드로 건너가지 않는다.
    private func copy(_ password: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: password]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        copied = true
    }
}
