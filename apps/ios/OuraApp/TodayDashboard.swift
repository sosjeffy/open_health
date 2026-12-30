import SwiftUI

struct TodayDashboard: View {
    let s: Summary
    let day: String
    let selected: DayAnalysisKind?
    let onReport: (DayAnalysisKind) -> Void
    let onVital: (VitalKind) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = 38.0
    @ScaledMetric(relativeTo: .title2) private var valueSize = 27.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sleepCard
            if typeSize.isAccessibilitySize {
                activityCard
                heartCard
            } else {
                HStack(alignment: .top, spacing: 12) {
                    activityCard
                    heartCard
                }
            }
            Text("Vitals")
                .font(.title3.weight(.bold))
                .foregroundStyle(Obs.ink)
                .padding(.top, 2)
            vitals
        }
    }

    private var night: NightRow? { s.night(forDay: day) }
    private var sleepMinutes: Int? {
        guard let night, night.stagingComplete, night.durationS.isFinite, night.durationS > 0 else { return nil }
        let stages = night.analysisStages
        guard stages.count > 1, stages.allSatisfy({ (1...4).contains($0) }) else { return nil }
        return Sleep.metrics(stages, inBedS: night.durationS).map { Int($0.asleepMin.rounded()) }
    }
    private var displayedSleepMinutes: Int? {
        if let minutes = sleepMinutes { return minutes }
        guard let hours = night?.in_bed_h, hours.isFinite, hours >= 0 else { return nil }
        return Int((hours * 60).rounded())
    }

    @ViewBuilder private var sleepValue: some View {
        if let minutes = displayedSleepMinutes {
            (Text("\(minutes / 60)")
             + Text("h ").font(.system(size: heroSize * 0.55, weight: .medium))
             + Text("\(minutes % 60)")
             + Text("m").font(.system(size: heroSize * 0.55, weight: .medium)))
                .font(.system(size: heroSize, weight: .semibold))
                .tracking(-1.4)
                .minimumScaleFactor(0.75)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        } else {
            Text("No sleep data").font(.title.weight(.semibold))
        }
    }

    private var sleepCard: some View {
        Button { onReport(.sleep) } label: {
            VStack(alignment: .leading, spacing: 6) {
                cardTitle("Sleep", symbol: "moon.fill", color: colorScheme == .dark ? .white : Color(red: 0.28, green: 0.22, blue: 0.56))
                sleepValue.padding(.top, 2)
                if let night {
                    Text("\(night.start ?? "–") – \(night.end ?? "–")")
                        .font(.subheadline.weight(.medium))
                    if sleepMinutes == nil {
                        Text("Time in bed · sleep stages unavailable")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Sync your ring to see your night")
                        .font(.subheadline)
                }
            }
            .foregroundStyle(colorScheme == .dark ? .white : Color(red: 0.15, green: 0.13, blue: 0.24))
            .frame(maxWidth: .infinity, minHeight: 109, alignment: .topLeading)
            .padding(16)
            .background { SleepLandscape().accessibilityHidden(true) }
            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay {
                if selected == .sleep {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .strokeBorder(Obs.accent, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 23))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows sleep stages and the full sleep report")
        .accessibilityIdentifier("today-sleep")
    }

    private var activityCard: some View {
        Button { onReport(.activity) } label: {
            VStack(alignment: .leading, spacing: 6) {
                cardTitle("Activity", symbol: "figure.walk", color: Obs.activity)
                metricValue(number(s.activity_daily[day]?.steps), unit: "steps")
                DashboardBars(values: s.activity_profile[day] ?? [], color: Obs.activity)
                    .frame(height: 30)
                    .accessibilityHidden(true)
                Text(s.activity_daily[day]?.active_kcal.map { "\(number($0)) active kcal" } ?? "Active energy unavailable")
                    .font(.caption2).foregroundStyle(Obs.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dashboardCard(selected: selected == .activity)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows movement and activity sessions")
        .accessibilityIdentifier("today-activity")
    }

    private var heartCard: some View {
        Button { onVital(.heartRate) } label: {
            VStack(alignment: .leading, spacing: 6) {
                cardTitle("Heart rate", symbol: "heart.fill", color: Obs.heart)
                metricValue(number(s.vitals.hr?.latest ?? s.vitals.rhr.latest), unit: "bpm")
                Sparkline(series: s.vitals.rhr.series, accent: Obs.heart, baseline: s.vitals.rhr.baseline)
                    .frame(height: 30)
                Text(s.vitals.hr.map { latestLabel(date: $0.date, time: $0.hm) } ?? "Nightly minimum")
                    .font(.caption2).foregroundStyle(Obs.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dashboardCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows hourly heart rate and the nightly minimum trend")
        .accessibilityIdentifier("vital-heart rate")
    }

    private var vitals: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            vitalCell(.hrv)
            vitalDivider
            vitalCell(.temp)
            vitalDivider
            vitalCell(.oxygen)
        }
        .padding(.vertical, 10)
        .background(Obs.surface, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
    }

    @ViewBuilder private var vitalDivider: some View {
        if typeSize.isAccessibilitySize {
            Rectangle().fill(Obs.rule).frame(height: 1).padding(.horizontal, 12).padding(.vertical, 8)
        } else {
            Rectangle().fill(Obs.rule).frame(width: 1, height: 58).padding(.top, 2)
        }
    }

    private func vitalCell(_ kind: VitalKind) -> some View {
        let source = s.nights.first { row in
            switch kind {
            case .temp: return row.skin_temp?.isFinite == true
            case .oxygen: return row.spo2_mean?.isFinite == true
            default: return false
            }
        }
        let value: Double? = switch kind {
        case .hrv: s.vitals.hrv.latest
        case .temp: source?.skin_temp
        case .oxygen: source?.spo2_mean
        case .heartRate: s.vitals.rhr.latest
        }
        let color: Color = switch kind {
        case .temp: .orange
        case .oxygen: .blue
        default: Obs.accent
        }
        let series: [Double] = switch kind {
        case .hrv: s.vitals.hrv.series
        case .temp: Array(s.nights.compactMap(\.skin_temp).prefix(14).reversed())
        case .oxygen: Array(s.nights.compactMap(\.spo2_mean).prefix(14).reversed())
        case .heartRate: s.vitals.rhr.series
        }
        return Button { onVital(kind) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(kind.displayTitle)
                    .font(.caption.weight(.medium)).foregroundStyle(Obs.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(number(value, decimals: kind.decimals))
                        .font(.title3.weight(.semibold)).foregroundStyle(Obs.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(kind == .temp ? "°C" : kind.unit)
                        .font(.caption).foregroundStyle(Obs.muted)
                }
                Sparkline(series: series, accent: color, baseline: kind.baseline(in: s))
                if kind == .hrv, let delta = s.vitals.hrv.delta_pct, delta.isFinite {
                    Text(String(format: "%+.0f%% vs base", delta))
                        .font(.caption2)
                        .foregroundStyle(Obs.tone(delta: delta))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let source {
                    Text(latestLabel(date: s.wakeYmd(source)))
                        .font(.caption2).foregroundStyle(Obs.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the trend over time")
        .accessibilityIdentifier("vital-\(kind.title)")
    }

    private func cardTitle(_ title: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2).opacity(0.6)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(color)
    }

    private func metricValue(_ value: String, unit: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: valueSize, weight: .semibold)).tracking(-1)
                Text(unit).font(.caption).foregroundStyle(Obs.muted)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: valueSize, weight: .semibold)).tracking(-1)
                Text(unit).font(.caption).foregroundStyle(Obs.muted)
            }
        }
        .foregroundStyle(Obs.ink)
        .monospacedDigit()
    }

    private func number(_ value: Double?, decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "–" }
        return value.formatted(.number.precision(.fractionLength(decimals)))
    }

    private func latestLabel(date: String?, time: String? = nil) -> String {
        let stamp = [date.map { String($0.suffix(5)) }, time].compactMap { $0 }.joined(separator: " · ")
        return stamp.isEmpty ? "Latest sync" : "Latest · \(stamp)"
    }
}

private extension View {
    func dashboardCard(selected: Bool = false) -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Obs.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Obs.accent, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}

private struct DashboardBars: View {
    let values: [Double]
    let color: Color
    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let high = values.filter(\.isFinite).max() ?? 0
            guard high > 0 else { return }
            let width = size.width / CGFloat(values.count)
            for (index, value) in values.enumerated() where value.isFinite && value >= 0 {
                let height = size.height * CGFloat(value / high)
                let rect = CGRect(x: CGFloat(index) * width + width * 0.15,
                                  y: size.height - height, width: max(0.5, width * 0.7), height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, width * 0.35)),
                             with: .color(color.opacity(0.55 + 0.45 * value / high)))
            }
        }
    }
}

