import Foundation
import SwiftUI
import WidgetKit

struct CategoryItem: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var colorHex: String

    init(id: UUID = UUID(), name: String, colorHex: String) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }

    var color: Color {
        Color(hex: colorHex)
    }

    static let defaultPalette: [String] = [
        "#22C55E", // Verde
        "#3B82F6", // Azul
        "#F59E0B", // Laranja
        "#A855F7", // Roxo
        "#FACC15", // Amarelo
        "#14B8A6", // Turquesa
        "#EF4444", // Vermelho
        "#EC4899", // Rosa
        "#6366F1", // Índigo
        "#94A3B8"  // Cinza
    ]

    static let defaults: [CategoryItem] = [
        CategoryItem(name: "Alimentação", colorHex: "#22C55E"),
        CategoryItem(name: "Lazer",       colorHex: "#3B82F6"),
        CategoryItem(name: "Transporte",  colorHex: "#F59E0B"),
        CategoryItem(name: "Casa",        colorHex: "#A855F7"),
        CategoryItem(name: "Obra",        colorHex: "#FACC15"),
        CategoryItem(name: "Mercado",     colorHex: "#14B8A6"),
        CategoryItem(name: "Saúde",       colorHex: "#EF4444"),
        CategoryItem(name: "Outros",      colorHex: "#94A3B8")
    ]
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (148, 163, 184)
        }
        self.init(
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0
        )
    }
}

struct Expense: Identifiable, Codable {
    let id: UUID
    var title: String
    var amount: Double
    var date: Date
    var category: String
    let installmentGroupID: UUID?
    var recurringRuleID: UUID? = nil

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        date: Date = Date(),
        category: String = "Outros",
        installmentGroupID: UUID? = nil,
        recurringRuleID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.date = date
        self.category = category
        self.installmentGroupID = installmentGroupID
        self.recurringRuleID = recurringRuleID
    }
}

struct RecurringExpense: Identifiable, Codable {
    let id: UUID
    var title: String
    var amount: Double
    var category: String
    var nextDate: Date
    var dayOfMonth: Int

    init(id: UUID = UUID(), title: String, amount: Double, category: String, firstDate: Date) {
        self.id = id
        self.title = title
        self.amount = amount
        self.category = category
        self.nextDate = firstDate
        self.dayOfMonth = Calendar.current.component(.day, from: firstDate)
    }

    static func nextOccurrence(after date: Date, day: Int, calendar: Calendar = .current) -> Date? {
        guard let monthStart = calendar.dateInterval(of: .month, for: date)?.start,
              let nextStart = calendar.date(byAdding: .month, value: 1, to: monthStart),
              let days = calendar.range(of: .day, in: .month, for: nextStart) else { return nil }
        return calendar.date(byAdding: .day, value: min(max(1, day), days.count) - 1, to: nextStart)
    }
}

struct DailyExpenseSummary: Identifiable {
    let date: Date
    let day: Int
    let expenses: [Expense]
    var id: Date { date }
    var total: Double { expenses.reduce(0) { $0 + $1.amount } }
}

struct FutureExpenseEntry: Identifiable {
    enum Kind: Equatable {
        case installment, recurring, other
    }

    let id: UUID
    let title: String
    let category: String
    let amount: Double
    let date: Date
    let kind: Kind
    let isProjected: Bool
}

struct FutureMonthSummary: Identifiable {
    let month: Date
    let entries: [FutureExpenseEntry]
    var id: Date { month }
    var total: Double { entries.reduce(0) { $0 + $1.amount } }
    var installmentTotal: Double { entries.filter { $0.kind == .installment }.reduce(0) { $0 + $1.amount } }
}

struct MonthlyForecast: Identifiable {
    let month: Date
    let installments: Double
    let recurring: Double
    let other: Double
    let limit: Double
    var id: Date { month }
    var total: Double { installments + recurring + other }
    var remaining: Double { limit - total }
}

struct CategoryBudgetStatus: Identifiable {
    let name: String
    let spent: Double
    let limit: Double
    var id: String { name }
    var progress: Double { limit > 0 ? spent / limit : 0 }
    var threshold: Int {
        if progress >= 1 { return 100 }
        if progress >= 0.9 { return 90 }
        if progress >= 0.75 { return 75 }
        return 0
    }
}

