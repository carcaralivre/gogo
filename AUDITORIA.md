# Auditoria do GoGo

Base: commit `351b0d0` (código igual ao da tag `v1.0.0`) e o zip publicado no release 1.0.0. Nenhum código do projeto foi alterado.

> **Andamento:** os lotes 1 a 7 foram aplicados. Compilação, 26 testes e uso real do app foram verificados em macOS 15, no CI do GitHub. As descrições e os números de linha abaixo se referem ao commit auditado (`351b0d0`), antes das correções.

## Situação das correções

| Itens | Situação | Como foi verificado |
|---|---|---|
| 1, 3, 4 | Corrigidos | Testes automáticos; aviso de arquivo ilegível visto na tela |
| 2, 5, 12, 13, 15 | Corrigidos | Testes automáticos e capturas do painel |
| 6, 11 | Corrigidos | App real: clique sem nada marcado, reabrir, "Sobre" por cima, foco após Esc e após clicar em outro app |
| 7, 18, 19 | Corrigidos | Testes automáticos. O Safari de fato não aparecia: o link em `/Applications` tem a flag `hidden` |
| 8 | Corrigido | App real: aviso de app que não abre; "Iniciar com o macOS" ligou e desligou. O caso "falta autorizar nos Ajustes" não foi testado |
| 9 | Corrigido | App real: busca, setas, Enter, Esc e ⌃⌥⌘L. O VoiceOver em si não foi testado |
| 14, 16 | Corrigidos | Contraste conferido nas capturas; tooltip não foi visto |
| 17 | Corrigido em parte | O app só anuncia o atalho se o sistema o aceitar; continua fixo |
| 20, 21 | Corrigidos | `gogo://launch` limitado a um disparo a cada 5 s; diagnóstico removido |
| 22 | Corrigido | `make dist` roda no CI, com assinaturas conferidas no DMG e no zip |
| 10 | Corrigido em parte | Hardened runtime e SHA-256 prontos. **Falta** Developer ID e notarização |
| 23 | Corrigido em parte | Testes e CI prontos. **Falta** escolher a licença. O e-mail continua no histórico do git |

Encontrados durante a correção:

- **`make dist` falhava com Swift 6.1.** O build das duas arquiteturas no mesmo comando recusa o `swiftLanguageMode` do pacote. Agora cada uma é compilada separadamente.
- **A varredura leva de 12 a 23 ms** com 70 apps no CI, então não foi movida para segundo plano (item 18).

As correções só chegam a quem baixou o app quando sair um novo release.

## O que o app é

Launcher de menu bar para macOS 15+, feito em Swift com AppKit e SwiftUI. São 10 arquivos, cerca de 900 linhas e nenhuma dependência externa.

- **Clique esquerdo** (ou ⌃⌥⌘G, ou `gogo://launch`): abre todos os apps marcados que não estão rodando.
- **Clique direito**: painel para marcar e desmarcar apps.
- **Estado**: um `state.json` local com duas listas, `known` (apps já vistos) e `unchecked` (desmarcados). Todo app fora de `known` entra **marcado**.
- **Build**: SwiftPM com um Makefile, que gera DMG e zip com assinatura ad-hoc.

**Áreas pedidas que não existem aqui:** backend, API, banco de dados, login, web, celular e tablet. O app também não faz nenhuma chamada de rede. O equivalente ao banco é o `state.json`, analisado abaixo.

## Como verifiquei

| Marca | Significado |
|---|---|
| **Executado** | Reproduzido rodando o `AppCatalog.swift` e o `Launcher.swift` reais (Swift 6.0.3 no Linux, com stubs de AppKit e do `Bundle` e pastas de teste) |
| **Código** | Confirmado pela leitura do código |
| **Binário** | Confirmado no zip publicado |
| **Não confirmado** | Depende do comportamento do macOS; precisa de teste em um Mac |

> **Na auditoria, as telas não foram vistas.** O app só roda em macOS e o ambiente da auditoria é Linux, sem nenhum Mac conectado. Os achados de UI e UX vêm da leitura do código. Celular e tablet não se aplicam.

## Resumo

