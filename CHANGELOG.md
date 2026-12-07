# Changelog

Todas as mudanças relevantes deste projeto são registradas aqui.

O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto usa [versionamento semântico](https://semver.org/lang/pt-BR/).

## [Não lançado]

### Planejado
- Backup e restauração das configurações de energia.
- Opção para ativar o plano **Desempenho Máximo**.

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
