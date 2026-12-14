import SwiftUI

struct SnowfallView: View {
    private let flakes: [(x: Double, speed: Double, size: CGFloat, drift: Double)] = (0..<45).map { i in
        let seed = Double(i * 37 % 100) / 100.0
        return (
            x: Double((i * 73) % 100) / 100.0,
            speed: 0.08 + seed * 0.14,
            size: CGFloat(3 + (i % 5)),
            drift: (seed - 0.5) * 0.08
        )
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for (idx, f) in flakes.enumerated() {
                    let progress = (t * f.speed + Double(idx) * 0.17).truncatingRemainder(dividingBy: 1.0)
                    let y = progress * size.height
                    let xOffset = sin(t * 1.5 + Double(idx)) * 18.0 + f.drift * size.width
                    let x = (f.x * size.width + xOffset).truncatingRemainder(dividingBy: size.width)
                    let rect = CGRect(x: x < 0 ? x + size.width : x, y: y, width: f.size, height: f.size)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.45)))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct GarlandBanner: View {
    private let colors: [Color] = [.red, .green, .yellow, .cyan, .pink, .orange]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.7)) { timeline in
            let tick = Int(timeline.date.timeIntervalSinceReferenceDate / 0.7)
            HStack(spacing: 14) {
                ForEach(0..<14, id: \.self) { i in
                    let color = colors[(i + tick) % colors.count]
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                        .shadow(color: color, radius: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }
}

struct SantaHatBadge: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Path { p in
                p.move(to: CGPoint(x: 8, y: 24))
                p.addQuadCurve(to: CGPoint(x: 24, y: 2), control: CGPoint(x: 12, y: 4))
                p.addQuadCurve(to: CGPoint(x: 38, y: 18), control: CGPoint(x: 34, y: 6))
                p.addLine(to: CGPoint(x: 32, y: 24))
                p.closeSubpath()
            }
            .fill(LinearGradient(colors: [.red, Color(red: 0.75, green: 0.05, blue: 0.1)], startPoint: .top, endPoint: .bottom))

            Circle()
                .fill(.white)
                .frame(width: 9, height: 9)
                .shadow(color: .black.opacity(0.25), radius: 2)
                .offset(x: -1, y: 14)

            Capsule()
                .fill(.white)
                .frame(width: 28, height: 7)
                .shadow(color: .black.opacity(0.2), radius: 2)
                .offset(x: -6, y: 21)
        }
        .frame(width: 44, height: 32)
        .rotationEffect(.degrees(14))
        .allowsHitTesting(false)
    }
}
