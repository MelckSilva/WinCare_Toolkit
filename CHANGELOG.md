# Changelog

Todas as mudanças relevantes deste projeto são registradas aqui.

O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto usa [versionamento semântico](https://semver.org/lang/pt-BR/).

## [Não lançado]

### Planejado
- Restauração automática do plano de energia a partir do backup.
- Opção para ativar o plano **Desempenho Máximo**.
- Modo automático por parâmetros (sem menu), para Tarefa Agendada / RMM.
- Identificar antivírus de terceiros pela Central de Segurança do Windows.

## [1.2.0] - 2026-12-08

### Adicionado
- Barra animada com tempo decorrido enquanto comandos demorados (DISM, SFC, defrag etc.) são executados.
- Barra de progresso geral ("Etapa X de 11") na manutenção completa e progresso da remoção de arquivos na limpeza de temporários.
- As animações aparecem só na tela; o relatório `.txt` continua sem elas.

### Alterado
- A saída dos comandos é exibida ao final de cada um, sem as linhas de porcentagem repetidas do DISM e do SFC.
- Novos limites padrão: limpeza de temporários com mais de **7 dias** (antes 14), até **15 eventos** listados (antes 10) e relatórios mantidos por **30 dias** (antes 90).

## [1.1.0] - 2026-12-08

### Adicionado
- A opção 9 agora lista **dispositivos com problema de driver** (Gerenciador de Dispositivos). Antes ela só verificava o antivírus.
- Antes de cada ajuste de energia, o plano ativo é exportado (`powercfg /export`) para a pasta de relatórios. Sem essa cópia, o ajuste é cancelado.
- Tempo gasto em cada etapa aparece no relatório.
- A limpeza de temporários também remove **pastas vazias** antigas.
- Relatórios e backups com mais de 90 dias são apagados automaticamente.
- Limites (dias da limpeza, % de disco, período de eventos etc.) ficam configuráveis no topo do script.

### Alterado
- A pasta `C:\ProgramData\WinCareToolkit` passa a ser acessível **somente por Administradores e SYSTEM**. Antes, qualquer usuário do computador podia ler os relatórios. Se a pasta for um atalho (junção), a pasta reserva é usada.
- "CPU mínima 100%" altera **somente** o valor na tomada; o valor na bateria não é mais mudado para 5%.
- "Reescanear dispositivos" verifica a versão do Windows antes de executar.
- Mensagens de erro de programas externos aparecem no relatório sem o cabeçalho técnico do PowerShell.

### Corrigido
- O resumo listava "Total de alertas: N" como se fosse um dos alertas.
- Os ajustes avançados exibiam sucesso mesmo quando o `powercfg` falhava.
- A limpeza podia apagar arquivos recém-extraídos por instaladores que preservam a data original. Agora a data de **criação** também precisa ser antiga.
- A saída do `sfc` aparecia com letras espaçadas no relatório.
- A resolução dos monitores aparecia reduzida com escala de tela acima de 100%.
- Uma tarefa desconhecida era ignorada em silêncio.

## [1.0.0] - 2026-12-07

### Adicionado
- Primeira versão pública.
- Menu com 11 rotinas de manutenção e diagnóstico, execução completa e ajustes avançados de energia.
- Relatório `.txt` automático a cada execução.
- `README.md`, `CHANGELOG.md`, `.gitattributes` e `.gitignore`.

### Alterado
- Código separado em dois arquivos: `Iniciar.bat` (inicializador) e `src/WinCareToolkit.ps1` (ferramenta).
  O script deixou de ser extraído para a pasta `%TEMP%` antes da execução.
- Nome da ferramenta, pastas e textos passaram a ser neutros e configuráveis no topo do script.
- Ajustes avançados agora são funções próprias, chamadas só pelo menu avançado após a confirmação `SIM`, com o risco de cada um exibido antes. Antes, variáveis de ambiente (`TI_*`) definidas fora do programa podiam aplicar ajustes sem confirmação.
- A lista de erros recentes inclui eventos **críticos** (nível 1) e diferencia "nenhum evento" de "falha na consulta".
- O relatório mostra quem executou e quem está logado no computador.

### Corrigido
- A limpeza de temporários não segue mais atalhos de pasta (junções), que podiam levá-la a apagar arquivos fora do `%TEMP%`.
- A limpeza também alcança o `%TEMP%` do usuário logado quando outro administrador autoriza a elevação.
- A pasta reserva de relatórios saiu do `%TEMP%` (agora em `Documentos`), para que a limpeza não apague relatórios antigos.

### Removido
- Bloco de ajuste de resolução que nunca era executado.
