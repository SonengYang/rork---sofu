import SwiftUI

/// Today's weather where the phone is, and what to wear under the outfit (秋衣秋裤).
struct WeatherCard: View {
    @Environment(\.interfaceArt) private var art
    @Environment(SofuStore.self) private var store
    @Environment(\.openURL) private var openURL
    let outfit: [Item]
    /// Evening mode shows tomorrow's forecast.
    var cityOverride: City?
    @State private var asking = false

    var body: some View {
        let city = cityOverride ?? store.city
        Group {
            if city.isUnknown {
                locate
            } else {
                weather(city)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .background {
            LinearGradient(colors: [art.accent.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center)
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func weather(_ city: City) -> some View {
        let advice = outfit.isEmpty ? Warmth.generic(city) : Warmth.advice(outfit, city: city)
        let sky = city.nowSky ?? city.sky
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: WeatherService.symbol(sky))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 26))
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.green)
                        Text(city.label)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    Text("\(city.low)°–\(city.high)° · \(city.sky) · 风 \(city.wind) 级")
                        .font(.body)
                    if let low = city.feelsLow, let high = city.feelsHigh {
                        Text("体感 \(low)°–\(high)°").font(.subheadline)
                    }
                    if let humidity = city.humidity {
                        Text("湿度 \(humidity)%").font(.subheadline)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    if let current = city.nowTemp {
                        Text("\(current)°").font(.largeTitle)
                    }
                    if let f = city.nowFeels {
                        Text("现在体感 \(f)°").font(.subheadline)
                    }
                }
            }
            if !advice.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.green)
                    Text(advice)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.greenTint, in: .rect(cornerRadius: 10))
            }
        }
        .animation(.smooth, value: advice)
    }

    private var locate: some View {
        let denied = WeatherService.shared.isDenied
        return HStack(spacing: 12) {
            Image(systemName: "location.slash")
                .font(.system(size: 22))
                .foregroundStyle(Palette.secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(denied ? "定位已关闭" : "还没定位")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("按当地体感温度配厚薄")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 8)
            Button {
                if denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } else {
                    asking = true
                    Task {
                        if await WeatherService.shared.requestAccess() { await store.refreshWeather(force: true) }
                        asking = false
                    }
                }
            } label: {
                if asking {
                    ProgressView().tint(Palette.green)
                } else {
                    Text(denied ? "去设置" : "开启定位")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.green)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .overlay(Capsule().stroke(Palette.green, lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: asking)
        }
    }
}
