import SwiftUI
import AppIntents

struct AppAppearance: DynamicProperty {
    @AppStorage("appearance_oled_black") var oled = false

    var background: Color {
        oled ? .black : Color(red: 13/255, green: 17/255, blue: 28/255)
    }

    var card: Color {
        oled ? Color(white: 0.11) : Color(red: 24/255, green: 30/255, blue: 48/255)
    }
}

struct OLEDListBackground: ViewModifier {
    private var appearance = AppAppearance()

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(appearance.oled ? .hidden : .automatic)
            .background(appearance.oled ? Color.black : Color.clear)
    }
}

/// Restrict opening to a deliberate horizontal swipe from the left edge,
/// so chart interaction and ordinary vertical scrolling do not open the drawer.
enum SidebarSwipe {
    static func shouldOpen(startX: CGFloat, translation: CGSize) -> Bool {
        (0...44).contains(startX) && translation.width >= 65 &&
        translation.width > abs(translation.height) * 1.4
    }

    static func shouldClose(translation: CGSize) -> Bool {
        translation.width <= -65 && -translation.width > abs(translation.height) * 1.4
    }

    /// Begin following a deliberate horizontal gesture without waiting
    /// for the larger distance required to commit opening or closing.
    static func canTrack(isOpen: Bool, startX: CGFloat, translation: CGSize) -> Bool {
        guard abs(translation.width) > abs(translation.height) * 1.4 else { return false }
        if isOpen { return translation.width < 0 }
        return (0...44).contains(startX) && translation.width > 0
    }

    static func visibleWidth(menuWidth: CGFloat, isOpen: Bool, translation: CGFloat) -> CGFloat {
        min(max((isOpen ? menuWidth : 0) + translation, 0), menuWidth)
    }
}

// The gesture lifetime must not reset the rendered offset before the snap.
struct SidebarPosition {
    var isOpen = false
    var drag: CGFloat?

    func visibleWidth(_ width: CGFloat) -> CGFloat {
        SidebarSwipe.visibleWidth(menuWidth: width, isOpen: isOpen, translation: drag ?? 0)
    }

    mutating func settle(open: Bool) {
        self = SidebarPosition(isOpen: open)
    }
}

struct ContentView: View {
    @EnvironmentObject var store: BudgetStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var intentRouter = PendingIntentRouter.shared

    @State private var selectedMonth: Date = Date()
    @State private var amountText: String = ""
    @State private var descriptionText: String = ""
    @State private var selectedCategoryName: String = "Alimentação"
    @State private var selectedDate: Date = Date()
    @State private var installments: Int = 1
    @AppStorage("home_expense_form_expanded_v1") private var isExpenseFormExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var confirmingDeleteID: UUID? = nil
    @State private var editingExpense: Expense? = nil
    @State private var showCategoriesSheet = false
    @State private var page: Page = .home
    @AppStorage(MerchantLookup.preference) private var onlineLookup = false
    @State private var drawer = SidebarPosition()
    @GestureState private var gestureActive = false
    @Environment(\.displayScale) private var displayScale
    private var showMenu: Bool { drawer.isOpen }
    @State private var showLimitAlert = false
    @State private var newLimitText = ""
    @FocusState private var focusedField: Bool

