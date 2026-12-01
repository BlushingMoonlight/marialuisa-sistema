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

Na Fase 2 não há servidor: a trava principal é que **nada sai sem a mão do Jean**, porque é ele quem envia. O que
existe antes disso está em cada item, como "Na Fase 2".

## A tabela

| # | Regra | Onde vive | Fase |
| --- | --- | --- | --- |
| 1 | Limites de envio e aquecimento | banco, n8n | 3 |
| 2 | Opt-out na hora e para sempre | n8n, banco | 2 e 3 |
| 3 | Só em horário comercial | banco, n8n | 3 |
| 4 | Nunca fechar, aceitar valor nem pagar | n8n | 3 |
| 5 | Só dizer do Jean o que a missão libera | n8n | 3 |
| 6 | Não negar ser IA a quem pergunta | n8n, Git | 2 e 3 |
| 7 | Sem emojis | n8n, Git | 2 e 3 |
| 8 | Nada sai antes do briefing fechado | n8n, banco | 3 |
| 9 | Manipulação por texto de terceiros, nas conversas | n8n | 3 |
| 10 | Manipulação por texto de terceiros, no Projeto | banco, n8n, Projeto | 3 |
| 11 | Manipulação por texto de terceiros, no parecer | n8n | 3 |
| 12 | O manual nunca muda pelo que um contato escreveu | banco, Git | 2 e 3 |
| 13 | O número cair | n8n, banco | 3 |
| 14 | Parar tudo | banco, n8n | 3 |
| 15 | O conteúdo das execuções | n8n, Git | 3 |
| 16 | Só a lista fechada de comandos | n8n, Git | 3 |
| 17 | Tarefas agendadas só com os conectores de que precisam | Projeto | 3 |
| 18 | Só o token da instância dela | n8n, Evolution, Git | 3 |
| 19 | A origem de cada contato | banco | 2 e 3 |
| 20 | Guardar as conversas só o tempo necessário | banco | 3 |
| 21 | Nenhum dado de terceiro no repositório | Git | 1 |

## Cada trava

**1. Limites de envio e aquecimento** (DEC-011, Q-004). A função do banco que libera cada envio conta os envios do dia e
da hora e o dia do aquecimento do chip, e recusa o que passar; o n8n só envia com a liberação. Intervalo ao acaso entre
as primeiras mensagens. O banco recusa mais contatos que o limite da missão (15 na Fase 3).

**2. Opt-out na hora e para sempre** (DEC-010). Toda mensagem que chega, de qualquer número, passa por palavras fixas
**antes** da IA; pedido de saída grava o bloqueio e manda uma confirmação fixa, por caminho próprio. A função de envio
recusa número bloqueado, em qualquer missão, e o "criar missão" recusa contato bloqueado. Na Fase 2: o arquivo "Pediram
para sair" do Projeto, conferido a cada lista nova e importado para os `bloqueios` na Fase 3.

**3. Só em horário comercial** (DEC-010, Q-010). A função de envio confere a hora de Brasília, o dia da semana e os
feriados nacionais; fora da janela, a mensagem fica na fila. A única exceção é a confirmação do opt-out (Q-013).

**4. Nunca fechar, aceitar valor nem pagar** (DEC-002). A IA das conversas não tem ferramentas: não paga, não assina,
não acessa nada. A conferência de saída retém mensagem com palavra de fechamento ou pagamento (valor aceito, "fechado",
"pode mandar", Pix, dados bancários) e avisa o Jean. Quando o contato quer fechar, as palavras fixas o pegam antes da IA
e a resposta é fixa ("o Jean confirma"). Na Fase 2: o manual e o Jean, que envia.

**5. Só dizer do Jean o que a missão libera** (DEC-004, Q-002). A lista `pode_dizer` da missão é o único dado do Jean
que entra no texto que a IA recebe. Os outros dados dele (o WhatsApp e o e-mail dos avisos) ficam só nas credenciais do
n8n, e a conferência de saída retém a mensagem que trouxer algum deles, ou qualquer telefone, e-mail, CPF ou endereço que
não esteja na lista. Na Fase 2: o briefing fecha a lista e o Jean confere antes de enviar.

**6. Não negar ser IA a quem pergunta** (DEC-007). A pergunta de "é pessoa ou robô" é pega por palavras fixas **antes**
da IA e recebe a resposta fixa do manual ("sou a assistente do Jean, cuido da agenda e dos contatos dele"); um
classificador pode pegar mais casos, mas nunca libera o que as palavras pegaram. A conferência de saída retém qualquer
frase que se diga humana. O `verificar.mjs` reprova manual ou instrução do Projeto (`manuais/`, inclusive o
`projeto.md`) que se diga humana ou mande negar ser IA, e qualquer um deles sem a seção "pessoa ou robô" com a resposta
fixa.

**7. Sem emojis** (DEC-007). A conferência de saída retém mensagem com emoji. O `verificar.mjs` reprova emoji nos
manuais e nas instruções do Projeto.

**8. Nada sai antes do briefing fechado** (DEC-004). O "criar missão" só aceita briefing com todos os campos; o banco
não cria lote nem mensagem sem missão com o briefing fechado. Com "aprovar antes", nada sai antes do "aprovar lote" com
o código do lote que o Jean viu.

