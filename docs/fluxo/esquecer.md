# Fluxo: "esquece o fulano"

O comando para o Jean apagar, de uma vez, tudo o que a Maria Luísa guarda de uma pessoa (DEC-142). Para o Jean aprovar
o desenho e para quem constrói. Segue o método de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual. Vale em todas as
missões (orçamento, prospecção e secretária), porque a pessoa pode estar em mais de uma.

## 1. Quem, o quê, em que ordem

- **Quem pede:** só o Jean, pelo WhatsApp dele (o 17) ou pelo Projeto (o comando 54, com a aprovação a cada uso).
- **O que ele precisa resolver:** "não quero mais nada dessa pessoa aqui", às vezes também "e não responde mais ela".
- **A ordem:**
  1. ele diz quem (o nome ou o final do número) e, se quiser, que ela não seja mais respondida ou que ela agradeça;
  2. ela mostra o que vai apagar: quem (com o final do número), em que missões, quantas mensagens, o combinado, os
     recados, a ficha, o parecer que cita a pessoa e se o número entra na lista dos que ela não responde;
  3. ele diz "pode" (pelo WhatsApp) ou o código que recebeu no WhatsApp (pelo Projeto), em 15 minutos;
  4. ela apaga na hora e conta que apagou.
- **Mensagens do Jean:** duas pelo WhatsApp (o pedido e o "pode"); pelo Projeto, o pedido e o código.

```mermaid
flowchart TD
  A["O Jean: esquece o fulano"] --> B{"Por onde?"}
  B -->|WhatsApp| C["O 17: a IA traduz em esquecer, com o contato"]
  B -->|Projeto| D["O 54, ver: com o contato"]
  C --> E["ml.pedir_esquecer: confere e guarda a ordem com o código"]
  D --> E
  E --> F["O Jean vê o que vai ser apagado (no WhatsApp, o pode; pelo Projeto, o aviso com o código)"]
  F -->|pode ou código, em 15 minutos| G["ml.esquecer_pelo_codigo: uma vez só"]
  F -->|nada, ou outra mensagem| H["A ordem vence e nada é apagado"]
  G --> I["Apaga as conversas e os dados em todas as missões com o mesmo número"]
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
| O combinado (preço, prazo, condições) | A lista do "não" da prospecção (trava 31): só o número embaralhado |
| Os recados e as fichas de passagem | Os números vistos em conversas (trava 9): só o número embaralhado |
| O parecer que cita a pessoa (o texto inteiro, que pode ter o nome dela; o Jean pode pedir outro) | O registro de que houve um "esquecer" (`comandos`), sem dado da pessoa |
| O contato (ou, com o agradecimento, tudo menos o número, até ele sair) | A ordem usada, só com "feito" |

Saem sozinhas, em pouco tempo: uma ordem de outro comando que citava a pessoa (1 dia), a busca de empresas (7 dias) e um
parecer que a cite pelo nome sem a citação marcada (os 6 meses da guarda). O que ela escreveu num grupo sai; o que
outras pessoas escreveram no grupo fica.

O opt-out e a origem continuam valendo (DEC-010): quem pediu para sair continua bloqueado, e, se a pessoa escrever de
novo, ela entra como qualquer pessoa nova, com a origem de novo.

## 3. As travas

- Só com o código da ordem que o Jean viu, em 15 minutos, uma vez só (trava 43, que é a 29 aplicada a apagar).
- Pelo Projeto, o código só vai ao WhatsApp do Jean, nunca ao Projeto: um texto de terceiro lido no Projeto não
  consegue apagar ninguém sozinho. A ordem do Projeto fica à parte: um "sim" no WhatsApp não a confirma, e uma ordem
  nova do WhatsApp não a descarta.
- Grupo não se esquece por aqui; agradecer e pôr na lista ao mesmo tempo não vale (quem vai para a lista não recebe
  mensagem).
- O comando 54 entra na lista fechada do ADR 0009 (o 10º comando); o `regras_n8n.mjs` aceita "Available in MCP" só
  nos 10 a 16, no 19, no 50 e no 54.

## 4. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Pedir | o contato, as missões com o mesmo número, as contagens | `ordens_pendentes` (o "esquecer", com o código) |
| Confirmar | o código, a ordem | `ordens_pendentes` (usada, depois só "feito") |
| Apagar | o contato e o número | apaga em `mensagens`, `campos_extraidos`, `recados`, `fichas_passagem`, `tetos_avisados`, `sem_numero_avisados`, `contatos`; muda `pareceres`, `missoes` (a que ficou sem ninguém); grava `nao_responder` (se ele pediu), `comandos` |
| Agradecer | o texto que o Jean aprovou | `lotes` (agradecimento), `mensagens` (a que sai); a limpeza (o 02) apaga o resto quando sai |

## Questões abertas para o Jean

Nenhuma.
