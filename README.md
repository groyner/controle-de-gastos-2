# Controle de Gastos (iOS)

Aplicativo nativo (SwiftUI, iOS 17 ou superior) para acompanhar despesas e orçamento mensal, inclusive compras parceladas.

## Versão 1.1

- Painel de gastos mensais, saldo disponível e comparação por mês.
- Projeção dos seis próximos meses, considerando parcelas e despesas recorrentes.
- Gestão de despesas fixas e recorrentes.
- Limites por categoria opcionais, desativados por padrão; o valor pode ser salvo e a categoria ativada quando desejar, com alertas de 75%, 90% e 100% somente quando ativa.
- Exportação de lançamentos em CSV e backup/restauração em JSON.
- Atalhos e registro de compras, categorias e edição de despesas já existentes.
- Widget com valores reais quando o compartilhamento de dados está disponível; exibe um aviso quando a instalação não concede acesso em vez de mostrar zero incorretamente.

## Compilação e instalação

O workflow **Build IPA** no GitHub Actions usa XcodeGen e Xcode e gera dois artefatos:
- `ControleDeGastos-IPA`: IPA sem assinatura, compatível com o fluxo de sideload já utilizado.
- `ControleDeGastos-IPA-AppGroups`: IPA com assinatura ad hoc de preparação e os entitlements de App Groups incorporados. **Não é uma assinatura de distribuição válida**: o instalador ainda precisa reassinar e provisionar o aplicativo e a extensão.

Para atualizar pelo Sideloadly, use a mesma conta Apple e o mesmo bundle ID personalizado, se tiver utilizado um anteriormente. Não desinstale a versão atual antes de confirmar que os dados estão preservados. Abra o app atualizado e exporte um backup JSON antes de mudar de método de instalação.

### Widget

O app e a extensão precisam ter acesso ao mesmo App Group em seus perfis de provisionamento. A atualização do widget é agendada pelo iOS, não necessariamente instantânea.

Se o Sideloadly não provisionar o grupo, teste a variante AppGroups. Se ainda não houver sincronização, uma alternativa gratuita a testar é o [AltStore Classic para Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) com a variante AppGroups e as extensões preservadas. Seu código de assinatura registra grupos de app e grava os identificadores autorizados no Info.plist. A disponibilidade real depende do perfil obtido na instalação; não é possível garantir sincronização apenas compilando o IPA.

Referência: [App Groups na Apple](https://developer.apple.com/documentation/xcode/configuring-app-groups) e [implementação de provisionamento do AltStore](https://github.com/altstoreio/AltStore/blob/classic/AltStore/Operations/FetchProvisioningProfilesOperation.swift).

## Backup do código

A compilação estável anterior (#26, 28/12/2026) está preservada na branch `backup-ipa-2026-12-28-build-26`.
