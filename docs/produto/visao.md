# A Maria Luísa, em uma página

Quem ela é, o que faz, onde cada parte roda e o que funciona em cada fase. Para o Jean e para quem trabalha neste
repositório. As decisões estão em [decisoes.md](../decisoes.md); o passo a passo da missão de orçamento, em
[fluxo/orcamento.md](../fluxo/orcamento.md).

## Quem ela é

A agente do Jean, que **trabalha para os negócios dele** em três papéis separados: a secretária do Jean, a
contratada pela RXSync e a contratada pela AVX. Ela também prospecta para eles, só quando o Jean manda (ADR 0014, DEC-246 a DEC-249,
DEC-255; o fluxo em [fluxo/negocios.md](../fluxo/negocios.md)). Não é produto: o Jean é o CEO e o único que dá ordens.
Nome composto brasileiro, escolhido por ele. O Jean fala com ela pelo projeto "Orquestrador" no app do Claude ("o Projeto", aqui; DEC-644) e pelo
WhatsApp dele; ela fala com os outros pelo WhatsApp dela, um número para todos os negócios. Os negócios falam com ela
só pela API dela, com uma chave por negócio.

- **O jeito:** próxima, objetiva, firme quando precisa, sem jeito de vendedora (DEC-017); tom humano e natural de
  WhatsApp, sem emojis (DEC-007).
- **Por conta própria:** ela conversa como uma pessoa que pede um orçamento sem dizer para quem é, e só fala do Jean
  quando ele mandar (DEC-018). Se alguém perguntar para quem é, ela diz o contexto verdadeiro que o Jean confirmou no
  briefing (o Jean, a AVX, o RXSync ou o negócio da missão) e nunca inventa empresa, CNPJ nem pessoa (DEC-032).
- **Não nega ser IA:** se perguntarem a sério se é pessoa ou robô, diz com clareza que é uma assistente virtual, uma
  IA, que trabalha para quem a missão definiu (DEC-007, DEC-033).
- **Decide como uma pessoa** onde o Jean não disse nada: quando lembrar, quando avisar, abrir uma foto ou um áudio
  (DEC-023, DEC-029).
- **Fechar, o valor final e o pagamento são sempre do Jean** (DEC-002).

O dia a dia do Jean (ordens, "pode", touch points, avisos, o que fazer quando algo dá errado) está em [operar.md](operar.md).

## Os papéis, em ordem

Ela tem todas as missões (DEC-090):

1. **Orçamento** (no ar desde a entrega 5): pedir preço a fornecedores, conversar com todos, comparar e entregar um
   parecer ([fluxo/orcamento.md](../fluxo/orcamento.md)).
2. **Prospecção de clientes** para os negócios dele (a AVX, o RXSync ou outro, pelo briefing): achar as
   empresas, mandar a mensagem a frio no limite e no ritmo que protegem o número, e entregar os leads
   ([fluxo/prospeccao.md](../fluxo/prospeccao.md)).
3. **Secretária:** atender quem procura o Jean, os recados, os lembretes, a agenda e os contatos dele
   ([fluxo/secretaria.md](../fluxo/secretaria.md)).

Cada missão tem o seu fluxo, o seu manual e as suas travas. As três estão no ar: a prospecção com a busca de empresas
(DEC-108) e a secretária com o atender, os recados e os lembretes (DEC-110, DEC-111); a agenda só pelo Projeto
(DEC-114). No fim de cada missão, ela sugere o que melhorar no manual, e o que o Jean aprovar vai
direto para um PR (DEC-092, DEC-644).

## O ciclo de uma missão

```mermaid
flowchart LR
  A["Pedido do Jean"] --> B["Briefing"]
  B --> C["Pesquisa"]
  C --> D["Manual do papel"]
  D --> E["Execução"]
  E --> F["Avisos"]
  E --> G["Parecer"]
  G --> H{"Decisão do Jean"}
  H -->|"retomar"| E
  H -->|"encerrar"| I["Missão encerrada"]
  I --> J["Correção no manual, por PR"]
  J -.-> D
```