    private var appearance = AppAppearance()
    private let borderColor = Color.white.opacity(0.10)
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)

    private enum Page: String, CaseIterable {
        case home = "Início"
        case summary = "Resumo financeiro"
        case planning = "Planejamento"
        case recurring = "Recorrentes"
        case pendingPurchases = "Compras pendentes"
        case applePay = "Apple Pay"

        var icon: String {
            switch self {
            case .home: return "house"
            case .summary: return "chart.bar.xaxis"
            case .planning: return "calendar.badge.clock"
            case .recurring: return "repeat"
            case .pendingPurchases: return "tray.fill"
            case .applePay: return "creditcard.fill"
            }
        }

        var subtitle: String {
            switch self {
            case .home: return "Adicionar e consultar lançamentos"
            case .summary: return "Histórico diário, mensal e categorias"
            case .planning: return "Previsão, limites e backup"
            case .recurring: return "Gerenciar despesas mensais fixas"
            case .pendingPurchases: return "Revisar compras antes de registrar"
            case .applePay: return "Configurar e testar a integração"
            }
        }
    }

    private let installmentOptions = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 18, 24]

    private var monthExpenses: [Expense] {
        store.expenses(for: selectedMonth)
    }

    private var monthTotal: Double {
        store.totalSpent(for: selectedMonth)
    }

    private var categoryBreakdown: [(name: String, color: Color, total: Double)] {
        store.categoryTotals(for: selectedMonth)
    }

    private var limitProgress: Double {
        guard store.limit > 0 else { return 0 }
        let progress = monthTotal / store.limit
        return progress.isFinite ? max(0, progress) : 0
    }

    private var limitProgressColor: Color {
        limitProgress >= 1.0 ? .red : (limitProgress >= 0.75 ? .yellow : .green)
    }

    private var limitPercentText: String {
        String(format: "%.0f%%", limitProgress * 100)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            appearance.background.ignoresSafeArea()

            VStack(spacing: 0) {
                navigationHeader
                switch page {
                case .home:
                    homePage
                case .summary:
                    summaryPage
                case .planning:
                    planningPage
                case .recurring:
                    RecurringExpensesView()
                        .tint(accentButton)
                case .pendingPurchases:
                    PendingPurchasesView()
                case .applePay:
                    ApplePaySetupView()
                }
            }
            .accessibilityHidden(showMenu)
            .allowsHitTesting(!showMenu)

            // Keep the drawer mounted so it can follow the finger continuously.
            GeometryReader { geometry in
                let width = min(310, geometry.size.width * 0.84)
                let visible = drawer.visibleWidth(width)
                let fraction = width > 0 ? Double(visible / width) : 0

                ZStack(alignment: .leading) {
                    Color.black.opacity(0.55 * fraction)
                        .ignoresSafeArea()
                        .onTapGesture { closeMenu() }
                        .accessibilityHidden(true)

                    sidebar
                        .frame(width: width)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .background(appearance.background.ignoresSafeArea(edges: .vertical))
                        .overlay(alignment: .trailing) {
                            Color(red: 52/255, green: 52/255, blue: 58/255)
                                .frame(width: 1 / displayScale)
                                .ignoresSafeArea(edges: .vertical)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        .shadow(color: .black.opacity(0.45 * fraction), radius: 20, x: 8)
                        .offset(x: visible - width)
                        .opacity(visible > 0 ? 1 : 0)
                }
            }
            .allowsHitTesting(showMenu)
            .accessibilityHidden(!showMenu)
            .zIndex(2)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($gestureActive) { _, active, _ in active = true }
                .onChanged { value in
                    guard drawer.drag != nil || SidebarSwipe.canTrack(
                        isOpen: showMenu,
                        startX: value.startLocation.x,
                        translation: value.translation
                    ) else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { drawer.drag = value.translation.width }
                }
                .onEnded { value in
                    guard drawer.drag != nil else { return }
                    let open = showMenu
                        ? !SidebarSwipe.shouldClose(translation: value.translation)
                        : SidebarSwipe.shouldOpen(startX: value.startLocation.x, translation: value.translation)
                    settleMenu(open: open)
                }
        )
        .onChange(of: gestureActive) { _, active in
            // Cancelled gestures skip onEnded. A normal release already cleared drag.
            if !active && drawer.drag != nil { settleMenu(open: showMenu) }
        }
        .onAppear {
            syncSelectedCategory()
            intentRouter.refreshInbox()
            store.materializeRecurringExpenses()
            Task { @MainActor in BudgetAlertManager.evaluate(store.categoryBudgetStatuses(for: Date())) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { intentRouter.refreshInbox() }
        }
        .onChange(of: store.categoryBudgetStatuses(for: Date()).map { "\($0.name)|\($0.threshold)" }) { _, _ in
            Task { @MainActor in BudgetAlertManager.evaluate(store.categoryBudgetStatuses(for: Date())) }
        }
        .onChange(of: store.categories) { _, _ in
            syncSelectedCategory()
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .sheet(item: $intentRouter.pendingExpense) { pending in
            ApplePayConfirmSheet(
                pending: pending,
                defaultCategory: selectedCategoryName,
                onIgnored: { if !pending.isTest { intentRouter.remove(id: pending.id) } }
            ) { savedDate in
                if !pending.isTest { intentRouter.remove(id: pending.id) }
                selectedMonth = savedDate
                page = .pendingPurchases
                drawer.settle(open: false)
            }
            .environmentObject(store)
        }
        .sheet(item: $editingExpense) { expense in
            EditExpenseSheet(expense: expense)
                .environmentObject(store)
        }
        .sheet(isPresented: $showCategoriesSheet) {
            ManageCategoriesSheet()
                .environmentObject(store)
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

    private var navigationHeader: some View {
        HStack(spacing: 12) {
            Button { openMenu() } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Abrir menu")
            .accessibilityHint("Navegar entre as áreas do aplicativo")

            Text(page.rawValue)
                .font(.headline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)

            if page != .pendingPurchases && !intentRouter.queuedExpenses.isEmpty {
                Button {
                    focusedField = false
                    page = .pendingPurchases
                } label: {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .topTrailing) {
                            Text("\(intentRouter.queuedExpenses.count)")
                                .font(.caption2.bold())
                                .foregroundStyle(appearance.background)
                                .padding(4)
                                .background(accentButton, in: Capsule())
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(intentRouter.queuedExpenses.count) compras pendentes")
                .accessibilityHint("Revisar compras recebidas da Carteira")
            } else {
                Color.clear.frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(appearance.background)
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "creditcard.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(accentButton)
                        Text("Bolso")
                            .font(.title2.bold())
                    }
                    Spacer(minLength: 8)
                    Button { closeMenu() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fechar menu")
                }
                Divider()
                Text("NAVEGAÇÃO")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(Page.allCases, id: \.self) { destination in
                    Button {
                        page = destination
                        closeMenu()
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: destination.icon)
                                .font(.system(size: 19, weight: .medium))
                                .frame(width: 24)
                                .foregroundStyle(accentButton)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(destination.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                Text(destination.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if destination == .pendingPurchases && !intentRouter.queuedExpenses.isEmpty {
                                Text("\(intentRouter.queuedExpenses.count)")
                                    .font(.caption.bold())
                                    .foregroundStyle(appearance.background)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(accentButton, in: Capsule())
                                    .accessibilityLabel("\(intentRouter.queuedExpenses.count) pendentes")
                            }
                            if page == destination {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(accentButton)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(page == destination ? appearance.card : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == destination ? .isSelected : [])
                }

                Divider()
                Text("AJUSTES")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Toggle(isOn: appearance.$oled) {
                    Label("Preto OLED", systemImage: "moon.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(accentButton)
                .padding(12)
                .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Consultar estabelecimentos online", isOn: $onlineLookup)
                        .font(.subheadline.weight(.semibold))
                        .tint(accentButton)
                    Text("Se o Bolso não reconhecer a compra, envia apenas o nome do estabelecimento ao Mapas da Apple para sugerir uma categoria.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))

                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                   let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                    Divider()
                    Text("Versão \(version) (\(build))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .foregroundStyle(Color.white)
    }

    private func openMenu() { settleMenu(open: true) }

    private func closeMenu() { settleMenu(open: false) }

    private func settleMenu(open: Bool) {
        if open && !showMenu {
            focusedField = false
            confirmingDeleteID = nil
        }
        withAnimation(.easeInOut(duration: 0.22)) {
            drawer.settle(open: open)
        }
    }

    private var monthNavigation: some View {
        HStack {
            Button {
                changeMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 38, height: 38)
                    .background(appearance.card)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(borderColor, lineWidth: 1)
                    )
            }
            .accessibilityLabel("Mês anterior")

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
                    .background(appearance.card)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(borderColor, lineWidth: 1)
                    )
            }
            .accessibilityLabel("Próximo mês")
        }
        .padding(.top, 8)
    }

    private var monthOverview: some View {
        // Total do mês + pílula e barra do limite
        VStack(spacing: 8) {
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
                    Text(limitPercentText)
                        .foregroundStyle(limitProgressColor)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.65))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(appearance.card)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(borderColor, lineWidth: 1))
            }
            if store.limit > 0 {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(limitProgressColor)
                            .frame(width: geometry.size.width * CGFloat(min(limitProgress, 1)))
                    }
                }
                .frame(height: 5)
                .frame(maxWidth: 220)
                .accessibilityHidden(true) // Percentual já anunciado no botão do limite.
            }
        }
        .padding(.vertical, 6)
    }

    private var collapsibleExpenseForm: some View {
        VStack(spacing: 12) {
            Button {
                if isExpenseFormExpanded { focusedField = false }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) {
                    isExpenseFormExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isExpenseFormExpanded ? "minus.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                    Text("Novo gasto")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(isExpenseFormExpanded ? "Recolher" : "Adicionar")
                        .font(.caption.weight(.medium))
                    Image(systemName: isExpenseFormExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(accentButton)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(appearance.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderColor, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpenseFormExpanded ? "Recolher formulário de novo gasto" : "Adicionar novo gasto")
            .accessibilityValue(isExpenseFormExpanded ? "Expandido" : "Recolhido")

            if isExpenseFormExpanded {
                expenseForm
                    .transition(.opacity)
            }
        }
    }

    private var expenseForm: some View {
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
                    .background(appearance.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(borderColor, lineWidth: 1)
                    )

                Menu {
                    ForEach(store.categories) { cat in
                        Button(cat.name) {
                            selectedCategoryName = cat.name
                        }
                    }
                    Divider()
                    Button {
                        showCategoriesSheet = true
                    } label: {
                        Label("Gerenciar categorias...", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(store.color(for: selectedCategoryName))
                            .frame(width: 8, height: 8)
                        Text(selectedCategoryName)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(appearance.card)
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
                .background(appearance.card)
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
                    .background(appearance.card)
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
                    .background(appearance.card)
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
                    .foregroundStyle(appearance.background)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(accentButton)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var categorySummary: some View {
        // Seção: Por categoria
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Por categoria")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.white)
                Spacer()
                Button {
                    showCategoriesSheet = true
                } label: {
                    Text("Gerenciar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(accentButton)
                }
            }

            if categoryBreakdown.isEmpty {
                Text("Sem gastos neste mês.")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.5))
            } else {
                let maxCat = categoryBreakdown.first?.total ?? 1
                ForEach(categoryBreakdown, id: \.name) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.name)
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
                                .fill(entry.color)
                                .frame(width: geo.size.width * ratio, height: 8)
                        }
                        .frame(height: 8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var expenseList: some View {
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
                                .fill(store.color(for: item.category))
                                .frame(width: 4, height: 42)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Color.white)
                                    .lineLimit(1)
                                Text("\(BudgetStore.formatDateShort(item.date)), \(item.category)")
                                    .font(.caption)
                                    .foregroundStyle(Color.white.opacity(0.55))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if confirmingDeleteID != nil {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        confirmingDeleteID = nil
                                    }
                                } else {
                                    editingExpense = item
                                }
                            }

                            Text(BudgetStore.formatBRL(item.amount))
                                .font(.body.weight(.bold))
                                .foregroundStyle(Color.white)
                                .onTapGesture {
                                    if confirmingDeleteID != nil {
                                        withAnimation(.easeInOut(duration: 0.15)) {
                                            confirmingDeleteID = nil
                                        }
                                    } else {
                                        editingExpense = item
                                    }
                                }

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
                                        .background(appearance.card)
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
                                        .background(appearance.card)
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

    private var homePage: some View {
        ScrollView {
            VStack(spacing: 18) {
                monthNavigation
                monthOverview
                collapsibleExpenseForm
                expenseList
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var summaryPage: some View {
        ScrollView {
            VStack(spacing: 18) {
                monthNavigation
                monthOverview
                BudgetDashboardCard(month: selectedMonth)
                categorySummary
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }

    private var planningPage: some View {
        VStack(spacing: 4) {
            monthNavigation
                .padding(.horizontal, 16)
            BudgetToolsView(month: selectedMonth)
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "controledegastos" else { return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = components.queryItems ?? []

        let rawAmount = items.first(where: { $0.name == "valor" })?.value ?? ""
        let rawDesc = items.first(where: { $0.name == "descricao" })?.value ?? ""

        guard items.contains(where: { $0.name == "valor" || $0.name == "descricao" }) else { return }
        intentRouter.trigger(rawAmount: rawAmount, rawDescription: rawDesc, source: "Link de Atalhos")
    }

    private func syncSelectedCategory() {
        if !store.categories.contains(where: { $0.name == selectedCategoryName }),
           let first = store.categories.first {
            selectedCategoryName = first.name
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
            category: selectedCategoryName,
            installments: installments
        )
        selectedMonth = selectedDate
        amountText = ""
        descriptionText = ""
        installments = 1
        focusedField = false
    }

    private func parseValue(_ text: String) -> Double? {
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let filtered = text.unicodeScalars.filter { allowed.contains($0) }
        var cleaned = String(String.UnicodeScalarView(filtered))

        if cleaned.contains(",") {
            cleaned = cleaned
                .replacingOccurrences(of: ".", with: "")
                .replacingOccurrences(of: ",", with: ".")
        }
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}

// MARK: - Compras pendentes

private struct PendingPurchasesView: View {
    @ObservedObject private var router = PendingIntentRouter.shared
    private let accent = Color(red: 165/255, green: 180/255, blue: 252/255)

    var body: some View {
        List {
            Section {
                if router.queuedExpenses.isEmpty {
                    ContentUnavailableView(
                        "Nenhuma compra pendente",
                        systemImage: "tray",
                        description: Text("Novas compras recebidas pelo Atalhos aparecerão aqui.")
                    )
                } else {
                    ForEach(router.queuedExpenses) { expense in
                        Button {
                            router.review(expense)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(expense.title.isEmpty ? "Compra sem descrição" : expense.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(expense.receivedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(WalletAmountParser.parse(expense.amountText).map { BudgetStore.formatBRL($0) } ?? "Verificar valor")
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }
                    }

                }
            } header: {
                if !router.queuedExpenses.isEmpty {
                    Text(router.queuedExpenses.count == 1 ? "1 compra para revisar" : "\(router.queuedExpenses.count) compras para revisar")
                }
            } footer: {
                if !router.queuedExpenses.isEmpty {
                    Text("Toque em uma compra para categorizar, salvar ou ignorar. Fechar sem salvar mantém a pendência.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
        .tint(accent)
        .onAppear { router.refreshInbox() }
    }
}

// MARK: - Configuração e diagnóstico Apple Pay

private struct ApplePaySetupView: View {
    @ObservedObject private var router = PendingIntentRouter.shared
    private let accent = Color(red: 165/255, green: 180/255, blue: 252/255)

    var body: some View {
        List {
            Section {
                Label("Integração com a Carteira", systemImage: "creditcard.fill")
                    .font(.title3.bold())
                Text("Receba compras pelo Atalhos e revise depois em Compras pendentes. O app não lê notificações nem o histórico da Carteira.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Configuração") {
                ShortcutsLink()
                Link(destination: URL(string: "shortcuts://")!) {
                    Label("Criar automação no Atalhos", systemImage: "arrow.up.forward.app")
                }
                DisclosureGroup("Como configurar a automação") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1. Abra Atalhos → Automação → + → Transação. Selecione os cartões desejados e Executar Imediatamente.")
                        Text("2. Crie uma automação em branco e adicione a ação Registrar Gasto.")
                        Text("3. No campo Valor, selecione a variável Entrada do Atalho/Transação e escolha Valor, se disponível. Em Estabelecimento, selecione o nome do comerciante, se disponível.")
                        Text("4. Após uma compra por aproximação, confira Compras pendentes no menu lateral.")
                        Text("É preciso configurar a automação uma única vez no Atalhos. Os dados disponíveis variam conforme o iOS e o cartão.")
                            .foregroundStyle(.secondary)
                        Link("Documentação oficial da Apple", destination: URL(string: "https://support.apple.com/pt-br/guide/shortcuts/apd65c67538a/ios")!)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 6)
                }
            }
            Section("Testes") {
                Button {
                    router.trigger(rawAmount: "12,34", rawDescription: "Teste local (não salvar)", source: "Teste local", isTest: true)
                } label: {
                    Label("Abrir confirmação de teste", systemImage: "checkmark.circle")
                }
                Text("O teste local e o atalho Testar Apple Pay simulam R$ 12,34 sem cadastrar despesas.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                DisclosureGroup("Diagnóstico nesta sessão") {
                    if let date = router.lastReceivedAt, let source = router.lastSource {
                        Label("Recebido: \(source)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Label("Nenhum evento recebido nesta sessão", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    Text("Se o teste local funcionar, mas o atalho não, confira a automação e os campos enviados.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(OLEDListBackground())
        .tint(accent)
    }
}

// MARK: - Confirmação de Compra no Apple Pay

struct ApplePayConfirmSheet: View {
    @EnvironmentObject var store: BudgetStore
    @Environment(\.dismiss) var dismiss

    let pending: PendingApplePayExpense
    let onIgnored: () -> Void
    let onSaved: (Date) -> Void

    @AppStorage(MerchantLookup.preference) private var onlineLookup = false
    private enum Field { case amount, merchant }
    @FocusState private var focusedField: Field?
    @State private var amountText: String
    @State private var titleText: String
    @State private var category: MerchantCategory
    @State private var date: Date = Date()
    @State private var installments: Int = 1

    private var appearance = AppAppearance()
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)
    private let installmentOptions = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 18, 24]

    init(
        pending: PendingApplePayExpense,
        defaultCategory: String,
        onIgnored: @escaping () -> Void,
        onSaved: @escaping (Date) -> Void
    ) {
        self.pending = pending
        self.onIgnored = onIgnored
        self.onSaved = onSaved
        _amountText = State(initialValue: pending.amountText)
        _titleText = State(initialValue: pending.title)
        _category = State(initialValue: MerchantCategory(fallback: defaultCategory))
        _date = State(initialValue: pending.receivedAt)
    }

    private var searchName: String? {
        category.query(enabled: onlineLookup && !pending.isTest && focusedField != .merchant)
    }

    private func reviewField(_ placeholder: String, text: Binding<String>, field: Field) -> some View {
        let canClear = focusedField == field && !text.wrappedValue.isEmpty
        return TextField(placeholder, text: text)
            .focused($focusedField, equals: field)
            .padding(.trailing, canClear ? 44 : 0)
            .overlay(alignment: .trailing) {
                if canClear {
                    Button {
                        text.wrappedValue = ""
                        focusedField = field
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(field == .amount ? "Limpar valor" : "Limpar estabelecimento")
                }
            }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                appearance.background.ignoresSafeArea()

                Form {
                    Section(pending.isTest ? "Teste local (sem registro)" : "Compra recebida pelo atalho") {
                        reviewField("Valor (ex.: 25,90)", text: $amountText, field: .amount)
                            .keyboardType(.decimalPad)
                        if WalletAmountParser.parse(amountText) == nil {
                            Text("Confira o valor recebido ou digite o valor correto.")
                                .font(.caption).foregroundStyle(.orange)
                        }

                        reviewField("Estabelecimento / Descrição", text: $titleText, field: .merchant)

                        Picker("Categoria", selection: Binding(
                            get: { category.name },
                            set: { category.select($0) }
                        )) {
                            ForEach(store.categories) { cat in
                                Text(cat.name).tag(cat.name)
                            }
                        }

                        Picker("Parcelas", selection: $installments) {
                            ForEach(installmentOptions, id: \.self) { count in
                                Text(count == 1 ? "À vista (1x)" : "\(count)x parcelado").tag(count)
                            }
                        }

                        DatePicker("Data", selection: $date, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "pt_BR"))
                    }
                    .listRowBackground(appearance.card)
                }
                .scrollContentBackground(.hidden)
            }
            .onChange(of: titleText, initial: true) { _, title in
                category.update(merchant: title, available: store.categories.map(\.name))
            }
            .task(id: searchName) { [query = searchName] in
                guard let query else { return }
                do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                guard query == searchName,
                      let suggestion = await MerchantLookup.suggestion(for: query, search: MerchantLookup.appleMaps),
                      !Task.isCancelled, query == searchName,
                      query == titleText.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                category.apply(suggestion, for: query, available: store.categories.map(\.name))
            }
            .navigationTitle("Incluir gasto?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(pending.isTest ? "Fechar teste" : "Ignorar") {
                        onIgnored()
                        dismiss()
                    }
                    .foregroundStyle(Color.red)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accentButton)
                    .disabled(pending.isTest || WalletAmountParser.parse(amountText) == nil)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        guard !pending.isTest, let value = WalletAmountParser.parse(amountText) else { return }

        store.addExpense(
            title: titleText,
            totalAmount: value,
            date: date,
            category: category.name,
            installments: installments
        )
        onSaved(date)
        dismiss()
    }
}

// MARK: - Tela de Edição de Lançamento

struct EditExpenseSheet: View {
    @EnvironmentObject var store: BudgetStore
    @Environment(\.dismiss) var dismiss

    let expense: Expense

    @State private var amountText: String
    @State private var titleText: String
    @State private var categoryName: String
    @State private var date: Date

    private var appearance = AppAppearance()
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)

    init(expense: Expense) {
        self.expense = expense
        _amountText = State(initialValue: String(format: "%.2f", expense.amount).replacingOccurrences(of: ".", with: ","))
        _titleText = State(initialValue: expense.title)
        _categoryName = State(initialValue: expense.category)
        _date = State(initialValue: expense.date)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                appearance.background.ignoresSafeArea()

                Form {
                    Section("Detalhes") {
                        TextField("Valor (ex.: 25,90)", text: $amountText)
                            .keyboardType(.decimalPad)

                        TextField("Descrição", text: $titleText)

                        Picker("Categoria", selection: $categoryName) {
                            ForEach(store.categories) { cat in
                                Text(cat.name).tag(cat.name)
                            }
                            if !store.categories.contains(where: { $0.name == categoryName }) {
                                Text(categoryName).tag(categoryName)
                            }
                        }

                        DatePicker("Data", selection: $date, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "pt_BR"))
                    }
                    .listRowBackground(appearance.card)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Editar lançamento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accentButton)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() {
        let cleaned = amountText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value > 0 else { return }

        store.updateExpense(
            id: expense.id,
            title: titleText,
            amount: value,
            date: date,
            category: categoryName
        )
        dismiss()
    }
}

// MARK: - Tela de Gerenciar Categorias

struct ManageCategoriesSheet: View {
    @EnvironmentObject var store: BudgetStore
    @Environment(\.dismiss) var dismiss

    @State private var newName: String = ""
    @State private var newColorHex: String = CategoryItem.defaultPalette[0]
    @State private var editingCategory: CategoryItem? = nil

    private var appearance = AppAppearance()
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)

    var body: some View {
        NavigationStack {
            ZStack {
                appearance.background.ignoresSafeArea()

                List {
                    Section("Nova categoria") {
                        TextField("Nome da categoria", text: $newName)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(CategoryItem.defaultPalette, id: \.self) { hex in
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.white, lineWidth: newColorHex == hex ? 3 : 0)
                                        )
                                        .onTapGesture {
                                            newColorHex = hex
                                        }
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        Button {
                            store.addCategory(name: newName, colorHex: newColorHex)
                            newName = ""
                        } label: {
                            Text("Adicionar categoria")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(accentButton)
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .listRowBackground(appearance.card)

                    Section("Suas categorias (toque para editar)") {
                        ForEach(store.categories) { cat in
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(cat.color)
                                    .frame(width: 12, height: 12)
                                Text(cat.name)
                                    .foregroundStyle(Color.white)
                                Spacer()
                                Image(systemName: "pencil")
                                    .font(.caption)
                                    .foregroundStyle(Color.white.opacity(0.45))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingCategory = cat
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                let cat = store.categories[index]
                                store.deleteCategory(id: cat.id)
                            }
                        }
                    }
                    .listRowBackground(appearance.card)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Categorias")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                        .foregroundStyle(accentButton)
                }
            }
            .sheet(item: $editingCategory) { cat in
                EditCategorySheet(category: cat)
                    .environmentObject(store)
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct EditCategorySheet: View {
    @EnvironmentObject var store: BudgetStore
    @Environment(\.dismiss) var dismiss

    let category: CategoryItem
    @State private var name: String
    @State private var colorHex: String

    private var appearance = AppAppearance()
    private let accentButton = Color(red: 165/255, green: 180/255, blue: 252/255)

    init(category: CategoryItem) {
        self.category = category
        _name = State(initialValue: category.name)
        _colorHex = State(initialValue: category.colorHex)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                appearance.background.ignoresSafeArea()

                Form {
                    Section("Editar categoria") {
                        TextField("Nome", text: $name)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(CategoryItem.defaultPalette, id: \.self) { hex in
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.white, lineWidth: colorHex == hex ? 3 : 0)
                                        )
                                        .onTapGesture {
                                            colorHex = hex
                                        }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listRowBackground(appearance.card)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Editar categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        store.updateCategory(id: category.id, newName: name, newColorHex: colorHex)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accentButton)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
