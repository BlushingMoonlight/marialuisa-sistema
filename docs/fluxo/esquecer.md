# Fluxo: "esquece o fulano"

O comando para o Jean apagar, de uma vez, tudo o que a Maria Luísa guarda de uma pessoa (DEC-142), confirmado como os
outros comandos, sem código nenhum (DEC-170). Para o Jean aprovar
o desenho e para quem constrói. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual. Vale em todas as
missões (orçamento, prospecção e secretária), porque a pessoa pode estar em mais de uma.

## 1. Quem, o quê, em que ordem

- **Quem pede:** só o Jean, pelo WhatsApp dele (o 17) ou pelo Projeto (o comando 54, com a aprovação a cada uso).
- **O que ele precisa resolver:** "não quero mais nada dessa pessoa aqui", às vezes também "e não responde mais ela".
- **A ordem:**
  1. ele diz quem (o nome ou o final do número) e, se quiser, que ela não seja mais respondida ou que ela agradeça;
  2. ela mostra o que vai apagar: quem (com o final do número), em que missões, quantas mensagens, o combinado, os
     recados, a ficha, o parecer que cita a pessoa e se o número entra na lista dos que ela não responde;
  3. ele diz "pode" (pelo WhatsApp, em 15 minutos, só o sim forte escrito, DEC-171) ou que sim (pelo Projeto, que manda o "apagar" com o contato e o
     final do número que viu, com a aprovação dele no app);
  4. ela apaga na hora e conta que apagou.
- **Mensagens do Jean:** duas, pelo WhatsApp (o pedido e o "pode") ou pelo Projeto (o pedido e o sim).

```mermaid
flowchart TD
  A["O Jean: esquece o fulano"] --> B{"Por onde?"}
  B -->|WhatsApp| C["O 17: a IA traduz em esquecer, com o contato"]
  B -->|Projeto| D["O 54, ver: ml.conferir_esquecer, sem guardar nada"]
  C --> E["ml.pedir_esquecer: confere e guarda a ordem, que espera o pode"]
  E --> F["O Jean vê no WhatsApp o que vai ser apagado"]
  D --> F2["O Projeto mostra ao Jean o que vai ser apagado (o nome marcado como texto de terceiro)"]
  F -->|pode, em 15 minutos| G["O 54, apagar: ml.esquecer confere de novo e apaga, uma vez só"]
  F2 -->|o Jean diz que sim: o contato e o final do número, com a aprovação no app| G
  G -->|o final não bate| H2["Recusa: contato_nao_confere, nada é apagado"]
  F -->|nada, não, ou outra mensagem| H["Nada é apagado"]
  F2 -->|o Jean não diz que sim| H
  G --> I["Apaga as conversas e os dados em todas as missões com o mesmo número"]
  I --> O["A ordem usada fica só com feito"]
  I --> J{"Agradecer?"}
  J -->|não| K["O contato sai na hora"]
  J -->|sim| L["Fica só o contato até o agradecimento sair; a limpeza apaga"]
  I --> M["A missão que ficou sem ninguém termina (menos a secretária)"]
  I --> N["Se ele pediu: o número entra na lista dos que ela não responde"]
```

## 2. O que apaga e o que fica

| Apaga na hora | Fica |
| --- | --- |
| As mensagens (com e sem texto), de todas as missões com o mesmo número, e as de fora do mesmo número (e a foto que esperava a resposta, junto com a mensagem, DEC-168) | O bloqueio de quem pediu para sair (trava 1): só o número embaralhado |
| A conversa do chat do site da AVX ligada ao contato (o texto da pessoa, a fala da Maria e o contexto do simulador; DEC-506, trava 147) | — |
| O combinado (preço, prazo, condições) | A lista do "não" da prospecção (DEC-103): só o número embaralhado |
| Os recados e as fichas de passagem | Os números vistos em conversas (trava 9): só o número embaralhado |
| O parecer que cita a pessoa (o texto inteiro, que pode ter o nome dela; o Jean pode pedir outro) | O registro de que houve um "esquecer" (`comandos`), sem dado da pessoa |
| O contato (ou, com o agradecimento, tudo menos o número, até ele sair) | A ordem usada, só com "feito" |

Saem sozinhas, em pouco tempo: uma ordem de outro comando que citava a pessoa (1 dia), a busca de empresas (7 dias) e um
parecer que a cite pelo nome sem a citação marcada (os 6 meses da guarda). O que ela escreveu num grupo sai; o que
outras pessoas escreveram no grupo fica.

O opt-out e a origem continuam valendo (DEC-010): quem pediu para sair continua bloqueado, e, se a pessoa escrever de
novo, ela entra como qualquer pessoa nova, com a origem de novo.

## 3. As travas

- Só depois de o Jean ver o que vai ser apagado, sem código nenhum (trava 43, DEC-170): pelo WhatsApp, com o "pode",
  em 15 minutos, uma vez só (a trava 29 aplicada a apagar), e só o sim forte escrito ("pode", "manda", "sim",
  "confirmo"): o sim fraco e o joinha, nem logo depois do "Pode?", não confirmam, e ela pede o "pode" (DEC-171); pelo Projeto, com o "apagar", que é outra chamada e pede a
  aprovação dele no app a cada uso (trava 25). Um texto de terceiro lido no Projeto não aprova nada: o nome que o
  "ver" devolve vem marcado como texto de terceiro.
- O "apagar" leva o `final` do número (os 4 últimos dígitos) junto com o contato; o banco confere e recusa o que não
  bate (`contato_nao_confere`). Pelo WhatsApp, a ordem guarda o final e o leva ao 54.
- **Risco aceito (DEC-170):** pelo Projeto, o servidor não sabe se o "ver" veio antes do "apagar"; o "ver antes" vem
  do manual, e a barreira é a aprovação do Jean no app a cada uso. O final evita o contato trocado, mas não é segredo.
- A `ml.esquecer` confere tudo de novo antes de apagar: a pessoa que já foi esquecida não é esquecida duas vezes.
- Grupo não se esquece por aqui; agradecer e pôr na lista ao mesmo tempo não vale (quem vai para a lista não recebe
  mensagem).
- O comando 54 entra na lista fechada do ADR 0009 (o 10º comando); o `regras_n8n.mjs` aceita "Available in MCP" só
  nos 10 a 16, no 19, no 50 e no 54.

## 4. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Ver (Projeto) | o contato, as missões com o mesmo número, as contagens | nada (só `comandos`, se recusar) |
| Pedir (WhatsApp) | o contato, as missões com o mesmo número, as contagens | `ordens_pendentes` (o "esquecer", com o contato e o final do número, que espera o "pode") |
| Confirmar (WhatsApp) | a ordem que espera; só o sim forte (DEC-171) | `ordens_pendentes` (usada) |
| Apagar | o contato, o final e o número | apaga em `mensagens`, `campos_extraidos`, `recados`, `fichas_passagem`, `tetos_avisados`, `sem_numero_avisados`, `contatos`; muda `pareceres`, `missoes` (a que ficou sem ninguém, menos a secretária e a permanente da marca, DEC-387); grava `nao_responder` (se ele pediu), `comandos`; a ordem de esquecer usada fica só com "feito" |
| Agradecer | o texto que o Jean aprovou | `lotes` (agradecimento), `mensagens` (a que sai); a limpeza (o 02) apaga o resto quando sai |

## Questões abertas para o Jean

Nenhuma. O sim forte no esquecer foi decidido na DEC-171.