private struct SleepLandscape: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let dark = colorScheme == .dark
            let sky: [UInt32] = dark
                ? [0x1c234e, 0x473e79, 0xc37c97, 0xffa586]
                : [0xc9c9fa, 0xe1dcfd, 0xffe2da, 0xffc09b]
            let full = CGRect(origin: .zero, size: size)
            context.fill(Path(full), with: .linearGradient(
                Gradient(stops: zip(sky, [0.0, 0.39, 0.76, 1.0]).map { .init(color: color($0.0), location: $0.1) }),
                startPoint: .zero, endPoint: CGPoint(x: size.width * 0.12, y: size.height)))
            let sun = CGPoint(x: size.width * 0.745, y: size.height * 0.555)
            context.fill(Path(full), with: .radialGradient(
                Gradient(colors: [color(0xffce96).opacity(dark ? 0.4 : 0.8), .clear]),
                center: sun, startRadius: 0, endRadius: size.width * 0.36))
            var random = LandscapeRandom()
            for index in 0..<55 {
                let x = random.next() * size.width
                let y = random.next() * size.height * 0.48
                let radius = 0.35 + random.next() * 0.5
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                             with: .color(.white.opacity(0.3 + random.next() * 0.6)))
                if index.isMultiple(of: 8) {
                    var star = Path()
                    star.move(to: CGPoint(x: x - 2, y: y + radius)); star.addLine(to: CGPoint(x: x + 2, y: y + radius))
                    star.move(to: CGPoint(x: x, y: y - 2)); star.addLine(to: CGPoint(x: x, y: y + 3))
                    context.stroke(star, with: .color(.white.opacity(0.6)), lineWidth: 0.45)
                }
            }
            let radius = size.height * 0.1125
            context.fill(Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius,
                                                width: radius * 2, height: radius * 2)), with: .color(color(0xfff9de)))
            let layers: [[Double]] = [
                [0.89,0.81,0.79,0.74,0.66,0.62,0.54,0.62,0.66,0.59,0.49,0.45,0.38],
                [0.92,0.9,0.82,0.81,0.75,0.69,0.66,0.73,0.68,0.68,0.56,0.51,0.42],
                [0.93,0.92,0.89,0.85,0.83,0.79,0.76,0.8,0.75,0.69,0.64,0.53,0.49],
                [0.89,0.87,0.91,0.93,0.92,0.87,0.84,0.82,0.79,0.74,0.72,0.61,0.57],
                [0.95,0.97,1,0.99,0.96,0.93,0.91,0.89,0.91,0.82,0.77,0.72,0.65],
                [1.08,1.05,1,0.99,1.01,1,0.98,0.96,0.94,0.92,0.85,0.8,0.74]
            ]
            let shades: [UInt32] = dark
                ? [0x83648b,0x665689,0x483f73,0x35305f,0x21244a,0x10162e]
                : [0xd9b1c4,0xb9a1ce,0x988aca,0x786bb5,0x544d98,0x353774]
            for (index, heights) in layers.enumerated() {
                var mountain = Path()
                mountain.move(to: CGPoint(x: 0, y: size.height))
                let phase = random.next() * 100
                let count = max(1, Int(size.width * 2))
                for step in 0...count {
                    let x = CGFloat(step) / CGFloat(count) * size.width
                    let t = Double(step) / Double(count) * 12
                    let segment = min(11, Int(t))
                    let u = t - Double(segment)
                    let base = heights[segment] * (1 - u) + heights[segment + 1] * u
                    let texture = sin(Double(x) / 8 + phase) * 1.2 + sin(Double(x) / 3 + phase) * 0.6
                    let y = size.height * base + texture
                    mountain.addLine(to: CGPoint(x: x, y: y))
                    if index >= 3 && random.next() < 0.22 {
                        let treeHeight = (1 + pow(random.next(), 3) * (index == 5 ? 22 : 10)) * (0.35 + x / size.width)
                        var tree = Path()
                        tree.move(to: CGPoint(x: x, y: y - treeHeight))
                        tree.addLine(to: CGPoint(x: x - treeHeight * 0.18, y: y + 1))
                        tree.addLine(to: CGPoint(x: x + treeHeight * 0.18, y: y + 1))
                        tree.closeSubpath()
                        context.fill(tree, with: .color(color(shades[index])))
                    }
                }
                mountain.addLine(to: CGPoint(x: size.width, y: size.height))
                mountain.closeSubpath()
                context.fill(mountain, with: .linearGradient(
                    Gradient(colors: [color(shades[index]), color(index < 4 ? (dark ? 0xb78aa5 : 0xf3cad7) : shades[index])]),
                    startPoint: CGPoint(x: 0, y: size.height * 0.5), endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
    }

    private func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255,
              green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

private struct LandscapeRandom {
    private var state: UInt64 = 43
    mutating func next() -> Double {
        state = state &* 1664525 &+ 1013904223
        return Double(state & 0xffffffff) / Double(UInt32.max)
    }
}
