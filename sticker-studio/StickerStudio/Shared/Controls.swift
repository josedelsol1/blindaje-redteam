import StickerCore
import SwiftUI

extension Color {
    init(_ color: RGBAColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension RGBAColor {
    init(_ color: Color) {
        var (red, green, blue, alpha) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        // Un color Display P3 puede salirse de 0...1 en sRGB.
        let clamp = { (value: CGFloat) in Double(min(max(value, 0), 1)) }
        self.init(clamp(red), clamp(green), clamp(blue), clamp(alpha))
    }
}

extension Binding where Value == RGBAColor {
    var swiftUI: Binding<Color> {
        Binding<Color>(get: { Color(wrappedValue) }, set: { wrappedValue = RGBAColor($0) })
    }
}

/// Deslizador con nombre y valor a la vista.
struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.subheadline)
            Group {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(format(value))
        }
    }
}

/// Fila horizontal de opciones con icono.
struct OptionChips<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var symbol: ((Option) -> String)?
    var font: ((Option) -> Font)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == selection
                    Button { selection = option } label: {
                        HStack(spacing: 6) {
                            if let symbol { Image(systemName: symbol(option)).imageScale(.small) }
                            Text(label(option)).font(font?(option) ?? .subheadline)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        // Los botones llegan hasta el borde de la pantalla al desplazarse.
        .padding(.horizontal, -16)
    }
}

/// Selector de un tramo con dos tiradores.
struct RangeSlider: View {
    @Binding var lower: Double
    @Binding var upper: Double
    let bounds: ClosedRange<Double>
    let minSpan: Double
    var maxSpan = Double.infinity
    var height: CGFloat = 44
    let format: (Double) -> String

    private let handleWidth: CGFloat = 16
    @State private var dragStart: (lower: Double, upper: Double)?

    private var total: Double { max(bounds.upperBound - bounds.lowerBound, 0.0001) }

    var body: some View {
        GeometryReader { proxy in
            let track = max(proxy.size.width - handleWidth * 2, 1)
            let x = { (value: Double) in CGFloat((value - bounds.lowerBound) / total) * track }
            let start = x(lower), end = x(upper)

            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.5)).frame(width: start + handleWidth)
                Rectangle().fill(.black.opacity(0.5))
                    .frame(width: max(track - end, 0) + handleWidth)
                    .offset(x: end + handleWidth)
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .frame(width: end - start + handleWidth * 2)
                    .contentShape(.rect)
                    .offset(x: start)
                    .gesture(drag(track: track) { base, delta in
                        let shift = min(max(delta, bounds.lowerBound - base.lower), bounds.upperBound - base.upper)
                        lower = base.lower + shift
                        upper = base.upper + shift
                    })
                    .accessibilityHidden(true)
                handle(title: "Inicio", value: lower, step: { setLower(lower + $0) })
                    .offset(x: start)
                    .gesture(drag(track: track) { base, delta in setLower(base.lower + delta) })
                handle(title: "Fin", value: upper, step: { setUpper(upper + $0) })
                    .offset(x: end + handleWidth)
                    .gesture(drag(track: track) { base, delta in setUpper(base.upper + delta) })
            }
        }
        .frame(height: height)
        .clipShape(.rect(cornerRadius: 8))
    }

    private func setLower(_ value: Double) {
        lower = min(max(value, bounds.lowerBound), max(upper - minSpan, bounds.lowerBound))
        if upper - lower > maxSpan { upper = lower + maxSpan }
    }

    private func setUpper(_ value: Double) {
        upper = max(min(value, bounds.upperBound), min(lower + minSpan, bounds.upperBound))
        if upper - lower > maxSpan { lower = upper - maxSpan }
    }

    private func handle(title: String, value: Double, step: @escaping (Double) -> Void) -> some View {
        Rectangle()
            .fill(Color.accentColor)
            .overlay { Capsule().fill(.white).frame(width: 3, height: 16) }
            .frame(width: handleWidth)
            .contentShape(.rect.inset(by: -10))
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue(format(value))
            .accessibilityAdjustableAction { direction in
                step(direction == .increment ? total / 20 : -total / 20)
            }
    }

    private func drag(track: CGFloat, _ change: @escaping ((lower: Double, upper: Double), Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let base = dragStart ?? (lower, upper)
                dragStart = base
                change(base, Double(value.translation.width / track) * total)
            }
            .onEnded { _ in dragStart = nil }
    }
}

/// Cuadrícula que indica transparencia.
struct Checkerboard: View {
    var square: CGFloat = 12

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.96)))
            var path = Path()
            for row in 0...Int(size.height / square) {
                for column in 0...Int(size.width / square) where (row + column).isMultiple(of: 2) {
                    path.addRect(CGRect(x: CGFloat(column) * square, y: CGFloat(row) * square, width: square, height: square))
                }
            }
            context.fill(path, with: .color(Color(white: 0.86)))
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Algo no salió bien", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("Entendido", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