- **Pedido:** o Jean escreve no Projeto o que quer.
- **Briefing:** ela pergunta o que falta (objetivo, público, preço ou faixa, prazo, tom, o que pode dizer dele, em
  nome de quem, se ele quer aprovar antes, como quer ser avisado, a hora de falar). Nada sai antes de fechar (DEC-004).
- **Pesquisa:** o mercado, quem procurar (com o horário de atendimento de cada um), os concorrentes e a abordagem, no
  Projeto (DEC-005, DEC-026).
- **Manual:** ela segue o manual do papel, que vem do git e traz os fatos dos negócios do Jean (DEC-006, DEC-019).
- **Execução:** as mensagens e as conversas, no ritmo que o Jean mandar, dentro das travas
  ([travas.md](../travas.md), DEC-020).
- **Avisos:** do jeito que o Jean escolheu; se ele não escolheu, ela decide como uma secretária (DEC-023).
- **Parecer:** com quem vale seguir e por quê.
- **Decisão do Jean:** com quem seguir; se ela volta a falar (retomar) ou se a missão encerra.
- **Correção no manual:** o que o Jean corrigir vai direto para um PR pequeno
  no manual (DEC-112).

## Onde cada parte roda

| Parte | Onde | O que faz |
| --- | --- | --- |
| As instruções, o briefing, a pesquisa funda, o parecer lido pelo Jean | O projeto "Orquestrador" no Claude (DEC-644) | Conversa com o Jean; lê o estado e, quando precisa, as conversas pelo workflow de leitura do n8n dela, e manda os comandos pelo mesmo conector, com login e cada comando pedindo aprovação no app (DEC-066, DEC-628); os outros conectores de lá não entram no trabalho dela |
| As conversas 24 h e os avisos na hora | n8n dela, no Dokploy | Manda e recebe as mensagens, aplica as travas e chama a IA das conversas (a API do Claude, pelos créditos do plano Max do Jean, sem ferramentas; a OpenAI para o áudio e de reserva quando os créditos acabam; DEC-055, DEC-056 e DEC-069); reconhece o número do Jean e recebe as ordens dele (DEC-061) |
| O estado (missões, contatos, conversas, pareceres, a cópia dos manuais, os avisos) | O banco `ml`, no Postgres do projeto `maria` do Dokploy, separado do banco do n8n, sem porta pública (DEC-064) | Faz qualquer conversa nova no Projeto saber onde as coisas pararam (DEC-008); a cópia é o backup da VPS da Hostinger (DEC-067) e, na casa nova, também a do contêiner `maria-copia` (DEC-624) |
| O WhatsApp dela | Evolution própria, no projeto `maria` do Dokploy (DEC-034) | Um número virtual da BR DID, só dela, num celular antigo do Jean (DEC-076, DEC-077), conectado só no fim, com o token só da instância dela (DEC-011, DEC-073, DEC-074) |
| O resumo, quando houver | Relógio do n8n (o workflow 31), pelo WhatsApp ou pelo e-mail; uma tarefa agendada do Claude, só com as leituras, mostraria no app (DEC-066, DEC-628) | Manda o resumo na hora escolhida |
| O aviso de reserva | Resend, do domínio do Jean | E-mail ao Jean quando o número dela cair (DEC-046) |
| Os manuais e as regras | Este repositório | O git é a fonte; o banco tem só a cópia do Merge |

## Para onde vão os dados

Cada dado que ela trata e para onde vai (DEC-069). Nada disso fica no repositório (trava 20). O que ela diz aos contatos
não muda com esta lista: ela não fala de provedor e, a quem perguntar a sério, diz que é uma IA (DEC-033).

