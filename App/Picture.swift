import UIKit

/// Рисует содержимое окошка.
enum Picture {
    private static let size = CGSize(width: 640, height: 440)

    static func message(_ title: String, _ detail: String) -> UIImage {
        render { _ in
            draw(title, CGRect(x: 24, y: 130, width: 592, height: 70), 48, .white, .center)
            draw(detail, CGRect(x: 24, y: 215, width: 592, height: 120), 30, .lightGray, .center)
        }
    }

    static func deck(_ found: Found, _ index: Int, _ icons: [Int: UIImage]) -> UIImage {
        let deck = found.decks[index]
        return render { _ in
            draw(found.name, CGRect(x: 16, y: 6, width: 420, height: 44), 34, .white, .left)
            let chance = deck.percent.map { "\($0)%" } ?? "профиль"
            draw(chance, CGRect(x: 440, y: 6, width: 184, height: 44), 34, .systemGreen, .right)
            for (i, card) in deck.cards.prefix(8).enumerated() {
                let box = CGRect(x: 14 + CGFloat(i % 4) * 156, y: 54 + CGFloat(i / 4) * 172, width: 144, height: 168)
                if let icon = icons[card.id] {
                    let scale = min(box.width / icon.size.width, box.height / icon.size.height)
                    let fit = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
                    icon.draw(in: CGRect(x: box.midX - fit.width / 2, y: box.midY - fit.height / 2,
                                         width: fit.width, height: fit.height))
                } else {
                    draw(card.name, box.insetBy(dx: 2, dy: 40), 26, .white, .center)
                }
            }
            let info = String(format: "Эликсир %.1f   Колода %d из %d", deck.elixir, index + 1, found.decks.count)
            draw(info, CGRect(x: 16, y: 400, width: 608, height: 36), 26, .lightGray, .left)
        }
    }

    private static func render(_ body: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.08, green: 0.11, blue: 0.20, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            body(context)
        }
    }

    private static func draw(_ text: String, _ box: CGRect, _ points: CGFloat, _ color: UIColor, _ side: NSTextAlignment) {
        let style = NSMutableParagraphStyle()
        style.alignment = side
        style.lineBreakMode = .byWordWrapping
        let look: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: points), .foregroundColor: color, .paragraphStyle: style,
        ]
        (text as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: look, context: nil)
    }
}
