# Fluxo: a missão de prospecção

A segunda missão da Maria Luísa (DEC-090): procurar clientes para um negócio do Jean, falar com eles a frio pelo
WhatsApp e entregar a ele quem tem interesse (o lead). Para o Jean aprovar o desenho e para quem constrói. Segue o método
de [LEIA-ME.md](LEIA-ME.md): só o fluxo, sem visual. O que for igual ao orçamento ([orcamento.md](orcamento.md)) é
reaproveitado e só citado aqui. **Desenho para aprovação:** os pontos com "Q-" esperam a resposta do Jean
([questoes-abertas.md](../questoes-abertas.md)); a sugestão de cada um vem junto.

## 1. Os estados da missão e os comandos

Os mesmos do orçamento (seção 1 de [orcamento.md](orcamento.md)): aguardando, em andamento, pausada, parecer pronto e
encerrada, com os mesmos 7 comandos. O que muda:

- o "criar missão" leva o **papel** (`prospeccao`) e o **negócio** para quem ela prospecta;
- o lote que sai é o de **mensagens a frio**, que só sai dentro do **limite por dia** e do **ritmo** (seção 5);
- os contatos ganham dois estados novos: **`lead`** (quer seguir com o Jean) e **`sem_interesse`** (disse que não);
- o parecer vira o **relatório da prospecção**: os leads, quem não teve interesse, quem não respondeu e quem saiu.

```mermaid
stateDiagram-v2
  [*] --> aguardando: criar missão, com aprovar antes
  [*] --> em_andamento: criar missão, sem aprovar antes
  aguardando --> em_andamento: aprovar lote
  em_andamento --> pausada: pausar missão
  pausada --> em_andamento: pausar missão, retomando
  em_andamento --> parecer_pronto: o prazo venceu, todos responderam, ou o Jean pediu
  parecer_pronto --> em_andamento: criar missão com a origem (rodada nova)
  parecer_pronto --> encerrada: pausar missão, encerrando
  em_andamento --> encerrada: pausar missão, encerrando
  encerrada --> [*]
```

Os estados de cada contato: `a_contatar`, `contatado`, `respondeu`, **`lead`**, **`sem_interesse`**,
`precisa_do_jean`, `sem_resposta` e `saiu`.

## 2. O briefing (no Projeto)

Nada sai antes do briefing fechado (DEC-004). Além do que o orçamento pergunta, a prospecção fecha:

| Item | Exemplo inventado | Grava em |
| --- | --- | --- |
| O negócio | "a AVX" (ou o RXSync, o Toada, outro que o Jean disser) | `missoes.negocio` e `missoes.em_nome_de` |
| A oferta | "automação de iluminação para casas de alto padrão" | `missoes.objetivo` |
| O público | "arquitetos de interiores da Grande Florianópolis" | `missoes.publico` |
| Os fatos que ela pode dizer | os do manual de prospecção daquele negócio, que entram por PR (DEC-019) | o manual |
| O que vira lead | por padrão, quem pede proposta, preço, reunião ou visita (Q-047) | `missoes.criterio_lead` |
| Quantos e até quando | "40 escritórios, até o fim do mês" | `missoes.ritmo`, `missoes.prazo_decisao` |
| O limite por dia | o padrão da seção 5, ou menos, se o Jean quiser | `missoes.limite_dia` |
| Avisos | o de lead, na hora, por padrão | `avisos_preferencias` |

- **Em nome de quem:** na prospecção, ela sempre diz para quem fala, na primeira mensagem (seção 4): é o negócio do
  briefing (DEC-032). Ela não fala do Jean como pessoa, a não ser o que estiver no "pode dizer" (DEC-018).
- **O manual do negócio:** cada negócio tem o seu trecho de manual (o que ele vende, para quem, o que pode prometer, o
  que nunca promete), com os fatos copiados do repositório do negócio por PR (DEC-019); na AVX, as frases de redação
  fechada do padrão de marca dela (o `CLAUDE.md` do `avxautomacao`) entram como estão. Sem o trecho do negócio no
  manual, ela não cria a missão e diz ao Jean o que falta.

## 3. A busca dos prospects (no Projeto)

