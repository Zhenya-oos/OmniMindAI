import SwiftUI
import UIKit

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
    
    static let neonCyan = Color(red: 0.24, green: 0.80, blue: 1.0)
    static let neonIndigo = Color(red: 0.48, green: 0.36, blue: 1.0)
    static let neonViolet = Color(red: 0.78, green: 0.30, blue: 0.98)
    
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
                .overlay {
                    Circle()
                        .stroke(
                            isHighlighted ? AnyShapeStyle(OmniTheme.subtleNeonBorder) : AnyShapeStyle(OmniTheme.subtleBorder),
                            lineWidth: 1
                        )
                }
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
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(OmniTheme.subtleBorder, lineWidth: 1)
            }
    }
}

extension View {
    func oledCard(cornerRadius: CGFloat = 18, elevated: Bool = false) -> some View {
        modifier(OLEDCardModifier(cornerRadius: cornerRadius, elevated: elevated))
    }
}

// MARK: - Живой неоновый логотип OmniMind v2.0 (новая иконка + GPU-аура + отклик на голос)
struct OmniMindNeonLogoView: View {
    var size: CGFloat = 112
    var audioLevel: CGFloat = 0.0
    
    @State private var startDate = Date()
    private let logoUIImage: UIImage? = UIImage(named: "OmniLogo")
    
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            let auraSize = size * 1.56
            let breath = 0.5 + 0.5 * sin(elapsed * 1.65)
            let activeBoost = min(max(Double(audioLevel), 0.0), 1.5)
            let breathScale = 1.0 + 0.028 * sin(elapsed * 1.65) + activeBoost * 0.12
            let floatOffsetY = activeBoost < 0.05 ? sin(elapsed * 1.35) * 3.0 : 0.0
            let squircleRadius = size * 0.23
            
            ZStack {
                // Внешнее вращающееся бирюзово-фиолетовое свечение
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
                            angle: .degrees(elapsed * 28.0)
                        )
                    )
                    .frame(
                        width: size * (1.02 + 0.12 * breath + 0.22 * activeBoost),
                        height: size * (1.02 + 0.12 * breath + 0.22 * activeBoost)
                    )
                    .blur(radius: size * 0.24)
                    .opacity(0.42 + 0.22 * breath + 0.28 * activeBoost)
                    .allowsHitTesting(false)
                
                // Тонкая пульсирующая волна при разговоре (Live-режим)
                if activeBoost > 0.04 {
                    RoundedRectangle(cornerRadius: squircleRadius * 1.15, style: .continuous)
                        .stroke(OmniTheme.neonGradient, lineWidth: 1.5)
                        .frame(
                            width: size * (1.08 + 0.26 * activeBoost),
                            height: size * (1.08 + 0.26 * activeBoost)
                        )
                        .opacity(max(0.0, 0.55 - activeBoost * 0.22))
                        .blur(radius: 2)
                }
                
                // Основная иконка OmniMind (или векторный фолбэк)
                Group {
                    if let uiImage = logoUIImage {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                            .overlay {
                                // Мягкий пульсирующий отблеск в центре нейронного ядра
                                Rectangle()
                                    .fill(
                                        RadialGradient(
                                            colors: [
                                                Color.white.opacity(0.32 * breath + 0.35 * activeBoost),
                                                OmniTheme.neonCyan.opacity(0.18 * breath + 0.20 * activeBoost),
                                                Color.clear
                                            ],
                                            center: .center,
                                            startRadius: 0,
                                            endRadius: size * 0.36
                                        )
                                    )
                                    .blendMode(.screen)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: squircleRadius, style: .continuous))
                            .overlay {
                                // Переливающаяся неоновая окантовка по краю сквиркла
                                RoundedRectangle(cornerRadius: squircleRadius, style: .continuous)
                                    .stroke(
                                        AngularGradient(
                                            colors: [
                                                OmniTheme.neonCyan.opacity(0.85),
                                                OmniTheme.neonIndigo.opacity(0.55),
                                                OmniTheme.neonViolet.opacity(0.85),
                                                OmniTheme.neonCyan.opacity(0.85)
                                            ],
                                            center: .center,
                                            angle: .degrees(-elapsed * 36.0)
                                        ),
                                        lineWidth: max(size * 0.015, 1.3)
                                    )
                            }
                            .shadow(color: OmniTheme.neonCyan.opacity(0.35), radius: 14, x: -4, y: 2)
                            .shadow(color: OmniTheme.neonViolet.opacity(0.35), radius: 14, x: 4, y: 2)
                    } else {
                        Circle()
                            .stroke(OmniTheme.neonGradient, lineWidth: max(size * 0.036, 2.5))
                            .frame(width: size * 0.84, height: size * 0.84)
                    }
                }
                .scaleEffect(breathScale)
                .offset(y: floatOffsetY)
            }
            .frame(width: auraSize, height: auraSize)
            .drawingGroup()
        }
    }
}

// MARK: - Короткий премиальный OLED Splash-экран при запуске приложения
struct OmniMindSplashView: View {
    let onFinished: () -> Void
    
    @State private var logoScale: CGFloat = 0.72
    @State private var logoOpacity: Double = 0.0
    @State private var textOpacity: Double = 0.0
    @State private var pulseLevel: CGFloat = 0.0
    @State private var isDismissing: Bool = false
    
    var body: some View {
        ZStack {
            OmniTheme.oledBlack.ignoresSafeArea()
            
            Rectangle()
                .fill(
                    RadialGradient(
                        colors: [
                            OmniTheme.neonIndigo.opacity(0.22),
                            OmniTheme.neonCyan.opacity(0.08),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 290
                    )
                )
                .ignoresSafeArea()
                .opacity(logoOpacity)
            
            VStack(spacing: 22) {
                OmniMindNeonLogoView(size: 132, audioLevel: pulseLevel)
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
                
                VStack(spacing: 6) {
                    Text("OmniMind AI")
                        .font(OmniTheme.roundedDisplay(26, weight: .bold))
                        .foregroundStyle(OmniTheme.neonGradient)
                    
                    Text("v2.0")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(OmniTheme.graphiteCard, in: Capsule())
                        .overlay {
                            Capsule().stroke(OmniTheme.subtleBorder, lineWidth: 1)
                        }
                }
                .opacity(textOpacity)
            }
            .scaleEffect(isDismissing ? 1.06 : 1.0)
            .opacity(isDismissing ? 0.0 : 1.0)
        }
        .task {
            HapticSoundService.shared.tap()
            withAnimation(.spring(response: 0.58, dampingFraction: 0.76)) {
                logoScale = 1.0
                logoOpacity = 1.0
                pulseLevel = 0.55
            }
            try? await Task.sleep(nanoseconds: 220_000_000)
            withAnimation(.easeOut(duration: 0.42)) {
                textOpacity = 1.0
                pulseLevel = 0.15
            }
            try? await Task.sleep(nanoseconds: 850_000_000)
            withAnimation(.easeInOut(duration: 0.34)) {
                isDismissing = true
            }
            try? await Task.sleep(nanoseconds: 340_000_000)
            onFinished()
        }
    }
}
