# As travas

Cada regra que protege alguém (o Jean, os contatos, o número dela) e a **trava técnica** que a garante. A frase nas
instruções não basta: a trava é o que segura a regra mesmo que a IA erre ou que alguém tente manipulá-la. Para quem
monta o Projeto (Fase 2) e o servidor (Fase 3), e para o revisor de todo PR. Regra nova entra aqui no mesmo PR.

Onde vive cada trava:

- **Projeto:** as instruções e os conectores do Projeto "Maria Luísa" no Claude;
- **n8n:** os workflows dela (o código, que vem do git);
- **banco:** o projeto dela no Supabase (restrições, funções e permissões);
- **Evolution:** a instância dela no WhatsApp;
- **Git:** este repositório e o `scripts/verificar.mjs`, que roda em todo PR.

Na Fase 2 não há servidor: a trava principal é que **nada sai sem a mão do Jean**, porque é ele quem envia. As travas
da Fase 2 abaixo são as que existem antes disso.

## A tabela

| Regra | Trava técnica | Onde vive | Fase |
| --- | --- | --- | --- |
| **Limites de envio e aquecimento** (DEC-011, Q-004) | A função do banco que libera cada envio conta os envios do dia e da hora e o dia do aquecimento do chip, e recusa o que passar; o n8n só envia com a liberação; intervalo ao acaso entre as primeiras mensagens; o banco recusa mais contatos que o limite da missão (15 na Fase 3) | banco, n8n | 3 |
| **Opt-out na hora e para sempre** (DEC-010) | Toda mensagem recebida passa por palavras fixas e um classificador **antes** da IA; pedido de saída grava o bloqueio (o número embaralhado) e manda uma resposta fixa; a função de envio recusa número bloqueado, em qualquer missão; o "criar missão" tira os bloqueados da lista | n8n, banco | 3 (na 2: o manual manda o Jean parar, e a lista entregue marca quem já pediu para sair) |
| **Só em horário comercial** (DEC-010, Q-010) | A função de envio confere a hora de Brasília, o dia da semana e os feriados nacionais; fora da janela, a mensagem fica na fila e sai no começo da próxima | banco, n8n | 3 |
| **Nunca fechar, aceitar valor nem pagar** (DEC-002) | A IA das conversas não tem ferramentas (não paga, não assina, não acessa nada); a conferência de saída retém mensagem com palavra de fechamento ou pagamento (valor aceito, "fechado", "pode mandar", Pix, dados bancários) e avisa o Jean; quando o contato quer fechar, a resposta é fixa ("o Jean confirma") e vai o aviso | n8n | 3 (na 2: o manual e o Jean, que envia) |
| **Só dizer do Jean o que a missão libera** (DEC-004, Q-002) | A lista `pode_dizer` da missão é o único dado do Jean que entra no texto que a IA recebe; a conferência de saída retém mensagem com telefone, e-mail, CPF ou endereço que não estejam na lista; o banco não guarda dado do Jean fora dessa lista | n8n, banco | 3 (na 2: o briefing fecha a lista e o Jean confere antes de enviar) |
| **Não negar ser IA a quem pergunta a sério** (DEC-007) | Pergunta de "é pessoa ou robô" é detectada **antes** da IA e recebe a resposta fixa do manual ("sou a assistente do Jean, cuido da agenda e dos contatos dele"); a conferência de saída retém qualquer frase que se diga humana; o `verificar.mjs` reprova manual ou instrução que mande negar ser IA ou que não tenha a resposta fixa | n8n, Git | 2 (a conferência dos manuais) e 3 |
| **Sem emojis** (DEC-007) | A conferência de saída tira ou retém emoji; o `verificar.mjs` reprova emoji nos manuais e nas mensagens-modelo | n8n, Git | 2 e 3 |
| **Nada sai antes do briefing fechado** (DEC-004) | O "criar missão" só aceita briefing com todos os campos; o banco não cria lote nem mensagem sem missão com o briefing fechado; com "aprovar antes", nada sai antes do "aprovar lote" com o número do lote que o Jean viu | n8n, banco | 3 |
| **Manipulação por texto de terceiros** (ADR 0009) | A IA das conversas não tem ferramentas e só lê a própria conversa; o texto do contato entra como dado, separado das instruções; as conferências de sair, de "é robô" e de fechar rodam antes da IA e não dependem dela; o manual só chega ao banco pela publicação do Merge; no Projeto, só os conectores dela, o Supabase preso ao projeto dela e só leitura; os comandos são só os 5 da lista fechada, e o Projeto só os manda quando o Jean pede na conversa | n8n, banco, Projeto, Git | 2 (o Projeto) e 3 |
| **O manual nunca muda pelo que um contato escreveu** (DEC-006) | O n8n não tem permissão de escrita na tabela `manuais`; só a publicação do Merge grava a cópia, com o commit de origem | banco, Git | 3 (na 2: o manual só existe no git) |
| **O número cair** (DEC-009, DEC-011) | O n8n confere o estado da instância a cada poucos minutos; fora do ar, marca no `estado_geral`, pausa os envios e avisa o Jean por e-mail (Resend); nunca tenta outro número nem a chave geral | n8n, banco, Evolution | 3 |
| **Parar tudo** (ADR 0009) | O comando grava `parado` no `estado_geral`; a função de envio confere antes de cada mensagem e não libera nada; volta só por pedido do Jean no Projeto; de reserva, o Jean desliga a instância no painel | banco, n8n, Evolution | 3 |
| **O conteúdo das execuções** (ADR 0009) | Os workflows dela ficam com "não guardar execuções" (sucesso, erro e manual); o aviso de falha leva só o tipo do erro; o `verificar.mjs` confere essas configurações em cada arquivo de `n8n/` | n8n, Git | 3 |
| **Só a lista fechada de comandos por MCP** (ADR 0009, DEC-013) | Só os 5 workflows da lista ficam com "Available in MCP"; "Auto-expose new workflows" desligado; o `verificar.mjs` reprova outro workflow exposto | n8n, Git | 3 |
| **Só o token da instância dela** (DEC-011) | A credencial do n8n dela é o token da instância; a chave geral da Evolution não existe nesse n8n; o `verificar.mjs` reprova chamada às rotas que pedem a chave geral | n8n, Evolution, Git | 3 |
| **A origem de cada contato** (DEC-010) | O banco não aceita contato sem `origem` e `base_legal`; apagar a pedido apaga tudo dele, menos o bloqueio embaralhado | banco | 3 (na 2: a lista entregue traz a origem de cada um) |
| **Guardar as conversas só o tempo necessário** (Q-009) | Uma rotina do banco apaga o texto das conversas depois do prazo decidido | banco | 3 |
| **Nenhum dado de terceiro no repositório** (DEC-016) | O `verificar.mjs` reprova segredo e número de telefone nos documentos | Git | 1 |

## O que já roda na Fase 1

O `scripts/verificar.mjs` desta fase confere os documentos: links, títulos, numeração das DEC e das Q, nenhum segredo,
nenhum telefone, nenhum visual em `docs/fluxo/`, nada da prospecção do RXSync (DEC-014). As conferências dos manuais
(emoji, negar ser IA, a resposta fixa) já estão no script e passam a valer quando a pasta `manuais/` existir (Fase 2).
As de `n8n/` entram com a Fase 3.

## Questões abertas para o Jean

Os números dos limites (Q-004), o horário (Q-010), o que pode dizer de você (Q-002), o que pode prometer (Q-003), o
"Não me Ligue" (Q-008) e o prazo das conversas (Q-009), em [questoes-abertas.md](questoes-abertas.md).
