import SwiftUI
import AppKit
import ChroxyShared

enum MainTab: Int, CaseIterable {
    case setup = 0
    case lists = 1
    case check = 2

    var title: String {
        switch self {
        case .setup: return "Настройка"
        case .lists: return "Списки"
        case .check: return "Проверка"
        }
    }

    var icon: String {
        switch self {
        case .setup: return "slider.horizontal.3"
        case .lists: return "list.bullet.rectangle"
        case .check: return "checkmark.shield"
        }
    }
}

struct WindowVibrancyBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .underWindowBackground
        nsView.blendingMode = .behindWindow
        nsView.state = .active
    }
}

private struct BundledIconView: View {
    let image: NSImage?
    let fallbackSymbol: String
    let fallbackFont: Font
    let size: CGFloat

    static func loadImage(envKey: String, resourceName: String) -> NSImage? {
        let envPath = ProcessInfo.processInfo.environment[envKey] ?? ""
        if !envPath.isEmpty, let img = NSImage(contentsOfFile: envPath) {
            return img
        }
        if let resPath = Bundle.main.path(forResource: resourceName, ofType: "png"),
            let img = NSImage(contentsOfFile: resPath)
        {
            return img
        }
        return nil
    }

    var body: some View {
        if let img = image {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackSymbol)
                .font(fallbackFont)
                .foregroundColor(.accentColor)
                .frame(width: size, height: size)
        }
    }
}

struct ChroxyIconView: View {
    var size: CGFloat = 28
    private static let sharedImage = BundledIconView.loadImage(envKey: "CHROXY_APP_ICON", resourceName: "app-icon")

    var body: some View {
        BundledIconView(
            image: Self.sharedImage,
            fallbackSymbol: "triangle.inset.filled",
            fallbackFont: .system(size: size * 0.72, weight: .semibold),
            size: size
        )
    }
}

struct BulbaLogoView: View {
    var size: CGFloat = 16
    private static let sharedImage = BundledIconView.loadImage(envKey: "MACVPN_BULBA_LOGO", resourceName: "bulba-logo")

    var body: some View {
        BundledIconView(
            image: Self.sharedImage,
            fallbackSymbol: "paperplane.circle.fill",
            fallbackFont: .system(size: size - 1),
            size: size
        )
    }
}

struct StatusIconView: View {
    let state: String
    var size: CGFloat = 13

    private var symbolName: String {
        switch state {
        case "ok": return "checkmark.circle.fill"
        case "warn": return "exclamationmark.triangle.fill"
        case "err": return "xmark.circle.fill"
        default: return "minus.circle.fill"
        }
    }

    private var iconColor: Color {
        switch state {
        case "ok": return .green
        case "warn": return .orange
        case "err": return .red
        default: return .secondary
        }
    }

    private var accessibilityText: String {
        switch state {
        case "ok": return "Работает"
        case "warn": return "Предупреждение"
        case "err": return "Ошибка"
        default: return "Не активно"
        }
    }

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(iconColor)
            .accessibilityLabel(accessibilityText)
    }
}

struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) {
                    content()
                }
            } else {
                content()
            }
        #else
            content()
        #endif
    }
}

