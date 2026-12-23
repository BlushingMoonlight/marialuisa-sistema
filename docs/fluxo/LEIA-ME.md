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
| [crm.md](crm.md) | O CRM dela, sem tela: a pessoa e a empresa uma só em todas as missões, as etapas, o próximo passo com data, o retorno, o que o Jean conta e pergunta, o que é apagado (DEC-180 a DEC-192); a mesma pessoa com outro número (seção 11), aprovado (DEC-446); e o CRM dos leads na Central da RXSync, pela API (seção 12, DEC-580), desligado |
| [esquecer.md](esquecer.md) | "Esquece o fulano": o que o Jean vê antes, o que apaga e o que fica, as travas (DEC-142) |
| [mecanismos.md](mecanismos.md) | A agenda real do Jean nas reuniões da prospecção, a revisão das conversas pelo Projeto e a biblioteca de material (DEC-197 a DEC-199; quem decide pela Receita saiu, DEC-200); as falhas, resolvidas só quando o workflow roda bem de novo (DEC-405) |
| [negocios.md](negocios.md) | A Maria nos negócios do Jean: os quatro papéis, o jeito de cada empresa, os touch points, os avisos de negócio e os técnicos, a API e os fluxos (a ficha, o mini teste, o chat, a pergunta que ela não sabe, a mensagem retida, a retomada, as clínicas, a AVX, a troca do número, os resumos, a reunião, a TV, as melhorias, a indicação e a pergunta de como a pessoa chegou, aprovada na DEC-453), cada um com o PR que o constrói (DEC-246 a DEC-249, DEC-255) |
| [painel.md](painel.md) | O painel de TV: o que ele mostra, em que ordem, de onde vem cada número, a entrada da TV pelo código no WhatsApp do Jean e as travas (DEC-281, DEC-286) |
| [painel-whatsapp.md](painel-whatsapp.md) | O resumo do painel pelo WhatsApp do Jean: a pergunta ("como tá o painel?"), os números da mesma porta da TV na ordem dela, a mensagem montada pelo código, a falha e a trava 70; no ar (DEC-495, DEC-499) |
| [empresa.md](empresa.md) | A empresa de agentes: as camadas e a regra de ouro, a cerca do "bora trabalhar", o lead da busca à primeira mensagem, a resposta, a Revisora, a escalada, o freio, o plano da semana, a Analista, a troca de modelo, o diário de bordo e a ordem de construir (DEC-204 a DEC-220) |
| [prospeccao-avx.md](prospeccao-avx.md) | A empresa de agentes prospectando também para a AVX: o público (só empresas de arquitetura, interiores, construtoras e incorporadoras), as cidades, a abertura do material para arquitetos, a conversa até a reunião com a equipe, a cerca e a verba por negócio, os papéis, as travas, os avisos, a medição no ar (DEC-460 a DEC-464) |
| [chat-site-avx.md](chat-site-avx.md) | A Maria conversando dentro do site da AVX, em qualquer página e no simulador, e o mordomo da demonstração do app: o workflow 98, os limites do modelo do mini teste da RXSync, os avisos e as travas; construído (DEC-456 a DEC-459, DEC-541), com a conversa do site ligada ao contato (DEC-504, DEC-506); liga depois do conhecimento da AVX |
| [conversa.md](conversa.md) | A Maria só conversa (o Jean fala do jeito dele, ela traduz para o catálogo das ordens, o "pode" só para dinheiro, apagar e mensagem para muita gente) e a consulta livre aos dados dela (as visões, o que fica de fora, os limites); a consulta livre no ar; as ordens sem o "pode", construídas e não ligadas (DEC-404 a DEC-417) |

O que está ligado agora: a tabela da seção 1.3 do [negocios.md](negocios.md), que sai de uma fonte só, o
[`docs/funcoes.json`](../funcoes.json) (DEC-575).

Ela tem todas as missões (DEC-090): cada uma com o seu documento aqui, o seu manual e as suas travas. No fim de cada
missão, junto com o parecer, ela sugere o que melhorar no manual, e o que o Jean aprovar vira PR (DEC-092).