| # | Severidade | Problema | Verificação |
|---|---|---|---|
| 1 | Alta | App desmarcado volta marcado quando some por um instante, como em uma atualização | Executado |
| 2 | Alta | "Marcar todos" e "Desmarcar todos" apagam a seleção sem confirmar nem desfazer, e ignoram a busca | Executado |
| 3 | Média | Apps novos da Apple e desinstaladores entram marcados | Executado |
| 4 | Média | `state.json` ilegível apaga a seleção em silêncio | Executado |
| 5 | Média | Clicar em uma linha faz a lista andar; um duplo clique altera dois apps | Código |
| 6 | Média | Primeiro uso: clicar no ícone não faz nada visível | Executado |
| 7 | Média | Apps em subpastas, ou ainda sendo copiados, não são detectados | Código |
| 8 | Média | Falhas ao abrir apps e ao ligar "Iniciar com o macOS" são silenciosas | Código |
| 9 | Média | Marcar apps só com teclado ou VoiceOver é difícil ou impossível | Código |
| 10 | Média | Release sem notarização e sem hardened runtime; o README manda remover a quarentena | Binário |
| 11 | Média | O painel devolve o foco ao app errado e pode cobrir o "Sobre" | Código; efeito não confirmado |
| 12–23 | Baixa | Ver a seção "Baixa" | — |

Não há achado crítico. **Segredos:** não encontrei chaves, tokens nem senhas nos arquivos ou no histórico do git.

---

## Alta

### 1. App desmarcado volta marcado depois de uma atualização
**Onde:** `Sources/GoGo/AppCatalog.swift:117-118` · **Executado**

Cada varredura faz `known = ids` e `unchecked.formIntersection(ids)`. Se um app não aparece em uma única varredura, o GoGo esquece que ele existia e que estava desmarcado. Quando volta, conta como novo e entra marcado.

Isso pode acontecer em qualquer atualização que troque o `.app`, em reinstalações, ou se o painel for aberto durante uma cópia. O teste reproduziu os dois casos:

```
usuário marca só Slack:                  ["Slack"]
Zoom some em uma varredura e volta:      ["Slack", "Zoom"]
Zoom incompleto durante a cópia, depois: ["Slack", "Zoom"]
```

**Impacto:** a seleção se corrompe aos poucos, e o próximo clique abre apps que o usuário tinha excluído.

**Correção:** trocar a linha 117 por `known.formUnion(ids)` e remover a 118. Testei em uma cópia: nos dois cenários o resultado fica `["Slack"]`. Junto com isso, `setAllChecked(false)` (linha 76) deve somar a `unchecked` em vez de substituir, para não esquecer apps ausentes.

### 2. "Marcar todos" e "Desmarcar todos" são destrutivos e ignoram a busca
**Onde:** `Sources/GoGo/LauncherView.swift:198-199`, `Sources/GoGo/AppCatalog.swift:74-79` · **Executado**

- Os dois itens são vizinhos no menu, agem na hora e gravam em disco. Não há confirmação nem desfazer.
- Com uma busca ativa (por exemplo, "adobe"), "Marcar todos" marca **todos** os apps do Mac, não os filtrados.
- Inclui os utilitários de `/System/Applications/Utilities`. No teste, o clique seguinte abriu o Assistente de Migração.

**Impacto:** um clique errado perde toda a seleção, ou faz o próximo clique abrir dezenas de apps. O README (linha 7) ainda sugere "Marcar todos" no primeiro uso.

**Correção:**
1. Com busca ativa, aplicar só aos apps visíveis e mudar o rótulo ("Marcar 4 resultados").
2. Guardar o conjunto anterior e oferecer "Desfazer".
3. Deixar os apps de `.system` fora do "Marcar todos".
4. Pedir confirmação ao abrir muitos apps de uma vez (por exemplo, mais de 15).

---

## Média

### 3. Apps novos da Apple e desinstaladores entram marcados
**Onde:** `Sources/GoGo/AppCatalog.swift:106-117`, `:143-145` · **Executado**

O README (linha 7) promete a marcação automática só para `/Applications` e `~/Applications`. O código aplica a mesma regra a `/System/Applications` e às subpastas. No teste, `Games.app` (sistema) e `Suite/Uninstall Suite.app` entraram marcados.

