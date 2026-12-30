# Operar a Maria

Manual do Jean, para o dia a dia, pelo iPad e pelo celular. Não é o que a Maria lê (isso mora em `manuais/`). Tudo aqui
vem do que já existe: as DECs, as travas e os fluxos citados em cada seção. Nomes de pessoas, números e empresas nos
exemplos são inventados. Mudou uma regra: este texto muda no mesmo PR.

## 1. O que cada papel faz

Três papéis separados e a prospecção que você manda, cada conversa com uma marca e um papel (trava 82, DEC-256, DEC-258). Só a Maria fala com fora
(DEC-204).

| Papel | Quem é | O que faz |
| --- | --- | --- |
| 1. Secretária do Jean | a Maria | atende quem te procura, os recados, os lembretes, os orçamentos a fornecedores |
| 2. Contratada pela RXSync | a Maria | atende os leads e as clínicas da RXSync, com o link oficial e o preço público |
| 3. Contratada pela AVX | a Maria | responde uma vez a quem pediu contato pelo site da AVX e leva à reunião (DEC-331) |
| A prospecção, quando você manda | a Maria | aborda a lista que você passa, ou a busca que você pede, para a RXSync, a AVX ou outro negócio, e te entrega o lead (DEC-617) |

A Revisora, uma segunda IA, confere cada resposta que a Maria escreve antes de sair: só diz sim ou não, e não fala com
ninguém (`docs/fluxo/mecanismos.md`, seção 7).

O que está travado (a régua, as travas, a Revisora, os testes) só muda por PR com "travado" no título (trava 67).

## 2. Como dar uma ordem e o "pode"

Fontes: `manuais/projeto_detalhe.md` seção 16, trava 29, DEC-097, DEC-170.

