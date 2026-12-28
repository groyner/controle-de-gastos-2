import Foundation
import SwiftUI
import WidgetKit

enum ExpenseCategory: String, CaseIterable, Codable, Identifiable {
    case alimentacao = "Alimentação"
    case lazer = "Lazer"
    case transporte = "Transporte"
    case casa = "Casa"
    case obra = "Obra"
    case mercado = "Mercado"
    case saude = "Saúde"
    case outros = "Outros"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .alimentacao: return Color(red: 34/255, green: 197/255, blue: 94/255)   // Verde
        case .lazer:       return Color(red: 59/255, green: 130/255, blue: 246/255)  // Azul
        case .transporte:  return Color(red: 245/255, green: 158/255, blue: 11/255)  // Laranja
        case .casa:        return Color(red: 168/255, green: 85/255, blue: 247/255)  // Roxo
        case .obra:        return Color(red: 250/255, green: 204/255, blue: 21/255)  // Amarelo
        case .mercado:     return Color(red: 20/255, green: 184/255, blue: 166/255)  // Turquesa
        case .saude:       return Color(red: 239/255, green: 68/255, blue: 68/255)   // Vermelho
        case .outros:      return Color(red: 148/255, green: 163/255, blue: 184/255) // Cinza
        }
    }
}

struct Expense: Identifiable, Codable {
    let id: UUID
    let title: String
    let amount: Double
    let date: Date
    let category: ExpenseCategory
    let installmentGroupID: UUID?

    init(
        id: UUID = UUID(),
        title: String,
        amount: Double,
        date: Date = Date(),
        category: ExpenseCategory = .outros,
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
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: "GastosWidget")
        WidgetCenter.shared.reloadAllTimelines()
    }

    func expenses(for monthDate: Date) -> [Expense] {
        let cal = Calendar.current
        return expenses
            .filter { cal.isDate($0.date, equalTo: monthDate, toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    func totalSpent(for monthDate: Date) -> Double {
        expenses(for: monthDate).reduce(0) { $0 + $1.amount }
    }

    func categoryTotals(for monthDate: Date) -> [(category: ExpenseCategory, total: Double)] {
        let monthItems = expenses(for: monthDate)
        var dict: [ExpenseCategory: Double] = [:]
        for item in monthItems {
            dict[item.category, default: 0] += item.amount
        }
        return dict
            .map { (category: $0.key, total: $0.value) }
            .sorted { $0.total > $1.total }
    }

    func addExpense(
        title: String,
        totalAmount: Double,
        date: Date,
        category: ExpenseCategory,
        installments: Int
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = cleanTitle.isEmpty ? category.rawValue : cleanTitle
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
