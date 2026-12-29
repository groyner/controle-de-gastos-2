import AppIntents
import Foundation

/// Wallet/Shortcuts can send Brazilian or English formatted amounts.
/// Reject ambiguous malformed input instead of silently changing the amount.
enum WalletAmountParser {
    static func parse(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: "R$", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "BRL", with: "", options: .caseInsensitive)
            .filter { !$0.isWhitespace }
        guard !cleaned.isEmpty, cleaned.allSatisfy({ "0123456789.,".contains($0) }) else { return nil }

        func validGroups(_ parts: [Substring]) -> Bool {
            guard let first = parts.first, (1...3).contains(first.count) else { return false }
            return parts.dropFirst().allSatisfy { $0.count == 3 }
        }

        let hasComma = cleaned.contains(",")
        let hasDot = cleaned.contains(".")
        var normalized = cleaned
        if hasComma && hasDot {
            guard let decimal = cleaned.last(where: { $0 == "." || $0 == "," }) else { return nil }
            let grouping: Character = decimal == "." ? "," : "."
            let decimalParts = cleaned.split(separator: decimal, omittingEmptySubsequences: false)
            guard decimalParts.count == 2, (1...2).contains(decimalParts[1].count),
                  decimalParts[1].allSatisfy({ $0.isNumber }) else { return nil }
            let groups = decimalParts[0].split(separator: grouping, omittingEmptySubsequences: false)
            guard validGroups(groups), groups.allSatisfy({ $0.allSatisfy { $0.isNumber } }) else { return nil }
            normalized = groups.joined() + "." + String(decimalParts[1])
        } else if hasComma || hasDot {
            let separator: Character = hasComma ? "," : "."
            let parts = cleaned.split(separator: separator, omittingEmptySubsequences: false)
            if parts.count == 2, (1...2).contains(parts[1].count) {
                normalized = (parts[0].isEmpty ? "0" : String(parts[0])) + "." + String(parts[1])
            } else {
                guard parts.count >= 2, validGroups(parts) else { return nil }
                normalized = parts.joined()
            }
        }
        guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
        return value
    }

    static func formatted(_ raw: String) -> String {
        guard let amount = parse(raw) else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount).replacingOccurrences(of: ".", with: ",")
    }
}

struct PendingApplePayExpense: Identifiable {
    let id = UUID()
    let amountText: String
    let title: String
    let isTest: Bool
}

@MainActor
final class PendingIntentRouter: ObservableObject {
    static let shared = PendingIntentRouter()
    @Published var pendingExpense: PendingApplePayExpense? = nil
    @Published private(set) var lastReceivedAt: Date?
    @Published private(set) var lastSource: String?

    func trigger(rawAmount: String, rawDescription: String, source: String = "Atalhos", isTest: Bool = false) {
        let formatted = WalletAmountParser.formatted(rawAmount)
        let cleanTitle = rawDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        lastReceivedAt = Date()
        lastSource = source
        self.pendingExpense = PendingApplePayExpense(amountText: formatted, title: cleanTitle, isTest: isTest)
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

    static var parameterSummary: some ParameterSummary {
        Summary("Registrar gasto de \(\.$amount) em \(\.$merchant)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingIntentRouter.shared.trigger(
            rawAmount: amount,
            rawDescription: merchant ?? ""
        )
        return .result()
    }
}

/// A preconfigured, harmless App Shortcut for checking that Atalhos can open
/// the app. It never allows the sample transaction to be saved.
struct TestApplePayIntegrationIntent: AppIntent {
    static var title: LocalizedStringResource = "Testar Apple Pay"
    static var description = IntentDescription("Abre uma confirmação de teste sem cadastrar nenhuma despesa.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingIntentRouter.shared.trigger(rawAmount: "12,34", rawDescription: "Teste pelo Atalhos (não salvar)",
                                           source: "Teste pelo Atalhos", isTest: true)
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
        AppShortcut(
            intent: TestApplePayIntegrationIntent(),
            phrases: [
                "Testar Apple Pay no \(.applicationName)",
                "Testar integração no \(.applicationName)"
            ],
            shortTitle: "Testar Apple Pay",
            systemImageName: "checkmark.circle"
        )
    }
}
