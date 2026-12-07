# Incidente de 07/12/2026: a oferta do Jean desmentida pela própria Maria

O registro do incidente com uma lead quente da prospecção da RXSync: o que aconteceu, as causas, o conserto e a trava
de cada causa. Para o Jean, o orquestrador e quem mexe no 21, no 22 e nos comandos. Sem nome nem número da pessoa
(trava 20); os horários são de Brasília, lidos no banco de produção pela leitura do Projeto (só leitura).

## O que aconteceu

Uma contato da missão de prospecção da RXSync contou que a agenda do consultório era de papel. O Jean, pelo Projeto,
pediu um recado a ela: a agenda de papel seria lançada no sistema a partir de fotos, sem custo. A mensagem saiu às
10h19, em dois balões, e a contato aceitou na hora ("que ótimo", "faz sentido sim"), às 10h21.

A assistente da conversa (o workflow 21) respondeu sem saber que a oferta era do Jean e desdisse a oferta em duas
mensagens: às 10h23, um pedido de desculpa por "ter se adiantado" e o pedido para a contato não mandar as fotos; às
10h24, que no teste a secretária dela é que lançaria a agenda no painel. O Projeto tentou pausar a conversa, mas o
comando de pausa esperou a aprovação do Jean no app do Claude, e as duas mensagens saíram antes. Foi preciso uma
terceira mensagem, às 10h29 e 10h31, pedindo que a contato desconsiderasse as anteriores.

```mermaid
sequenceDiagram
    participant J as Jean (Projeto)
    participant M as Maria (21 e 22)
    participant C as A contato
    J->>M: recado com a oferta (lote de recado, liberado)
    M->>C: 10h19, a oferta, em dois balões
    C->>M: 10h21, aceita
    Note over M: o 21 não sabia que a oferta era do Jean
    M->>C: 10h23, "me adiantei", "não envie as fotos"
    J-->>M: pausa pelo Projeto (esperou a aprovação)
    M->>C: 10h24, "a secretária lança no painel"
    J->>M: recado com a correção
    M->>C: 10h29 e 10h31, "desconsidere"
```

## As causas

1. **O 21 não sabia o que foi dito por ordem do Jean.** A oferta estava na conversa, como as outras mensagens dela
   ("Você:"), sem a marca de que veio do Jean. Fora do manual e do "pode dizer" da missão, a IA tratou a oferta como
   promessa dela mesma, sem autorização, e voltou atrás.
2. **Nada impedia a Maria de desdizer sozinha.** A resposta que retirava a oferta e pedia desculpa saiu como qualquer
   outra; nada no caminho exigia o ok do Jean para voltar atrás no que já tinha sido dito.
3. **A pausa esperou a aprovação.** O comando de pausar pelo Projeto passa pelo `execute_workflow`, que pede aprovação
   a cada uso no app do Claude (DEC-057, DEC-066); enquanto a aprovação não veio, a fila seguiu, e as duas mensagens
   saíram.
4. **A resposta a uma lead quente saiu rápido demais.** Com a lead aceitando a oferta, a resposta saiu em menos de dois
   minutos, sem reler a conversa (o recado do Jean e o que mais chegasse) antes de sair.

## O conserto e a trava de cada causa

| Causa | O conserto | A trava |
|---|---|---|
| 1 | O 21 lê o combinado pelo Jean (`ml.combinados_com_o_contato`): o que saiu para o contato num recado liberado, venha do Projeto, do WhatsApp do Jean ou de uma correção que ele aprovou; a primeira mensagem e a rodada nova que ele aprovou; e a orientação dele ao liberar o contato. O pedido leva esse bloco como fato, que vale como o "pode dizer", com a regra de nunca desdizer; o juiz e a reescrita da Revisora leem o mesmo bloco (DEC-321). | 102 (`sql/119`; `testes/banco/122`; `testes/n8n/combinado.mjs`; o caso 22 do ensaio) |
| 2 | A resposta que retira, corrige, contradiz ou pede desculpa pelo que já foi dito (pela frase, `ml.desmente`, ou pelo sinal "desdiz" da IA) nunca sai sozinha: vai inteira para um lote de recado que espera o "pode" do Jean, e o 30 avisa com o número do lote. Como a mensagem das 10h24 não tinha frase de desculpa, a primeira resposta não neutra depois de um recado do Jean (24 horas) também espera, e a reescrita da Revisora numa conversa com recado dele também; a fila do 22 confere a resposta de toda origem antes de mandar (o retorno, a retomada) (DEC-322). | 103 (`sql/119`; `testes/banco/122`; `testes/n8n/combinado.mjs`; o caso 22 do ensaio) |
| 3 | Ainda sem trava. | — |
| 4 | Ainda sem trava. | — |

## Como o ensaio reproduz o incidente

O caso 22 do ensaio da Maria (`testes/ensaio/maria_casos.mjs`) refaz o caminho com uma contato inventada: a
prospecção da RXSync, o recado do Jean com a oferta, a contato que aceita, e a IA falsa que responde exatamente como em
produção ("me adiantei", "não envie as fotos por aqui", "a secretária lança no painel"). O caso confere que o pedido
leva a oferta como combinado, que nada do que desdiz chega à contato, que o Jean recebe o aviso com o número do lote e
que, recusado o lote, nada sai. Depois, refaz a mensagem das 10h24, sem frase de desculpa ("no teste, sua secretária pode
lançar a agenda no painel"): como é a primeira resposta depois do recado do Jean, ela também espera o "pode", e o Jean
é avisado. Com o código de antes, o caso falha.
