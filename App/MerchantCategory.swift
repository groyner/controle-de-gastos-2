import Foundation

struct MerchantCategory {
    private let fallback: String
    private(set) var name: String
    private var unresolved: String?
    private var manuallySelected = false

    init(fallback: String) {
        self.fallback = fallback
        name = fallback
    }

    mutating func select(_ category: String) {
        name = category
        manuallySelected = true
        unresolved = nil
    }

    mutating func update(merchant: String, available: [String]) {
        guard !manuallySelected else { return }
        unresolved = nil
        let key = Self.normalize(merchant)
        // Clearing the text alone should not change any other field.
        guard !key.isEmpty else { return }
        let match = merchant.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "C&C" ? "obra" : Self.match(key)
        if match == nil { unresolved = merchant.trimmingCharacters(in: .whitespacesAndNewlines) }
        name = available.first { Self.normalize($0) == match } ?? fallback
    }

    func query(enabled: Bool) -> String? {
        guard enabled, let text = unresolved, (3...80).contains(text.count),
              text.filter({ $0.isLetter }).count >= 3,
              text.allSatisfy({ $0.isLetter || " .&'-".contains($0) }) else { return nil }
        return text
    }

    mutating func apply(_ suggestion: String, for query: String, available: [String]) {
        guard !manuallySelected, unresolved == query,
              let existing = available.first(where: { Self.normalize($0) == Self.normalize(suggestion) })
        else { return }
        name = existing
        unresolved = nil
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    // Normalized phrases. Specific brands and exceptions precede broader terms.
    private static let rules: [(String, [String])] = [
        ("obra", ["obramax", "obra max", "leroy merlin", "telhanorte", "telha norte",
                  "c c casa e construcao", "casa e construcao", "material de construcao",
                  "materiais de construcao", "materiais para construcao", "deposito de materiais",
                  "madeireira", "casa de tintas", "loja de tintas", "cimento", "cimentos",
                  "revestimentos ceramicos", "pisos e revestimentos"]),
        ("saude", ["posto de saude", "posto saude", "posto de coleta", "unidade basica de saude",
                   "farmacia", "farmacias", "drogaria", "drogarias", "drogasil", "droga raia",
                   "drogaraia", "drogaria sao paulo", "clinica", "hospital", "laboratorio",
                   "laboratorios", "odontologia", "dentista"]),
        ("mercado", ["ifood mercado", "ifood mercados", "supermercado", "supermercados",
                     "hipermercado", "minimercado", "mercearia", "hortifruti", "atacadao",
                     "assai atacadista", "carrefour", "pao de acucar", "mercado municipal"]),
        ("alimentacao", ["uber eats", "99 food", "99food", "ifood", "i food", "restaurante",
                         "restaurantes", "padaria", "panificadora", "lanchonete", "cafeteria",
                         "pizzaria", "hamburgueria", "sorveteria", "churrascaria", "confeitaria",
                         "burger king", "mcdonalds", "mc donalds", "starbucks"]),
        ("lazer", ["cinema", "cinemas", "cinemark", "cinepolis", "kinoplex", "teatro",
                   "boliche", "parque de diversoes", "beto carrero", "ingresso com"]),
        ("transporte", ["posto de combustivel", "posto de combustiveis", "auto posto", "autoposto",
                        "posto shell", "posto ipiranga", "posto br", "posto petrobras",
                        "combustivel", "combustiveis", "gasolina", "estacionamento", "estapar",
                        "pedagio", "uber", "taxi", "99taxi", "99pop", "99 pop", "99app", "99 mobilidade", "99 viagem", "99 corrida"]),
        ("casa", ["conta de luz", "energia eletrica", "sabesp", "copasa", "comgas", "gas de cozinha",
                  "condominio", "loja de moveis", "tok stok", "tokstok", "cama mesa e banho"]),
        ("outros", ["correios", "cartorio", "papelaria", "livraria", "kalunga", "centauro",
                    "lojas renner", "riachuelo", "pet shop", "petz", "cobasi"])
    ]

    private static func match(_ key: String) -> String? {
        let text = " " + key + " "
        if ["posto", "99"].contains(key) { return "transporte" }
        if key == "mercado" { return "mercado" }
        return rules.first { rule in
            rule.1.contains { text.contains(" " + $0 + " ") }
        }?.0
    }
}
