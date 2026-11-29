import SwiftUI
import AppKit

/// 안내판을 종이 한 장에 맞춰 인쇄한다. 아이폰의 안내판과 같은 그림(`WifiPosterView`)을 쓴다.
@MainActor
enum MacPosterPrinter {
    static func print(_ poster: WifiPosterView, title: String) {
        // 종이 폭에 맞춰 키워도 QR 이 흐려지지 않게 넉넉한 해상도로 그린다
        guard let image = renderer(poster, scale: 6).nsImage else { return }

        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .portrait
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true

        // 여백 안쪽에 비율을 지켜 가득 채운다
        let area = NSSize(width: info.paperSize.width - info.leftMargin - info.rightMargin,
                          height: info.paperSize.height - info.topMargin - info.bottomMargin)
        let ratio = min(area.width / image.size.width, area.height / image.size.height)
        let view = NSImageView(frame: NSRect(x: 0, y: 0,
                                             width: image.size.width * ratio,
                                             height: image.size.height * ratio))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown

        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = title
        NSApp.activate(ignoringOtherApps: true)
        operation.run()
    }

    private static func renderer(_ poster: WifiPosterView, scale: CGFloat) -> ImageRenderer<some View> {
        let renderer = ImageRenderer(content: poster
            .environment(\.layoutDirection, Locale.app.language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.locale, .app))
        renderer.scale = scale
        return renderer
    }

    #if DEBUG
    /// 스크린샷용 — 인쇄될 안내판을 앱 임시 폴더의 `screenshot-poster.png` 로 남긴다.
    static func saveForScreenshot(_ poster: WifiPosterView) {
        guard let cg = renderer(poster, scale: 3).cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: FileManager.default.temporaryDirectory.appending(path: "screenshot-poster.png"))
    }
    #endif
}
