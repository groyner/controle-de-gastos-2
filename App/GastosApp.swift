import SwiftUI

@main
struct GastosApp: App {
    @StateObject private var store = BudgetStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.materializeRecurringExpenses()
                        store.refreshWidget()
                        Task { @MainActor in BudgetAlertManager.evaluate(store.categoryBudgetStatuses(for: Date())) }
                    }
                }
        }
    }
}
