#if DEBUG
import SwiftUI

/// A made-up letter in bad light, for the simulator, which has no camera. Only for UITests/ and for trying things out:
/// start the app with `-sample-letter`.
enum SampleLetter {
    static var isWanted: Bool { ProcessInfo.processInfo.arguments.contains("-sample-letter") }

    static var preview: some View { Image(uiImage: photo).resizable().scaledToFit() }

    /// Like a burst: shaken ones and a sharp one. Every second page is shaken throughout.
    static func photos(number: Int) -> [Data] {
        let pictures = number % 2 == 1 ? [shaken] : [shaken, photo]
        return pictures.compactMap { $0.jpegData(compressionQuality: 0.9) }
    }

    private static let size = CGSize(width: 1500, height: 2000)
    private static let photo = draw(shift: 0)
    private static let shaken = draw(shift: 14)

    private static func draw(shift: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let sharp = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.23, green: 0.16, blue: 0.11, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: 200, y: 180)
            context.cgContext.rotate(by: 0.03)
            letter(context.cgContext)
        }
        guard shift > 0 else { return shaded(sharp, format) }
        let moved = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            for step in 0..<shift {
                sharp.draw(at: CGPoint(x: step, y: step), blendMode: .normal, alpha: 1 / CGFloat(step + 1))
            }
        }
        return shaded(moved, format)
    }

    private static func letter(_ context: CGContext) {
        UIColor(white: 0.97, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 0, width: 1120, height: 1584))
        UIColor(red: 0.12, green: 0.31, blue: 0.47, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: 0, width: 1120, height: 46))
        func write(_ text: String, _ y: CGFloat, size: CGFloat = 25, bold: Bool = false) {
            let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
            (text as NSString).draw(at: CGPoint(x: 105, y: y), withAttributes: [.font: font, .foregroundColor: UIColor(white: 0.12, alpha: 1)])
        }
        write("Ahornstrom", 90, size: 40, bold: true)
        for (index, line) in ["Lena Beispiel", "Lindenallee 7", "12345 Musterstadt"].enumerated() { write(line, 270 + CGFloat(index) * 34) }
        write("Dein Abschlag für 2027", 470, bold: true)
        let lines = [
            "Hallo Lena,", "wir haben deinen Verbrauch für das vergangene Jahr abgerechnet.", "Dein neuer Abschlag beträgt ab Januar 104 Euro im Monat.",
            "", "Grundpreis für zwölf Monate: 142,80 Euro", "Arbeitspreis für 3.482 Kilowattstunden: 1.079,42 Euro", "Gezahlte Abschläge: 1.140,00 Euro",
            "", "Du kannst den Abschlag jederzeit in deinem Kundenkonto ändern.", "Bei Fragen hilft dir unser Kundenservice gern weiter.", "", "Viele Grüße", "Ahornstrom",
        ]
        for (index, line) in lines.enumerated() { write(line, 560 + CGFloat(index) * 52) }
    }

    /// The shadow of a hand from the left and a lamp from the right.
    private static func shaded(_ image: UIImage, _ format: UIGraphicsImageRendererFormat) -> UIImage {
        UIGraphicsImageRenderer(size: size, format: format).image { context in
            image.draw(at: .zero)
            let colours = [UIColor(white: 0, alpha: 0.62).cgColor, UIColor(white: 0, alpha: 0.5).cgColor, UIColor(white: 0, alpha: 0.12).cgColor]
            guard let gradient = CGGradient(colorsSpace: nil, colors: colours as CFArray, locations: [0, 0.42, 0.6]) else { return }
            context.cgContext.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: 300), end: CGPoint(x: size.width, y: 900), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
}
#endif
