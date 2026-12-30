import Foundation
import XCTest
import MapKit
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

    @MainActor
    func testWalletQueuePersistsAcrossLaunchesAndOnlyRemovesReviewedItem() {
        let defaults = freshDefaults()
        let router = PendingIntentRouter(defaults: defaults)
        router.trigger(rawAmount: "15,50", rawDescription: "Padaria", receivedAt: day(2027, 1, 5))
        router.trigger(rawAmount: "32,10", rawDescription: "Mercado", receivedAt: day(2027, 1, 6))
        XCTAssertNil(router.pendingExpense, "Uma compra em segundo plano não deve abrir a confirmação")
        XCTAssertEqual(router.queuedExpenses.count, 2)

        let reloaded = PendingIntentRouter(defaults: defaults)
        XCTAssertEqual(reloaded.queuedExpenses.map(\.title), ["Mercado", "Padaria"])
        XCTAssertEqual(reloaded.queuedExpenses.last?.receivedAt, day(2027, 1, 5))
        let first = reloaded.queuedExpenses[0]
        reloaded.review(first)
        XCTAssertEqual(reloaded.pendingExpense?.id, first.id)
        XCTAssertEqual(reloaded.queuedExpenses.count, 2, "Abrir a confirmação não remove a pendência")
        reloaded.remove(id: first.id)
        XCTAssertEqual(PendingIntentRouter(defaults: defaults).queuedExpenses.map(\.title), ["Padaria"])
        reloaded.trigger(rawAmount: "12,34", rawDescription: "Teste", isTest: true)
        XCTAssertEqual(reloaded.pendingExpense?.isTest, true)
        XCTAssertEqual(PendingIntentRouter(defaults: defaults).queuedExpenses.count, 1)
    }

    func testWalletAmountParserHandlesBrazilianAndEnglishCurrencySafely() {
        XCTAssertEqual(WalletAmountParser.parse("R$ 1.234,56"), 1234.56)
        XCTAssertEqual(WalletAmountParser.parse("BRL 1,234.56"), 1234.56)
        XCTAssertEqual(WalletAmountParser.parse("25,90"), 25.90)
        XCTAssertEqual(WalletAmountParser.parse("25.90"), 25.90)
        XCTAssertEqual(WalletAmountParser.parse("1.234"), 1234)
        XCTAssertEqual(WalletAmountParser.parse("0,50"), 0.5)
        XCTAssertEqual(WalletAmountParser.formatted("1,234.56"), "1234,56")
        XCTAssertNil(WalletAmountParser.parse("-25,90"))
        XCTAssertNil(WalletAmountParser.parse("1,23,4"))
        XCTAssertNil(WalletAmountParser.parse("12.34,56"))
        XCTAssertNil(WalletAmountParser.parse("texto 123"))
        XCTAssertNil(WalletAmountParser.parse("0"))
        XCTAssertNil(WalletAmountParser.parse(""))
    }

    func testCategoryChartStacksAmountsWithoutChangingPeriodTotal() {
        let segments = CategoryChartSegment.grouped([
            (category: "Mercado", amount: 30.0),
            (category: "Casa", amount: 20.0),
            (category: "Mercado", amount: 10.0),
            (category: "Transporte", amount: 25.5),
            (category: "Sem gastos", amount: 0.0)
        ])
        XCTAssertEqual(segments.map(\.category), ["Casa", "Mercado", "Transporte"])
        XCTAssertEqual(segments.map(\.amount), [20, 40, 25.5])
        XCTAssertEqual(segments.map(\.lower), [0, 20, 60])
        XCTAssertEqual(segments.map(\.upper), [20, 60, 85.5])
        XCTAssertEqual(segments.last?.upper, 85.5)
        XCTAssertTrue(CategoryChartSegment.grouped([]).isEmpty)
    }

    @MainActor
    func testOptionalMerchantLookup() async throws {
        let available = CategoryItem.defaults.map(\.name)
        var selection = MerchantCategory(fallback: "Casa")
        selection.update(merchant: "Obra Max", available: available)
        XCTAssertNil(selection.query(enabled: true))
        selection.update(merchant: "Nome 123456", available: available)
        XCTAssertNil(selection.query(enabled: true))
        selection.update(merchant: "Flor do Sul", available: available)
        XCTAssertNil(selection.query(enabled: false))
        let query = try XCTUnwrap(selection.query(enabled: true))
        let result = await MerchantLookup.suggestion(for: query) { name in
            XCTAssertEqual(name, "Flor do Sul")
            return [.init(name: "FLOR DO SUL", kind: .bakery)]
        }
        let answer = try XCTUnwrap(result)
        var accepted = selection
        accepted.apply(answer, for: query, available: available)
        XCTAssertEqual(accepted.name, "Alimentação")
        var edited = selection
        edited.update(merchant: "Cinemark", available: available)
        edited.apply(answer, for: query, available: available)
        XCTAssertEqual(edited.name, "Lazer")
        selection.select("Obra")
        selection.apply(answer, for: query, available: available)
        XCTAssertEqual(selection.name, "Obra")
        let ambiguous = await MerchantLookup.suggestion(for: query) { name in
            [.init(name: name, kind: .cafe), .init(name: name, kind: .hospital)]
        }
        XCTAssertNil(ambiguous)
        let different = await MerchantLookup.suggestion(for: query) { _ in
            [.init(name: "Flor do Norte", kind: .hospital)]
        }
        XCTAssertNil(different)
        let offline = await MerchantLookup.suggestion(for: query) { _ in
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertNil(offline)
    }

    func testMerchantCategorySuggestions() {
        let available = CategoryItem.defaults.map(\.name)
        var category = MerchantCategory(fallback: "Casa")
        let cases = [
            ("POSTO", "Transporte"), ("Posto de gasolina", "Transporte"),
            ("UBER *TRIP", "Transporte"), ("Táxi", "Transporte"), ("99", "Transporte"),
            ("PADARIA São José", "Alimentação"), ("Restaurante", "Alimentação"),
            ("Uber Eats", "Alimentação"), ("Cinemark", "Lazer"), ("CINÉPOLIS", "Lazer"),
            ("Posto de Saúde", "Saúde"), ("Farmácia", "Saúde"), ("iFood Mercado", "Mercado"),
            ("ObraMax", "Obra"), ("OBRA MAX - SP", "Obra"), ("Leroy-Merlin", "Obra"),
            ("Materiais de Construção", "Obra"), ("C&C", "Obra"), ("Correios", "Outros"),
            ("Loja 199", "Casa"), ("Uberlândia", "Casa"), ("Ferramentas", "Casa"),
            ("Mercado Pago", "Casa"), ("Loja desconhecida", "Casa")
        ]
        for (merchant, expected) in cases {
            category.update(merchant: merchant, available: available)
            XCTAssertEqual(category.name, expected, merchant)
        }
        var other = MerchantCategory(fallback: "Lazer")
        other.update(merchant: "Sabesp", available: available)
        XCTAssertEqual(other.name, "Casa")
        category.update(merchant: "Posto de Saúde", available: ["Casa", "Transporte"])
        XCTAssertEqual(category.name, "Casa")
        category.update(merchant: "Obramax", available: available)
        category.update(merchant: "", available: available)
        XCTAssertEqual(category.name, "Obra")
        category.select("Mercado")
        category.update(merchant: "Uber", available: available)
        XCTAssertEqual(category.name, "Mercado")
    }

    func testSidebarReleaseTrajectory() {
        let width: CGFloat = 310
        for opening in [true, false] {
            for distance: CGFloat in [190, 310, 350] {
                var drawer = SidebarPosition(isOpen: !opening)
                var positions = [drawer.visibleWidth(width)]
                for step: CGFloat in [12, 85, distance] {
                    drawer.drag = opening ? step : -step
                    positions.append(drawer.visibleWidth(width))
                }
                let released = drawer.visibleWidth(width)
                drawer.settle(open: opening)
                XCTAssertNil(drawer.drag)
                let target = drawer.visibleWidth(width)
                XCTAssertEqual(target, opening ? width : 0)
                // A saturated drag must not move even one point at release.
                if distance >= width { XCTAssertEqual(released, target) }
                positions.append(target)
                for (before, after) in zip(positions, positions.dropFirst()) {
                    XCTAssertTrue(opening ? after >= before : after <= before)
                }
            }
            var cancelled = SidebarPosition(isOpen: !opening, drag: opening ? 50 : -50)
            cancelled.settle(open: cancelled.isOpen)
            XCTAssertEqual(cancelled.visibleWidth(width), opening ? 0 : width)
        }
    }

    func testSidebarSwipeOpensOnlyFromLeftEdgeAndClosesInReverse() {
        XCTAssertTrue(SidebarSwipe.shouldOpen(startX: 10, translation: CGSize(width: 90, height: 10)))
        XCTAssertFalse(SidebarSwipe.shouldOpen(startX: 100, translation: CGSize(width: 90, height: 10)))
        XCTAssertFalse(SidebarSwipe.shouldOpen(startX: 10, translation: CGSize(width: 75, height: 120)))
        XCTAssertFalse(SidebarSwipe.shouldOpen(startX: 10, translation: CGSize(width: 40, height: 2)))
        XCTAssertFalse(SidebarSwipe.shouldOpen(startX: 10, translation: CGSize(width: -90, height: 2)))
        XCTAssertTrue(SidebarSwipe.shouldClose(translation: CGSize(width: -90, height: 10)))
        XCTAssertFalse(SidebarSwipe.shouldClose(translation: CGSize(width: -75, height: 100)))
        XCTAssertFalse(SidebarSwipe.shouldClose(translation: CGSize(width: 90, height: 10)))

        XCTAssertTrue(SidebarSwipe.canTrack(isOpen: false, startX: 10, translation: CGSize(width: 12, height: 1)))
        XCTAssertFalse(SidebarSwipe.canTrack(isOpen: false, startX: 100, translation: CGSize(width: 12, height: 1)))
        XCTAssertFalse(SidebarSwipe.canTrack(isOpen: false, startX: 10, translation: CGSize(width: 12, height: 40)))
        XCTAssertTrue(SidebarSwipe.canTrack(isOpen: true, startX: 120, translation: CGSize(width: -15, height: 1)))
        XCTAssertEqual(SidebarSwipe.visibleWidth(menuWidth: 300, isOpen: false, translation: 100), 100)
        XCTAssertEqual(SidebarSwipe.visibleWidth(menuWidth: 300, isOpen: false, translation: 350), 300)
        XCTAssertEqual(SidebarSwipe.visibleWidth(menuWidth: 300, isOpen: false, translation: -10), 0)
        XCTAssertEqual(SidebarSwipe.visibleWidth(menuWidth: 300, isOpen: true, translation: -100), 200)
        XCTAssertEqual(SidebarSwipe.visibleWidth(menuWidth: 300, isOpen: true, translation: -350), 0)
    }

    func testFutureHistoryExcludesPastAndProjectsInstallmentsAndRecurringWithoutWriting() {
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        store.addExpense(title: "Compra", totalAmount: 300, date: day(2027, 1, 15), category: "Casa", installments: 3)
        store.addExpense(title: "Passado", totalAmount: 20, date: day(2027, 1, 10), category: "Casa", installments: 1)
        store.addExpense(title: "Hoje", totalAmount: 10, date: day(2027, 1, 16), category: "Casa", installments: 1)
        store.addRecurringExpense(title: "Internet", amount: 120, category: "Casa",
                                  firstDate: day(2027, 1, 31), now: day(2027, 1, 1))
        let originalCount = store.expenses.count
        let months = store.futureMonths(from: day(2027, 1, 16), count: 2)
        XCTAssertEqual(months.count, 3)
        XCTAssertEqual(months[0].total, 130, accuracy: 0.001)
        XCTAssertEqual(months[0].installmentTotal, 0, accuracy: 0.001)
        XCTAssertEqual(months[1].total, 220, accuracy: 0.001)
        XCTAssertEqual(months[1].installmentTotal, 100, accuracy: 0.001)
        XCTAssertEqual(months[2].total, 220, accuracy: 0.001)
        XCTAssertEqual(months[1].entries.last?.date, day(2027, 2, 28))
        XCTAssertEqual(months[1].entries.last?.isProjected, true)
        XCTAssertEqual(months[1].total, store.forecast(for: day(2027, 2, 1)).total, accuracy: 0.001)
        XCTAssertEqual(store.expenses.count, originalCount)

        store.materializeRecurringExpenses(now: day(2027, 2, 1))
        let reloaded = store.futureMonths(from: day(2027, 1, 16), count: 2)
        XCTAssertEqual(reloaded[1].total, 220, accuracy: 0.001)
        XCTAssertEqual(reloaded[1].entries.last?.isProjected, false)
    }

    func testDailyHistoryIncludesEmptyDaysAndOnlySelectedMonth() {
        let store = BudgetStore(defaultsOverride: freshDefaults(), now: day(2028, 2, 1))
        let calendar = Calendar.current
        let morning = day(2028, 2, 2)
        let evening = calendar.date(byAdding: .hour, value: 18, to: morning)!
        store.addExpense(title: "Anterior", totalAmount: 99, date: day(2028, 1, 31), category: "Casa", installments: 1)
        store.addExpense(title: "Manhã", totalAmount: 10, date: morning, category: "Casa", installments: 1)
        store.addExpense(title: "Noite", totalAmount: 15, date: evening, category: "Casa", installments: 1)
        store.addExpense(title: "Último dia", totalAmount: 30, date: day(2028, 2, 29), category: "Casa", installments: 1)
        store.addExpense(title: "Próximo", totalAmount: 75, date: day(2028, 3, 1), category: "Casa", installments: 1)

        let summaries = store.dailyExpenseSummaries(for: day(2028, 2, 15))
        XCTAssertEqual(summaries.map(\.day), Array(1...29))
        XCTAssertEqual(summaries[0].total, 0)
        XCTAssertEqual(summaries[1].total, 25, accuracy: 0.001)
        XCTAssertEqual(summaries[1].expenses.map(\.title), ["Noite", "Manhã"])
        XCTAssertEqual(summaries.last?.total, 30)
        XCTAssertEqual(summaries.reduce(0) { $0 + $1.total }, store.totalSpent(for: day(2028, 2, 1)), accuracy: 0.001)
        XCTAssertEqual(store.dailyExpenseSummaries(for: day(2027, 2, 1)).count, 28)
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
        store.setCategoryLimitEnabled(true, for: category.name)
        store.addExpense(title: "A", totalAmount: 75, date: day(2027, 1, 5), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 75)
        store.addExpense(title: "B", totalAmount: 15, date: day(2027, 1, 6), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 90)
        store.addExpense(title: "C", totalAmount: 10, date: day(2027, 1, 7), category: category.name, installments: 1)
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.threshold, 100)
        store.updateCategory(id: category.id, newName: "Renomeada", newColorHex: category.colorHex)
        XCTAssertEqual(store.categoryLimits["Renomeada"], 100)
        XCTAssertNil(store.categoryLimits[category.name])
        XCTAssertTrue(store.isCategoryLimitEnabled(for: "Renomeada"))
        XCTAssertFalse(store.enabledCategoryLimits.contains(category.name))
        XCTAssertEqual(store.categoryBudgetStatuses(for: day(2027, 1, 1)).first?.spent, 100)
    }

    func testBackupRoundTripAndRejectInvalidBeforeMutation() throws {
        let source = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        source.limit = 2500
        source.addExpense(title: "Gasto", totalAmount: 80, date: day(2027, 1, 10), category: "Mercado", installments: 1)
        source.addRecurringExpense(title: "Mensalidade", amount: 130, category: "Casa",
                                   firstDate: day(2027, 1, 20), now: day(2027, 1, 1))
        source.setCategoryLimit(500, for: "Mercado")
        source.setCategoryLimitEnabled(true, for: "Mercado")
        source.setCategoryLimit(300, for: "Casa")
        let backup = try BudgetStore.decodeBackup(source.backupData())
        let target = BudgetStore(defaultsOverride: freshDefaults(), now: day(2027, 1, 1))
        try target.restoreBackup(backup, now: day(2027, 1, 1))
        XCTAssertEqual(target.limit, 2500)
        XCTAssertEqual(Set(target.expenses.map { $0.id }), Set(source.expenses.map { $0.id }))
        XCTAssertEqual(target.recurringExpenses.first?.amount, 130)
        XCTAssertEqual(target.categoryLimits["Mercado"], 500)
        XCTAssertTrue(target.isCategoryLimitEnabled(for: "Mercado"))
        XCTAssertEqual(target.categoryLimits["Casa"], 300)
        XCTAssertFalse(target.isCategoryLimitEnabled(for: "Casa"))
        let invalid = BudgetBackup(version: 1, createdAt: Date(), limit: 9000,
                                   expenses: backup.expenses + backup.expenses,
                                   categories: backup.categories,
                                   recurringExpenses: backup.recurringExpenses,
                                   categoryLimits: backup.categoryLimits)
        XCTAssertThrowsError(try target.restoreBackup(invalid))
        XCTAssertEqual(target.limit, 2500)
        XCTAssertEqual(target.expenses.count, 2)
    }

    func testCategoryLimitActivationIsIndependentAndPersists() throws {
        let defaults = freshDefaults()
        let now = day(2027, 1, 1)
        let store = BudgetStore(defaultsOverride: defaults, now: now)
        let category = store.categories.first!
        XCTAssertFalse(store.isCategoryLimitEnabled(for: category.name))
        store.setCategoryLimitEnabled(true, for: category.name)
        XCTAssertFalse(store.isCategoryLimitEnabled(for: category.name), "Cannot enable before a valid value")
        store.setCategoryLimit(100, for: category.name)
        store.addExpense(title: "Teste", totalAmount: 95, date: now, category: category.name, installments: 1)
        XCTAssertEqual(store.categoryLimits[category.name], 100)
        XCTAssertFalse(store.isCategoryLimitEnabled(for: category.name), "Saving does not enable")
        XCTAssertTrue(store.categoryBudgetStatuses(for: now).isEmpty)
        store.setCategoryLimitEnabled(true, for: category.name)
        XCTAssertEqual(store.categoryBudgetStatuses(for: now).first?.threshold, 90)

        let reloaded = BudgetStore(defaultsOverride: defaults, now: now)
        XCTAssertTrue(reloaded.isCategoryLimitEnabled(for: category.name))
        XCTAssertEqual(reloaded.categoryLimits[category.name], 100)
        reloaded.setCategoryLimitEnabled(false, for: category.name)
        reloaded.setCategoryLimit(150, for: category.name)
        XCTAssertFalse(reloaded.isCategoryLimitEnabled(for: category.name))
        XCTAssertEqual(reloaded.categoryLimits[category.name], 150)
        XCTAssertTrue(reloaded.categoryBudgetStatuses(for: now).isEmpty)

        let disabledReload = BudgetStore(defaultsOverride: defaults, now: now)
        XCTAssertFalse(disabledReload.isCategoryLimitEnabled(for: category.name))
        XCTAssertEqual(disabledReload.categoryLimits[category.name], 150)
        disabledReload.setCategoryLimitEnabled(true, for: category.name)
        disabledReload.setCategoryLimit(nil, for: category.name)
        XCTAssertFalse(disabledReload.isCategoryLimitEnabled(for: category.name))
        XCTAssertNil(disabledReload.categoryLimits[category.name])

        disabledReload.setCategoryLimit(200, for: category.name)
        disabledReload.setCategoryLimitEnabled(true, for: category.name)
        disabledReload.deleteCategory(id: category.id)
        XCTAssertNil(disabledReload.categoryLimits[category.name])
        XCTAssertFalse(disabledReload.enabledCategoryLimits.contains(category.name))
    }

    func testLegacyCategoryLimitsRemainSavedButDisableOnFirstUpgradeAndRestore() throws {
        let now = day(2027, 1, 1)
        let defaults = freshDefaults()
        defaults.set(try JSONEncoder().encode(["Mercado": 100.0]), forKey: "category_limits_v1")
        let migrated = BudgetStore(defaultsOverride: defaults, now: now)
        XCTAssertEqual(migrated.categoryLimits["Mercado"], 100)
        XCTAssertFalse(migrated.isCategoryLimitEnabled(for: "Mercado"))
        XCTAssertTrue(migrated.categoryBudgetStatuses(for: now).isEmpty)

        // Legacy app backup JSON contains amounts, but has no activation field.
        let oldBackup = BudgetBackup(version: 1, createdAt: now, limit: 2000,
                                    expenses: [], categories: migrated.categories,
                                    recurringExpenses: [], categoryLimits: ["Mercado": 100.0])
        let decoded = try BudgetStore.decodeBackup(JSONEncoder().encode(oldBackup))
        XCTAssertNil(decoded.enabledCategoryLimits)
        migrated.setCategoryLimitEnabled(true, for: "Mercado")
        try migrated.restoreBackup(decoded, now: now)
        XCTAssertEqual(migrated.categoryLimits["Mercado"], 100)
        XCTAssertFalse(migrated.isCategoryLimitEnabled(for: "Mercado"))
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
