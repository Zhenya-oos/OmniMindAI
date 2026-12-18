import SwiftUI

// MARK: - Язык интерфейса приложения (RU / EN / Системный)
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "system"
    case russian = "ru"
    case english = "en"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .system: return String(localized: "lang.system")
        case .russian: return "Русский"
        case .english: return "English"
        }
    }
    
    var locale: Locale {
        switch self {
        case .system: return Locale.autoupdatingCurrent
        case .russian: return Locale(identifier: "ru")
        case .english: return Locale(identifier: "en")
        }
    }
    
    var speechLocaleIdentifier: String {
        switch self {
        case .russian: return "ru-RU"
        case .english: return "en-US"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "ru"
            return preferred.hasPrefix("en") ? "en-US" : "ru-RU"
        }
    }
}

// MARK: - OLED Палитра v2.0
enum OmniTheme {
    static let oledBlack = Color(red: 0.0, green: 0.0, blue: 0.0)              // #000000
    static let graphiteCard = Color(red: 0.067, green: 0.067, blue: 0.078)   // #111114
    static let elevatedCard = Color(red: 0.086, green: 0.086, blue: 0.102)   // #16161A
    static let subtleBorder = Color.white.opacity(0.08)
    static let strongBorder = Color.white.opacity(0.14)
    
    static let neonCyan = Color(red: 0.24, green: 0.78, blue: 1.0)
    static let neonIndigo = Color(red: 0.48, green: 0.36, blue: 1.0)
    static let neonViolet = Color(red: 0.70, green: 0.30, blue: 0.98)
    
    static var neonGradient: LinearGradient {
        LinearGradient(
            colors: [neonCyan, neonIndigo, neonViolet],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    static var neonHorizontalGradient: LinearGradient {
        LinearGradient(
            colors: [neonCyan, neonIndigo],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
    
    static var subtleNeonBorder: LinearGradient {
        LinearGradient(
            colors: [neonCyan.opacity(0.55), neonIndigo.opacity(0.45), Color.white.opacity(0.12)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    static func roundedDisplay(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Стеклянная круглая кнопка (для верхнего бара)
struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 16
    var isHighlighted: Bool = false
    let action: () -> Void
    
    var body: some View {
        Button {
            HapticSoundService.shared.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isHighlighted ? AnyShapeStyle(OmniTheme.neonGradient) : AnyShapeStyle(Color.white.opacity(0.92)))
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .stroke(
                            isHighlighted ? AnyShapeStyle(OmniTheme.subtleNeonBorder) : AnyShapeStyle(OmniTheme.subtleBorder),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - OLED-карточка с тонкой обводкой
struct OLEDCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var elevated: Bool = false
    
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(elevated ? OmniTheme.elevatedCard : OmniTheme.graphiteCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(OmniTheme.subtleBorder, lineWidth: 1)
            )
    }
}

extension View {
    func oledCard(cornerRadius: CGFloat = 18, elevated: Bool = false) -> some View {
        modifier(OLEDCardModifier(cornerRadius: cornerRadius, elevated: elevated))
    }
}

// MARK: - Фирменный неоновый логотип OmniMind с «дышащей» GPU-аурой
struct OmniMindNeonLogoView: View {
    var size: CGFloat = 112
    var audioLevel: CGFloat = 0.0
    
    @State private var startDate = Date()
    
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            let auraSize = size * 1.48
            let breath = 0.5 + 0.5 * sin(elapsed * 1.65)
            let activeBoost = min(max(Double(audioLevel), 0.0), 1.5)
            let breathScale = 1.0 + 0.03 * sin(elapsed * 1.65) + activeBoost * 0.14
            
            ZStack {
                // Вращающаяся неоновая аура (GPU-рендеринг без MetalToolchain)
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                OmniTheme.neonCyan,
                                OmniTheme.neonIndigo,
                                OmniTheme.neonViolet,
                                OmniTheme.neonCyan
                            ],
                            center: .center,
                            angle: .degrees(elapsed * 32.0)
                        )
                    )
                    .frame(
                        width: size * (0.94 + 0.10 * breath + 0.16 * activeBoost),
                        height: size * (0.94 + 0.10 * breath + 0.16 * activeBoost)
                    )
                    .blur(radius: size * 0.25)
                    .opacity(0.42 + 0.22 * breath + 0.24 * activeBoost)
                    .allowsHitTesting(false)
                
                // Внешнее неоновое кольцо
                Circle()
                    .stroke(OmniTheme.neonGradient, lineWidth: max(size * 0.036, 2.5))
                    .frame(width: size * 0.84, height: size * 0.84)
                    .shadow(color: OmniTheme.neonCyan.opacity(0.45), radius: 10)
                
                // Внутреннее орбитальное кольцо
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [OmniTheme.neonViolet.opacity(0.85), OmniTheme.neonCyan.opacity(0.55)],
                            startPoint: .bottomLeading,
                            endPoint: .topTrailing
                        ),
                        lineWidth: max(size * 0.02, 1.5)
                    )
                    .frame(width: size * 0.62, height: size * 0.62)
                
                // Центральное нейронное ядро
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white, OmniTheme.neonCyan, OmniTheme.neonIndigo],
                            center: .center,
                            startRadius: 1,
                            endRadius: size * 0.22
                        )
                    )
                    .frame(width: size * 0.28, height: size * 0.28)
                    .shadow(color: OmniTheme.neonCyan.opacity(0.75), radius: 14)
                
                // 4 орбитальных узла
                ForEach(0..<4, id: \.self) { idx in
                    let deg = Double(idx) * 90.0 + elapsed * 14.0
                    let rad = deg * .pi / 180.0
                    let orbitR = size * 0.42
                    Circle()
                        .fill(Color.white)
                        .frame(width: max(size * 0.068, 5), height: max(size * 0.068, 5))
                        .shadow(color: OmniTheme.neonCyan.opacity(0.8), radius: 5)
                        .offset(x: cos(rad) * orbitR, y: sin(rad) * orbitR)
                }
            }
            .scaleEffect(breathScale)
            .frame(width: auraSize, height: auraSize)
            .drawingGroup()
        }
    }
}
