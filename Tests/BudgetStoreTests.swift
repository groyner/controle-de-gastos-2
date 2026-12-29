import Foundation
import XCTest
@testable import ControleDeGastos

final class BudgetStoreTests: XCTestCase {
    private var domains = [String]()

    private func freshDefaults() -> UserDefaults {
        let name = "GastosTests.\(UUID().uuidString)"
        domains.append(name)
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    override func tearDown() {
        for domain in domains { UserDefaults.standard.removePersistentDomain(forName: domain) }
        domains.removeAll()
        super.tearDown()
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testLegacyMigrationPreservesExpensesAndLimitAndDoesNotOverwriteNewData() throws {
        let old = freshDefaults()
        let target = freshDefaults()
        let initial = Expense(title: "Mercado", amount: 42.5, date: day(2026, 12, 10), category: "Mercado")
        old.set(3400.0, forKey: "monthly_limit")
        old.set(try JSONEncoder().encode([initial]), forKey: "monthly_expenses_v2")
        old.set(try JSONEncoder().encode([CategoryItem(name: "Mercado", colorHex: "#22C55E")]), forKey: "custom_categories_v1")

        let store = BudgetStore(defaultsOverride: target, legacyOverrides: [old], now: day(2026, 12, 28))
        XCTAssertEqual(store.limit, 3400)
        XCTAssertEqual(store.expenses.first?.id, initial.id)
        XCTAssertEqual(store.categories.first?.name, "Mercado")
        store.limit = 3900

        let reloaded = BudgetStore(defaultsOverride: target, legacyOverrides: [old], now: day(2026, 12, 28))
        XCTAssertEqual(reloaded.limit, 3900)
        XCTAssertEqual(reloaded.expenses.first?.id, initial.id)
    }

    func testLegacyExpenseJSONWithoutRecurringFieldDecodes() throws {
        let id = UUID()
        let oldJSON = """
        [{"id":"\(id.uuidString)","title":"Legado","amount":10.5,"date":0,"category":"Outros"}]
        """
        let expenses = try JSONDecoder().decode([Expense].self, from: Data(oldJSON.utf8))
        XCTAssertEqual(expenses.first?.id, id)
        XCTAssertNil(expenses.first?.recurringRuleID)
        XCTAssertNil(expenses.first?.installmentGroupID)
    }

    func testRecurringClampsShortMonthAndDoesNotDuplicate() {
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        store.addRecurringExpense(title: "Internet", amount: 120, category: "Casa",
                                  firstDate: day(2027, 1, 31), now: day(2027, 1, 1))
        store.materializeRecurringExpenses(now: day(2027, 2, 1))
        store.materializeRecurringExpenses(now: day(2027, 2, 22))
        store.materializeRecurringExpenses(now: day(2027, 3, 1))
        let dates = store.expenses.sorted { $0.date < $1.date }.map { Calendar.current.component(.day, from: $0.date) }
        XCTAssertEqual(dates, [31, 28, 31])
        XCTAssertEqual(store.expenses.count, 3)
        let id = store.recurringExpenses[0].id
        store.removeRecurringExpense(id: id)
        store.materializeRecurringExpenses(now: day(2027, 4, 1))
        XCTAssertEqual(store.expenses.count, 3, "Encerrar recorrência preserva histórico sem criar novos lançamentos")
    }

    func testForecastCombinesInstallmentsRecurringAndOtherOnce() {
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        store.limit = 1000
        store.addExpense(title: "Compra", totalAmount: 300, date: day(2027, 1, 15), category: "Casa", installments: 3)
        store.addRecurringExpense(title: "Internet", amount: 120, category: "Casa",
                                  firstDate: day(2027, 1, 10), now: day(2027, 1, 1))
        store.addExpense(title: "Planejado", totalAmount: 30, date: day(2027, 2, 15), category: "Outros", installments: 1)
        let forecast = store.forecast(for: day(2027, 2, 1))
        XCTAssertEqual(forecast.installments, 100, accuracy: 0.0001)
        XCTAssertEqual(forecast.recurring, 120, accuracy: 0.0001)
        XCTAssertEqual(forecast.other, 30, accuracy: 0.0001)
        XCTAssertEqual(forecast.remaining, 750, accuracy: 0.0001)
        store.materializeRecurringExpenses(now: day(2027, 2, 1))
        XCTAssertEqual(store.forecast(for: day(2027, 2, 1)).recurring, 120, accuracy: 0.0001)
        XCTAssertEqual(store.upcomingForecast(from: day(2027, 1, 1)).count, 6)
    }

    func testCategoryThresholdsAndRename() {
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        let category = store.categories.first!
        store.setCategoryLimit(100, for: category.name)
        store.addExpense(title: "A", totalAmount: 75, date: day(2027, 1, 5), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 75)
        store.addExpense(title: "B", totalAmount: 15, date: day(2027, 1, 6), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 90)
        store.addExpense(title: "C", totalAmount: 10, date: day(2027, 1, 7), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 100)
        store.updateCategory(id: category.id, newName: "Renomeada", newColorHex: category.colorHex)
        XCTAssertEqual(store.categoryLimits["Renomeada"], 100)
        XCTAssertNil(store.categoryLimits[category.name])
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.spent, 100)
    }

    func testBackupRoundTripAndRejectInvalidBeforeMutation() throws {
        let source = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        source.limit = 2500
        source.addExpense(title: "Gasto", totalAmount: 80, date: day(2027, 1, 10), category: "Mercado", installments: 1)
        source.addRecurringExpense(title: "Mensalidade", amount: 130, category: "Casa",
                                   firstDate: day(2027, 1, 20), now: day(2027, 1, 1))
        source.setCategoryLimit(500, for: "Mercado")
        let backup = try BudgetStore.decodeBackup(source.backupData())
        let target = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        try target.restoreBackup(backup, now: day(2027, 1, 1))
        XCTAssertEqual(target.limit, 2500)
        XCTAssertEqual(Set(target.expenses.map { $0.id }), Set(source.expenses.map { $0.id }))
        XCTAssertEqual(target.recurringExpenses.first?.amount, 130)
        XCTAssertEqual(target.categoryLimits["Mercado"], 500)
        let invalid = BudgetBackup(version: 1, createdAt: Date(), limit: 9000,
                                   expenses: backup.expenses + backup.expenses,
                                   categories: backup.categories,
                                   recurringExpenses: backup.recurringExpenses,
                                   categoryLimits: backup.categoryLimits)
        XCTAssertThrowsError(try target.restoreBackup(invalid))
        XCTAssertEqual(target.limit, 2500)
        XCTAssertEqual(target.expenses.count, 2)
    }

    func testCSVQuotesSemicolonsAndProtectsSpreadsheetFormulas() {
        XCTAssertEqual(BudgetStore.escapeCSV("A;B"), "\"A;B\"")
        XCTAssertEqual(BudgetStore.escapeCSV("A\"B"), "\"A\"\"B\"")
        XCTAssertEqual(BudgetStore.escapeCSV("=1+1"), "\"'=1+1\"")
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        store.addExpense(title: "=A1", totalAmount: 12.5, date: day(2027, 1, 10), category: "Casa", installments: 1)
        let csv = String(decoding: store.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=A1\""))
        XCTAssertTrue(csv.contains(";12,50;"))
    }
}
