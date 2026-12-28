import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: BudgetStore

    @State private var selectedMonth: Date = Date()
    @State private var amountText: String = ""
    @State private var descriptionText: String = ""
    @State private var selectedCategory: ExpenseCategory = .alimentacao
    @State private var selectedDate: Date = Date()
    @State private var installments: Int = 1

    @State private var confirmingDeleteID: UUID? = nil
    @State private var showLimitAlert = false
    @State private var newLimitText = ""
    @FocusState private var focusedField: Bool

    private let bgColor = Color(red: 13/255, green: 17/255, blue: 28/255)
    private let cardColor = Color(red: 24/255, green: 30/255, blue: 48/255)
    private let borderColor = Color.white.opacity(0.10)
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)

    private let installmentOptions = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 18, 24]

    private var monthExpenses: [Expense] {
        store.expenses(for: selectedMonth)
    }

    private var monthTotal: Double {
        store.totalSpent(for: selectedMonth)
    }

    private var categoryBreakdown: [(category: ExpenseCategory, total: Double)] {
        store.categoryTotals(for: selectedMonth)
    }

    private var limitProgress: Double {
        guard store.limit > 0 else { return 0 }
        return monthTotal / store.limit
    }

    var body: some View {
        ZStack {
            bgColor.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    // Cabeçalho de navegação mensal
                    HStack {
                        Button {
                            changeMonth(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 38, height: 38)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(borderColor, lineWidth: 1)
                                )
                        }

                        Spacer()

                        Text(BudgetStore.formatMonthTitle(selectedMonth))
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(Color.white)

                        Spacer()

                        Button {
                            changeMonth(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 38, height: 38)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(borderColor, lineWidth: 1)
                                )
                        }
                    }
                    .padding(.top, 8)

                    // Total do mês + pílula do limite
                    VStack(spacing: 6) {
                        Text(BudgetStore.formatBRL(monthTotal))
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)

                        Button {
                            newLimitText = String(format: "%.2f", store.limit).replacingOccurrences(of: ".", with: ",")
                            showLimitAlert = true
                        } label: {
                            HStack(spacing: 6) {
                                Text("Limite: \(BudgetStore.formatBRL(store.limit))")
                                Text("•")
                                Text("\(Int(round(limitProgress * 100)))%")
                                    .foregroundStyle(
                                        limitProgress >= 1.0 ? Color.red :
                                        limitProgress >= 0.75 ? Color.yellow : Color.green
                                    )
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(cardColor)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(borderColor, lineWidth: 1))
                        }
                    }
                    .padding(.vertical, 6)

                    // Formulário inline
                    VStack(spacing: 10) {
                        // Linha 1: Valor + Categoria
                        HStack(spacing: 10) {
                            TextField("Valor (ex.: 25,90)", text: $amountText)
                                .keyboardType(.decimalPad)
                                .focused($focusedField)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(borderColor, lineWidth: 1)
                                )

                            Menu {
                                ForEach(ExpenseCategory.allCases) { cat in
                                    Button(cat.rawValue) {
                                        selectedCategory = cat
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(selectedCategory.rawValue)
                                        .foregroundStyle(Color.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.6))
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(borderColor, lineWidth: 1)
                                )
                            }
                            .frame(maxWidth: .infinity)
                        }

                        // Linha 2: Descrição
                        TextField("Descrição (opcional)", text: $descriptionText)
                            .focused($focusedField)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(cardColor)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(borderColor, lineWidth: 1)
                            )

                        // Linha 3: Data + Parcelas
                        HStack(spacing: 10) {
                            DatePicker("", selection: $selectedDate, displayedComponents: .date)
                                .labelsHidden()
                                .environment(\.locale, Locale(identifier: "pt_BR"))
                                .tint(accentButton)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(borderColor, lineWidth: 1)
                                )

                            Menu {
                                ForEach(installmentOptions, id: \.self) { count in
                                    Button(count == 1 ? "À vista (1x)" : "\(count)x parcelado") {
                                        installments = count
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(installments == 1 ? "À vista" : "\(installments)x")
                                        .foregroundStyle(Color.white)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption)
                                        .foregroundStyle(Color.white.opacity(0.6))
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .background(cardColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(borderColor, lineWidth: 1)
                                )
                            }
                            .frame(width: 120)
                        }

                        // Botão Adicionar
                        Button {
                            handleAdd()
                        } label: {
                            Text("Adicionar")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(bgColor)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(accentButton)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }

                    // Seção: Por categoria
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Por categoria")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Color.white)

                        if categoryBreakdown.isEmpty {
                            Text("Sem gastos neste mês.")
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.5))
                        } else {
                            let maxCat = categoryBreakdown.first?.total ?? 1
                            ForEach(categoryBreakdown, id: \.category) { entry in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(entry.category.rawValue)
                                            .font(.subheadline)
                                            .foregroundStyle(Color.white)
                                        Spacer()
                                        Text(BudgetStore.formatBRL(entry.total))
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(Color.white)
                                    }

                                    GeometryReader { geo in
                                        let ratio = max(0.05, entry.total / maxCat)
                                        Capsule()
                                            .fill(entry.category.color)
                                            .frame(width: geo.size.width * ratio, height: 8)
                                    }
                                    .frame(height: 8)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)

                    // Seção: Lançamentos
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Lançamentos")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Color.white)

                        if monthExpenses.isEmpty {
                            Text("Nenhum lançamento registrado.")
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.5))
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(monthExpenses.enumerated()), id: \.element.id) { index, item in
                                    HStack(spacing: 12) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(item.category.color)
                                            .frame(width: 4, height: 42)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .font(.body.weight(.medium))
                                                .foregroundStyle(Color.white)
                                                .lineLimit(1)
                                            Text("\(BudgetStore.formatDateShort(item.date)), \(item.category.rawValue)")
                                                .font(.caption)
                                                .foregroundStyle(Color.white.opacity(0.55))
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if confirmingDeleteID != nil {
                                                withAnimation(.easeInOut(duration: 0.15)) {
                                                    confirmingDeleteID = nil
                                                }
                                            }
                                        }

                                        Spacer()

                                        Text(BudgetStore.formatBRL(item.amount))
                                            .font(.body.weight(.bold))
                                            .foregroundStyle(Color.white)

                                        if confirmingDeleteID == item.id {
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.15)) {
                                                    store.deleteExpense(id: item.id)
                                                    confirmingDeleteID = nil
                                                }
                                            } label: {
                                                Text("Apagar?")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(Color.white)
                                                    .padding(.horizontal, 10)
                                                    .frame(height: 30)
                                                    .background(cardColor)
                                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(borderColor, lineWidth: 1)
                                                    )
                                            }
                                        } else {
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.15)) {
                                                    confirmingDeleteID = item.id
                                                }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundStyle(Color.white.opacity(0.7))
                                                    .frame(width: 30, height: 30)
                                                    .background(cardColor)
                                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(borderColor, lineWidth: 1)
                                                    )
                                            }
                                        }
                                    }
                                    .padding(.vertical, 10)

                                    if index < monthExpenses.count - 1 {
                                        Divider()
                                            .background(Color.white.opacity(0.08))
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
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
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focusedField = false }
            }
        }
    }

    private func changeMonth(by value: Int) {
        confirmingDeleteID = nil
        if let newDate = Calendar.current.date(byAdding: .month, value: value, to: selectedMonth) {
            selectedMonth = newDate
        }
    }

    private func handleAdd() {
        confirmingDeleteID = nil
        guard let value = parseValue(amountText), value > 0 else { return }
        store.addExpense(
            title: descriptionText,
            totalAmount: value,
            date: selectedDate,
            category: selectedCategory,
            installments: installments
        )
        selectedMonth = selectedDate
        amountText = ""
        descriptionText = ""
        installments = 1
        focusedField = false
    }

    private func parseValue(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
        return Double(cleaned)
    }
}