struct LiquidGlassButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color? = nil
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let accentBlue = Color(red: 0.18, green: 0.58, blue: 1.0)

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .font(.system(size: compact ? 12 : 13, weight: prominent ? .semibold : .medium))
            .foregroundColor(labelColor)
            .padding(.horizontal, compact ? 11 : 16)
            .padding(.vertical, compact ? 6 : 8)
            .frame(minHeight: compact ? 26 : 32)
            .background { glassBackground(pressed: pressed) }
            .contentShape(Capsule())
            .scaleEffect(reduceMotion ? 1.0 : (pressed ? 0.965 : 1.0))
            .opacity(isEnabled ? (pressed ? 0.88 : 1.0) : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
    }

    private var labelColor: Color {
        if prominent { return .white }
        if let tint { return tint }
        return .primary
    }

    @ViewBuilder
    private func glassBackground(pressed: Bool) -> some View {
        let increasedContrast = (colorSchemeContrast == .increased)
        let rim = Capsule().stroke(rimGradient(pressed: pressed), lineWidth: increasedContrast ? 1.35 : (prominent ? 1.0 : 0.9))
        let sheen = Capsule().fill(
            LinearGradient(
                colors: [
                    Color.white.opacity(prominent ? 0.24 : (pressed ? 0.16 : 0.11)),
                    Color.white.opacity(0.0),
                ],
                startPoint: .top,
                endPoint: .center
            )
        )
        Group {
            if reduceTransparency {
                Capsule()
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(Capsule().fill(baseTintFill(pressed: pressed)))
                    .overlay(rim)
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(baseTintFill(pressed: pressed)))
                    .overlay(sheen)
                    .overlay(rim)
            }
        }
        .shadow(
            color: ambientShadowColor,
            radius: prominent ? 10 : 8,
            y: prominent ? 4 : 3
        )
    }

    private func baseTintFill(pressed: Bool) -> AnyShapeStyle {
        if prominent {
            let base = tint ?? accentBlue
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        base.opacity(pressed ? 0.62 : 0.50),
                        base.opacity(pressed ? 0.44 : 0.34),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        if let tint {
            return AnyShapeStyle(tint.opacity(pressed ? 0.28 : 0.18))
        }
        let op = colorScheme == .dark ? (pressed ? 0.16 : 0.09) : (pressed ? 0.44 : 0.30)
        return AnyShapeStyle(Color.white.opacity(op))
    }

    private func rimGradient(pressed: Bool) -> LinearGradient {
        let colors: [Color]
        if prominent {
            let glow = tint ?? accentBlue
            colors = [Color.white.opacity(0.65), Color.white.opacity(0.16), glow.opacity(0.45)]
        } else if let tint {
            colors = [Color.white.opacity(0.44), tint.opacity(0.24), Color.white.opacity(0.20)]
        } else {
            colors = [Color.white.opacity(pressed ? 0.56 : 0.44), Color.white.opacity(0.08), Color.white.opacity(0.22)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var ambientShadowColor: Color {
        if prominent {
            return (tint ?? accentBlue).opacity(0.32)
        }
        if let tint {
            return tint.opacity(0.20)
        }
        return Color.black.opacity(colorScheme == .dark ? 0.24 : 0.08)
    }
}

private struct ContentCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let increasedContrast = (colorSchemeContrast == .increased)
        let strokeColor = Color.primary.opacity(
            increasedContrast ? (colorScheme == .dark ? 0.36 : 0.28) : (colorScheme == .dark ? 0.11 : 0.08)
        )
        let strokeWidth: CGFloat = increasedContrast ? 1.25 : 0.75
        content
            .background {
                #if compiler(>=6.2)
                    if #available(macOS 26.0, *) {
                        shape
                            .fill(
                                Color(nsColor: .controlBackgroundColor)
                                    .opacity((reduceTransparency || increasedContrast) ? 0.98 : (colorScheme == .dark ? 0.52 : 0.78))
                            )
                            .overlay(
                                shape.stroke(strokeColor, lineWidth: strokeWidth)
                            )
                    } else {
                        legacyCardBackground(shape: shape, increasedContrast: increasedContrast)
                    }
                #else
                    legacyCardBackground(shape: shape, increasedContrast: increasedContrast)
                #endif
            }
    }

    @ViewBuilder
    private func legacyCardBackground(shape: RoundedRectangle, increasedContrast: Bool) -> some View {
        let strokeWidth: CGFloat = increasedContrast ? 1.25 : 0.75
        let strokeOpacity = increasedContrast ? (colorScheme == .dark ? 0.36 : 0.28) : (colorScheme == .dark ? 0.12 : 0.09)
        if reduceTransparency || increasedContrast {
            shape
                .fill(Color(nsColor: .controlBackgroundColor).opacity(increasedContrast ? 1.0 : 0.95))
                .overlay(
                    shape.stroke(Color.primary.opacity(strokeOpacity), lineWidth: strokeWidth)
                )
        } else {
            shape
                .fill(.regularMaterial)
                .overlay(
                    shape.stroke(Color.primary.opacity(strokeOpacity), lineWidth: strokeWidth)
                )
        }
    }
}