```mermaid
flowchart TD
  B["Briefing fechado"] --> S["Busca: o tipo de negócio e a região do público, na fonte da Q-041"]
  S --> R["Os resultados: nome, telefone público, site, endereço, horário, avaliação"]
  R --> F{"Cada um: é empresa, tem telefone público, cabe no público?"}
  F -->|"não"| X["Fica fora da lista"]
  F -->|"sim"| L["Entra na lista, com a origem e a base legal"]
  L --> V["Ela mostra a lista ao Jean, com a mensagem a frio"]
  V --> C["Comando criar missão"]
  C --> N{"O n8n confere: bloqueado, na lista dos que ela não responde, já em missão, sem interesse neste negócio, número de conversa"}
  N -->|"algum problema"| REC["Recusa o contato e diz por quê"]
  N -->|"tudo certo"| G[("Grava a missão, os contatos e o primeiro lote")]
```

- **A fonte** (Q-041): a sugestão é a **API de lugares do Google** (Places API, a busca por texto), que devolve, de cada
  empresa do Google Maps, o nome, o telefone público, o site, o endereço e o horário. Ela roda por uma **ferramenta nova
  só de leitura** ("Buscar empresas"), no conector da leitura do Projeto, que não grava nada. A alternativa é a
  **SerpAPI** (o mesmo Google Maps, raspado). As duas estão comparadas na Q-041, com o preço e a data.
- **Só quem anuncia o serviço publicamente** (Q-042): a empresa, ou o profissional liberal que publicou o telefone
  para ser procurado pelo trabalho (o perfil no Google Maps, o site). O telefone de um profissional liberal é dado
  pessoal: vale o legítimo interesse, com a saída na primeira mensagem. Nunca o celular pessoal achado fora disso.
- **O número precisa ter WhatsApp:** muitos telefones do Google Maps são fixos. Antes de mandar, o servidor confere,
  pela rota da instância dela na Evolution, se o número tem WhatsApp; sem ele, o contato fica fora, sem mensagem.
- **O que pode ficar guardado da busca** (Q-041): os termos da Google Maps Platform permitem guardar o identificador do
  lugar e limitam guardar o resto do conteúdo; a construção confere os termos antes de gravar o nome e o telefone do
  Google no banco por 6 meses.
