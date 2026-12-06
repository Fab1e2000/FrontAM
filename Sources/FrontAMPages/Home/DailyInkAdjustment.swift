import SwiftUI

enum DailyInkTarget: String, CaseIterable {
    case updateDate, summary, controls, rowIcons

    var label: String {
        switch self {
        case .updateDate: "更新日期"
        case .summary: "曲目数与时长"
        case .controls: "页面操作图标"
        case .rowIcons: "歌曲行图标"
        }
    }

    var initial: Int { 55 }
}

struct DailyRowInk: Equatable {
    let artist = FeaturedArtworkInk.white
    let icons: CGFloat
}

@MainActor @Observable
final class DailyInkAdjustment {
    static let shared = DailyInkAdjustment()
    private let defaults = UserDefaults(suiteName: "com.elsterlee.NeoMusic.dailyInk")!
    private var levels: [String: Int]

    private init() {
        levels = defaults.dictionary(forKey: "percentages") as? [String: Int] ?? [:]
    }

    func percent(_ target: DailyInkTarget) -> Int {
        min(100, max(0, levels[target.rawValue] ?? target.initial))
    }

    func strength(_ target: DailyInkTarget) -> CGFloat { CGFloat(percent(target)) / 100 }

    func color(_ target: DailyInkTarget) -> Color {
        Color(.sRGB, white: strength(target), opacity: 1)
    }

    var row: DailyRowInk {
        DailyRowInk(icons: strength(.rowIcons))
    }

    func set(_ target: DailyInkTarget, to value: Int) {
        guard percent(target) != value else { return }
        levels[target.rawValue] = min(100, max(0, value))
        save()
    }

    func save() {
        defaults.set(Dictionary(uniqueKeysWithValues: DailyInkTarget.allCases.map { ($0.rawValue, percent($0)) }),
                     forKey: "percentages")
    }
}

struct DailyInkAdjustmentPanel: View {
    @State private var target = DailyInkTarget.updateDate
    @Environment(\.dismiss) private var dismiss
    private let ink = DailyInkAdjustment.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Picker("调节项目", selection: $target) {
                    ForEach(DailyInkTarget.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                Spacer()
                Button("完成") { dismiss() }
            }
            HStack {
                Slider(value: Binding(get: { Double(ink.percent(target)) },
                                      set: { ink.set(target, to: Int($0.rounded())) }), in: 0...100, step: 1)
                    .accessibilityLabel(target.label)
                Text("\(ink.percent(target))%").monospacedDigit().frame(minWidth: 48, alignment: .trailing)
            }
            Button("还原此项") { ink.set(target, to: target.initial) }
                .font(.footnote).disabled(ink.percent(target) == target.initial)
        }
        .padding(.horizontal, 20)
        .presentationDetents([.height(170), .medium])
        .presentationBackgroundInteraction(.enabled)
        .presentationDragIndicator(.visible)
        .onAppear { ink.save() }
    }
}
