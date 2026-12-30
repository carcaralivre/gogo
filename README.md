# GoGo

Launcher nativo de menu bar para macOS. Fica como um ícone `>>` na barra superior.

- **Clique esquerdo** no ícone (ou **⌃⌥⌘G**): abre todos os apps marcados que ainda não estão rodando.
- **Clique direito**: painel com busca, a lista dos apps **marcados** e uma seção **Não marcados** colapsada. Clicar num app só alterna o check (ele troca de seção na próxima abertura); o painel fica aberto até você clicar fora ou apertar Esc.
- Na primeira execução nada vem marcado, e o clique abre a lista para você escolher (use o menu para escolher, ou **Marcar todos, menos os do macOS**). Daí em diante, apps novos instalados direto em `/Applications` ou `~/Applications` entram na lista já marcados; os do sistema e os de subpastas entram desmarcados.
- **Marcar/Desmarcar todos** ficam na engrenagem, valem só para os resultados quando há busca e podem ser desfeitos enquanto o painel está aberto.
- Acima de 15 apps a abrir de uma vez, o GoGo pede confirmação.
- Abrir o GoGo de novo pelo Finder ou Spotlight também mostra a lista, útil se o ícone ficar escondido pelo notch.
- **Teclado**: ⌃⌥⌘L mostra a lista. Digite para buscar, use ↑ ↓ para escolher, Enter para marcar ou desmarcar e Esc para fechar.
- Opção **Iniciar com o macOS** no menu.
- URL scheme: `open gogo://launch` dispara o mesmo que o clique esquerdo; `open gogo://menu` abre/fecha o painel (bom para Atalhos, Raycast, scripts).

Fontes de apps: `/Applications`, `~/Applications` e `/System/Applications` (inclusive subpastas como `Utilities`, até dois níveis).

## Build

Requer Xcode (Swift 6). Não precisa de projeto Xcode; é um Swift Package.

```bash
make install   # compila, monta GoGo.app, instala em /Applications e abre
```

Outros alvos: `make app` (só monta `build/GoGo.app`), `make run` (roda de `build/`), `make icon` (regenera `Resources/AppIcon.icns`), `make dist` (DMG e zip para distribuir), `make test` (testes), `make clean`.

## Instalar em outro Mac

Baixe o DMG mais recente em [Releases](https://github.com/carcaralivre/gogo/releases), ou gere você mesmo:

```bash
make dist
```

Isso gera `dist/GoGo-<versão>.dmg` e `dist/GoGo-<versão>.zip` com binário universal (Apple Silicon e Intel), e `dist/SHA256SUMS` para colar no texto do release. Para publicar uma versão, mude `CFBundleShortVersionString` em `Resources/Info.plist` e dê push: o CI cria o rascunho do release com esses arquivos, e falta só revisar e publicar.

No outro Mac:

1. Confira se o arquivo é o mesmo que foi publicado: `shasum -a 256 GoGo-<versão>.dmg` deve bater com o SHA-256 da página do release.
2. Abra o DMG e arraste **GoGo** para **Aplicativos**.
3. Na primeira abertura o macOS vai bloquear, porque o app é assinado só localmente (sem conta Apple Developer paga não há notarização). Em **Ajustes do Sistema → Privacidade e Segurança**, role até o aviso sobre o GoGo e clique em **Abrir Mesmo Assim**.
4. Opcional: no painel do GoGo, engrenagem → **Iniciar com o macOS**.

Isso só é preciso uma vez por Mac. Alternativa, se o outro Mac tiver Xcode: clone o projeto e rode `make install`.

Estado (apps já vistos e desmarcados) fica em `~/Library/Application Support/GoGo/state.json`. Se o arquivo ficar ilegível, a seleção recomeça vazia e o original é guardado como `state.json.bak`.

## Licença

[MIT](LICENSE).