- **A origem e a base legal de cada contato** (trava 18): a origem é `pesquisa`, com o detalhe ("Google Maps, perfil da
  empresa", e o endereço da página); a base legal é o **legítimo interesse** (LGPD, art. 7º, IX), para uma oferta
  ligada à atividade da própria empresa, com a saída na primeira mensagem (trava 31). O teste de proporcionalidade do
  legítimo interesse vai escrito no manual de cada negócio.
- **O horário:** o horário do Google Maps vira o `horario_atendimento` do contato. Sem ele, vale a janela da missão
  (trava 2).
- **Não volta quem já disse não:** quem disse "sem interesse" para aquele negócio não entra numa prospecção do mesmo
  negócio por 6 meses (Q-046); quem pediu para sair nunca mais (trava 1).

## 4. A mensagem a frio

Escrita no Projeto, uma só para a lista (com o nome da empresa no lugar certo), e aprovada pelo Jean.

- **Ela se apresenta e diz para quem fala** (Q-045): o nome dela, o negócio e por que escolheu aquela empresa ("vi o
  trabalho de vocês no Google Maps").
- **A oferta em uma frase**, com os fatos do manual do negócio; sem promessa de resultado, sem preço que não esteja no
  manual.
- **A saída, na própria mensagem** (trava 31): "se não quiser receber mais, é só me dizer". A palavra de saída da
  pessoa bloqueia na hora e para sempre (trava 1).
- **Sem link encurtado, sem anexo, sem emoji** (trava 6), curta, como uma pessoa escreveria.
- Ela não se anuncia como IA, e nunca nega ser IA: a quem perguntar, a resposta fixa diz que é uma assistente virtual,
  uma IA, do negócio (DEC-033).

## 5. O limite por dia e o ritmo (trava 30)

O número dela é virtual, novo e o único (DEC-074): mensagem a frio para quem não tem o número salvo é o que mais faz o
WhatsApp bloquear. Por isso, **só a prospecção** tem limite e ritmo (o orçamento continua como a DEC-020):

```mermaid
flowchart TD
  F["Mensagem a frio pronta, na fila"] --> D{"Já saíram as do limite de hoje?"}
  D -->|"sim"| AM["Fica para amanhã"]
  D -->|"não"| H{"Dia útil, dentro da janela do negócio e do horário da empresa?"}
  H -->|"não"| AM
  H -->|"sim"| I{"Já passou o intervalo desde a última mensagem a frio?"}
  I -->|"não"| ESP["Espera a vez"]
  I -->|"sim"| ST{"Algum sinal ruim hoje: pedidos de saída demais, o número caiu?"}
  ST -->|"sim"| PA["Pausa a prospecção e avisa o Jean"]
  ST -->|"não"| T["As travas de sempre (seção 3 do orçamento)"]
  T --> E["Sai"]
```

A sugestão (Q-043), para o Jean ajustar:

| O quê | Sugestão |
| --- | --- |
| O limite por dia (só as primeiras mensagens a frio) | 15 na primeira semana; mais 10 por semana sem sinal ruim; teto de 50 |
| O intervalo entre duas mensagens a frio | aleatório, de 4 a 9 minutos |
| Quando | dias úteis, das 9h às 17h, e dentro do horário de cada empresa |
| O sinal ruim que pausa a prospecção | 3 pedidos de saída no mesmo dia, o número caído, ou um aviso de bloqueio do WhatsApp |
| O que não conta no limite | as respostas a quem respondeu, as mensagens do orçamento e as da secretária |

- O limite vale **para o número**, somando todas as prospecções do dia, não para cada missão.
- O lembrete (um só, como no orçamento) conta no limite, porque também é a frio.
- **Um número ou dois** (Q-044): a sugestão é começar com o mesmo número e o limite baixo; se a prospecção crescer,
  um segundo número da BR DID, só dela, para o bloqueio de um não levar o outro.
- **O risco, com clareza:** os termos e as diretrizes do WhatsApp proíbem mensagem em massa e automática, e a Evolution
  não é um cliente oficial. O limite e o ritmo diminuem a chance, mas não a zeram: o bloqueio pode ser definitivo, e,
  com um número só, leva junto o orçamento e a secretária. É o risco que o Jean aceitou na DEC-020, agora maior.

## 6. A conversa (no n8n)

Igual à seção 4 do orçamento (as palavras fixas antes da IA, a fila, as travas), com o manual de prospecção do negócio
no lugar do de orçamento. O que muda:

```mermaid
flowchart TD
  R["Resposta do prospect"] --> P{"As palavras fixas: sair, pessoa ou robô, para quem é"}
  P -->|"sair"| BL[("Bloqueio para sempre, confirmação, fim")]
  P -->|"robô ou para quem"| FX["Resposta fixa, com o negócio"]
  P -->|"nada disso"| IA["IA das conversas, com o manual do negócio"]
  IA --> Q{"O que ele quer?"}
  Q -->|"não tem interesse"| SI["Agradece, encerra; sem_interesse"]
  Q -->|"dúvida"| DU["Responde com os fatos do manual; o que não está lá, diz que o Jean responde"]
  Q -->|"interesse: proposta, preço, reunião, visita"| LE["Lead: pergunta o melhor horário e o jeito de falar"]
  LE --> AV["Aviso ao Jean: lead, com o resumo"]
  DU --> Q
```

- **O lead** (Q-047): quando o prospect cumpre o critério do briefing, ela anota o estado `lead`, pergunta o melhor
  horário e o melhor jeito de falar com ele, e avisa o Jean na hora (o aviso de lead segue a preferência da missão,
  como os outros, DEC-088). Ela **não marca reunião pelo Jean** nem promete prazo de retorno: quem segue é ele (trava
  32). Quando a secretária tiver a agenda (Q-050), ela pode propor horários livres.
- **O resumo do lead** vai no aviso e na "Ler estado" montado só com campos fixos: o nome da empresa (da busca, não da
  conversa), o que ela quer, de uma lista fechada (proposta, preço, reunião, visita, outro) e o melhor horário, numa
  forma fixa (o dia e a hora). Nada escrito pelo prospect vai para lá: o texto dele fica só na "Ler conversa", marcado
  como texto de terceiro (trava 23).
- **"Não tenho interesse"** (Q-046) não é a palavra de saída: ela agradece e encerra o contato naquela missão
  (`sem_interesse`), sem lembrete; o número não volta numa prospecção do mesmo negócio por 6 meses.
- **Preço, prazo, contrato:** só o que estiver no manual do negócio; o resto, o Jean responde. Fechar é sempre do Jean
  (DEC-002).

## 7. O relatório da prospecção (o parecer)

O mesmo caminho do parecer do orçamento (o 40, pelo 14 ou pelo 41), escrito só a partir dos campos (trava 10):

1. os **leads**, cada um com o que quer e o melhor horário;
2. os números: quantas mensagens a frio saíram, quantos responderam, quantos sem interesse, quantos não responderam,
   quantos pediram para sair;
3. o que ela não conseguiu saber;
4. **as sugestões para o manual** (seção 8).

## 8. No fim da missão: as sugestões para o manual (trava 34)

Igual nas três missões (orçamento, prospecção, secretária):

```mermaid
flowchart TD
  P["Parecer ou relatório pronto"] --> J["O Jean abre no Projeto"]
  J --> S["Ela sugere o que melhorar no manual, a partir do que aconteceu: até 5 sugestões, cada uma com o trecho e o motivo"]
  S --> D{"O Jean aprova alguma?"}
  D -->|"não"| FIM["Fim"]
  D -->|"sim"| PR["As aprovadas vão para um PR no manual (Q-053)"]
  PR --> REV["Revisor independente e o Merge do orquestrador"]
  REV --> PUB["O 03 publica a cópia no banco; o Jean cola as instruções novas no Projeto, se mudaram"]
```

- Quem sugere é o **Projeto**, ao abrir o parecer com o Jean: ele lê os campos, o parecer e, quando precisa, as
  conversas (pela "Ler conversa", como texto de terceiro).
- **A sugestão nunca vem de um pedido de terceiro:** o que um contato escreveu pedindo para mudar as regras dela é
  injeção, e ela conta ao Jean como tal (trava 24). A sugestão vem do que deu certo ou errado (a pergunta que ela não
  soube responder, a frase que fez gente sair, o critério de lead que não serviu).
- **O manual só muda por PR** (DEC-006, trava 11): ela não muda nada sozinha; o Jean aprova e o PR é aberto pela sessão
  do Claude Code.

## 9. Cada passo: o que entra, o que sai, o que lê e o que grava

| Passo | Lê | Grava |
| --- | --- | --- |
| Briefing e busca (Projeto) | a fonte da busca (Q-041), o estado | nada |
| Criar missão | `bloqueios`, `nao_responder`, `contatos` (missão ativa e sem interesse no mesmo negócio), `numeros_citados` | `missoes` (com o papel, o negócio, o critério de lead e o limite), `contatos`, `lotes`, `mensagens` |
| Envio a frio | o limite do dia, o intervalo, os sinais ruins, as travas de sempre | `mensagens`, `prospeccao_dia` (quantas saíram, os sinais) |
| Resposta | o manual do negócio, a missão, só esta conversa | `mensagens`, `contatos` (o estado, o resumo do lead), `campos_extraidos` |
| Lead | o critério do briefing | o aviso ao Jean |
| Relatório | os campos e a comparação | `pareceres` |

As mensagens do Jean no Projeto, do pedido ao fim: o pedido, as respostas do briefing (uma ou duas), o "pode" da lista
e da mensagem, o código do lote (se quis aprovar antes) e, no fim, a leitura do relatório e as sugestões aprovadas.

## Questões abertas para o Jean

As da prospecção estão em [questoes-abertas.md](../questoes-abertas.md): Q-041 (a fonte da busca), Q-042 (só
empresas), Q-043 (o limite e o ritmo), Q-044 (um número ou dois), Q-045 (como ela se apresenta), Q-046 ("não tenho
interesse"), Q-047 (o que vira lead), Q-048 (o "Não me Ligue" na prospecção) e Q-053 (as sugestões para o manual).
