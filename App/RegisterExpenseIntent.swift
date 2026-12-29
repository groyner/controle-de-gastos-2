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

struct PendingApplePayExpense: Identifiable, Codable, Equatable {
    let id: UUID
    let amountText: String
    let title: String
    let receivedAt: Date
    let source: String
    let isTest: Bool

    init(id: UUID = UUID(), amountText: String, title: String, receivedAt: Date = Date(),
         source: String = "Atalhos", isTest: Bool = false) {
        self.id = id
        self.amountText = amountText
        self.title = title
        self.receivedAt = receivedAt
        self.source = source
        self.isTest = isTest
    }
}

@MainActor
final class PendingIntentRouter: ObservableObject {
    static let shared = PendingIntentRouter()
    private let defaults: UserDefaults
    private let inboxKey = "wallet_pending_expenses_v1"
    @Published var pendingExpense: PendingApplePayExpense? = nil
    @Published private(set) var queuedExpenses: [PendingApplePayExpense] = []
    @Published private(set) var lastReceivedAt: Date?
    @Published private(set) var lastSource: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        refreshInbox()
    }

    /// A background App Intent writes to the app's own defaults, not the widget group.
    /// Reload at foreground activation and before writes so queued items survive relaunch.
    func refreshInbox() {
        if let data = defaults.data(forKey: inboxKey),
           let items = try? JSONDecoder().decode([PendingApplePayExpense].self, from: data) {
            queuedExpenses = items.sorted { $0.receivedAt > $1.receivedAt }
            if let newest = queuedExpenses.first,
               lastReceivedAt == nil || newest.receivedAt > (lastReceivedAt ?? .distantPast) {
                lastReceivedAt = newest.receivedAt
                lastSource = newest.source
            }
        } else {
            queuedExpenses = []
        }
    }

    private func persistInbox() {
        if let data = try? JSONEncoder().encode(queuedExpenses) {
            defaults.set(data, forKey: inboxKey)
        }
    }

    func trigger(rawAmount: String, rawDescription: String, source: String = "Atalhos",
                 isTest: Bool = false, receivedAt: Date = Date()) {
        let expense = PendingApplePayExpense(
            amountText: WalletAmountParser.formatted(rawAmount),
            title: rawDescription.trimmingCharacters(in: .whitespacesAndNewlines),
            receivedAt: receivedAt, source: source, isTest: isTest
        )
        if isTest {
            lastReceivedAt = receivedAt
            lastSource = source
            pendingExpense = expense
        } else {
            refreshInbox()
            queuedExpenses.insert(expense, at: 0)
            persistInbox()
            lastReceivedAt = receivedAt
            lastSource = source
        }
    }

    func review(_ expense: PendingApplePayExpense) {
        pendingExpense = expense
    }

    func remove(id: UUID) {
        refreshInbox()
        queuedExpenses.removeAll { $0.id == id }
        persistInbox()
    }
}

struct RegisterExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Registrar Gasto"
    static var description = IntentDescription("Guarda a compra para revisar e categorizar quando você abrir o Controle de Gastos.")
    static var openAppWhenRun: Bool = false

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
