import AppIntents
import Foundation

struct PendingApplePayExpense: Identifiable {
    let id = UUID()
    let amountText: String
    let title: String
}

@MainActor
final class PendingIntentRouter: ObservableObject {
    static let shared = PendingIntentRouter()
    @Published var pendingExpense: PendingApplePayExpense? = nil

    func trigger(rawAmount: String, rawDescription: String) {
        let formatted = Self.formatIncomingAmount(rawAmount)
        let cleanTitle = rawDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.pendingExpense = PendingApplePayExpense(amountText: formatted, title: cleanTitle)
    }

    private static func formatIncomingAmount(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let filtered = text.unicodeScalars.filter { allowed.contains($0) }
        var cleaned = String(String.UnicodeScalarView(filtered))

        if cleaned.contains(",") {
            cleaned = cleaned
                .replacingOccurrences(of: ".", with: "")
                .replacingOccurrences(of: ",", with: ".")
        }

        if let parsed = Double(cleaned), parsed > 0 {
            return String(format: "%.2f", parsed).replacingOccurrences(of: ".", with: ",")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct RegisterExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Registrar Gasto"
    static var description = IntentDescription("Abre o Controle de Gastos para confirmar e categorizar uma compra.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Valor")
    var amount: String

    @Parameter(title: "Estabelecimento / Descrição")
    var merchant: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingIntentRouter.shared.trigger(
            rawAmount: amount,
            rawDescription: merchant ?? ""
        )
        return .result()
    }
}

struct GastosShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RegisterExpenseIntent(),
            phrases: [
                "Registrar gasto no \(.applicationName)",
                "Adicionar compra no \(.applicationName)"
            ],
            shortTitle: "Registrar Gasto",
            systemImageName: "creditcard.fill"
        )
    }
}
