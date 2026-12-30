import SwiftUI
import Charts
import UniformTypeIdentifiers
import UserNotifications

private let insightsAccent = Color(red: 165/255, green: 180/255, blue: 252/255)

private func parsePositiveAmount(_ raw: String) -> Double? {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    text = text.replacingOccurrences(of: "R$", with: "").replacingOccurrences(of: " ", with: "")
    if text.contains(",") {
        text = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
    }
    guard let amount = Double(text), amount.isFinite, amount > 0 else { return nil }
    return amount
}

private func brl(_ amount: Double) -> String { BudgetStore.formatBRL(amount) }

private func statusColor(_ threshold: Int) -> Color {
    if threshold >= 100 { return .red }
    if threshold >= 90 { return .orange }
    if threshold >= 75 { return .yellow }
    return .green
}

// MARK: - Dashboard shown on the main screen

/// An explicit stacked segment; its height is the category's expense total.
struct CategoryChartSegment: Identifiable {
    let category: String
    let amount: Double
    let lower: Double
    let upper: Double
    var id: String { category }

    static func grouped(_ values: [(category: String, amount: Double)]) -> [CategoryChartSegment] {
        var totals: [String: Double] = [:]
        for value in values where value.amount.isFinite && value.amount > 0 {
            totals[value.category, default: 0] += value.amount
        }
        var base = 0.0
        return totals.keys.sorted().compactMap { category in
            guard let amount = totals[category], amount.isFinite else { return nil }
            let end = base + amount
            guard end.isFinite else { return nil }
            let segment = CategoryChartSegment(category: category, amount: amount, lower: base, upper: end)
            base = end
            return segment
        }
    }
}

private struct CategoryChartLegend: View {
    @EnvironmentObject private var store: BudgetStore
    let categories: [String]

