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

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        date: Date = Date(),
        category: String = "Outros",
        installmentGroupID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.date = date
        self.category = category
        self.installmentGroupID = installmentGroupID
    }
}

final class BudgetStore: ObservableObject {
    private let limitKey = "monthly_limit"
    private let expensesKey = "monthly_expenses_v2"
    private let categoriesKey = "custom_categories_v1"

    private let defaults: UserDefaults

    static var resolvedAppGroupID: String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.controle.gastos"
        let baseBundleID = bundleID.hasSuffix(".widget")
            ? String(bundleID.dropLast(".widget".count))
            : bundleID
        let dynamicGroup = "group.\(baseBundleID)"

        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: dynamicGroup) != nil {
            return dynamicGroup
        }
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.controle.gastos") != nil {
            return "group.com.controle.gastos"
        }
        return dynamicGroup
    }

    @Published var limit: Double {
        didSet {
            defaults.set(limit, forKey: limitKey)
            reloadWidgets()
        }
    }

    @Published var expenses: [Expense] {
        didSet {
            if let data = try? JSONEncoder().encode(expenses) {
                defaults.set(data, forKey: expensesKey)
            }
            reloadWidgets()
        }
    }

    @Published var categories: [CategoryItem] {
        didSet {
            if let data = try? JSONEncoder().encode(categories) {
                defaults.set(data, forKey: categoriesKey)
            }
        }
    }

    init() {
        self.defaults = UserDefaults(suiteName: Self.resolvedAppGroupID) ?? .standard
        let savedLimit = defaults.double(forKey: limitKey)
        self.limit = savedLimit > 0 ? savedLimit : 2000.0

        if let data = defaults.data(forKey: expensesKey),
           let decoded = try? JSONDecoder().decode([Expense].self, from: data) {
            self.expenses = decoded
        } else {
            self.expenses = []
        }

        if let data = defaults.data(forKey: categoriesKey),
           let decoded = try? JSONDecoder().decode([CategoryItem].self, from: data),
           !decoded.isEmpty {
            self.categories = decoded
        } else {
            self.categories = CategoryItem.defaults
        }
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: "GastosWidget")
        WidgetCenter.shared.reloadAllTimelines()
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
              let idx = categories.firstIndex(where: { $0.id == id }) else {
            return
        }
        let oldName = categories[idx].name
        categories[idx].name = trimmed
        categories[idx].colorHex = newColorHex

        if oldName != trimmed {
            for i in expenses.indices where expenses[i].category == oldName {
                expenses[i].category = trimmed
            }
        }
    }

    func deleteCategory(id: UUID) {
        guard categories.count > 1 else { return }
        categories.removeAll { $0.id == id }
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
        let partAmount = totalAmount / Double(count)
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
            expenses.insert(item, at: 0)
        }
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
        expenses[idx].title = cleanTitle.isEmpty ? category : cleanTitle
        expenses[idx].amount = amount
        expenses[idx].date = date
        expenses[idx].category = category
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
