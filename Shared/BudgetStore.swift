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
    static let appGroupID = "group.com.controle.gastos"
    private let limitKey = "monthly_limit"
    private let expensesKey = "monthly_expenses_v2"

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

    func expenses(for monthDate: Date) -> [Expense]
