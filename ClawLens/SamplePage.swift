#if DEBUG && targetEnvironment(simulator)
import AppIntents
import UIKit

@MainActor
enum SamplePage {
    static var didLaunch = false
    static func review() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let page = UIGraphicsImageRenderer(size: CGSize(width: 1400, height: 1500), format: format)
        let bytes = page.pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1400, height: 1500))
            let lines = [
                "We set out just before dawn. The sea was",
                "still, and the lighthouse was the only bright",
                "spot on the long curve of the coast.",
                "",
                "At the edge of the dunes we found a line",
                "of small footprints. They ran all the way",
                "from the tall grass down to the water.",
                "",
                "By the time we turned back, the tide had",
                "taken them. A gull lifted from a rock and",
                "flew into the first light of the morning."
            ]
            for (index, line) in lines.enumerated() {
                line.draw(at: CGPoint(x: 74, y: 96 + 99 * index),
                          withAttributes: [.font: UIFont.systemFont(ofSize: 58), .foregroundColor: UIColor.black])
            }
        }
        let shortcut = ScanPageIntent()
        shortcut.page = IntentFile(data: bytes, filename: "coast.png", type: .png)
        _ = try await shortcut.perform()
    }
}
#endif