**9. Manipulação nas conversas** (ADR 0009). A IA das conversas não tem ferramentas e só lê a própria conversa; o texto
do contato entra como dado, separado das instruções. As conferências de sair, de "é robô" e de fechar são palavras
fixas que rodam antes da IA e não dependem dela. O que a IA escreve passa pela conferência de saída.

**10. Manipulação no Projeto** (ADR 0009). O Projeto tem os comandos que escrevem e ainda lê algum texto de terceiros
(a web, na pesquisa; os campos curtos e as citações do parecer). O risco não some; ele fica pequeno, com estas barreiras:

- o usuário do Supabase do Projeto, preso ao projeto dela e só de leitura, enxerga uma visão sem o texto das
  `mensagens` e sem os `bloqueios`; só os campos extraídos (preço e prazo em número e data, estado da lista fixa,
  "condições" com até 200 letras) e o parecer, com as citações curtas e marcadas como texto do fornecedor;
- no Projeto, só os conectores dela;
- o n8n recusa, no "criar missão", número que só apareceu no texto de uma conversa, e confere o limite de 15 contatos;
- o "aprovar lote" exige o código do lote mostrado ao Jean;
- tudo o que sai ainda passa pelas palavras fixas e pela conferência de saída do n8n (itens 2 a 9), que não dependem do
  Projeto.

**11. Manipulação no parecer.** O parecer não é escrito lendo as conversas juntas: cada conversa vira campos (preço,
prazo, condições), a comparação é uma regra fixa sobre os campos, e a IA escreve o texto só a partir deles. O que um
fornecedor escreveu aparece só como citação marcada ("o fornecedor disse: ..."), com até 200 letras: é o texto mais
longo de um terceiro que chega ao Projeto (item 10).

**12. O manual nunca muda pelo que um contato escreveu** (DEC-006). O n8n não tem permissão de escrita na tabela
`manuais`; só a publicação do Merge grava a cópia, com o commit de origem. Na Fase 2: o manual e as instruções só
existem no git.

**13. O número cair** (DEC-009, DEC-011). O n8n confere o estado da instância a cada poucos minutos; fora do ar, marca no
`estado_geral`, devolve as mensagens à fila, pausa os envios e avisa o Jean por e-mail (Resend). Nunca tenta outro número
nem a chave geral.

**14. Parar tudo** (ADR 0009). O comando grava `parado` no `estado_geral`; a função de envio confere antes de cada
mensagem e não libera nada, nem a confirmação do opt-out. Volta só pelo "parar tudo" desligado, a pedido do Jean. De
reserva, sem tocar na Evolution (que é compartilhada): no celular do chip, desconectar os aparelhos conectados do
WhatsApp.

**15. O conteúdo das execuções** (ADR 0009). Os workflows dela ficam com "não guardar execuções" (sucesso, erro e
manual); o aviso de falha leva só o tipo do erro. O `verificar.mjs` passa a conferir essas configurações em cada arquivo
de `n8n/` na Fase 3.

**16. Só a lista fechada de comandos** (ADR 0009, DEC-013). Só os 5 workflows da lista ficam com "Available in MCP";
"Auto-expose new workflows" fica desligado. O `verificar.mjs` passa a reprovar outro workflow exposto na Fase 3.

**17. Tarefas agendadas** (ADR 0009, item 4). A tarefa agendada que manda o resumo leva só os conectores de que precisa
(a leitura do banco dela e o envio do aviso), nunca os comandos que escrevem.

**18. Só o token da instância dela** (DEC-011). A credencial do n8n dela é o token da instância; a chave geral da
Evolution não existe nesse n8n. O `verificar.mjs` passa a reprovar chamada às rotas que pedem a chave geral na Fase 3.

**19. A origem de cada contato** (DEC-010). O banco não aceita contato sem `origem` e `base_legal`; apagar a pedido
apaga tudo dele, menos o bloqueio. Na Fase 2: a lista entregue traz a origem de cada um.

**20. Guardar as conversas só o tempo necessário** (Q-009). Uma rotina do banco apaga o texto das conversas depois do
prazo decidido. O bloqueio guarda o número embaralhado com uma chave secreta (HMAC, a chave só no n8n), que não se
reverte por tentativa; mesmo assim, é dado pessoal pseudonimizado e fica pelo legítimo interesse de não escrever de novo.

**21. Nenhum dado de terceiro no repositório** (DEC-016). O `verificar.mjs` reprova segredo, telefone, e-mail, CPF e
CNPJ nos arquivos do repositório.

## O que já roda na Fase 1

O `scripts/verificar.mjs` desta fase confere os documentos: links, títulos, numeração das DEC e das Q, nenhum segredo,
telefone, e-mail, CPF ou CNPJ, nenhum visual em `docs/fluxo/`, nada da prospecção do RXSync (DEC-014). As conferências
dos manuais e das instruções do Projeto (emoji, se dizer humana ou mandar negar ser IA, a resposta fixa) já estão no
script e passam a valer quando a pasta `manuais/` existir (Fase 2). As de `n8n/` entram com a Fase 3.

## Questões abertas para o Jean

Os números dos limites (Q-004), o horário (Q-010), o que pode dizer de você (Q-002), o que pode prometer (Q-003), o
"Não me Ligue" (Q-008), o prazo das conversas (Q-009) e os padrões em proposta (Q-013), em
[questoes-abertas.md](questoes-abertas.md).
