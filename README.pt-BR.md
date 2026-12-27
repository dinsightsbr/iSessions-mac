# iSessions

[![CI](https://github.com/dinsightsbr/iSessions-mac/actions/workflows/ci.yml/badge.svg)](https://github.com/dinsightsbr/iSessions-mac/actions/workflows/ci.yml)
[![Licença: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Plataforma: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)

[English](README.md) · **Português (Brasil)**

Os limites de uso das suas contas Claude, na barra de menus do Mac.

<p align="center">
  <img src="docs/images/overview.png" width="400" alt="O painel do iSessions na aba Todas: no topo, a conta para usar agora; abaixo, uma linha por conta com uma barra para cada limite e o horário de reset">
</p>

O iSessions é um app nativo de barra de menus (Swift, SwiftUI e AppKit), sem dependências. Ele lê o
login que o Claude Code já deixou na sua máquina, pergunta à Anthropic quanto de cada limite foi
usado e mostra a resposta. Ele só lê: nunca faz login, nunca renova token, nunca muda uma credencial
e nunca manda nada para um modelo responder.

> **Projeto independente.** O iSessions não tem vínculo, apoio nem aprovação da Anthropic, e depende
> de endpoints que não são documentados. Leia
> [Sem vínculo com a Anthropic](#sem-vínculo-com-a-anthropic) antes de usar.

> **Idioma:** a interface do app está só em português do Brasil por enquanto. Contribuições de
> tradução são muito bem-vindas; veja [Contribuir](#contribuir).

## Antes de começar

- **macOS 14 (Sonoma) ou mais novo.** O iSessions não roda em Linux, em Windows nem em VPS. De um
  Mac, dá para acompanhar por SSH uma conta logada num servidor, desde que o login lá esteja em
  arquivo.
- **Uma assinatura do Claude** (Pro, Max ou Team). Os limites mostrados são os da assinatura; uma
  chave de API não tem esses limites. Um token criado com `claude setup-token` também não serve.
- **Claude Code**, com o login feito na conta que você quer acompanhar.
- **Xcode 26 ou mais novo**, para compilar o app. Ele próprio pede macOS 15.6 ou mais novo, então um
  Mac ainda no macOS 14 roda o iSessions, mas não o compila. Ainda não há versão pronta para baixar.

## Instalar

Por enquanto, instalar é compilar o app e copiar para `/Applications`.

1. Instale o Xcode 26 ou mais novo e abra uma vez, para ele terminar a própria instalação. O código
   usa o Liquid Glass, que só existe no SDK do macOS 26. O app em si roda no macOS 14 e no 15.
2. No Terminal, baixe o código e compile:

   ```bash
   git clone https://github.com/dinsightsbr/iSessions-mac.git
   cd iSessions-mac
   bash scripts/build-app.sh
   ```

3. Copie o app e abra:

   ```bash
   rm -rf /Applications/iSessions.app
   cp -R build/iSessions.app /Applications/
   open /Applications/iSessions.app
   ```

O ícone aparece na barra de menus. Não há ícone no Dock.

Para atualizar, saia do iSessions, rode `git pull` na mesma pasta e repita os passos 2 (só o último
comando) e 3. O app tem assinatura ad-hoc, então o macOS pode ver um novo build como outro app. Se as
notificações ou o **Abrir ao iniciar sessão** pararem depois de atualizar, ligue de novo.

## A primeira conta, em três passos

Este é o caso mais comum: uma conta, neste Mac.

1. **Entre com o Claude Code**, se ainda não entrou. No Terminal: `claude auth login`.
2. **Adicione a conta.** Clique no ícone do iSessions, abra a aba **Contas** e clique em
   **Adicionar conta**. Dê um nome, deixe **Este Mac** selecionado e a pasta vazia.
3. **Confira e salve.** Clique em **Testar conexão**. Quando aparecerem o plano e o uso, clique em
   **Adicionar**.

Os limites passam a aparecer no painel e na barra de menus, e são atualizados a cada 5 minutos.

## Mais contas

| Origem | O que o iSessions lê | Bom saber |
| --- | --- | --- |
| **Este Mac** | O item do Keychain que o Claude Code criou para a pasta. Se não houver, `<pasta>/.credentials.json`. | Pasta vazia quer dizer `~/.claude`. |
| **Arquivo** | Um arquivo de credenciais gravado pelo Claude Code, no caminho que você informar. | Uma cópia para de funcionar quando o token dela vence, porque o Claude Code renova o original, não a cópia. |
| **SSH** | O arquivo de credenciais no seu servidor, por padrão `~/.claude/.credentials.json`. | Veja [Uma conta num servidor](#uma-conta-num-servidor). |

### Segunda conta no mesmo Mac

O Claude Code guarda um login por pasta de configuração. Entre na segunda conta usando uma pasta só
dela:

```bash
CLAUDE_CONFIG_DIR=~/.claude-2 claude auth login
```

Depois, adicione uma conta no iSessions com **Este Mac** e essa mesma pasta, `~/.claude-2`. O app
mostra esse comando, pronto para copiar. Daí em diante, `CLAUDE_CONFIG_DIR=~/.claude-2 claude` abre o
Claude Code na segunda conta.

### Uma conta num servidor

O iSessions roda o `ssh` do próprio Mac e lê o arquivo com `cat`. Não grava nada no servidor. Para
funcionar:

- a sua chave SSH precisa estar carregada no agente (`ssh-add`), porque o app nunca pede senha;
- você precisa ter conectado nesse host uma vez pelo Terminal. O iSessions recusa um servidor cuja
  chave ele não conhece, ou cuja chave mudou;
- o login no servidor precisa estar em arquivo, como acontece no Linux. Um login guardado no Keychain
  de outro Mac não pode ser lido assim.

Os apelidos do `~/.ssh/config` funcionam no campo do host. Se o Claude Code usa outra pasta no
servidor, mude o caminho remoto.

### Quando a conta mostra "Reconectar"

O token do Claude Code dura cerca de 8 horas, e quem renova é o próprio Claude Code, quando roda. O
iSessions nunca renova. Se você passa um tempo sem usar uma conta, o token vence e ela mostra
**Reconectar**, com um comando para copiar:

1. Abra o Claude Code nessa conta (`claude`, ou `CLAUDE_CONFIG_DIR=<pasta> claude`). Costuma bastar.
2. Se não bastar, faça login de novo: `claude auth login`, com o mesmo `CLAUDE_CONFIG_DIR` na frente
   quando a conta tem pasta própria.

Para uma conta de servidor, faça isso no servidor. O iSessions lê o login novo na próxima atualização.

## O que aparece

Clique no ícone para abrir o painel. Ele abre em **Todas**. O clique direito abre um menu rápido.

- **Barra de menus.** O tempo que falta na sessão de 5 horas, quanto dela foi usado, e a semana:
  `2h13 42% · 7d 12%`. O texto fica laranja quando algum limite dessa conta chega a 70% e vermelho em
  90%. Dá para mostrar só a sessão ou só o ícone.
- **Todas.** Uma linha por conta, com uma barra para a sessão de 5 horas e uma para cada limite
  semanal: todos os modelos e, quando o plano tem, cada modelo separado. A coluna da direita é o
  horário de reset. Clique numa conta para colocá-la na barra de menus e abrir os detalhes.
- **Usar agora.** Com duas ou mais contas, o topo de **Todas** diz qual tem mais folga, contando a
  sessão e a semana. Contas no limite, ou que o app não conseguiu ler, ficam de fora. Um botão copia o
  comando que abre o Claude Code nessa conta, quando o login dela está neste Mac.
- **Previsão de ritmo.** A parte clara de cada barra mostra onde o limite vai estar no reset, no ritmo
  atual. Se ele chegar a 100% antes, o horário de reset fica laranja; deixe o cursor sobre a linha para
  ver quando. A sessão segue a última hora e os limites semanais seguem as últimas 24 horas, ou a média
  até agora quando falta histórico. É uma estimativa, não uma promessa.
- **Resumo.** Todos os limites de uma conta, com a porcentagem, o horário de reset, a contagem
  regressiva e a previsão em texto. O uso extra aparece quando está ligado na conta.
- **Histórico.** Um gráfico pequeno por conta, todos na mesma escala, em 24 horas, 7 dias ou 30 dias.
  Escolha uma conta para ver cada limite dela. O iSessions só registra enquanto está aberto, então
  falhas na linha são normais.
- **Notificações.** Uma quando um limite passa de 80% e outra em 95%.

Os horários aparecem no fuso do seu Mac.

<p align="center">
  <img src="docs/images/summary.png" width="360" alt="A aba Resumo: cada limite de uma conta, com a porcentagem usada, o horário de reset e a previsão de ritmo">
  &nbsp;&nbsp;
  <img src="docs/images/history.png" width="360" alt="A aba Histórico: um gráfico pequeno de uso por conta, todos no mesmo eixo de tempo">
</p>

## Ajustes

Ficam no fim da aba **Contas** e são salvos na hora.

| Ajuste | O que faz |
| --- | --- |
| **Atualizar a cada** | De 2 a 60 minutos; 5 por padrão. |
| **Barra de menus** | Sessão e semana, só sessão ou só ícone. |
| **Mostrar nome da conta na barra** | Põe o nome da conta antes dos números. |
| **Aparência** | Escuro, ou igual ao sistema. |
| **Notificar em 80% e 95%** | Ligado por padrão. Só funciona no `.app`. |
| **Abrir ao iniciar sessão** | Só aparece no `.app`. |

Na mesma aba dá para pausar, editar e remover contas. Remover uma conta apaga o histórico dela no
iSessions e não mexe no login do Claude Code.

## Privacidade

- **O que lê:** o login do Claude Code de cada conta que você adicionar, a cada atualização, e mais
  nada do Claude Code. Suas conversas e seus projetos nunca são lidos.
- **Para onde manda:** o token de acesso vai só para `api.anthropic.com`, para consultar o uso e o
  perfil (e-mail, organização e plano). Se você cadastrar uma conta por SSH, o app também se conecta
  ao seu servidor.
- **O que grava**, em `~/Library/Application Support/br.dinsights.isessions/`, em arquivos que só o
  seu usuário lê:
  - `accounts.json`: nomes, origens (pasta, arquivo, ou host e usuário de SSH), e-mail, organização e
    plano. Sem tokens;
  - `accounts.json.invalid`: uma cópia desse arquivo, feita só se uma parte dele não puder ser lida,
    antes de o app gravar por cima;
  - `history.jsonl`: as leituras de uso dos últimos 30 dias.
- **O que nunca faz:** gravar um token (eles ficam só em memória), renovar um token, fazer login,
  mudar uma credencial ou mandar algo para um modelo responder.
- **Sem telemetria**, sem análise de uso e sem checagem de atualização.

## Sem vínculo com a Anthropic

O iSessions é um projeto independente. Não tem vínculo, apoio nem aprovação da Anthropic. "Claude" e
"Claude Code" são marcas da Anthropic, citadas aqui só para dizer com o que o app funciona.

Antes de usar, saiba que:

- Os dois endpoints que ele consulta, `/api/oauth/usage` e `/api/oauth/profile`, não são
  documentados. Podem mudar ou parar a qualquer momento, e o iSessions pararia junto.
- As regras da Anthropic dizem que o OAuth existe para o uso normal do Claude Code e dos apps dela, e
  que desenvolvedores terceiros não podem coletar, guardar ou intermediar credenciais do Claude.ai.
- Não conhecemos permissão explícita para medidores como este. O iSessions lê o login na sua máquina,
  não o grava e só o envia à Anthropic. Isso descreve como ele funciona. Não é uma permissão.

O uso é por sua conta e risco. Leia a
[página de regras da Anthropic](https://code.claude.com/docs/en/legal-and-compliance) e decida por
você. Use só contas que são suas.

## Desinstalar

1. Se você ligou **Abrir ao iniciar sessão**, desligue.
2. Clique com o botão direito no ícone e escolha **Sair do iSessions**.
3. Apague o app, os dados e os ajustes:

   ```bash
   rm -rf /Applications/iSessions.app
   rm -rf ~/Library/Application\ Support/br.dinsights.isessions
   defaults delete br.dinsights.isessions
   defaults delete br.dinsights.isessions.demo
   ```

   A última linha é dos ajustes da [demonstração](#desenvolvimento). Se você nunca a abriu, o comando
   responde que o domínio não foi encontrado, e está tudo certo.

Os logins do Claude Code ficam como estão.

## Desenvolvimento

```bash
swift build                     # build de debug
swift test                      # testes
bash scripts/run-dev.sh         # roda o build de debug com as suas contas de verdade
bash scripts/build-app.sh       # release, assinatura ad-hoc, em build/iSessions.app
```

Não é preciso ter conta para ver a interface. A demonstração tem cinco contas inventadas, não faz
requisição de rede e não lê nem altera as suas contas e o seu histórico:

```bash
.build/debug/iSessions --demo --open
```

Os outros argumentos funcionam junto com `--open`. As contas são contadas a partir do 0.

| Argumento | Efeito |
| --- | --- |
| `--demo` | contas e histórico de exemplo, só em memória |
| `--open` | abre o painel ao iniciar |
| `--tab all\|summary\|history\|accounts` | abre o painel nessa aba |
| `--then-tab <aba>` | troca de aba logo depois, para conferir o redimensionamento |
| `--history-metric session\|weekly` | o que o histórico compara |
| `--history-range 24h\|7d\|30d` | o período do histórico |
| `--history-account <n>` | mostra o histórico de uma conta |
| `--edit <n>` | abre o formulário de edição de uma conta |
| `--expired-login <n>` | mostra uma conta com o token vencido; só com `--demo`, e funciona também sem `--open` |
| `--frame-file <arquivo>` | grava o retângulo do painel como `x,y,w,h`, pronto para `screencapture -R` |

Notificações e **Abrir ao iniciar sessão** só funcionam no `.app`. O log usa o subsystem
`br.dinsights.isessions`:

```bash
log stream --predicate 'subsystem == "br.dinsights.isessions"'
```

## Arquitetura

```
Sources/iSessions/
  App/          ponto de entrada, AppDelegate, argumentos de desenvolvimento
  Models/       contas, limites, estado da conexão
  Credentials/  o formato do login do Claude Code e os leitores (Keychain, arquivo, SSH)
  Providers/    as duas requisições HTTP e a conversão do JSON em limites
  Services/     atualização, estado do app, ritmo, "Usar agora", histórico, avisos, demonstração
  Storage/      accounts.json e history.jsonl
  Support/      processos, datas, arquivos privados, log
  UI/           item da barra de menus, painel de vidro, uma view por aba
```

O caminho de uma consulta, as regras exatas e os motivos estão, em inglês, em
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Contribuir

Contribuições são bem-vindas, em português ou inglês: relatos de bug, ideias, correções e
principalmente a tradução da interface. Leia o [CONTRIBUTING.md](CONTRIBUTING.md) e o
[Código de Conduta](CODE_OF_CONDUCT.md). Para relatar um problema de segurança, veja o
[SECURITY.md](SECURITY.md). Nunca cole um token numa issue.

## Licença

[MIT](LICENSE) © 2026 Data Insights
