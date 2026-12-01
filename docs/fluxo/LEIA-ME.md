# Fluxo: o esqueleto da Maria Luísa

Esta pasta descreve **o que** ela faz em cada missão, passo a passo, sem nenhum visual: o que entra e sai em cada
passo, que dado ela lê e grava, as mensagens do Jean no Projeto, os avisos e as travas. É o passo 1 do método
(`standards/fluxograma.md` do `saas-standards`): primeiro o fluxo, depois o resto. Para quem desenha ou muda uma
missão.

## A regra desta pasta

- Aqui se escreve o fluxo, os dados, as conexões e as mensagens do Jean. **Não** se escreve cor, fonte, tamanho, ícone
  nem nome de componente visual.
- Ela não tem tela: no lugar dos toques, conta-se **quantas mensagens o Jean escreve no Projeto** do pedido até o fim.
  Aviso que chega para ele não conta.
- Toda missão nova ou mudança de comportamento entra aqui **antes** do manual e do código, no mesmo PR que a decisão.
- Toda regra que protege alguém aponta para a trava em [travas.md](../travas.md).
- Os nomes das tabelas e dos campos são o rascunho da Fase 2 (a do servidor, DEC-030); mudam por PR, junto com este documento.

## Os documentos

| Documento | O que responde |
| --- | --- |
| [orcamento.md](orcamento.md) | A missão de orçamento inteira: briefing, pesquisa, envio, conversa, opt-out, avisos, parecer e fechamento |

As outras missões (secretária, Fase 3; prospecção, Fase 4) entram aqui, cada uma no seu documento, quando chegar a vez
delas.
