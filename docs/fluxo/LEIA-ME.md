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
- Os nomes das tabelas e dos campos são os do banco `ml`, construído na Fase 2 (DEC-112, DEC-121); mudam por PR, junto
  com este documento.

## Os documentos

| Documento | O que responde |
| --- | --- |
| [orcamento.md](orcamento.md) | A missão de orçamento inteira: briefing, pesquisa, envio, conversa, opt-out, avisos, parecer e fechamento |
| [prospeccao.md](prospeccao.md) | A prospecção: o pedido e a busca, a pesquisa do nicho e o roteiro com versões, a abertura a frio (A e B), o ritmo do Jean, a conversa até o lead, o relatório e a melhora a cada rodada |
| [secretaria.md](secretaria.md) | A secretária: atender quem procura o Jean, os recados, os lembretes, a agenda e os contatos dele |
| [crm.md](crm.md) | O CRM dela, sem tela: a pessoa e a empresa uma só em todas as missões, as etapas, o próximo passo com data, o retorno, o que o Jean conta e pergunta, o que é apagado (DEC-180 a DEC-192) |
| [esquecer.md](esquecer.md) | "Esquece o fulano": o que o Jean vê antes, o que apaga e o que fica, as travas (DEC-142) |
| [mecanismos.md](mecanismos.md) | Os quatro mecanismos novos, ainda sem código: a agenda real do Jean nas reuniões, a revisão das conversas pelo Projeto, a biblioteca de material e quem decide pela Receita (Q-091 a Q-102) |

Ela tem todas as missões (DEC-090): cada uma com o seu documento aqui, o seu manual e as suas travas. No fim de cada
missão, junto com o parecer, ela sugere o que melhorar no manual, e o que o Jean aprovar vira PR (DEC-092).