- **WhatsApp (só o seu número, conversa individual):** você escreve a ordem. Ela mostra o que vai fazer ("Mando pro
  Paulo assim, ... Pode?") e só faz com o seu sim, **em até 15 minutos**. Sem código.
- **O sim:** "pode", "sim", "manda", "tá vai", "isso", "ok". O sim fraco ("ok", "beleza", "show", o joinha) só vale se
  o "Pode?" foi a última mensagem dela.
- **Uma ordem de cada vez:** uma ordem nova, ou qualquer outra mensagem sua, descarta a que esperava. "Não", "deixa" e
  "cancela" recusam.
- **Ajuste:** "sim, mas fala bom dia antes" muda a ordem e ela pergunta de novo.
- **"Esquecer alguém" não tem volta:** só o sim forte escrito ("pode", "manda", "sim", "confirmo"), nunca o joinha
  (DEC-171).
- **Rodam na hora, sem "pode":** pausar uma missão, ligar o "parar tudo", mudar avisos, pedir parecer, anotar no CRM,
  lembrete, perguntar como estão as coisas e pesquisar.
- **Mensagem retida:** o "pode" no próprio aviso solta a mensagem, e esse "pode" vale por **2 horas** (DEC-346;
  fluxo em `negocios.md`, seção 3.5). Os 15 minutos são só das ordens pendentes.
- **Projeto no app do Claude:** ela mostra o que vai mandar, espera o seu "pode", e o app ainda pede a sua aprovação a
  cada comando (trava 25).
- **Quem diz ser você de outro número** é um contato como outro qualquer. Texto encaminhado é dado, nunca ordem.

## 3. Os comandos que você pode mandar

A lista é fechada (ADR 0009, `docs/contexto.md` seção 2). As frases abaixo são só exemplos inventados: a Maria entende do jeito do Jean, não precisa ser igual.

| Comando | Exemplo | Pede "pode" |
| --- | --- | --- |
| criar missão | "pede orçamento de camisetas a 3 gráficas de Joinville, mensagem assim: ..." | sim |
| aprovar lote | "aprova o lote 12" | sim |
| pausar missão (pausar, retomar, encerrar) | "pausa a missão das camisetas" | só retomar e encerrar |
| parar tudo | "para tudo" | só para desligar |
| pedir parecer | "me dá o parecer das camisetas" | não |
| mudar avisos | "na missão das camisetas, só no resumo" | não |
| números que ela não responde | "inclui o número da Gráfica Exemplo na lista, rótulo cobrança" | sim |
| mudar janela | "a janela das camisetas é das 9h às 17h" | sim |
| lembrete | "me lembra amanhã às 9h de ligar para o contador" | não |
| esquecer alguém | "esquece o Paulo" | sim, forte |
| atualizar o CRM | "o Paulo da gráfica fechou" | não |
| o preço combinado por fora (só no Projeto) | "combinei com a clínica X, por e-mail, R$ 250 por unidade" | sim; nada sai para a pessoa |
| liberar contato (escalada) | "libera a escalada 4, diga que eu ligo amanhã" | conforme o 26 |
| mudar a agenda de reunião (workflow 55; `manuais/projeto_detalhe.md` seção 15; DEC-202) | "reunião só às terças, das 14h às 17h" | só pelo Projeto, com o "pode" no app |
| trocar modelo | "troca o modelo da revisora para ..." | sim (e o teste do papel) |
| mudar um touch point | "liga rxsync.retomada" | sim |
| trocar o número | "trocar o número" (abre 30 minutos) | sim |

Perguntar nunca pede "pode": "como estão as coisas?", "e o Paulo?", "painel" (o resumo dos negócios em números, com o `geral.painel_whatsapp` ligado, DEC-499) e "touch points". Busca de empresas ("pesquisa arquitetos
em Florianópolis") também roda sem "pode"; a prospecção que sai dela espera o seu sim (DEC-109). A agenda de reunião e a
agenda no Google só pelo Projeto (DEC-114). O resultado de cada comando aparece na "Ler estado", em `ultimos_comandos`.

## 4. Os touch points: ligar e desligar

Fonte: `docs/fluxo/negocios.md` seção 1.3, DEC-256, DEC-259, trava 87.

**Como:** mande "liga NOME" ou "desliga NOME" no WhatsApp e responda "pode". Pelo Projeto, é o comando "mudar um touch
point". Mande "touch points" para ver o estado real de agora. Cada função nova nasce desligada, e o n8n confere o touch point
antes de cada envio. Ligar nunca manda mensagem sozinho.

<!-- funcoes: gerado por scripts/funcoes.mjs -->
Lido em produção em 23/12/2026. O estado de agora é o que ela responde a "touch points" no WhatsApp ou no Projeto.

| Nome | O que liga | Estado | O que mandar |
| --- | --- | --- | --- |
| `geral.parar_tudo` | o "parar tudo" | pelo comando próprio | "para tudo" |
| `geral.lead_novo` | o aviso de cada lead novo, de qualquer entrada, na hora | **ligada** desde 05/12 | nada |
| `geral.avisos_de_negocio` | os avisos de negócio, a pergunta ao Jean, a resposta retida e o registro técnico | **ligada** desde 06/12 | "desliga geral.avisos_de_negocio" |
| `geral.painel_whatsapp` | o resumo do painel pelo WhatsApp do Jean ("painel", "como tá a empresa"), em números, só a ele | **ligada** desde 19/12 | "desliga geral.painel_whatsapp" |
| `geral.consulta_livre` | a pergunta livre sobre os dados dela, só leitura | **ligada** desde 16/12 | "desliga geral.consulta_livre" |
| `geral.mesma_pessoa` | a sugestão ao Jean quando a mesma pessoa escreve de outro número | **ligada** desde 16/12 | "desliga geral.mesma_pessoa" |
| `geral.ordens_diretas` | as ordens que saem sem o "pode" | desligada | "liga geral.ordens_diretas" |
| `geral.trocar_numero` | a troca do número: o número novo na instância de sempre | desligada | "liga geral.trocar_numero" |
| `geral.respostas_oficiais` | o PR automático das respostas "pra todos" no arquivo oficial do negócio | não construída | nada |
| `jean.secretaria` | a secretária | pelo comando próprio | "liga a secretária" |
| `jean.orcamento` | os orçamentos | pelo comando próprio | cada missão de orçamento |
| `jean.lembretes` | os lembretes | pelo comando próprio | "me lembra..." |
| `jean.tudo` | parar ou soltar tudo do papel 1, sem mexer nos outros | **ligada** desde 04/12 | "desliga jean.tudo" |
| `rxsync.tudo` | parar ou soltar tudo da RXSync, sem mexer no resto | **ligada** desde 04/12 | "desliga rxsync.tudo" |
| `rxsync.ficha` | a entrada de quem começa o cadastro no site | **ligada** desde 05/12 | "desliga rxsync.ficha" |
| `rxsync.mini_teste` | a entrada de quem faz o mini teste | **ligada** desde 05/12 | "desliga rxsync.mini_teste" |
| `rxsync.demonstracao` | a entrada de quem pede a demonstração | **ligada** desde 05/12 | "desliga rxsync.demonstracao" |
| `rxsync.chat` | o chat do site | **ligada** desde 06/12 | "desliga rxsync.chat" |
| `rxsync.retomada` | a 2ª e a 3ª vez de quem parou no meio | **ligada** desde 05/12 | "desliga rxsync.retomada" |
| `rxsync.textos_fixos` | os textos aprovados pelo Jean no mini teste, no cadastro parado, na conta sem o WhatsApp e no fim do teste, sem a IA | **ligada** desde 22/12 | "desliga rxsync.textos_fixos" |
| `rxsync.teste_abertura` | pedir a quem acabou de conectar que teste a assistente, com o texto aprovado | **ligada** desde 22/12 | "desliga rxsync.teste_abertura" |
| `rxsync.retornos_fixos` | os retornos aprovados pelo Jean, em 1, 3 e 7 dias, a quem recebeu o link do teste ou não conectou o WhatsApp | **ligada** desde 22/12 | "desliga rxsync.retornos_fixos" |
| `rxsync.onboarding` | o acompanhamento de quem parou na configuração | **ligada** desde 11/12 | "desliga rxsync.onboarding" |
| `rxsync.teste_acabando` | a mensagem de quando o teste está acabando | **ligada** desde 11/12 | "desliga rxsync.teste_acabando" |
| `rxsync.whatsapp_caiu` | a ajuda a quem ficou com o WhatsApp da clínica fora do ar | **ligada** desde 11/12 | "desliga rxsync.whatsapp_caiu" |
| `rxsync.checkin` | o check-in do 3º e do 30º dia | **ligada** desde 11/12 | "desliga rxsync.checkin" |
| `rxsync.indicacao` | o lembrete do programa de indicação, na resposta ao check-in do 30º dia | **ligada** desde 22/12 | "desliga rxsync.indicacao" |
| `rxsync.retencao` | a pergunta a quem quer cancelar ou parou de usar | **ligada** desde 23/12 | "desliga rxsync.retencao" |
| `rxsync.cobranca` | o lembrete da mensalidade em atraso, com o texto aprovado | **ligada** desde 23/12 | "desliga rxsync.cobranca" |
| `rxsync.lead` | o que ela fez com cada lead do site, de volta à Central da RXSync | **ligada** desde 11/12 | "desliga rxsync.lead" |
| `rxsync.crm` | contar à Central da RXSync cada pessoa que veio até nós e seguir o que o Jean marca lá | **ligada** desde 23/12 | "desliga rxsync.crm" |
| `rxsync.crm_procurados` | o mesmo com quem ela procurou | **ligada** desde 23/12 | "desliga rxsync.crm_procurados" |
| `rxsync.estado` | perguntar à RXSync o estado da clínica antes de toda iniciativa | **ligada** desde 16/12 | "desliga rxsync.estado" |
| `rxsync.como_chegou` | perguntar como a pessoa chegou e gravar só a chave | **ligada** desde 18/12 | "desliga rxsync.como_chegou" |
| `rxsync.conhecimento` | usar o arquivo oficial publicado | **ligada** desde 13/12 | "desliga rxsync.conhecimento" |
| `rxsync.mensagem_pedido` | a mensagem que o negócio pede, só com o texto de um modelo do arquivo oficial | desligada | "liga rxsync.mensagem_pedido" |
| `rxsync.saida` | avisar a RXSync de que a pessoa saiu, no "pare" e no "esquecer" | **ligada** desde 06/12 | "desliga rxsync.saida" |
| `rxsync.aviso_ia` | o aviso de IA na primeira mensagem de prospecção | saiu, não liga | nada |
| `avx.tudo` | parar ou soltar tudo da AVX, sem mexer no resto | **ligada** desde 04/12 | "desliga avx.tudo" |
| `avx.site` | a porta de toda entrada do site direto à Maria | **ligada** desde 09/12 | "desliga avx.site" |
| `avx.ficha` | a resposta à ficha do site, no tom de concierge, uma vez, com os dois horários de reunião | **ligada** desde 06/12 | "desliga avx.ficha" |
| `avx.chat_site` | a Maria conversando no site da AVX | **ligada** desde 23/12 | "desliga avx.chat_site" |
| `avx.mordomo_demo` | o mordomo da demonstração do app no site | **ligada** desde 23/12 | "desliga avx.mordomo_demo" |
| `avx.conhecimento` | usar o arquivo oficial publicado | **ligada** desde 23/12 | "desliga avx.conhecimento" |
| `avx.como_chegou` | perguntar como a pessoa chegou e gravar só a chave | **ligada** desde 18/12 | "desliga avx.como_chegou" |
| `avx.prospeccao` | a prospecção da AVX que o Jean manda: só empresas, nos nichos dela | **ligada** desde 17/12 | "desliga avx.prospeccao" |
| `avx.mensagem_pedido` | a mensagem que o negócio pede, só com o texto de um modelo do arquivo oficial | desligada | "liga avx.mensagem_pedido" |
| `avx.retomada` | a 2ª e a 3ª vez da ficha | saiu, não liga | nada |
| `avx.saida` | avisar a AVX de que a pessoa saiu | saiu, não liga | nada |
| `avx.aviso_ia` | o aviso de IA na primeira mensagem de prospecção | saiu, não liga | nada |
<!-- funcoes: fim -->

## 5. O que chega para você e o que fazer

Fonte: `docs/fluxo/negocios.md` seção 1.4, trava 76, DEC-300, DEC-309, DEC-536.

**WhatsApp (negócio).** Todo aviso diz de que empresa e de quem é, a frase da pessoa (texto de terceiro) e o que decidir
(trava 76).

| Aviso | O que fazer |
| --- | --- |
| lead novo | nada, se a entrada está ligada (ela já fala com a pessoa); senão, ligue a entrada ou fale você |
| cadastro novo | conferir; a RXSync manda também um e-mail com nome e telefone |
| pergunta que ela não sabe | responda ("só para ela" ou "pra todos"); "pra todos" vira PR |
| mensagem retida pela Revisora | ler o motivo; para soltar, "pode" no próprio aviso (vale 2 horas, DEC-346); para orientar, "libera a escalada 4, ..." (e o "pode"); ou deixar |
| áudio que não chegou | se repetir, o orquestrador confere na Evolution se o "Webhook Base64" da instância está ligado |
| quem quer reunião | um aviso só, com quem é, a ficha e o número do lote (DEC-575); a pessoa escolhe um dos 2 horários (ou diz outro); o horário fica reservado até você confirmar (DEC-384) |
| quer cancelar | falar com a pessoa ou dizer o que ela faz |
| WhatsApp da clínica caído | resolver ou orientar |
| aviso da RXSync: dinheiro, clínica parada, contrato novo, segurança (DEC-626) | o que o próprio aviso diz |
| ficha da AVX | o aviso traz o telefone, o e-mail e a mensagem; se ela não chama, ele diz por quê, e quem responde é você ou a equipe |

**Técnico: registro técnico.** Uma Issue por problema no GitHub do `marialuisa-sistema`, com a etiqueta "registro
técnico" (trava 83). Quem lê é o orquestrador. Você só olha se perguntar. Entra aqui, e só aqui, o que é
técnico e não deixou ninguém para trás, mesmo que dure: a falha, a agenda sem ler, o parecer que não saiu, as rotinas do GitHub e o resultado da troca de
modelo (DEC-626). Parte do que é alarme (a lista abaixo) também fica guardada no registro, mas chega a você.

**Alarmes, por um canal só, uma vez, e outra quando volta, se a queda foi avisada** (DEC-626). Pelo WhatsApp: o teto
de verba; a IA parada; a mensagem que não saiu; a falha que pode ter deixado alguém para trás. Pelo e-mail de emergência: o número dela caiu, voltou ou foi
trocado; o n8n ou o banco fora; a cópia do banco atrasada. A tabela inteira:
`docs/fluxo/negocios.md`, seção 1.4. Número caído: nada sai até ele voltar; o e-mail chega na hora, e outro na volta. O passo a passo da reconexão está na seção 3.9 de `docs/fluxo/negocios.md`. Teto de verba: veja a seção 6.

## 6. O teto de gasto da IA

Fonte: DEC-343, trava 62, DEC-225, DEC-239.

- **R$ 600 por mês e R$ 40 por dia**, somando a Anthropic e a OpenAI, com a transcrição do áudio.
- O n8n corta sozinho ao chegar no teto. A conta da OpenAI tem o limite dela como segunda trava.
- O teto só muda por PR: peça ao orquestrador.
- O resumo pelo WhatsApp ("painel") mostra o gasto de hoje e o do mês contra o teto da IA. A "Ler estado" também traz só o gasto de hoje e o do mês. O aviso de que bateu o teto vai por e-mail.

## 7. O que é sempre seu

Fonte: DEC-002, DEC-131, DEC-270, DEC-384.

- **Fechar negócio, o valor final, o desconto, a exceção e o pagamento.** Ela nunca fecha nem aceita valor.
- **RXSync:** ela manda o link oficial com o preço público. Valor final, desconto e exceção são seus.
- **AVX:** a venda é sempre uma reunião com você. Ela oferece 2 horários livres da sua agenda, em dias diferentes, e você
  confirma. Para a AVX, ela diz "a equipe"; o seu nome só aparece no pessoal (DEC-333).
- **Só você** muda a régua, os limites fixos e o que está travado.

## 8. Quando algo dá errado

| Situação | O que fazer | Fonte |
| --- | --- | --- |
| uma conversa tomou um rumo errado | no Projeto: "segura a conversa do Paulo". Ela segura na hora (até 10 por hora): o que estava na fila fica retido, nada novo sai, só o recado seu sai. Depois, pause, corrija ou mande o recado | DEC-323, trava 104 |
| soltar a conversa segurada | no Projeto: "solta a conversa do Paulo" (pausar missão, `soltar_conversa`) | DEC-346 |
| tudo está estranho | "para tudo" (na hora). Só o papel 1: "desliga jean.tudo". Uma empresa: "desliga rxsync.tudo". Voltar: o mesmo, "liga" | trava 13, DEC-308 |
| pausar uma missão | "pausa a missão das camisetas"; "retoma" volta e ela reescreve a resposta que esperava | DEC-176 |
| a pessoa pediu para sair | ela deixa de ser contatada na hora e para sempre, em todas as marcas; nada a fazer | trava 1, DEC-010 |
| você quer que um número nunca seja respondido | "inclui o número da Gráfica Exemplo na lista, rótulo cobrança" | trava 28, DEC-060 |
| parar só os retornos de uma pessoa | "para os retornos do Paulo" (atualizar o CRM; ela ainda responde se ele escrever) | DEC-385 |
| apagar a pedido (LGPD) | "esquece o Paulo". Em dois passos: ela mostra o que será apagado (o `ver`) e só apaga com o seu sim forte. Não tem volta | DEC-142, DEC-170 |
| o número dela caiu | o passo a passo está na seção 3.9 de `docs/fluxo/negocios.md` | DEC-307 |

Dúvida sobre o que ela fez: pergunte "e o Paulo?" e ela lê a conversa. Ela só diz o que está registrado.

## 9. Onde olhar

- **O Projeto "Maria Luísa" no app do Claude:** a conversa com ela, a "Ler estado" e a "Ler CRM". Diga "como estão as
  coisas?" e ela responde do banco, nunca de memória. Para uma regra, ela lê o detalhe (`manuais/projeto_detalhe.md`)
  pela "Ler o manual".
- **O GitHub:** `marialuisa-sistema` tem os PRs (o orquestrador faz o Merge), as Issues, só com o detalhe e o histórico, e o registro
  técnico. A lista do que você faz à mão é a "Lista de tarefas". Para achar uma regra: `docs/indice.md`; o resumo da
  Maria: `docs/produto/visao.md`.
