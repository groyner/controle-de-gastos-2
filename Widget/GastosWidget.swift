import WidgetKit
import SwiftUI

enum BudgetWidgetState {
    case values(spent: Double, limit: Double, isPreview: Bool)
    case waitingForData
    case unavailable
}

struct BudgetEntry: TimelineEntry {
    let date: Date
    let state: BudgetWidgetState
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry {
        previewEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        completion(context.isPreview ? previewEntry() : loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let entry = loadEntry()
        let calendar = Calendar.current
        let nextRefresh = calendar.date(byAdding: .minute, value: 30, to: entry.date)
            ?? entry.date.addingTimeInterval(1800)
        // Refresh at a month boundary too, even if no new expense was entered.
        let monthEnd = calendar.dateInterval(of: .month, for: entry.date)?.end
            ?? nextRefresh
        completion(Timeline(entries: [entry], policy: .after(min(nextRefresh, monthEnd))))
    }

    private func previewEntry() -> BudgetEntry {
        BudgetEntry(date: Date(), state: .values(spent: 850, limit: 2000, isPreview: true))
    }

    private func loadEntry() -> BudgetEntry {
        let now = Date()

        // The widget and app are distinct processes. Never report the widget's
        // private defaults (or a hardcoded zero) as the user's actual budget.
        guard BudgetStore.hasSharedContainer else {
            return BudgetEntry(date: now, state: .unavailable)
        }
        guard BudgetStore.hasSharedBudgetSnapshot else {
            return BudgetEntry(date: now, state: .waitingForData)
        }

        let store = BudgetStore()
        let spent = store.totalSpent(for: now)
        let limit = store.limit
        guard spent.isFinite, limit.isFinite, limit > 0, (spent / limit).isFinite else {
            return BudgetEntry(date: now, state: .waitingForData)
        }
        return BudgetEntry(date: now, state: .values(spent: spent, limit: limit, isPreview: false))
    }
}

struct GastosWidgetView: View {
    var entry: BudgetEntry
    @Environment(\.widgetFamily) var family

    private func statusColor(_ progress: Double) -> Color {
        if progress >= 1.0 { return .red }
        if progress >= 0.75 { return .yellow }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch entry.state {
            case let .values(spent, limit, isPreview):
                summary(spent: spent, limit: limit, isPreview: isPreview)
            case .waitingForData:
                statusMessage(
                    title: "Aguardando dados",
                    detail: "Abra o app para atualizar.",
                    symbol: "arrow.triangle.2.circlepath"
                )
            case .unavailable:
                statusMessage(
                    title: "Sem sincronização",
                    detail: "Esta instalação não permite compartilhar os dados. Toque para abrir o app.",
                    symbol: "exclamationmark.triangle"
                )
            }
        }
        .containerBackground(for: .widget) {
            Color(red: 13/255, green: 17/255, blue: 28/255)
        }
        // WidgetKit opens the containing app when this widget is tapped.
    }

    @ViewBuilder
    private func summary(spent: Double, limit: Double, isPreview: Bool) -> some View {
        let progress = max(0, spent / limit)
        let remaining = limit - spent
        let color = statusColor(progress)
        HStack {
            Text(isPreview ? "PRÉVIA" : "LIMITE DE GASTOS")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.secondary)
            Spacer()
            Text(progress.formatted(.percent.precision(.fractionLength(0))))
                .font(.caption.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }

        Spacer(minLength: 0)

        Text(BudgetStore.formatBRL(spent))
            .font(.system(size: family == .systemSmall ? 22 : 28, weight: .bold, design: .rounded))
            .foregroundStyle(Color.white)
            .minimumScaleFactor(0.6)
            .lineLimit(1)

        Text("de \(BudgetStore.formatBRL(limit))")
            .font(.caption)
            .foregroundStyle(Color.secondary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)

        ProgressView(value: min(progress, 1.0))
            .tint(color)

        if family != .systemSmall {
            Text(
                remaining >= 0
                    ? "Disponível: \(BudgetStore.formatBRL(remaining))"
                    : "Excedido em \(BudgetStore.formatBRL(abs(remaining)))"
            )
            .font(.caption2.weight(.medium))
            .foregroundStyle(remaining >= 0 ? Color.secondary : Color.red)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func statusMessage(title: String, detail: String, symbol: String) -> some View {
        Text("LIMITE DE GASTOS")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.secondary)
        Spacer(minLength: 0)
        Image(systemName: symbol)
            .font(.headline)
            .foregroundStyle(Color.yellow)
            .accessibilityHidden(true)
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.white)
            .minimumScaleFactor(0.7)
            .lineLimit(2)
        Text(detail)
            .font(.caption2)
            .foregroundStyle(Color.secondary)
            .minimumScaleFactor(0.8)
            .lineLimit(family == .systemSmall ? 4 : 3)
        Spacer(minLength: 0)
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
        .description("Mostra os gastos e o limite mensal quando o app pode sincronizar os dados.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