**Impacto:** depois de uma atualização do macOS, o clique abre apps que ninguém escolheu. Instalar uma suíte pode incluir o desinstalador dela.

**Correção:** marcar automaticamente só quando `source != .system` e o app estiver na raiz da pasta; os demais entram em `unchecked`. O campo `source` já existe e hoje não é usado.

**Decisão sua:** vale reconsiderar se app novo deve entrar marcado. Entrar desmarcado, com um aviso no painel, é mais previsível.

### 4. `state.json` ilegível apaga a seleção em silêncio
**Onde:** `Sources/GoGo/AppCatalog.swift:177-182`, `:107-112` · **Executado**

Qualquer erro de leitura ou decodificação é ignorado. Com `known` vazio, o app conclui que é a primeira execução, desmarca tudo e sobrescreve o arquivo.

**Impacto:** a gravação é atômica, então a corrupção comum é improvável. O risco maior é uma versão futura: se `State` ganhar um campo obrigatório, todos os usuários perdem a seleção ao atualizar.

**Correção:** tratar como primeira execução só quando o arquivo não existe. Em erro, renomear para `state.json.bak`, registrar no log e avisar. Incluir um campo `version` opcional.

### 5. A lista anda sob o cursor a cada clique
**Onde:** `Sources/GoGo/LauncherView.swift:26-27`, `:46-51`, `:62-67` · **Código**

Ao clicar, a linha sai imediatamente da seção e a de baixo ocupa o lugar. Um duplo clique em "Marcados" desmarca dois apps. O segundo vai para "Não marcados", que fica recolhido, então o erro passa despercebido.

**Impacto:** alterações acidentais na tarefa principal do painel.

**Correção:** congelar a divisão das seções enquanto o painel está aberto. O clique muda só o check, e a linha troca de seção na próxima abertura.

### 6. No primeiro uso, clicar no ícone não faz nada visível
**Onde:** `Sources/GoGo/AppDelegate.swift:120-124`, `Sources/GoGo/LauncherView.swift:41-55` · **Executado** (0 apps abertos)

- Nada vem marcado, então o primeiro clique só pisca o ícone. A dica de usar o botão direito aparece apenas no tooltip.
- Quando o usuário acha o painel, ele está vazio e a lista de apps está recolhida.
- Não há `applicationShouldHandleReopen`: abrir o GoGo de novo pelo Finder ou Spotlight não faz nada. Se o ícone ficar escondido (barra cheia ou notch), só `gogo://menu` leva ao painel.

**Impacto:** o app parece quebrado para quem acabou de instalar.

**Correção:** em `launchAll()`, abrir o painel se não houver nenhum app marcado. Expandir "Não marcados" quando "Marcados" estiver vazio. Implementar `applicationShouldHandleReopen` abrindo o painel.

### 7. Apps em subpastas, ou ainda sendo copiados, não são detectados
**Onde:** `Sources/GoGo/AppCatalog.swift:54-58`, `:125-130`, `:201-212`; `Sources/GoGo/AppDelegate.swift:120-124` · **Código**; o momento exato dos eventos do kqueue está **não confirmado**

- O observador cobre só a raiz de cada pasta. Mudanças em `/Applications/Setapp/`, por exemplo, não geram evento.
- Um app grande cria a pasta `.app` no início da cópia. A varredura roda 1,5 s depois, encontra o pacote incompleto e o descarta. O fim da cópia acontece dentro do `.app` e não altera a raiz.
- O clique esquerdo não refaz a varredura. A lista só se corrige quando o painel é aberto.

**Impacto:** app recém-instalado não abre no clique, contrariando o README. App movido ou removido de uma subpasta falha em silêncio.

**Correção:** trocar o `DirectoryWatcher` por FSEvents, que é recursivo. Alternativa menor: chamar `rescan()` também em `launchAll()`, o que só é seguro **depois** de corrigir o item 1.

### 8. Falhas silenciosas
**Onde:** `Sources/GoGo/Launcher.swift:21-25`, `Sources/GoGo/LauncherView.swift:201-207`, `Sources/GoGo/LoginItem.swift:4` · **Código**

