# WinCare Toolkit

Ferramenta de **manutenção preventiva** para Windows 10 e Windows 11, feita em PowerShell com um menu simples no terminal.

Ela reúne em um só lugar verificações e limpezas comuns do dia a dia de suporte técnico: inventário, espaço em disco, limpeza de temporários, rede, integridade do Windows, antivírus, energia e eventos de erro. Cada execução gera um relatório em `.txt`.

> ⚠️ **Aviso:** esta ferramenta altera algumas configurações do Windows e apaga arquivos temporários. Use por sua conta e risco, de preferência em máquinas com backup. Leia a seção [O que cada opção faz](#o-que-cada-opção-faz) antes de usar.

---

## Requisitos

- Windows 10 ou Windows 11
- Windows PowerShell 5.1 (já vem instalado no Windows)
- Permissão de administrador (o próprio programa solicita)

## Como usar

1. Baixe o repositório (botão **Code → Download ZIP**) e extraia em uma pasta.
2. **Desbloqueie os arquivos baixados.** O Windows marca arquivos vindos da internet e pode exibir o aviso "O Windows protegeu o computador".
   - Clique com o botão direito em `Iniciar.bat` → **Propriedades** → marque **Desbloquear** → **OK**.
   - Faça o mesmo com `src\WinCareToolkit.ps1`.
   - Ou, no PowerShell, dentro da pasta extraída:
     ```powershell
     Get-ChildItem -Recurse | Unblock-File
     ```
3. Dê dois cliques em **`Iniciar.bat`** e aceite o pedido de administrador.
4. Escolha uma opção no menu.

> Mantenha a pasta `src` ao lado do `Iniciar.bat`. O inicializador procura o script nesse caminho.

### Durante a execução

- Comandos demorados (DISM, SFC, defrag) mostram uma **barra animada com o tempo decorrido**. A saída do comando aparece quando ele termina.
- Na manutenção completa (opção 12), uma barra no topo da janela indica a etapa atual ("Etapa 6 de 11").
- As barras aparecem só na tela: o relatório `.txt` não as registra.
- A opção 12 pode levar **vários minutos** (DISM, SFC e otimização de disco são as etapas mais longas). Prefira executá-la fora do horário de uso.

## Estrutura do projeto

```
/
├─ Iniciar.bat              ← inicializador: pede administrador e executa o script
├─ src/
│  └─ WinCareToolkit.ps1    ← todo o código da ferramenta
├─ README.md
├─ CHANGELOG.md
├─ .gitattributes           ← garante quebra de linha CRLF nos scripts
└─ .gitignore               ← impede o envio de relatórios ao repositório
```

O código fica todo no arquivo `.ps1`, que pode ser lido e revisado antes da execução. O `.bat` existe apenas para facilitar a abertura com dois cliques.

---

## O que cada opção faz

Legenda: 🔍 **só lê** informações · ✏️ **altera** algo no Windows

### Menu principal

| Opção | Nome | Tipo | O que faz |
|---|---|---|---|
| 1 | Inventário e memória RAM | 🔍 | Mostra versão do Windows, fabricante, modelo, RAM total/livre e último boot. |
| 2 | Espaço em disco | 🔍 | Mostra capacidade e espaço livre de cada disco. Alerta abaixo de 15% livre. |
| 3 | Limpeza de temporários | ✏️ | Apaga arquivos **criados e alterados há mais de 7 dias** no `%TEMP%` de quem executou, no `%TEMP%` do **usuário logado** (quando outro administrador autorizou a elevação) e em `C:\Windows\Temp`, e depois remove as pastas antigas que ficaram vazias. Arquivos em uso são ignorados, e atalhos de pasta (junções) nunca são seguidos. |
| 4 | Windows Search | 🔍 / ✏️ | Mostra o estado do serviço. Se estiver parado (e não desativado), **tenta iniciá-lo**. |
| 5 | Rede e DNS | 🔍 / ✏️ | Mostra IP e gateway das placas ativas e **limpa o cache de DNS** (`ipconfig /flushdns`). |
| 6 | DISM e SFC | 🔍 | Diagnóstico com `DISM /CheckHealth` e `sfc /verifyonly`. Não repara nada. |
| 7 | Limpeza de componentes | ✏️ | Executa `DISM /StartComponentCleanup` (remove versões antigas de componentes do Windows). Não usa `/ResetBase`. É ignorada se houver reinício pendente. |
| 8 | Otimização SSD / HDD | ✏️ | Executa `defrag C: /O`: o Windows escolhe a operação certa (TRIM no SSD, desfragmentação no HDD). |
| 9 | Antivírus e drivers | 🔍 | Mostra o estado do Microsoft Defender, avisa se há reinício pendente e lista dispositivos com problema de driver no Gerenciador de Dispositivos. |
| 10 | Energia e monitores | 🔍 | Mostra o plano de energia ativo e os monitores conectados. |
| 11 | Erros recentes | 🔍 | Lista até 15 eventos de **erro** e **críticos** do log *Sistema* dos últimos 2 dias (ex.: Kernel-Power 41, desligamento inesperado). Eventos críticos entram no resumo de alertas. |
| 12 | Executar todas | ✏️ | Executa as opções 1 a 11 em sequência. |
| 13 | Ajustes avançados | ✏️ | Abre o menu abaixo. |
| 14 | Abrir relatórios | 🔍 | Abre a pasta de relatórios no Explorador. |

### Ajustes avançados (pedem confirmação digitando `SIM`)

Os ajustes só são aplicados por este menu, depois que o risco é exibido e você digita `SIM`. As rotinas 1 a 12 nunca alteram configurações de energia.

| Opção | Ajuste | Efeito | Cuidado |
|---|---|---|---|
| 1 | Tela nunca desliga | Tempo para desligar a tela = nunca (tomada e bateria). | Mais consumo de energia. |
| 2 | Desativar suspensão | Tempo para suspender = nunca (tomada e bateria). | Notebooks gastam mais bateria. |
| 3 | Desativar hibernação | `powercfg /hibernate off`. Apaga o `hiberfil.sys`. | Também desliga a **Inicialização Rápida**. Em notebooks, perde-se a proteção quando a bateria acaba. |
| 4 | Tampa não faz nada | Fechar a tampa do notebook não suspende. | O notebook pode **esquentar dentro da mochila**. |
| 5 | CPU mínima 100% na tomada | Estado mínimo do processador = 100% na tomada. O valor na bateria não é alterado. | Mais calor, ruído e consumo. |
| 6 | Diagnosticar monitores | Mostra os monitores (só leitura). | — |
| 7 | Reescanear dispositivos | `pnputil /scan-devices`. | Requer Windows 10 versão 2004 ou mais recente. |

#### Como desfazer

Antes dos ajustes 1, 2, 4 e 5, o plano de energia ativo é salvo na pasta de relatórios como `WinCareToolkit_PlanoEnergia_<computador>_<data>.pow`. Se a cópia não puder ser salva, o ajuste é cancelado. Para restaurar, em um terminal como administrador:

```powershell
powercfg /import "C:\ProgramData\WinCareToolkit\Relatorios\WinCareToolkit_PlanoEnergia_....pow"
# o comando mostra o GUID do plano importado; ative-o com:
powercfg /setactive <GUID>
```

- **Hibernação** (ajuste 3) não faz parte do plano de energia: desfaça com `powercfg /hibernate on`.
- Para voltar tudo ao padrão do Windows: `powercfg -restoredefaultschemes` (restaura **todos** os planos).

---

## Relatórios e privacidade

Cada execução cria um arquivo `.txt` em:

```
C:\ProgramData\WinCareToolkit\Relatorios\
```

Se essa pasta não puder ser criada, o relatório vai para `Documentos\WinCareToolkit\Relatorios\` de quem executou. Os relatórios nunca ficam no `%TEMP%`, para que a limpeza de temporários não os apague.

A pasta `C:\ProgramData\WinCareToolkit` é acessível **somente por Administradores e SYSTEM**: usuários comuns do computador não conseguem ler os relatórios. Relatórios e backups com mais de **30 dias** são apagados automaticamente. Os limites (dias, porcentagens) podem ser alterados na seção `CONFIGURACOES GERAIS`, no topo do script.

Os relatórios contêm **nome do computador, quem executou, o usuário logado, endereços IP, gateway e mensagens de eventos**. Revise e remova essas informações antes de anexar um relatório em uma *issue* pública. O `.gitignore` do projeto já impede que relatórios sejam enviados ao repositório por engano.

O WinCare Toolkit **não envia nenhum dado para a internet**.

---

## Limitações conhecidas

- A interface está em português, sem acentos (para evitar problemas de codificação no terminal).
- A otimização de armazenamento (opção 8) atua só na unidade do sistema (`C:`).
- Com antivírus de terceiros, a opção 9 mostra apenas o estado do Microsoft Defender.
- Ainda não há modo automático (sem menu) nem restauração automática do plano de energia (o backup é manual, veja [Como desfazer](#como-desfazer)).
- Se uma política de grupo (GPO) definir a política de execução do PowerShell, o `-ExecutionPolicy Bypass` do `Iniciar.bat` é ignorado e o script pode não abrir.

Melhorias planejadas estão no [CHANGELOG](CHANGELOG.md).

## Licença

Este projeto ainda **não possui licença definida**. Até que uma licença seja adicionada, todos os direitos são reservados ao autor.