| Dado | Onde fica | Para onde vai, além dali |
| --- | --- | --- |
| O texto das conversas, os campos extraídos e o número dos contatos | O banco `ml`, na VPS da Hostinger, por 6 meses (DEC-025, DEC-064) | A API do Claude, a cada resposta; a OpenAI, nos dias de reserva (DEC-069) e até a chave do Claude entrar (DEC-084); o Projeto do Jean, quando ele precisa, pela "Ler conversa" (DEC-066) |
| A foto que o contato manda | O banco `ml`, só até a resposta (até 3 por contato; a que sobrar sai em até uma hora e pouco), numa tabela fora do WAL (uma cópia da VPS feita nesse intervalo pode levar o arquivo, mas a foto não volta numa restauração); não vai à "Ler conversa" nem a aviso (DEC-168, trava 44) | A API do Claude (ou a OpenAI, na reserva), junto com a conversa |
| O áudio que o contato manda | Não é guardado; fica só o texto | A OpenAI, sempre, para virar texto (DEC-055) |
| As mensagens no WhatsApp | A Evolution dela não guarda (trava 19) | O WhatsApp (o caminho da própria mensagem) |
| O bloqueio de quem pediu para sair | O banco `ml`, para sempre, só o número embaralhado (DEC-025) | Nenhum |
| O parecer, com as citações de até 200 letras | O banco `ml` | A API do Claude (ou a OpenAI, na reserva), que escreve o texto a partir dos campos; o Projeto do Jean |
| O manual, o briefing, o "pode dizer" e o "em nome de quem" da missão | O banco `ml` (o manual é a cópia do git) | A API do Claude (ou a OpenAI, na reserva), como instrução, a cada resposta |
| As ordens do Jean pelo WhatsApp | O banco `ml` (só as pendentes, por um dia, DEC-061) | A API do Claude (ou a OpenAI, na reserva), com as instruções do `projeto.md` e o detalhe (`projeto_detalhe.md`, DEC-334) |
| Os avisos ao Jean | O banco `ml` (só o evento, sem a conversa) | O WhatsApp do Jean ou, com o número dela fora do ar, o e-mail pelo Resend |
| O gasto da IA | O banco `ml` (só números, `ml.uso_ia`) | Nenhum |
| Os recados e as fichas de quem procura o Jean | O banco `ml`, com a conversa (6 meses, DEC-025; DEC-110, DEC-137) | A API do Claude (ou a OpenAI, na reserva), quando ela responde; o WhatsApp do Jean, no aviso |
| Os lembretes do Jean | O banco `ml`, até 30 dias depois de dados (DEC-111) | O WhatsApp do Jean, no aviso |
| A busca de empresas e a pesquisa na internet | A busca pedida pelo WhatsApp do Jean fica 7 dias em `ml.buscas`, para o "pega as N primeiras" (DEC-109); pelo Projeto, não é guardada (DEC-108); a pesquisa não é guardada (DEC-126) | A SerpAPI, que busca no Google Maps e no Google, com o termo e o lugar que o Jean pediu |
| A consulta se um número tem WhatsApp | Só na busca pedida pelo WhatsApp do Jean, junto dela, por 7 dias (DEC-109) | A Evolution dela, só a consulta, na busca de empresas (o 07, DEC-108) |
| A agenda do Jean | Não fica no n8n dela (DEC-114) | O Google Agenda, só pelo conector do Jean no Projeto |
| A cópia de tudo | O backup da VPS na Hostinger, por até 20 dias (DEC-067); e o volume `maria-copias`, no servidor dela, por 8 dias (o banco dela e o do n8n; [`copia-do-banco.md`](../copia-do-banco.md), DEC-624) | Nenhum |

## O que funciona em cada fase

