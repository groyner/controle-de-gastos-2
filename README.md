# Controle de Gastos (iOS)

Aplicativo nativo para iPhone (SwiftUI, iOS 17 ou superior) para controlar despesas, acompanhar o orçamento mensal e planejar compromissos futuros.

**Versão atual do código: 1.5.1** · [Baixar IPAs em Releases](https://github.com/groyner/controle-de-gastos-2/releases) · [Compilações no GitHub Actions](https://github.com/groyner/controle-de-gastos-2/actions/workflows/build.yml)

## Funcionalidades

| Área | O que você encontra |
| --- | --- |
| **Início** | Gastos e limite mensal, lançamentos por data, categorias personalizáveis e compras parceladas; editar ou excluir despesas. |
| **Resumo financeiro** | Histórico mensal e diário, gastos por categoria e gráficos com cores proporcionais às categorias. A opção Futuros permite consultar parcelas e compromissos dos próximos 6, 12 ou 24 meses. |
| **Planejamento** | Previsão dos próximos 6 meses, limites por categoria, alertas e exportação/backup. |
| **Recorrentes** | Cadastro, edição e encerramento de despesas fixas mensais, com lançamento automático sem duplicidade. |
| **Compras pendentes** | Revisão das compras recebidas pelo Atalhos, com categorização, ajuste de valor/data, parcelamento, confirmação ou descarte. |
| **Apple Pay** | Configuração, testes sem pagamento e diagnóstico da integração com o Atalhos. |

Abra o menu lateral pelo botão no canto superior esquerdo ou deslizando da borda esquerda para a direita. O ícone de compras pendentes no canto superior direito mostra a quantidade a revisar, sem ocupar espaço com um aviso duplicado na tela inicial.

Os limites por categoria são opcionais e começam desativados. O valor pode ser definido e guardado antes de ativar a categoria; alertas de 75%, 90% e 100% só se aplicam às categorias ativas quando as notificações estão habilitadas.

O aplicativo oferece exportação CSV de despesas e backup/restauração JSON. O widget mostra gastos e limite quando o compartilhamento de dados com a extensão está disponível; caso contrário, apresenta um aviso.

## Histórico de versões

- **1.5.1:** remove o aviso duplicado de compras pendentes da tela inicial, mantendo o contador superior.
- **1.5:** separa compras pendentes e configuração do Apple Pay; adiciona Recorrentes ao menu lateral e recolhe as instruções e o diagnóstico.
- **1.4:** gráficos com cores das categorias, atalhos Apple Pay e fila persistente para revisar compras depois.
- **1.3:** gesto para abrir e fechar o menu lateral, histórico futuro com parcelas e despesas recorrentes projetadas.
- **1.2:** menu lateral, resumo financeiro diário e separação de Planejamento.
- **1.1:** previsão, recorrentes, limites opcionais por categoria, exportação, backup e melhoria na identificação do compartilhamento do widget.

## Apple Pay / Carteira

A integração usa uma automação pessoal do app **Atalhos**, não leitura direta de notificações nem histórico bancário. A ação **Registrar Gasto** foi projetada para funcionar em segundo plano: coloca a compra na fila persistente sem abrir o app. Ao abrir o Controle de Gastos, toque em **Compras pendentes** no menu lateral ou no ícone de bandeja com contador no canto superior direito para revisar, categorizar, parcelar, salvar ou ignorar. O lançamento usa a data em que foi recebido, que pode ser ajustada. O backup de gastos inclui lançamentos já confirmados; revise as pendências antes de mudar o instalador.

1. No menu lateral do Controle de Gastos, abra **Apple Pay** e toque em **Abrir confirmação de teste**. O teste local não cadastra gastos.
2. A tela Apple Pay possui o botão oficial para abrir os atalhos do aplicativo. Execute **Testar Apple Pay**, um atalho pronto que não salva dados. A ação **Registrar Gasto** também é fornecida automaticamente pelo app. A automação pessoal precisa ser configurada pelo usuário uma única vez.
3. Abra Atalhos > Automação > + > Transação. Selecione os cartões da Carteira e Executar Imediatamente. Crie uma automação em branco e adicione Registrar Gasto.
4. Se o iOS disponibilizar os dados da transação, associe o Valor da Entrada do Atalho ao campo Valor e o nome do comerciante à Descrição. A disponibilidade e os rótulos variam conforme o iOS e o cartão.
5. Antes de realizar um pagamento, você pode criar um atalho manual com a ação Registrar Gasto, valor de teste e descrição “Teste”. Execute e abra Compras pendentes para revisar e descartar o lançamento. Para verificar o disparo automático pelo Wallet, teste uma compra real por aproximação. O acionador não é uma captura de todas as notificações, compras online ou histórico anterior.

Se a ação não aparecer em Atalhos, abra o aplicativo instalado pelo menos uma vez e procure novamente. O esquema de URL também permanece disponível: `controledegastos://registrar?valor=12%2C34&descricao=Teste`.

[Guia da Apple sobre acionadores de Transação](https://support.apple.com/pt-br/guide/shortcuts/apd65c67538a/ios).

## Compilação e instalação

O workflow **Build IPA** no GitHub Actions usa XcodeGen e Xcode, realiza testes automatizados de regressão e gera dois artefatos:
- `ControleDeGastos-IPA`: IPA sem assinatura, compatível com o fluxo de sideload já utilizado.
- `ControleDeGastos-IPA-AppGroups`: IPA com assinatura ad hoc de preparação e os entitlements de App Groups incorporados. **Não é uma assinatura de distribuição válida**: o instalador ainda precisa reassinar e provisionar o aplicativo e a extensão.

As versões aprovadas nos testes são publicadas na aba [Releases](https://github.com/groyner/controle-de-gastos-2/releases), com os dois IPAs e os hashes SHA-256. Também é possível baixar uma compilação específica: na aba [Actions](https://github.com/groyner/controle-de-gastos-2/actions/workflows/build.yml), abra a compilação concluída com sucesso mais recente e baixe o artefato desejado. Extraia o arquivo ZIP para obter o IPA.

Para atualizar pelo Sideloadly, use a mesma conta Apple e o mesmo bundle ID personalizado, se tiver utilizado um anteriormente. Não desinstale a versão atual antes de confirmar que os dados estão preservados. Abra o app atualizado e exporte um backup JSON antes de mudar de método de instalação.

### Widget

O app e a extensão precisam ter acesso ao mesmo App Group em seus perfis de provisionamento. A atualização do widget é agendada pelo iOS, não necessariamente instantânea.

Se o Sideloadly não provisionar o grupo, teste a variante AppGroups. Se ainda não houver sincronização, uma alternativa gratuita a testar é o [AltStore Classic para Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) com a variante AppGroups e as extensões preservadas. Seu código de assinatura registra grupos de app e grava os identificadores autorizados no Info.plist. A disponibilidade real depende do perfil obtido na instalação; não é possível garantir sincronização apenas compilando o IPA.

Referência: [App Groups na Apple](https://developer.apple.com/documentation/xcode/configuring-app-groups) e [implementação de provisionamento do AltStore](https://github.com/altstoreio/AltStore/blob/classic/AltStore/Operations/FetchProvisioningProfilesOperation.swift).

## Backup do código

A compilação estável anterior (#26, 28/12/2026) está preservada na branch `backup-ipa-2026-12-28-build-26`.