- Se um app não abre, o erro só vai para o log do sistema.
- "Iniciar com o macOS" usa `try?`: em caso de erro, a opção volta para desligada sem explicação.
- O estado `.requiresApproval` (usuário desativou nos Ajustes) é tratado como desligado, e a tela não diz o que fazer.

**Correção:** juntar as falhas de abertura e avisar ("Não foi possível abrir: X"). No login, mostrar o erro e, em `.requiresApproval`, chamar `SMAppService.openSystemSettingsLoginItems()`.

### 9. Teclado e VoiceOver
**Onde:** `Sources/GoGo/LauncherView.swift:117-132`, `:149-167`, `:211-213`, `:243-271`; `Sources/GoGo/AppDelegate.swift:77-85` · **Código**

- Depois de buscar, Enter e as setas não fazem nada: não há `onSubmit` nem navegação na lista.
- Não existe atalho para abrir o painel. ⌃⌥⌘G só abre os apps.
- Não há nenhuma chamada de acessibilidade no projeto. A linha é um botão com imagem, sem informar "marcado" ou "desmarcado". O ícone da barra, desenhado em código, não tem descrição.
- O acionamento pelo VoiceOver não é um clique direito, então cai em "abrir todos". O painel fica fora do alcance. *(Não confirmado em um Mac.)*

**Correção:** Enter alterna o primeiro resultado e as setas navegam. Usar `Toggle` ou `.accessibilityValue` e o traço de toggle na linha. Definir `accessibilityDescription` no ícone. Criar um segundo atalho para o painel.

### 10. Distribuição sem assinatura verificável
**Onde:** `Makefile:41`, `:74`; `README.md:33-35` · **Binário**: assinatura ad-hoc, hardened runtime desligado nas duas arquiteturas

**Impacto:** quem baixa não consegue confirmar a autoria. O README ensina `xattr -dr com.apple.quarantine`, que pula a checagem do Gatekeeper. Se o release for trocado, o usuário não percebe.

**Correção:**
- *Sem custo:* publicar o SHA-256 no texto do release, manter só o caminho pelos Ajustes no README e adicionar `--options runtime` ao `codesign`.
- *Definitiva:* assinar com Developer ID e notarizar. Exige conta Apple Developer paga.

### 11. Foco devolvido ao app errado
**Onde:** `Sources/GoGo/LauncherPopover.swift:57-74`, `:97-105`; `Sources/GoGo/LauncherView.swift:222-230` · **Código**; efeito visual **não confirmado**

Ao fechar, o painel sempre reativa o app que estava na frente antes de ele abrir. Dois cenários ruins:

- **Clicar em outro app para fechar:** estava no Safari, clicou no Terminal, e o GoGo pede para reativar o Safari. O macOS 14+ pode recusar o pedido, então talvez seja intermitente.
- **"Sobre o GoGo":** a janela abre e, quando a animação do painel termina, o app anterior volta para a frente e pode cobri-la.

**Correção:** reativar o app anterior só quando o painel fecha por Esc e o GoGo ainda está ativo (`NSApp.isActive`). Limpar `previousApp` antes de mostrar o "Sobre".

---

## Baixa

**12. O botão mostra um número errado.** `LauncherView.swift:28`, `:188` · **Executado.** "Abrir 4 apps" abriu 3, porque um já estava rodando. *Correção:* contar só os que não estão abertos e mostrar "Todos já abertos" quando for zero.

**13. O selo "aberto" fica desatualizado.** `LauncherView.swift:16-18`, `:31` · **Código.** Só é recalculado quando a tela redesenha por outro motivo, e nunca aparece para apps sem bundle ID, embora `Launcher.swift:12` trate esse caso. *Correção:* observar `didLaunchApplication` e `didTerminateApplication` e reutilizar `Launcher.isRunning`.

**14. Contraste baixo no modo claro.** `LauncherView.swift:176`, `:259-260` · **Estimado** com as cores padrão do sistema. O texto "aberto" (verde sobre verde claro) fica em cerca de 1,7:1 e as mensagens de lista vazia (`.tertiary`) em cerca de 1,9:1; o recomendado é 4,5:1. Uma dessas mensagens é a única instrução do primeiro uso. *Correção:* texto em `.primary` ou `.secondary`, com o verde só no fundo ou em um ponto.

