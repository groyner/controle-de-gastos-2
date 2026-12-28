import WidgetKit
import SwiftUI

struct BudgetEntry: TimelineEntry {
    let date: Date
    let spent: Double
    let limit: Double

    var progress: Double {
        guard limit > 0 else { return 0 }
        return spent / limit
    }

    var remaining: Double {
        limit - spent
    }
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry {
        BudgetEntry(date: Date(), spent: 850, limit: 2000)
    }

    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let entry = loadEntry()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private func loadEntry() -> BudgetEntry {
        let store = BudgetStore()
        let now = Date()
        return BudgetEntry(date: now, spent: store.totalSpent(for: now), limit: store.limit)
    }
}

struct GastosWidgetView: View {
    var entry: BudgetEntry
    @Environment(\.widgetFamily) var family

    private var statusColor: Color {
        if entry.progress >= 1.0 { return Color.red }
        if entry.progress >= 0.75 { return Color.yellow }
        return Color.green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LIMITE DE GASTOS")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                Spacer()
                Text("\(Int(round(entry.progress * 100)))%")
                    .font(.caption.bold())
                    .foregroundStyle(statusColor)
            }

            Spacer(minLength: 0)

            Text(BudgetStore.formatBRL(entry.spent))
                .font(.system(size: family == .systemSmall ? 22 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
                .minimumScaleFactor(0.6)
                .lineLimit(1)

            Text("de \(BudgetStore.formatBRL(entry.limit))")
                .font(.caption)
                .foregroundStyle(Color.secondary)

            ProgressView(value: min(entry.progress, 1.0))
                .tint(statusColor)

            if family != .systemSmall {
                Text(
                    entry.remaining >= 0
                        ? "Disponível: \(BudgetStore.formatBRL(entry.remaining))"
                        : "Excedido em \(BudgetStore.formatBRL(abs(entry.remaining)))"
                )
                .font(.caption2.weight(.medium))
                .foregroundStyle(entry.remaining >= 0 ? Color.secondary : Color.red)
            }
        }
        .containerBackground(for: .widget) {
            Color(red: 13/255, green: 17/255, blue: 28/255)
        }
    }
}

@main
struct GastosWidget: Widget {
    let kind: String = "GastosWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BudgetProvider()) { entry in
            GastosWidgetView(entry: entry)
        }
        .configurationDisplayName("Limite de Gastos")
        .description("Mostra o quanto você já consumiu do seu limite mensal.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
