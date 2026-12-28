import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: BudgetStore

    @State private var showAddSheet = false
    @State private var showLimitAlert = false
    @State private var showResetAlert = false

    @State private var newAmountText = ""
    @State private var newTitleText = ""
    @State private var newLimitText = ""

    private var statusColor: Color {
        if store.progress >= 1.0 { return .red }
        if store.progress >= 0.75 { return .yellow }
        return .green
    }

    var body: some View {
        NavigationStack {
            List {
                // Resumo do Limite
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Consumido do Limite")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(round(store.progress * 100)))%")
                                .font(.subheadline.bold())
                                .foregroundStyle(statusColor)
                        }

                        Text(BudgetStore.formatBRL(store.totalSpent))
                            .font(.system(size: 32, weight: .bold, design: .rounded))

                        ProgressView(value: min(store.progress, 1.0))
                            .tint(statusColor)
                            .scaleEffect(x: 1, y: 1.8, anchor: .center)

                        HStack {
                            Text("Limite: \(BudgetStore.formatBRL(store.limit))")
                            Spacer()
                            if store.remaining >= 0 {
                                Text("Restam \(BudgetStore.formatBRL(store.remaining))")
                            } else {
                                Text("Estourou \(BudgetStore.formatBRL(abs(store.remaining)))")
                                    .foregroundStyle(.red)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                // Histórico de Gastos
                Section("Lançamentos") {
                    if store.expenses.isEmpty {
                        Text("Nenhum gasto registrado.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.expenses) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.body)
                                    Text(item.date.formatted(date: .numeric, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(BudgetStore.formatBRL(item.amount))
                                    .font(.body.weight(.semibold))
                            }
                        }
                        .onDelete(perform: store.deleteExpense)
                    }
                }
            }
            .navigationTitle("Controle de Gastos")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Definir limite") {
                            newLimitText = String(format: "%.2f", store.limit).replacingOccurrences(of: ".", with: ",")
                            showLimitAlert = true
                        }
                        Button("Zerar gastos do mês", role: .destructive) {
                            showResetAlert = true
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newAmountText = ""
                        newTitleText = ""
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                NavigationStack {
                    Form {
                        TextField("Valor (ex: 45,90)", text: $newAmountText)
                            .keyboardType(.decimalPad)
                        TextField("Descrição (opcional)", text: $newTitleText)
                    }
                    .navigationTitle("Novo Gasto")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancelar") { showAddSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Salvar") {
                                if let val = parseValue(newAmountText), val > 0 {
                                    store.addExpense(title: newTitleText, amount: val)
                                    showAddSheet = false
                                }
                            }
                        }
                    }
                }
                .presentationDetents([.height(240)])
            }
            .alert("Limite Mensal", isPresented: $showLimitAlert) {
                TextField("Novo limite (ex: 3000)", text: $newLimitText)
                    .keyboardType(.decimalPad)
                Button("Salvar") {
                    if let val = parseValue(newLimitText), val > 0 {
                        store.limit = val
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Zerar gastos?", isPresented: $showResetAlert) {
                Button("Zerar tudo", role: .destructive) { store.resetMonth() }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Isso apaga todos os lançamentos atuais mantendo seu limite.")
            }
        }
    }

    private func parseValue(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
        return Double(cleaned)
    }
}