    var body: some View {
        if !categories.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10, alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(categories, id: \.self) { category in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(store.color(for: category))
                            .frame(width: 10, height: 10)
                        Text(category)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct MonthChartPoint: Identifiable {
    let month: Date
    let label: String
    let segments: [CategoryChartSegment]
    var id: Date { month }
}

struct BudgetDashboardCard: View {
    private var appearance = AppAppearance()
    @EnvironmentObject var store: BudgetStore
    var month: Date
    @State private var period: HistoryPeriod = .monthly

    private enum HistoryPeriod: String, CaseIterable {
        case monthly = "Mensal"
        case daily = "Diário"
        case future = "Futuros"
    }

    init(month: Date) { self.month = month }

    private var points: [MonthChartPoint] {
        let calendar = Calendar.current
        let base = calendar.dateInterval(of: .month, for: month)?.start ?? month
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.dateFormat = "MMM"
        return (-5...0).compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: offset, to: base) else { return nil }
            let segments = CategoryChartSegment.grouped(store.expenses(for: date).map { ($0.category, $0.amount) })
            return MonthChartPoint(month: date, label: formatter.string(from: date), segments: segments)
        }
    }

    private var previous: Double {
        guard let date = Calendar.current.date(byAdding: .month, value: -1, to: month) else { return 0 }
        return store.totalSpent(for: date)
    }

    private var current: Double { store.totalSpent(for: month) }
    private var remaining: Double { store.limit - current }
    private var alerts: [CategoryBudgetStatus] { store.categoryBudgetStatuses(for: month).filter { $0.threshold > 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Resumo financeiro").font(.headline)
                Spacer()
                Image(systemName: "chart.bar.xaxis").foregroundStyle(insightsAccent)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(remaining >= 0 ? "Disponível" : "Limite excedido").font(.caption).foregroundStyle(.secondary)
                    Text(brl(abs(remaining)))
                        .font(.title3.bold())
                        .foregroundStyle(remaining >= 0 ? Color.green : Color.red)
                        .lineLimit(1).minimumScaleFactor(0.55)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Mês anterior").font(.caption).foregroundStyle(.secondary)
                    Text(brl(previous)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                    if previous > 0 {
                        let delta = (current - previous) / previous * 100
                        Text(String(format: "%+.0f%%", delta))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(delta > 0 ? Color.orange : Color.green)
                    } else {
                        Text(previous == 0 && current == 0 ? "Sem variação" : "Sem base anterior")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Picker("Período", selection: $period) {
                ForEach(HistoryPeriod.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)

            if period == .monthly {
                let chartPoints = points
                Chart(chartPoints) { point in
                    if point.segments.isEmpty {
                        BarMark(x: .value("Mês", point.label),
                                yStart: .value("Início", 0.0), yEnd: .value("Fim", 0.0))
                            .foregroundStyle(Color.clear)
                    } else {
                        ForEach(point.segments) { segment in
                            BarMark(x: .value("Mês", point.label),
                                    yStart: .value("Início", segment.lower),
                                    yEnd: .value("Fim", segment.upper))
                                .foregroundStyle(store.color(for: segment.category))
                                .accessibilityLabel("\(BudgetStore.formatMonthTitle(point.month)), \(segment.category)")
                                .accessibilityValue(brl(segment.amount))
                        }
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 112)
                .accessibilityLabel("Gastos dos últimos seis meses por categoria")
                CategoryChartLegend(categories: Array(Set(chartPoints.flatMap { $0.segments.map(\.category) })).sorted())
            } else if period == .daily {
                DailyHistoryView(month: month)
                    .id(Calendar.current.dateInterval(of: .month, for: month)?.start ?? month)
            } else {
                FutureHistoryView()
            }
            if !alerts.isEmpty {
                Divider()
                ForEach(alerts) { status in
                    Label("\(status.name): \(status.threshold)% do limite atingido", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(statusColor(status.threshold))
                }
            }
        }
        .padding(16)
        .background(appearance.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

private struct DailyHistoryView: View {
    @EnvironmentObject private var store: BudgetStore
    let month: Date

    private var days: [DailyExpenseSummary] { store.dailyExpenseSummaries(for: month) }

    private var tickDays: [Int] {
        guard let last = days.last?.day else { return [] }
        return Array(Set([1, 5, 10, 15, 20, 25, last].filter { $0 <= last })).sorted()
    }

    var body: some View {
        let summaries = days
        let withExpenses = summaries.filter { !$0.expenses.isEmpty }.reversed()
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(BudgetStore.formatMonthTitle(month))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(brl(summaries.reduce(0) { $0 + $1.total }))
                    .font(.subheadline.bold())
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            Chart(summaries) { summary in
                let segments = CategoryChartSegment.grouped(summary.expenses.map { ($0.category, $0.amount) })
                if segments.isEmpty {
                    BarMark(x: .value("Dia", summary.day),
                            yStart: .value("Início", 0.0), yEnd: .value("Fim", 0.0))
                        .foregroundStyle(Color.clear)
                } else {
                    ForEach(segments) { segment in
                        BarMark(x: .value("Dia", summary.day),
                                yStart: .value("Início", segment.lower),
                                yEnd: .value("Fim", segment.upper))
                            .foregroundStyle(store.color(for: segment.category))
                            .accessibilityLabel("\(BudgetStore.formatDateShort(summary.date)), \(segment.category)")
                            .accessibilityValue(brl(segment.amount))
                    }
                }
            }
            .chartXScale(domain: 0...(max(1, summaries.last?.day ?? 1) + 1))
            .chartXAxis {
                AxisMarks(values: tickDays) { _ in
                    AxisGridLine()
                    AxisValueLabel()
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
            .accessibilityLabel("Gastos por dia do mês selecionado e por categoria")
            CategoryChartLegend(categories: Array(Set(summaries.flatMap { $0.expenses.map(\.category) })).sorted())

            if withExpenses.isEmpty {
                Text("Nenhum lançamento neste mês.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Toque em um dia para ver os lançamentos.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array(withExpenses)) { summary in
                    Divider()
                    DisclosureGroup {
                        ForEach(summary.expenses) { expense in
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(store.color(for: expense.category))
                                    .frame(width: 8, height: 8).padding(.top, 5)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(expense.title.isEmpty ? expense.category : expense.title)
                                        .font(.caption.weight(.medium))
                                    Text(expense.category)
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(brl(expense.amount))
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.vertical, 4)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(BudgetStore.formatDateShort(summary.date))
                                    .font(.subheadline.weight(.semibold))
                                Text(summary.expenses.count == 1 ? "1 lançamento" : "\(summary.expenses.count) lançamentos")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(brl(summary.total))
                                .font(.subheadline.bold())
                        }
                        .foregroundStyle(.primary)
                    }
                    .tint(insightsAccent)
                }
            }
        }
    }
}

private struct FutureHistoryView: View {
    @EnvironmentObject private var store: BudgetStore
    @State private var range = 6

    private func label(for entry: FutureExpenseEntry) -> String {
        switch entry.kind {
        case .installment: return "Parcela"
        case .recurring: return entry.isProjected ? "Recorrente · estimativa" : "Recorrente"
        case .other: return "Lançamento"
        }
    }

    var body: some View {
        let months = store.futureMonths(count: range)
        let total = months.reduce(0) { $0 + $1.total }
        let installments = months.reduce(0) { $0 + $1.installmentTotal }
        let ticks = months.enumerated().filter { $0.offset % (range == 6 ? 1 : (range == 12 ? 2 : 4)) == 0 }.map { $0.element.month }

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("A partir de hoje").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Próximos meses", selection: $range) {
                    Text("6 meses").tag(6)
                    Text("12 meses").tag(12)
                    Text("24 meses").tag(24)
                }
                .pickerStyle(.menu)
                .tint(insightsAccent)
            }
            Text("Inclui o restante deste mês e os próximos \(range) meses. Despesas recorrentes ainda não registradas são estimativas.")
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Total previsto").font(.caption).foregroundStyle(.secondary)
                Text(brl(total)).font(.title3.bold()).foregroundStyle(insightsAccent)
                Text("Em parcelas: \(brl(installments))").font(.caption).foregroundStyle(.secondary)
            }
            Chart(months) { summary in
                let segments = CategoryChartSegment.grouped(summary.entries.map { ($0.category, $0.amount) })
                if segments.isEmpty {
                    BarMark(x: .value("Mês", summary.month, unit: .month),
                            yStart: .value("Início", 0.0), yEnd: .value("Fim", 0.0))
                        .foregroundStyle(Color.clear)
                } else {
                    ForEach(segments) { segment in
                        BarMark(x: .value("Mês", summary.month, unit: .month),
                                yStart: .value("Início", segment.lower),
                                yEnd: .value("Fim", segment.upper))
                            .foregroundStyle(store.color(for: segment.category))
                            .accessibilityLabel("\(BudgetStore.formatMonthTitle(summary.month)), \(segment.category)")
                            .accessibilityValue(brl(segment.amount))
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: ticks) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .accessibilityLabel("Previsão de gastos por mês e por categoria")
            CategoryChartLegend(categories: Array(Set(months.flatMap { $0.entries.map(\.category) })).sorted())

            if total == 0 {
                Text("Sem lançamentos futuros neste período.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Toque em um mês para consultar os lançamentos.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(months) { summary in
                    Divider()
                    if summary.entries.isEmpty {
                        HStack {
                            Text(BudgetStore.formatMonthTitle(summary.month))
                            Spacer()
                            Text(brl(0))
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    } else {
                        DisclosureGroup {
                            ForEach(summary.entries) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle().fill(store.color(for: entry.category))
                                        .frame(width: 8, height: 8).padding(.top, 5)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.title).font(.caption.weight(.medium))
                                        Text("\(BudgetStore.formatDateShort(entry.date)) · \(entry.category)")
                                            .font(.caption2).foregroundStyle(.secondary)
                                        Text(label(for: entry))
                                            .font(.caption2).foregroundStyle(insightsAccent)
                                    }
                                    Spacer()
                                    Text(brl(entry.amount))
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.vertical, 4)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(BudgetStore.formatMonthTitle(summary.month))
                                        .font(.subheadline.weight(.semibold))
                                    Text("Parcelas: \(brl(summary.installmentTotal))")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(brl(summary.total))
                                    .font(.subheadline.bold())
                            }
                            .foregroundStyle(.primary)
                        }
                        .tint(insightsAccent)
                    }
                }
            }
        }
    }
}

// MARK: - Planning and data tools

struct BudgetToolsView: View {
    let month: Date

    init(month: Date) { self.month = month }

    var body: some View {
        TabView {
            ForecastView()
                .tabItem { Label("Previsão", systemImage: "calendar.badge.clock") }
            CategoryLimitsView(month: month)
                .tabItem { Label("Limites", systemImage: "gauge.with.dots.needle.67percent") }
            BudgetBackupView()
                .tabItem { Label("Backup", systemImage: "externaldrive") }
        }
        .tint(insightsAccent)
    }
}

private struct ForecastView: View {
    @EnvironmentObject private var store: BudgetStore
    private var forecast: [MonthlyForecast] { store.upcomingForecast() }

    var body: some View {
        List {
            Section {
                Text("Próximos 6 meses")
                    .font(.title2.bold())
                Text("Estimativa baseada nas parcelas já lançadas, despesas recorrentes e outros lançamentos cadastrados. Não inclui novos gastos.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Compromissos por mês") {
                ForEach(forecast) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(BudgetStore.formatMonthTitle(item.month)).font(.headline)
                            Spacer()
                            Text(brl(item.total)).font(.headline)
                        }
                        forecastLine("Parcelas", amount: item.installments)
                        forecastLine("Recorrentes", amount: item.recurring)
                        forecastLine("Outros já lançados", amount: item.other)
                        ProgressView(value: min(max(0, item.limit > 0 ? item.total / item.limit : 0), 1))
                            .tint(item.remaining < 0 ? Color.red : insightsAccent)
                        HStack {
                            Text(item.remaining >= 0 ? "Saldo previsto" : "Excedente previsto")
                            Spacer()
                            Text(brl(abs(item.remaining))).font(.subheadline.bold())
                        }
                        .font(.caption)
                        .foregroundStyle(item.remaining >= 0 ? Color.green : Color.red)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
    }

    private func forecastLine(_ title: String, amount: Double) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(brl(amount))
        }
        .font(.subheadline)
    }
}

struct RecurringExpensesView: View {
    @EnvironmentObject private var store: BudgetStore
    @State private var showAdd = false
    @State private var pendingDelete: RecurringExpense?
    @State private var showDelete = false
    @State private var editingRule: RecurringExpense?

    var body: some View {
        List {
            Section {
                Text("Despesas fixas").font(.title2.bold())
                Text("Cadastre uma despesa mensal. O lançamento é incluído automaticamente em cada mês, sem duplicidade, inclusive na previsão.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { showAdd = true } label: {
                    Label("Nova despesa recorrente", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                }
            }
            Section("Mensalidades") {
                if store.recurringExpenses.isEmpty {
                    Text("Nenhuma despesa recorrente cadastrada.").foregroundStyle(.secondary)
                } else {
                    ForEach(store.recurringExpenses) { rule in
                        HStack(spacing: 10) {
                            Circle().fill(store.color(for: rule.category)).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(rule.title).font(.subheadline.weight(.semibold))
                                Text("\(rule.category) · Dia \(rule.dayOfMonth)")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("Próximo: \(BudgetStore.formatDateShort(rule.nextDate))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(brl(rule.amount)).font(.subheadline.bold())
                            Button { editingRule = rule } label: {
                                Image(systemName: "pencil").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Editar \(rule.title)")
                            Button(role: .destructive) { pendingDelete = rule; showDelete = true } label: {
                                Image(systemName: "trash").font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Encerrar \(rule.title)")
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
        .sheet(isPresented: $showAdd) {
            NewRecurringExpenseSheet()
                .environmentObject(store)
        }
        .sheet(item: $editingRule) { rule in
            NewRecurringExpenseSheet(rule: rule).environmentObject(store)
        }
        .confirmationDialog("Encerrar despesa recorrente?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Encerrar", role: .destructive) {
                if let rule = pendingDelete { store.removeRecurringExpense(id: rule.id) }
                pendingDelete = nil
            }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Os lançamentos já registrados permanecem no histórico.")
        }
    }
}

private struct NewRecurringExpenseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: BudgetStore
    @State private var title = ""
    @State private var amount = ""
    @State private var category = ""
    @State private var date = Date()
    private let rule: RecurringExpense?

    init(rule: RecurringExpense? = nil) { self.rule = rule }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mensalidade") {
                    TextField("Descrição", text: $title)
                    TextField("Valor (ex.: 129,90)", text: $amount).keyboardType(.decimalPad)
                    Picker("Categoria", selection: $category) {
                        ForEach(store.categories) { item in Text(item.name).tag(item.name) }
                    }
                    if rule == nil {
                        DatePicker("Primeiro lançamento", selection: $date, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "pt_BR"))
                    } else {
                        Text("As alterações valem para os próximos lançamentos.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Text("Em meses mais curtos, o vencimento será ajustado para o último dia. Lançamentos do mês atual ou anteriores serão incluídos ao salvar.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .modifier(OLEDListBackground())
            .navigationTitle(rule == nil ? "Nova despesa fixa" : "Editar despesa fixa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        guard let value = parsePositiveAmount(amount), !category.isEmpty else { return }
                        if let rule = rule {
                            store.updateRecurringExpense(id: rule.id, title: title, amount: value, category: category)
                        } else {
                            store.addRecurringExpense(title: title, amount: value, category: category, firstDate: date)
                        }
                        dismiss()
                    }
                    .disabled(parsePositiveAmount(amount) == nil || category.isEmpty)
                }
            }
            .onAppear {
                if let rule = rule {
                    title = rule.title
                    amount = String(format: "%.2f", rule.amount).replacingOccurrences(of: ".", with: ",")
                    category = rule.category
                }
                if !store.categories.contains(where: { $0.name == category }) { category = store.categories.first?.name ?? "Outros" }
            }
        }
    }
}

// MARK: - Category limits and alerts

private struct CategoryLimitsView: View {
    @EnvironmentObject private var store: BudgetStore
    let month: Date
    @State private var editingName = ""
    @State private var amountText = ""
    @State private var showEditor = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var notificationError = false

    init(month: Date) { self.month = month }

    private var statuses: [CategoryBudgetStatus] { store.categoryBudgetStatuses(for: month) }

    var body: some View {
        List {
            Section {
                Text("Limites por categoria").font(.title2.bold())
                Text("Acompanhe o consumo de \(BudgetStore.formatMonthTitle(month).lowercased()). Salve os valores planejados e ative apenas as categorias desejadas. Os limites ativos sinalizam 75%, 90% e 100% do consumo.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Categorias") {
                ForEach(store.categories) { category in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Circle().fill(category.color).frame(width: 10, height: 10)
                            Text(category.name).foregroundStyle(.primary).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                editingName = category.name
                                if let limit = store.categoryLimits[category.name] {
                                    amountText = String(format: "%.2f", limit).replacingOccurrences(of: ".", with: ",")
                                } else { amountText = "" }
                                showEditor = true
                            } label: {
                                HStack(spacing: 5) {
                                    if let limit = store.categoryLimits[category.name] {
                                        Text(brl(limit)).font(.subheadline.weight(.medium))
                                    } else {
                                        Text("Definir valor").font(.subheadline)
                                    }
                                    Image(systemName: "pencil").font(.caption)
                                }
                                .foregroundStyle(insightsAccent)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Editar valor planejado para \(category.name)")
                        }

                        Toggle(isOn: Binding(
                            get: { store.isCategoryLimitEnabled(for: category.name) },
                            set: { store.setCategoryLimitEnabled($0, for: category.name) }
                        )) {
                            Text("Ativar limite").font(.caption.weight(.medium))
                        }
                        .tint(insightsAccent)
                        .disabled(!store.hasValidCategoryLimit(for: category.name))
                        .accessibilityLabel("Ativar limite de \(category.name)")

                        if let status = statuses.first(where: { $0.name == category.name }) {
                            HStack {
                                Text("\(brl(status.spent)) / \(brl(status.limit))")
                                    .font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.0f%%", status.progress * 100))
                                    .font(.caption.bold()).foregroundStyle(statusColor(status.threshold))
                            }
                            ProgressView(value: min(max(0, status.progress), 1))
                                .tint(statusColor(status.threshold))
                            if status.threshold > 0 {
                                Label("\(status.threshold)% do limite atingido", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption2).foregroundStyle(statusColor(status.threshold))
                            }
                        } else if store.hasValidCategoryLimit(for: category.name) {
                            Text("Valor planejado salvo · Limite desativado")
                                .font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Text("Defina um valor para poder ativar o limite.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section("Alertas no iPhone") {
                if notificationStatus == .authorized || notificationStatus == .provisional {
                    Label("Notificações ativadas", systemImage: "bell.badge.fill").foregroundStyle(.green)
                    Text("Ao registrar ou editar gastos do mês atual, o app avisa quando você cruza uma nova faixa de um limite ativo.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if notificationStatus == .denied {
                    Text("Notificações desativadas. Você ainda verá os alertas neste painel. Se desejar, permita notificações nas configurações do iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button {
                        Task {
                            do {
                                _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                                let settings = await UNUserNotificationCenter.current().notificationSettings()
                                notificationStatus = settings.authorizationStatus
                                await MainActor.run { BudgetAlertManager.evaluate(store.categoryBudgetStatuses(for: Date())) }
                            } catch { notificationError = true }
                        }
                    } label: { Label("Ativar notificações", systemImage: "bell") }
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationStatus = settings.authorizationStatus
        }
        .alert("Valor planejado de \(editingName)", isPresented: $showEditor) {
            TextField("Valor mensal (R$)", text: $amountText).keyboardType(.decimalPad)
            Button("Salvar") {
                if let amount = parsePositiveAmount(amountText) { store.setCategoryLimit(amount, for: editingName) }
            }
            Button("Apagar valor", role: .destructive) { store.setCategoryLimit(nil, for: editingName) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Informe um valor maior que zero. Salvar não ativa um limite desativado.") }
        .alert("Não foi possível ativar notificações", isPresented: $notificationError) { Button("OK", role: .cancel) {} }
    }
}

@MainActor
enum BudgetAlertManager {
    static func evaluate(_ statuses: [CategoryBudgetStatus], date: Date = Date()) {
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let calendar = Calendar.current
            let dateParts = calendar.dateComponents([.year, .month], from: date)
            let month = "\(dateParts.year ?? 0)-\(dateParts.month ?? 0)"
            let key = "category_alert_thresholds_\(month)"
            let defaults = UserDefaults.standard
            var recorded = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
            var requests = [UNNotificationRequest]()
            for status in statuses where status.threshold > 0 {
                guard status.threshold > (recorded[status.name] ?? 0) else { continue }
                recorded[status.name] = status.threshold
                let content = UNMutableNotificationContent()
                content.title = "Limite de gastos"
                content.body = "\(status.name) atingiu \(status.threshold)% do limite mensal."
                content.sound = .default
                requests.append(UNNotificationRequest(
                    identifier: "category-\(month)-\(status.name)-\(status.threshold)",
                    content: content, trigger: nil
                ))
            }
            // Persist before the asynchronous add calls, so simultaneous evaluations
            // never send the same threshold twice.
            defaults.set(recorded, forKey: key)
            for request in requests {
                try? await center.add(request)
            }
        }
    }
}

// MARK: - JSON / CSV backup and import

private struct BudgetExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BudgetImportError.invalidData }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct BackupFeedback: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

private struct BudgetBackupView: View {
    @EnvironmentObject private var store: BudgetStore
    @State private var document = BudgetExportDocument(data: Data())
    @State private var exportType: UTType = .json
    @State private var exportName = "ControleDeGastos-Backup"
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingBackup: BudgetBackup?
    @State private var showRestoreConfirmation = false
    @State private var feedback: BackupFeedback?

    var body: some View {
        List {
            Section {
                Text("Seus dados, com segurança").font(.title2.bold())
                Text("Salve o backup JSON no app Arquivos antes de reinstalar o IPA. O CSV é ideal para abrir suas despesas no Excel ou em planilhas.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Exportar") {
                Button {
                    do {
                        document = BudgetExportDocument(data: try store.backupData())
                        exportType = .json
                        exportName = "ControleDeGastos-Backup-\(dateSuffix)"
                        showExporter = true
                    } catch { feedback = .init(title: "Falha ao gerar backup", message: error.localizedDescription) }
                } label: { Label("Salvar backup completo (JSON)", systemImage: "externaldrive.badge.plus") }
                Button {
                    document = BudgetExportDocument(data: store.csvData())
                    exportType = .commaSeparatedText
                    exportName = "ControleDeGastos-Despesas-\(dateSuffix)"
                    showExporter = true
                } label: { Label("Exportar lançamentos (CSV)", systemImage: "tablecells") }
            }
            Section("Restaurar") {
                Button { showImporter = true } label: { Label("Restaurar de um backup JSON", systemImage: "arrow.counterclockwise") }
                Text("A restauração substitui os dados atuais. O arquivo é validado antes de você confirmar. Exporte os dados atuais primeiro.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Widget") {
                Label(store.hasWidgetSharing ? "Contêiner compartilhado disponível" : "Sem acesso ao App Group",
                      systemImage: store.hasWidgetSharing ? "checkmark.circle" : "exclamationmark.triangle.fill")
                    .foregroundStyle(store.hasWidgetSharing ? Color.green : Color.orange)
                Text(store.hasWidgetSharing
                     ? "O app pode enviar atualizações ao widget. O iOS controla o momento em que ele é redesenhado."
                     : "A assinatura instalada não concede acesso a uma área de dados compartilhada. O widget não consegue ler seus valores nesta instalação; os dados ficam salvos no próprio app.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Solicitar atualização do widget") { store.refreshWidget() }
                    .disabled(!store.hasWidgetSharing)
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
        .fileExporter(isPresented: $showExporter, document: document, contentType: exportType, defaultFilename: exportName) { result in
            switch result {
            case .success:
                feedback = .init(title: "Arquivo salvo", message: "Você pode encontrá-lo no app Arquivos, no local escolhido.")
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    feedback = .init(title: "Falha ao exportar", message: error.localizedDescription)
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let acquired = url.startAccessingSecurityScopedResource()
                defer { if acquired { url.stopAccessingSecurityScopedResource() } }
                let maxBytes = 20 * 1024 * 1024
                if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
                    throw BudgetImportError.invalidData
                }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                guard data.count <= maxBytes else { throw BudgetImportError.invalidData }
                pendingBackup = try BudgetStore.decodeBackup(data)
                showRestoreConfirmation = true
            } catch {
                if (error as NSError).code != NSUserCancelledError {
                    feedback = .init(title: "Backup não importado", message: error.localizedDescription)
                }
            }
        }
        .confirmationDialog("Substituir seus dados atuais?", isPresented: $showRestoreConfirmation, titleVisibility: .visible) {
            Button("Restaurar backup", role: .destructive) {
                guard let backup = pendingBackup else { return }
                do {
                    try store.restoreBackup(backup)
                    feedback = .init(title: "Backup restaurado", message: "Seus lançamentos e configurações foram recuperados.")
                } catch { feedback = .init(title: "Falha ao restaurar", message: error.localizedDescription) }
                pendingBackup = nil
            }
            Button("Cancelar", role: .cancel) { pendingBackup = nil }
        } message: {
            if let backup = pendingBackup {
                Text("O arquivo tem \(backup.expenses.count) lançamentos, \(backup.categories.count) categorias e \(backup.recurringExpenses.count) despesas fixas. Os dados atuais serão substituídos.")
            }
        }
        .alert(item: $feedback) { info in
            Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("OK")))
        }
    }

    private var dateSuffix: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