struct BudgetBackup: Codable {
    let version: Int
    let createdAt: Date
    let limit: Double
    let expenses: [Expense]
    let categories: [CategoryItem]
    let recurringExpenses: [RecurringExpense]
    let categoryLimits: [String: Double]
    // Missing in backups from build 27–30: planned values remain saved but inactive.
    var enabledCategoryLimits: Set<String>? = nil
}

enum BudgetImportError: LocalizedError {
    case unsupportedVersion
    case invalidData
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "Esta versão do backup não é compatível."
        case .invalidData: return "O arquivo contém informações inválidas ou duplicadas. Seus dados não foram alterados."
        }
    }
}

final class BudgetStore: ObservableObject {
    private static let limitKey = "monthly_limit"
    private static let expensesKey = "monthly_expenses_v2"
    private static let categoriesKey = "custom_categories_v1"
    private static let recurringKey = "recurring_expenses_v1"
    private static let categoryLimitsKey = "category_limits_v1"
    private static let enabledCategoryLimitsKey = "enabled_category_limits_v1"
    private static let migratedKey = "budget_storage_migrated_v1"

    private let defaults: UserDefaults
    private let isWidget: Bool
    private let isTesting: Bool
    private var batchUpdating = false

    private static var legacyAppGroupID: String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.controle.gastos"
        let baseBundleID = bundleID.hasSuffix(".widget")
            ? String(bundleID.dropLast(".widget".count))
            : bundleID
        return "group.\(baseBundleID)"
    }

    private static var dynamicAppGroupID: String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.controle.gastos"
        let normalized = bundleID.replacingOccurrences(of: ".widget.", with: ".")
        let appBundle = normalized.hasSuffix(".widget") ? String(normalized.dropLast(7)) : normalized
        return "group.\(appBundle)"
    }

    static var sharedAppGroupID: String? {
        // Only use a suite backed by an authorized container. Sideloading may remove
        // App Groups from the installed app and extension's signing entitlements.
        let original = "group.com.controle.gastos"
        let configured = (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [])
            .filter { $0 == original || $0.hasPrefix(original + ".") }
        let candidates = configured + [original, dynamicAppGroupID]
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }

    static var resolvedAppGroupID: String {
        sharedAppGroupID ?? legacyAppGroupID
    }

    static var hasSharedContainer: Bool { sharedAppGroupID != nil }

    static var hasSharedBudgetSnapshot: Bool {
        guard let group = sharedAppGroupID,
              let suite = UserDefaults(suiteName: group) else { return false }
        return suite.object(forKey: limitKey) != nil || suite.data(forKey: expensesKey) != nil
    }

    var hasWidgetSharing: Bool { Self.hasSharedContainer }

    @Published var limit: Double {
        didSet {
            defaults.set(limit, forKey: Self.limitKey)
            reloadWidgets()
        }
    }

    @Published var expenses: [Expense] {
        didSet {
            if let data = try? JSONEncoder().encode(expenses) {
                defaults.set(data, forKey: Self.expensesKey)
            }
            reloadWidgets()
        }
    }

    @Published var categories: [CategoryItem] {
        didSet {
            if let data = try? JSONEncoder().encode(categories) {
                defaults.set(data, forKey: Self.categoriesKey)
            }
        }
    }

    @Published var recurringExpenses: [RecurringExpense] {
        didSet {
            if let data = try? JSONEncoder().encode(recurringExpenses) {
                defaults.set(data, forKey: Self.recurringKey)
            }
        }
    }

    @Published private(set) var categoryLimits: [String: Double] {
        didSet {
            if let data = try? JSONEncoder().encode(categoryLimits) {
                defaults.set(data, forKey: Self.categoryLimitsKey)
            }
        }
    }

    @Published private(set) var enabledCategoryLimits: Set<String> {
        didSet {
            if let data = try? JSONEncoder().encode(enabledCategoryLimits) {
                defaults.set(data, forKey: Self.enabledCategoryLimitsKey)
            }
        }
    }

    init(defaultsOverride: UserDefaults? = nil, legacyOverrides: [UserDefaults]? = nil, now: Date = Date()) {
        let extensionProcess = Bundle.main.bundleURL.pathExtension == "appex"
        self.isWidget = extensionProcess
        self.isTesting = defaultsOverride != nil
        let groupID = Self.sharedAppGroupID
        let destination = defaultsOverride ?? groupID.flatMap { UserDefaults(suiteName: $0) } ?? UserDefaults.standard
        self.defaults = destination

        // Read legacy storage only inside the host app, and only fill missing keys.
        // Existing values in the destination always take precedence.
        if !extensionProcess && !destination.bool(forKey: Self.migratedKey) {
            var legacy = legacyOverrides ?? []
            if legacyOverrides == nil && defaultsOverride == nil {
                if let oldSuite = UserDefaults(suiteName: Self.resolvedAppGroupID) { legacy.append(oldSuite) }
                if Self.resolvedAppGroupID != Self.legacyAppGroupID,
                   let oldSuite = UserDefaults(suiteName: Self.legacyAppGroupID) { legacy.append(oldSuite) }
                if Self.resolvedAppGroupID != Self.dynamicAppGroupID,
                   let oldSuite = UserDefaults(suiteName: Self.dynamicAppGroupID) { legacy.append(oldSuite) }
                legacy.append(.standard)
            }
            for key in [Self.limitKey, Self.expensesKey, Self.categoriesKey, Self.recurringKey, Self.categoryLimitsKey, Self.enabledCategoryLimitsKey] {
                if destination.object(forKey: key) == nil,
                   let oldValue = legacy.lazy.compactMap({ $0.object(forKey: key) }).first {
                    destination.set(oldValue, forKey: key)
                }
            }
            destination.set(true, forKey: Self.migratedKey)
        }

        let savedLimit = destination.double(forKey: Self.limitKey)
        self.limit = savedLimit.isFinite && savedLimit > 0 ? savedLimit : 2000.0

        func decode<T: Decodable>(_ type: T.Type, key: String, fallback: T) -> T {
            guard let data = destination.data(forKey: key),
                  let decoded = try? JSONDecoder().decode(type, from: data) else { return fallback }
            return decoded
        }
        self.expenses = decode([Expense].self, key: Self.expensesKey, fallback: [])
        let existingCategories = decode([CategoryItem].self, key: Self.categoriesKey, fallback: [])
        self.categories = existingCategories.isEmpty ? CategoryItem.defaults : existingCategories
        self.recurringExpenses = decode([RecurringExpense].self, key: Self.recurringKey, fallback: [])
        let savedCategoryLimits = decode([String: Double].self, key: Self.categoryLimitsKey, fallback: [:])
        self.categoryLimits = savedCategoryLimits
        let validNames = Set((existingCategories.isEmpty ? CategoryItem.defaults : existingCategories).map { $0.name })
        let savedEnabled = decode(Set<String>.self, key: Self.enabledCategoryLimitsKey, fallback: [])
        self.enabledCategoryLimits = Set(savedEnabled.filter { name in
            guard let value = savedCategoryLimits[name] else { return false }
            return validNames.contains(name) && value.isFinite && value > 0
        })

        if !extensionProcess {
            // Persist explicit initial keys so a widget does not confuse a valid
            // new budget with an unavailable/uninitialized shared store.
            if destination.object(forKey: Self.limitKey) == nil {
                destination.set(limit, forKey: Self.limitKey)
            }
            if destination.object(forKey: Self.expensesKey) == nil,
               let data = try? JSONEncoder().encode(expenses) {
                destination.set(data, forKey: Self.expensesKey)
            }
            if destination.object(forKey: Self.categoriesKey) == nil,
               let data = try? JSONEncoder().encode(categories) {
                destination.set(data, forKey: Self.categoriesKey)
            }
            materializeRecurringExpenses(now: now)
        }
    }

    func refreshWidget() { reloadWidgets() }

    private func reloadWidgets() {
        guard !isWidget, !isTesting, !batchUpdating, Self.hasSharedContainer else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: "GastosWidget")
    }

    func color(for categoryName: String) -> Color {
        if let found = categories.first(where: { $0.name == categoryName }) {
            return found.color
        }
        return Color(hex: "#94A3B8")
    }

    // MARK: - Categorias

    func addCategory(name: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !categories.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return
        }
        categories.append(CategoryItem(name: trimmed, colorHex: colorHex))
    }

    func updateCategory(id: UUID, newName: String, newColorHex: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = categories.firstIndex(where: { $0.id == id }),
              !categories.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return
        }
        let oldName = categories[idx].name
        categories[idx].name = trimmed
        categories[idx].colorHex = newColorHex

        if oldName != trimmed {
            var updated = expenses
            for i in updated.indices where updated[i].category == oldName {
                updated[i].category = trimmed
            }
            expenses = updated
            var rules = recurringExpenses
            for i in rules.indices where rules[i].category == oldName { rules[i].category = trimmed }
            recurringExpenses = rules
            let wasEnabled = enabledCategoryLimits.remove(oldName) != nil
            if let oldLimit = categoryLimits.removeValue(forKey: oldName) {
                categoryLimits[trimmed] = oldLimit
                if wasEnabled { setCategoryLimitEnabled(true, for: trimmed) }
            }
        }
    }

    func deleteCategory(id: UUID) {
        guard categories.count > 1 else { return }
        guard let target = categories.first(where: { $0.id == id }) else { return }
        categories.removeAll { $0.id == id }
        categoryLimits.removeValue(forKey: target.name)
        enabledCategoryLimits.remove(target.name)
    }

    // MARK: - Lançamentos

    func expenses(for monthDate: Date) -> [Expense] {
        let cal = Calendar.current
        return expenses
            .filter { cal.isDate($0.date, equalTo: monthDate, toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    func totalSpent(for monthDate: Date) -> Double {
        expenses(for: monthDate).reduce(0) { $0 + $1.amount }
    }

    /// Every calendar day in the selected month, including days without transactions.
    func dailyExpenseSummaries(for monthDate: Date, calendar: Calendar = .current) -> [DailyExpenseSummary] {
        guard let interval = calendar.dateInterval(of: .month, for: monthDate),
              let days = calendar.range(of: .day, in: .month, for: monthDate) else { return [] }
        let monthItems = expenses.filter { $0.date >= interval.start && $0.date < interval.end }
        let grouped = Dictionary(grouping: monthItems) { calendar.startOfDay(for: $0.date) }
        return days.compactMap { day in
            guard let date = calendar.date(byAdding: .day, value: day - days.lowerBound, to: interval.start) else { return nil }
            let start = calendar.startOfDay(for: date)
            let items = (grouped[start] ?? []).sorted { $0.date > $1.date }
            return DailyExpenseSummary(date: start, day: day, expenses: items)
        }
    }

    func categoryTotals(for monthDate: Date) -> [(name: String, color: Color, total: Double)] {
        let monthItems = expenses(for: monthDate)
        var dict: [String: Double] = [:]
        for item in monthItems {
            dict[item.category, default: 0] += item.amount
        }
        return dict
            .map { (name: $0.key, color: color(for: $0.key), total: $0.value) }
            .sorted { $0.total > $1.total }
    }

    func addExpense(
        title: String,
        totalAmount: Double,
        date: Date,
        category: String,
        installments: Int
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = cleanTitle.isEmpty ? category : cleanTitle
        let count = max(1, installments)
        guard totalAmount.isFinite, totalAmount > 0 else { return }
        let partAmount = totalAmount / Double(count)
        var pending = [Expense]()
        let groupID: UUID? = count > 1 ? UUID() : nil
        let cal = Calendar.current

        for i in 0..<count {
            let itemDate = cal.date(byAdding: .month, value: i, to: date) ?? date
            let itemTitle = count > 1 ? "\(baseTitle) (\(i + 1)/\(count))" : baseTitle
            let item = Expense(
                title: itemTitle,
                amount: partAmount,
                date: itemDate,
                category: category,
                installmentGroupID: groupID
            )
            pending.insert(item, at: 0)
        }
        expenses.insert(contentsOf: pending, at: 0)
    }

    func updateExpense(
        id: UUID,
        title: String,
        amount: Double,
        date: Date,
        category: String
    ) {
        guard let idx = expenses.firstIndex(where: { $0.id == id }) else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard amount.isFinite, amount > 0 else { return }
        var updated = expenses
        updated[idx].title = cleanTitle.isEmpty ? category : cleanTitle
        updated[idx].amount = amount
        updated[idx].date = date
        updated[idx].category = category
        expenses = updated
    }

    func deleteExpense(id: UUID) {
        guard let target = expenses.first(where: { $0.id == id }) else { return }

        if let groupID = target.installmentGroupID {
            expenses.removeAll { item in
                item.id == id || (item.installmentGroupID == groupID && item.date >= target.date)
            }
        } else if let targetParsed = parseInstallmentTitle(target.title) {
            expenses.removeAll { item in
                if item.id == id { return true }
                guard item.category == target.category,
                      abs(item.amount - target.amount) < 0.01,
                      item.date >= target.date,
                      let itemParsed = parseInstallmentTitle(item.title) else {
                    return false
                }
                return itemParsed.base == targetParsed.base &&
                       itemParsed.total == targetParsed.total &&
                       itemParsed.index >= targetParsed.index
            }
        } else {
            expenses.removeAll { $0.id == id }
        }
    }

    private func parseInstallmentTitle(_ title: String) -> (base: String, index: Int, total: Int)? {
        guard let openParen = title.lastIndex(of: "("),
              title.hasSuffix(")") else { return nil }
        let inside = title[title.index(after: openParen)..<title.index(before: title.endIndex)]
        let parts = inside.split(separator: "/")
        guard parts.count == 2,
              let idx = Int(parts[0]),
              let total = Int(parts[1]),
              total > 1 else { return nil }
        let base = title[..<openParen].trimmingCharacters(in: .whitespaces)
        return (base, idx, total)
    }

    // MARK: - Despesas recorrentes e previsão

    func addRecurringExpense(title: String, amount: Double, category: String, firstDate: Date, now: Date = Date()) {
        guard amount.isFinite, amount > 0 else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        recurringExpenses.append(RecurringExpense(title: clean.isEmpty ? category : clean, amount: amount, category: category, firstDate: firstDate))
        materializeRecurringExpenses(now: now)
    }

    func updateRecurringExpense(id: UUID, title: String, amount: Double, category: String) {
        guard amount.isFinite, amount > 0,
              let index = recurringExpenses.firstIndex(where: { $0.id == id }) else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var rules = recurringExpenses
        rules[index].title = clean.isEmpty ? category : clean
        rules[index].amount = amount
        rules[index].category = category
        recurringExpenses = rules
    }

    func removeRecurringExpense(id: UUID) {
        // Keep historical occurrences already posted. Only stop future generation.
        recurringExpenses.removeAll { $0.id == id }
    }

    func materializeRecurringExpenses(now: Date = Date()) {
        guard !isWidget, let end = Calendar.current.dateInterval(of: .month, for: now)?.end else { return }
        var updatedRules = recurringExpenses
        var updatedExpenses = expenses
        var changed = false
        for i in updatedRules.indices {
            var rule = updatedRules[i]
            var iterations = 0
            while rule.nextDate < end && iterations < 1200 {
                let date = rule.nextDate
                guard let next = RecurringExpense.nextOccurrence(after: date, day: rule.dayOfMonth),
                      next > date else { break }
                // A posted occurrence is unique per rule and calendar month.
                if !updatedExpenses.contains(where: {
                    $0.recurringRuleID == rule.id && Calendar.current.isDate($0.date, equalTo: date, toGranularity: .month)
                }) {
                    updatedExpenses.append(Expense(title: rule.title, amount: rule.amount, date: date,
                                                  category: rule.category, recurringRuleID: rule.id))
                }
                rule.nextDate = next
                iterations += 1
                changed = true
            }
            updatedRules[i] = rule
        }
        if changed {
            batchUpdating = true
            expenses = updatedExpenses
            recurringExpenses = updatedRules
            batchUpdating = false
            reloadWidgets()
        }
    }

    func forecast(for month: Date) -> MonthlyForecast {
        let items = expenses(for: month)
        let installmentTotal = items.filter { $0.recurringRuleID == nil && ($0.installmentGroupID != nil || parseInstallmentTitle($0.title) != nil) }
            .reduce(0.0) { $0 + $1.amount }
        let postedRecurring = items.filter { $0.recurringRuleID != nil }
            .reduce(0.0) { $0 + $1.amount }
        let other = items.filter { $0.recurringRuleID == nil && $0.installmentGroupID == nil && parseInstallmentTitle($0.title) == nil }
            .reduce(0.0) { $0 + $1.amount }
        let cal = Calendar.current
        let monthInterval = cal.dateInterval(of: .month, for: month)
        let projected = recurringExpenses.filter { rule in
            guard let interval = monthInterval, rule.nextDate < interval.end else { return false }
            return !items.contains { $0.recurringRuleID == rule.id }
        }.reduce(0.0) { $0 + $1.amount }
        return MonthlyForecast(month: monthInterval?.start ?? month, installments: installmentTotal,
                               recurring: postedRecurring + projected, other: other, limit: limit)
    }

    func upcomingForecast(from date: Date = Date(), count: Int = 6) -> [MonthlyForecast] {
        let cal = Calendar.current
        guard let base = cal.dateInterval(of: .month, for: date)?.start else { return [] }
        return (1...max(1, count)).compactMap {
            cal.date(byAdding: .month, value: $0, to: base).map { forecast(for: $0) }
        }
    }

    /// Read-only schedule for today plus the requested number of future months.
    /// Recurring rules are projected without saving new expenses.
    func futureMonths(from date: Date = Date(), count: Int = 6) -> [FutureMonthSummary] {
        let cal = Calendar.current
        let cutoff = cal.startOfDay(for: date)
        guard let base = cal.dateInterval(of: .month, for: cutoff)?.start else { return [] }
        return (0...min(max(count, 1), 24)).compactMap { offset in
            guard let month = cal.date(byAdding: .month, value: offset, to: base),
                  let interval = cal.dateInterval(of: .month, for: month),
                  let days = cal.range(of: .day, in: .month, for: month) else { return nil }

            let items = expenses(for: month)
            var entries = items.filter { $0.date >= cutoff }.map { expense in
                let kind: FutureExpenseEntry.Kind
                if expense.recurringRuleID != nil {
                    kind = .recurring
                } else if expense.installmentGroupID != nil || parseInstallmentTitle(expense.title) != nil {
                    kind = .installment
                } else {
                    kind = .other
                }
                return FutureExpenseEntry(id: expense.id, title: expense.title, category: expense.category,
                                          amount: expense.amount, date: expense.date, kind: kind, isProjected: false)
            }
            for rule in recurringExpenses where rule.nextDate < interval.end {
                // A posted expense for this rule and month takes precedence, even if it is before today.
                guard !items.contains(where: { $0.recurringRuleID == rule.id }) else { continue }
                let occurrence: Date
                if rule.nextDate >= interval.start {
                    occurrence = rule.nextDate
                } else {
                    guard let projectedDate = cal.date(byAdding: .day,
                          value: min(max(1, rule.dayOfMonth), days.count) - 1, to: interval.start) else { continue }
                    occurrence = projectedDate
                }
                guard occurrence >= cutoff && occurrence < interval.end else { continue }
                entries.append(FutureExpenseEntry(id: rule.id, title: rule.title, category: rule.category,
                                                  amount: rule.amount, date: occurrence, kind: .recurring, isProjected: true))
            }
            entries.sort {
                if $0.date == $1.date { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                return $0.date < $1.date
            }
            return FutureMonthSummary(month: interval.start, entries: entries)
        }
    }

    // MARK: - Limites por categoria

    func setCategoryLimit(_ amount: Double?, for name: String) {
        guard categories.contains(where: { $0.name == name }) else { return }
        if let amount = amount {
            guard amount.isFinite && amount > 0 else { return }
            // Saving a planned value is independent from the activation switch.
            categoryLimits[name] = amount
        } else {
            enabledCategoryLimits.remove(name)
            categoryLimits.removeValue(forKey: name)
        }
    }

    func hasValidCategoryLimit(for name: String) -> Bool {
        guard let amount = categoryLimits[name] else { return false }
        return amount.isFinite && amount > 0 && categories.contains(where: { $0.name == name })
    }

    func isCategoryLimitEnabled(for name: String) -> Bool {
        enabledCategoryLimits.contains(name) && hasValidCategoryLimit(for: name)
    }

    func setCategoryLimitEnabled(_ enabled: Bool, for name: String) {
        if enabled && hasValidCategoryLimit(for: name) {
            enabledCategoryLimits.insert(name)
        } else {
            enabledCategoryLimits.remove(name)
        }
    }

    func categoryBudgetStatuses(for month: Date) -> [CategoryBudgetStatus] {
        let totals = Dictionary(grouping: expenses(for: month), by: { $0.category })
        return categoryLimits.compactMap { (name, limit) -> CategoryBudgetStatus? in
            guard isCategoryLimitEnabled(for: name) else { return nil }
            let total = (totals[name] ?? []).reduce(0.0) { $0 + $1.amount }
            return CategoryBudgetStatus(name: name, spent: total, limit: limit)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Backup e exportação

    func makeBackup() -> BudgetBackup {
        BudgetBackup(version: 1, createdAt: Date(), limit: limit, expenses: expenses,
                     categories: categories, recurringExpenses: recurringExpenses, categoryLimits: categoryLimits,
                     enabledCategoryLimits: enabledCategoryLimits)
    }

    func backupData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(makeBackup())
    }

    static func decodeBackup(_ data: Data) throws -> BudgetBackup {
        let backup = try JSONDecoder().decode(BudgetBackup.self, from: data)
        try validateBackup(backup)
        return backup
    }

    static func validateBackup(_ backup: BudgetBackup) throws {
        guard backup.version == 1 else { throw BudgetImportError.unsupportedVersion }
        guard backup.limit.isFinite && backup.limit > 0,
              !backup.categories.isEmpty,
              Set(backup.categories.map { $0.id }).count == backup.categories.count,
              Set(backup.categories.map { $0.name.lowercased() }).count == backup.categories.count,
              backup.categories.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(backup.expenses.map { $0.id }).count == backup.expenses.count,
              backup.expenses.allSatisfy({ $0.amount.isFinite && $0.amount > 0 && $0.date.timeIntervalSinceReferenceDate.isFinite }),
              Set(backup.recurringExpenses.map { $0.id }).count == backup.recurringExpenses.count,
              backup.recurringExpenses.allSatisfy({
                  $0.amount.isFinite && $0.amount > 0 && (1...31).contains($0.dayOfMonth) &&
                  $0.nextDate.timeIntervalSinceReferenceDate.isFinite
              }),
              backup.categoryLimits.values.allSatisfy({ $0.isFinite && $0 > 0 }),
              (backup.enabledCategoryLimits ?? []).allSatisfy({ name in
                  backup.categoryLimits[name] != nil && backup.categories.contains(where: { $0.name == name })
              }) else {
            throw BudgetImportError.invalidData
        }
    }

    func restoreBackup(_ backup: BudgetBackup, now: Date = Date()) throws {
        try Self.validateBackup(backup)
        batchUpdating = true
        limit = backup.limit
        categories = backup.categories
        expenses = backup.expenses
        recurringExpenses = backup.recurringExpenses
        categoryLimits = backup.categoryLimits
        enabledCategoryLimits = backup.enabledCategoryLimits ?? []
        batchUpdating = false
        materializeRecurringExpenses(now: now)
        reloadWidgets()
    }

    static func escapeCSV(_ text: String) -> String {
        // Brazilian spreadsheets use semicolon separators. Escape quotes, line
        // breaks and formulas from arbitrary merchant/category text.
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first
        let safe = first.map { "=+-@".contains($0) } == true ? "'" + text : text
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    func csvData() -> Data {
        var lines = ["Data;Descrição;Categoria;Valor (R$);Tipo"]
        for expense in expenses.sorted(by: { $0.date > $1.date }) {
            let value = String(format: "%.2f", expense.amount).replacingOccurrences(of: ".", with: ",")
            let type = expense.recurringRuleID != nil ? "Recorrente" :
                (expense.installmentGroupID != nil || parseInstallmentTitle(expense.title) != nil ? "Parcelado" : "À vista")
            lines.append([Self.escapeCSV(Self.formatDateShort(expense.date)),
                          Self.escapeCSV(expense.title), Self.escapeCSV(expense.category), value,
                          Self.escapeCSV(type)].joined(separator: ";"))
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    // MARK: - Formatação

    static func formatBRL(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = Locale(identifier: "pt_BR")
        return formatter.string(from: NSNumber(value: value)) ?? "R$ 0,00"
    }

    static func formatDateShort(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: date)
    }

    static func formatMonthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.dateFormat = "LLLL 'de' yyyy"
        let str = formatter.string(from: date)
        return str.prefix(1).uppercased() + str.dropFirst()
    }
}
