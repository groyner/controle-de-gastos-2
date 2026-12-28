import Foundation
import WidgetKit

struct Expense: Identifiable, Codable {
    let id: UUID
    let title: String
    let amount: Double
    let date: Date

    init(id: UUID = UUID(), title: String, amount: Double, date: Date = Date()) {
        self.id = id
        self.title = title
        self.amount = amount
        self.date = date
    }
}

final class BudgetStore: ObservableObject {
    static let appGroupID = "group.com.controle.gastos"
    private let limitKey = "monthly_limit"
    private let expensesKey = "monthly_expenses"

    private let defaults: UserDefaults

    @Published var limit: Double {
        didSet {
            defaults.set(limit, forKey: limitKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    @Published var expenses: [Expense] {
        didSet {
            if let data = try? JSONEncoder().encode(expenses) {
                defaults.set(data, forKey: expensesKey)
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    init() {
        self.defaults = UserDefaults(suiteName: Self.appGroupID) ?? .standard
        let savedLimit = defaults.double(forKey: limitKey)
        self.limit = savedLimit > 0 ? savedLimit : 2000.0

        if let data = defaults.data(forKey: expensesKey),
           let decoded = try? JSONDecoder().decode([Expense].self, from: data) {
            self.expenses = decoded
        } else {
            self.expenses = []
        }
    }

    var totalSpent: Double {
        expenses.reduce(0) { $0 + $1.amount }
    }

    var remaining: Double {
        limit - totalSpent
    }

    var progress: Double {
        guard limit > 0 else { return 0 }
        return totalSpent / limit
    }

    func addExpense(title: String, amount: Double) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = Expense(title: cleanTitle.isEmpty ? "Gasto" : cleanTitle, amount: amount)
        expenses.insert(item, at: 0)
    }

    func deleteExpense(at offsets: IndexSet) {
        expenses.remove(atOffsets: offsets)
    }

    func resetMonth() {
        expenses.removeAll()
    }

    static func formatBRL(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = Locale(identifier: "pt_BR")
        return formatter.string(from: NSNumber(value: value)) ?? "R$ 0,00"
    }
}