**15. "Não marcados" parece travado durante a busca.** `LauncherView.swift:55`, `:150`, `:155` · **Código.** Com texto na busca a seção fica sempre aberta; clicar no cabeçalho muda o estado escondido, mas a lista não recolhe. *Correção:* desativar o cabeçalho durante a busca.

**16. Nomes longos são cortados sem tooltip.** `LauncherView.swift:107`, `:253`; `AppCatalog.swift:160` · **Código.** A largura é fixa em 340 pt. O sufixo "(pasta)", que diferencia apps homônimos, fica no fim e é cortado primeiro. *Correção:* `.help(app.url.path)` e `.truncationMode(.middle)`.

**17. O atalho pode falhar sem aviso e não é configurável.** `HotKey.swift:15-24`, `AppDelegate.swift:30` · **Código.** O retorno de `RegisterEventHotKey` é ignorado, e a tela anuncia ⌃⌥⌘G mesmo assim. *Correção:* verificar o `OSStatus` e avisar. Tornar configurável só se houver demanda.

**18. Trabalho repetido na thread principal.** `AppCatalog.swift:95-123`, `:184-194`; `AppDelegate.swift:88` · **Executado** (regravação). Abrir o painel relê todos os pacotes e regrava o `state.json` mesmo sem mudanças. O custo em tempo **não foi medido**. *Correção:* gravar só quando houver mudança. Mover a varredura para segundo plano apenas se uma medição justificar.

