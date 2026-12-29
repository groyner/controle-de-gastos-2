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

## Versão 1.5

- Compras pendentes em uma tela independente, com contador no menu lateral.
- Configuração Apple Pay simplificada, com instruções e diagnóstico expansíveis.
- Recorrentes diretamente no menu lateral; Planejamento mantém Previsão, Limites e Backup.

## Apple Pay / Carteira

A integração usa uma automação pessoal do app **Atalhos**, não leitura direta de notificações nem histórico bancário. A ação **Registrar Gasto** funciona em segundo plano: coloca a compra na fila persistente sem abrir o app. Ao abrir o Controle de Gastos, toque em **Compras pendentes** no menu lateral ou no indicador de pendências para revisar, categorizar, parcelar, salvar ou ignorar. O lançamento usa a data em que foi recebido, que pode ser ajustada. O backup de gastos inclui lançamentos já confirmados; revise as pendências antes de mudar o instalador.

1. No menu lateral do Controle de Gastos, abra **Apple Pay** e teste a janela local. O teste local não cadastra gastos.
2. A tela Apple Pay possui o botão oficial para abrir os atalhos do aplicativo. Execute **Testar Apple Pay**, um atalho pronto que não salva dados. A ação **Registrar Gasto** também é fornecida automaticamente pelo app. A automação pessoal precisa ser configurada pelo usuário uma única vez.
3. Abra Atalhos > Automação > + > Transação. Selecione os cartões da Carteira e Executar Imediatamente. Crie uma automação em branco e adicione Registrar Gasto.
4. Se o iOS disponibilizar os dados da transação, associe o Valor da Entrada do Atalho ao campo Valor e o nome do comerciante à Descrição. A disponibilidade e os rótulos variam conforme o iOS e o cartão.
5. Teste uma compra por aproximação. O acionador não é uma captura de todas as notificações, compras online ou histórico anterior.

Se a ação não aparecer em Atalhos, abra o aplicativo instalado pelo menos uma vez e procure novamente. O esquema de URL também permanece disponível: `controledegastos://registrar?valor=12%2C34&descricao=Teste`.

[Guia da Apple sobre acionadores de Transação](https://support.apple.com/pt-br/guide/shortcuts/apd65c67538a/ios).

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