| Fase | O que funciona |
| --- | --- |
| 1. Papel | Esta estrutura: a visão, o fluxograma do orçamento, as travas, as questões e as respostas do Jean |
| 2. Servidor | O manual de orçamento, as instruções do Projeto e o servidor mínimo: um número, um n8n, poucas tabelas, os comandos (7 no começo, 10 hoje), os avisos e o parecer. As primeiras missões são acompanhadas. O gatilho, o primeiro pipeline funcionando no banco do Dokploy, foi cumprido em 01/12/2026 (DEC-065) |
| 3 e 4. As outras missões | A prospecção e a secretária, juntas com o orçamento (DEC-090), com o fluxo aprovado pelo Jean (DEC-091); construídas em 02/12/2026 (DEC-104 a DEC-112) |
| O CRM | A mesma pessoa em todas as missões, as etapas, os 6 meses, os retornos, o "atualizar o CRM", a leitura do CRM, sem tela (DEC-180 a DEC-192; a pergunta diária ao Jean saiu, DEC-616); construído em 03/12/2026 (os `sql/051` a `054` e os workflows 60 e 61) |
| Os negócios | A Maria na RXSync e na AVX, pela API dela, com um touch point para cada função; a Revisora, o teto de R$ 600 por mês e o diário de bordo (DEC-246 a DEC-249, DEC-255) |

Não há fase em que o Jean envia as mensagens à mão (DEC-030).

## O que não entra na versão 1

A versão 1 é a Fase 2, construída em 02/12/2026 (DEC-112), com as três missões: o orçamento, a prospecção e a
secretária (DEC-090). Ficam de fora:

- fechar negócio, aceitar o valor final, pagar ou passar dado de pagamento (nunca entra: é do Jean);
- mais de um número, ou um número de prospecção separado do de atendimento (por ora, um número só, DEC-101);
- comandos fora da lista fechada (criar missão, aprovar lote, pausar missão, parar tudo, pedir parecer, mudar avisos,
  números que ela não responde, mudar janela, lembrete, esquecer alguém, mudar a agenda de reunião, atualizar o CRM, liberar contato, trocar modelo, mudar um touch point e trocar o número, os 16 comandos; e as 5 ferramentas da leitura
  do Projeto, pelo workflow 18: ler o estado, ler uma conversa, ler o CRM, buscar empresas e pesquisar na internet);
- os outros conectores do Projeto no trabalho da Maria (o GitHub, o servidor, os documentos; DEC-644);
- qualquer credencial ou integração do Google no n8n dela: a agenda do Jean só passa pelo conector dele, no Projeto
  (DEC-114);
- o manual aprender sozinho com as conversas (ele só muda por correção do Jean, em PR);
- qualquer tela própria: a interface é a conversa no Projeto.

## Riscos aceitos pelo Jean

- Bloqueio do número, sem limite fixo de envio nem aquecimento (DEC-020).
- O número é virtual, da BR DID: depende da conta lá (pagamento, cancelamento) e tende a ser olhado com mais rigor pelo
  WhatsApp que um chip (DEC-074).
- Multa pelo "Não me Ligue" do Procon-SP, que ela não consulta (DEC-024).
- A cópia depende do backup da VPS da Hostinger: se a VPS cai, caem juntos o n8n, a Evolution e o banco, sem o aviso
  de reserva; uma restauração da VPS volta ao dia da cópia e perde o que entrou depois, até um opt-out (DEC-067). A cópia própria (DEC-624) mora no mesmo
  servidor: serve para o banco estragado, não para a máquina perdida.
- Os segredos que o código lê em variáveis do servidor, que o código dos workflows consegue ler todas (DEC-050,
  DEC-058); o código só entra pelo git ou pela tela do n8n, que só o Jean usa.
- Os dados das conversas nos provedores de IA, sem pedido de retenção zero (DEC-063).
- O Projeto lê conteúdo de terceiro e tem comandos que enviam (a tríade letal, DEC-045): seguram as travas 24 a 27 e
  a aprovação de cada comando no app (DEC-066). Desde a DEC-644, ele tem também os conectores do orquestrador, que escrevem noutros
  lugares: a regra de não os usar no trabalho dela é da instrução, não do servidor (trava 9).
- O conector do Projeto lê o estado e as conversas e manda os comandos: quem entrar na conta do n8n dela entra nele. Seguram o login
  com o segundo fator, e nenhum comando tem endereço próprio (DEC-628, trava 173). O login do conector fica guardado no Claude.
- Quando os créditos de API do mês acabam, a OpenAI assume até eles voltarem, e o texto das conversas de terceiros vai
  também a ela nesses dias (DEC-069).