private struct GlassButtonModifier: ViewModifier {
    var prominent: Bool
    var tint: Color?
    var compact: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *), !reduceTransparency {
                nativeGlassButton(content: content)
            } else {
                content.buttonStyle(LiquidGlassButtonStyle(prominent: prominent, tint: tint, compact: compact))
            }
        #else
            content.buttonStyle(LiquidGlassButtonStyle(prominent: prominent, tint: tint, compact: compact))
        #endif
    }

    #if compiler(>=6.2)
        @available(macOS 26.0, *)
        @ViewBuilder
        private func nativeGlassButton(content: Content) -> some View {
            let styled = Group {
                if prominent {
                    content.buttonStyle(.glassProminent)
                } else {
                    content.buttonStyle(.glass)
                }
            }
            let tinted = Group {
                if let tint {
                    styled.tint(tint)
                } else {
                    styled
                }
            }
            if compact {
                tinted.controlSize(.small)
            } else {
                tinted
            }
        }
    #endif
}

private struct GlassMenuButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content
                    .menuStyle(.button)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            } else {
                legacyMenu(content: content)
            }
        #else
            legacyMenu(content: content)
        #endif
    }

    private func legacyMenu(content: Content) -> some View {
        content
            .menuStyle(.borderlessButton)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .liquidGlassCapsule()
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    var interactive: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let increasedContrast = (colorSchemeContrast == .increased)
        let fallbackBorder = Capsule()
            .stroke(
                LinearGradient(
                    colors: [Color.white.opacity(0.46), Color.white.opacity(0.08), Color.white.opacity(0.24)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.0
            )
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                if reduceTransparency || increasedContrast {
                    content
                        .background {
                            Capsule()
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .overlay(
                                    Capsule().stroke(
                                        Color.primary.opacity(increasedContrast ? 0.32 : 0.14),
                                        lineWidth: increasedContrast ? 1.25 : 0.8
                                    )
                                )
                        }
                } else {
                    content
                        .glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
                }
            } else {
                legacyCapsule(content: content, border: fallbackBorder, increasedContrast: increasedContrast)
            }
        #else
            legacyCapsule(content: content, border: fallbackBorder, increasedContrast: increasedContrast)
        #endif
    }

    @ViewBuilder
    private func legacyCapsule(content: Content, border: some View, increasedContrast: Bool) -> some View {
        content.background {
            if reduceTransparency || increasedContrast {
                Capsule()
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        Capsule().stroke(
                            Color.primary.opacity(increasedContrast ? 0.32 : (colorScheme == .dark ? 0.16 : 0.12)),
                            lineWidth: increasedContrast ? 1.25 : 0.8
                        )
                    )
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(Color.black.opacity(0.10)))
                    .overlay(border)
                    .shadow(color: Color.black.opacity(0.22), radius: 12, y: 4)
            }
        }
    }
}

extension View {
    func contentCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(ContentCardModifier(cornerRadius: cornerRadius))
    }

    func liquidGlassCard(cornerRadius: CGFloat = 16) -> some View {
        contentCard(cornerRadius: cornerRadius)
    }

    func liquidGlassCapsule(interactive: Bool = false) -> some View {
        modifier(LiquidGlassCapsuleModifier(interactive: interactive))
    }

    func glassButton(prominent: Bool = false, tint: Color? = nil, compact: Bool = false) -> some View {
        modifier(GlassButtonModifier(prominent: prominent, tint: tint, compact: compact))
    }

    func glassMenuButton() -> some View {
        modifier(GlassMenuButtonModifier())
    }
}

struct InfoHintButton: View {
    let key: String
    let activeKey: Binding<String?>

    private var isPresented: Bool {
        activeKey.wrappedValue == key
    }

    private var isPresentedBinding: Binding<Bool> {
        Binding(
            get: { activeKey.wrappedValue == key },
            set: { newValue in
                if newValue {
                    activeKey.wrappedValue = key
                } else if activeKey.wrappedValue == key {
                    activeKey.wrappedValue = nil
                }
            }
        )
    }

    var body: some View {
        if let hint = MacVPNConst.uiHints[key] {
            Button {
                activeKey.wrappedValue = isPresented ? nil : key
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(isPresented ? .accentColor : .secondary.opacity(0.75))
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Подробнее: \(hint.title)")
            .help("Подробнее: \(hint.title)")
            .popover(isPresented: isPresentedBinding, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(hint.title)
                        .font(.callout.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(hint.body)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(width: 270, alignment: .leading)
            }
        }
    }
}