**19. Apps que não aparecem na lista.** `AppCatalog.swift:132-148` · **Executado** com pastas de teste.
- Apps a dois níveis de profundidade e pastas que são links simbólicos (comum com Nix) são ignorados.
- Dois apps com o mesmo bundle ID viram um só, e dentro da mesma raiz qual fica depende da ordem de leitura.
- **Não confirmado: o Safari pode estar ausente.** Desde o Ventura ele é um link em `/Applications`, com [relatos](https://forums.macrumors.com/threads/question-about-this-symlink.2375942) de que é marcado como oculto, e a varredura usa `.skipsHiddenFiles`. Basta procurar "Safari" no painel. Se faltar, este item sobe para Média.

**20. `gogo://launch` pode ser acionado por qualquer app ou página.** `AppDelegate.swift:52-75` · **Código.** O efeito se limita a abrir apps que o usuário já marcou, e os navegadores costumam pedir confirmação. *Correção:* aceitável como está. Basta um intervalo mínimo entre disparos e remover o `snapshot` (item 21).

**21. Código morto e diagnóstico no app publicado.** **Código** e **Binário.**

| O quê | Onde |
|---|---|
| `gogo://snapshot`, que grava PNG na pasta temporária; `?bottom` | `AppDelegate.swift:61-70`, `:103-110`; `LauncherPopover.swift:9`, `:80-83`, `:89-95`; `LauncherView.swift:87-89` |
| `onChange`, chamado 3 vezes e nunca atribuído | `AppCatalog.swift:25`, `:71`, `:78`, `:121` |
| Retornos nunca usados | `AppCatalog.swift:93-95`, `Launcher.swift:16-17` |
| Log de altura a cada mudança de layout | `LauncherView.swift:79` |
| `source`, gravado e nunca lido (**manter**: resolve o item 3) | `InstalledApp.swift:15` |

*Correção:* remover, ou colocar o diagnóstico em `#if DEBUG`. São cerca de 40 linhas.

**22. Makefile frágil.**
- `Makefile:5`: o caminho `.build/out/...` está fixo. Existe na máquina que gerou o release (**Binário**), mas [outras versões do SwiftPM](https://liamnichols.github.io/2020/08/01/building-swift-packages-as-a-universal-binary.html) usam `.build/apple/...`. Nelas, `make dist` falha com a mensagem enganosa "binário não é universal". *Correção:* usar `swift build --show-bin-path`.
- `Makefile:44-53`: o comentário das linhas 60-62 explica que pastas do iCloud invalidam a assinatura, mas `make app` e `make install` continuam montando dentro do projeto. *Correção:* usar a mesma pasta temporária.
- `Makefile:33-42` e `:68-74`: a montagem do `.app` está duplicada. *Correção:* fazer `dist` usar a mesma receita.
- `Makefile:65-91`: se `dist` falhar no meio, o DMG fica montado e a pasta temporária fica para trás. *Correção:* um `trap` de limpeza.
- `Makefile:76`: o zip contém arquivos `._*` dentro do `.app` (**Binário**). Extraído por ferramentas que não os tratam, isso pode invalidar a assinatura (**não confirmado**). *Correção:* `ditto --norsrc --noextattr`.

**23. Repositório público.**
- **Sem LICENSE:** legalmente, ninguém pode reutilizar nem redistribuir o código.
- **Sem testes nem CI:** os itens 1 a 4 teriam sido pegos por testes simples. As pastas estão fixas em `AppCatalog.swift:31-43`; recebê-las pelo `init` torna a classe testável.
- **Dados pessoais:** o histórico do git expõe um e-mail pessoal do autor, e o binário contém o caminho da pasta pessoal do autor. *Correção:* usar o e-mail `noreply` do GitHub daqui em diante e `strip -S` no release. Apagar o e-mail já publicado exigiria reescrever o histórico.

---

## Plano de correção

Todos os lotes foram aplicados; ver "Situação das correções". Cada lote é pequeno, independente e testável. A ordem importa entre os lotes 1 e 4.

| Lote | Itens | O que muda | Risco |
|---|---|---|---|
| **1. Proteger a seleção** | 1, 3, 4 | `AppCatalog` recebe as pastas pelo `init`; correções e testes | Baixo |
| **2. Evitar acidentes** | 2, 5, 12, 15 | Ações em massa com filtro e desfazer; lista estável; contagem correta | Médio |
| **3. Primeiro uso e erros** | 6, 8, 11 | Painel abre se nada estiver marcado; avisos de falha; foco correto | Médio, requer Mac |
| **4. Detecção de apps** | 7, 18, 19 | FSEvents; gravar só com mudança; Safari e links simbólicos | Médio |
| **5. Limpeza e build** | 20, 21, 22 | Remover diagnóstico e código morto; Makefile | Baixo |
| **6. Acessibilidade e visual** | 9, 13, 14, 16, 17 | Teclado, VoiceOver, contraste, tooltips, atalho | Médio, requer Mac |
| **7. Distribuição** | 10, 23 | LICENSE, checksums, CI, hardened runtime; notarização opcional | Baixo |

**Decisões suas:** app novo deve entrar marcado ou desmarcado (o lote 1 manteve marcado, só para a raiz de `/Applications` e `~/Applications`)? Vale pagar a conta Apple Developer (lote 7)? Qual licença (lote 7)?

## O que ficou sem analisar na auditoria

Parte destes pontos foi verificada depois, no CI (ver "Situação das correções"). Continuam em aberto: notch, vários monitores, textos maiores, memória e consumo em repouso, e se abrir vários apps faz cada um roubar o foco.

- **Telas reais:** aparência, animações, modo escuro, telas pequenas ou com notch, vários monitores e textos maiores.
- **Compilação completa no macOS:** aqui só rodei `AppCatalog` e `Launcher` com stubs. Os demais arquivos passaram apenas na checagem de sintaxe.
- **Desempenho real:** tempo de varredura, memória e consumo em repouso.
- **O DMG:** inspecionei apenas o zip. Também não comprovei que o binário foi gerado exatamente deste código; `Info.plist` e ícone são idênticos aos do repositório.
- **Comportamentos a testar em um Mac:**
  - Safari aparece na lista? (19)
  - A janela "Sobre" fica coberta? O foco volta para o app errado? (11)
  - Clicar com o botão direito no ícone, com o painel aberto, fecha ou reabre? O painel pode fechar no pressionar e reabrir no soltar (`LauncherPopover.swift:53-55`).
  - Abrir vários apps faz cada um roubar o foco? `Launcher.swift:20` não define `activates`.
  - "Iniciar com o macOS" funciona com assinatura ad-hoc?
