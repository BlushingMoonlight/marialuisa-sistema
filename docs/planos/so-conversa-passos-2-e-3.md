# A Maria só conversa, com a consulta livre: os passos 2 e 3

15/12/2026. O item 43 da lista central (saas-standards#88), "A Maria só conversa, com a consulta livre (passos 2 e
3)", nasceu do fluxo [`docs/fluxo/conversa.md`](../fluxo/conversa.md) (DEC-404, aprovado pelo Jean em 11/12/2026, com
as DEC-406 a DEC-411), seção 6, "A ordem de construir". Este documento diz o que são os passos, o que já está feito e o
que falta. Nada aqui muda a cerca nem o que é travado.

## O que são

1. **Passo 1, a consulta livre:** as visões do esquema `consulta`, o usuário `ml_consulta`, a conferência e os limites,
   e a ferramenta "Consultar os dados" no 18 (Projeto) e no 17 (WhatsApp), pelo workflow 56. Desligada pelo
   `geral.consulta_livre`.
2. **Passo 2, a Maria só conversa pelo WhatsApp:** o catálogo das ordens no git (`manuais/ordens.json`, travado), o banco
   do grupo, do registro, do limite de 20 por hora e do desfazer, e a tradução no 17: o Jean fala do jeito dele, e ela
   traduz para um item do catálogo; o dia a dia sai direto, com a frase de confirmação e o jeito de desfazer, e o "pode"
   fica para dinheiro, apagar dado e mensagem para muita gente. Desligada pelo `geral.ordens_diretas`.
3. **Passo 3, a Maria só conversa pelo Projeto:** o manual traduz a conversa para os comandos da lista fechada, com a
   aprovação a cada uso de sempre; a resposta à pergunta com opções vale 15 minutos; e a ferramenta "Proteger" do 18 faz
   sem a aprovação só o que protege (pausar uma missão, ligar o parar tudo, desligar um touch point do grupo direto), com
   o aviso ao Jean de cada uso.

## O que já está feito

- **Passo 1:** `sql/187` a `sql/189` e o 56 (as travas 120 a 124 estão construídas). O Jean já criou o `ml_consulta`,
  tirou do `PUBLIC` as funções de sessão e criou a credencial "Banco da Maria Luísa (consulta)" (seção 3.7 do fluxo,
  passos 1 a 3).
- **Passo 2:** `sql/190` (DEC-404 a DEC-411) e o 17. O orquestrador mudou o ADR 0009 antes, em 12/12/2026
  (saas-standards#89).
- **Passo 3:** `sql/191` (DEC-415), o aviso da "Proteger" no `sql/192` (DEC-416) e sem perda nem enxurrada no `sql/193`
  (DEC-417).

Ou seja, **o código dos passos 2 e 3 está pronto e nasceu desligado**. Os dois touch points, `geral.consulta_livre` e
`geral.ordens_diretas`, estão construídos e desligados, e até o Jean ligar tudo continua como antes.

## O que falta

Só o que é do Jean, quando ele quiser (o detalhe; a lista é a saas-standards#88):

1. **Ligar a consulta livre:** pelo Projeto, pedir "liga o geral.consulta_livre" e aprovar o comando "mudar um touch
   point" (o 81). É o passo 4 da seção 3.7 do fluxo.
2. **Ligar as ordens diretas:** no app do Claude, no conector "n8n Maria Luísa (leitura)", pôr só a "Proteger" e a
   "Segurar a conversa" em "sempre permitir"; depois, pelo Projeto, "liga o geral.ordens_diretas" e aprovar o 81
   (seção 6.1 do fluxo).

Do lado do código, sobra uma conferência de documento, que fica para um PR travado (o `docs/travas.md` é travado): as
travas 115 a 117 e 119 ainda dizem "em construção, desligada", e a 118 ainda diz "a construir", embora os passos 2 e 3
já tenham saído. O PR que as atualizar confere, trava por trava, o que foi construído e o teste de cada uma.
