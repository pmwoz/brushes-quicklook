import CoreGraphics

struct FormatStyle {
    let badge: String
    let name: String
    let color: CGColor
}

extension BrushFormat {
    var style: FormatStyle {
        let photoshop = CGColor(srgbRed: 0.184, green: 0.435, blue: 0.929, alpha: 1)
        let procreate = CGColor(srgbRed: 0.780, green: 0.302, blue: 0.078, alpha: 1)
        // Krita reads all five of its formats, so they share one colour.
        let krita = CGColor(srgbRed: 0.459, green: 0.239, blue: 0.722, alpha: 1)
        return switch self {
        case .abr: FormatStyle(badge: "ABR", name: "Photoshop brush pack", color: photoshop)
        case .brush: FormatStyle(badge: "BRUSH", name: "Procreate brush", color: procreate)
        case .brushset: FormatStyle(badge: "BRUSHSET", name: "Procreate brush set", color: procreate)
        case .kpp: FormatStyle(badge: "KPP", name: "Krita brush preset", color: krita)
        case .myb: FormatStyle(badge: "MYB", name: "MyPaint brush preset", color: krita)
        case .bundle: FormatStyle(badge: "BUNDLE", name: "Krita resource bundle", color: krita)
        case .gbr: FormatStyle(badge: "GBR", name: "GIMP brush tip", color: krita)
        case .gih: FormatStyle(badge: "GIH", name: "GIMP image hose", color: krita)
        }
    }
}
