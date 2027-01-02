# Índice das decisões e das travas

Gerado pelo `node scripts/indice.mjs --gravar` (ADR 0017, item 9; DEC-328); não edite à mão. O `verificar.mjs` confere
que está igual ao gerado. Uma linha por decisão e por trava vigente: leia aqui, ache o número e busque só o trecho
(`grep -n '^## DEC-NNN' docs/decisoes.md` ou `grep -n '^| NNN |' docs/travas.md`), nunca o `decisoes.md` inteiro.
A decisão substituída por inteiro não entra; a que mudou em parte leva a marca, e a mais nova vence.

## Decisões (593)

| DEC | Título | Onde se aplica |
| --- | --- | --- |
| DEC-688 | No site da AVX, ela pede o celular, e não mais o e-mail | — |
| DEC-686 | O recado marcado a quem está numa missão encerrada segue a janela padrão | sql/424; trava 170 |
| DEC-685 | O recado do Jean alcança quem já conversou com ela numa missão que acabou | sql/423; trava 110, 170 |
| DEC-677 | A mesma Maria gastando menos: o texto fixo fica 1 hora na memória, e a ordem do Jean leva só o que ela usa | sql/416; workflow 06, 17, 21 |
| DEC-673 | Ela não promete e-mail a ninguém, e o manual acompanha a RXSync e o site da AVX de hoje | trava 32; workflow 21 |
| DEC-672 | A espera curta antes de responder vale também no workflow, e a foto continua esperando a pergunta | — |
| DEC-671 | A lâmpada sem o neutro é pelo conhecimento da AVX, e o risco do número continua fora da conversa | — |
| DEC-670 | O que o treino de 300 conversas mudou no jeito dela | sql/409; trava 90 |
| DEC-669 | A Maria não escreve "assistente virtual" em mensagem nenhuma | sql/408; trava 5, 146, 152; workflow 17, 21, 24, 30, 98 |
| DEC-668 | Os retornos da RXSync contam tudo o que já saiu sem resposta, e seguem os dias da Política | sql/407; trava 52, 165 |
| DEC-667 | A frase sobre a casa não é pedido de saída, "é robô?" nem "quero fechar" | sql/406; trava 1, 3, 5 |
| DEC-665 | O "pode" vale para o aviso que o Jean acabou de ler, e o texto de fora chega limpo | sql/404; sql/405; trava 23, 29, 42, 133, 136; workflow 08, 20, 30, 98 |
| DEC-664 | O preço escrito de outro jeito passa pela mesma conferência | sql/403; trava 42, 64, 80; workflow 24, 30 |
| DEC-663 | O áudio só vai à transcrição dentro do limite | sql/402; trava 62; workflow 20 |
| DEC-662 | O aviso ao Jean não leva link de fora, e a ficha da AVX tem limite por dia | trava 76, 108; workflow 30, 95 |
| DEC-661 | O que se digita no site não muda o contato de outra pessoa: quem junta é o Jean | sql/401; trava 133, 147, 162; workflow 21, 30 |
| DEC-656 | A cópia do n8n vai para o ramo `copia-n8n`, e nada mais entra direto na `main` | — |
| DEC-655 | As repetições da agenda que outros programas escrevem ocupam o dia certo | trava 56 |
| DEC-654 | A vez de quem chegou pelo site não se perde com a IA fora do ar | sql/393; trava 75, 104 |
| DEC-653 | A mensagem que espera a IA não gasta as tentativas com a conversa parada | sql/392; trava 69, 104, 159 |
| DEC-652 | "Somos certificados" fica retido quando a marca não publicou certificado | sql/391; trava 42 |
| DEC-651 | A AVX não tem certificação nenhuma, nem ISO | — |
| DEC-650 | A foto e o áudio da conversa com mensagens temporárias chegam com o arquivo | — |
| DEC-649 | Só vale como do Jean a mensagem que o WhatsApp entregou direto | trava 29 |
| DEC-648 | O pedido de saída com "msg" vale na hora, e o "me tira da dúvida" não bloqueia ninguém | sql/390; trava 1, 3 |
| DEC-647 | A conversa com as mensagens temporárias ligadas chega a ela | trava 1 |
| DEC-646 | Na missão que só responde, quem responde depois também não recebe retorno | sql/389; trava 52 |
| DEC-644 | O Projeto da Maria no app do Claude passa a ser o "Orquestrador" | trava 9, 25, 34 |
| DEC-643 | Os workflows valem no n8n 2 e no n8n 3: nó de duas saídas não usa o "Always Output Data" | — |
| DEC-642 | A conduta na conversa da RXSync mora no manual, e a fronteira confere o nome de cada campo | — |
| DEC-641 | Quem é o Mordomo vem do que a AVX publica | sql/388; trava 137 |
| DEC-640 | A fronteira entre a Maria, a RXSync e a AVX fica fechada, com a prova de quem envia | sql/386; sql/387; trava 42, 171 |
| DEC-639 | As linhas que ficaram sem uso saem do banco | sql/385; trava 71, 87, 174 |
| DEC-638 | A saída que esperou o código da RXSync leva a hora em que a pessoa pediu | sql/384; trava 93, 171 |
| DEC-637 | Sai o que a API tinha e ninguém usava | sql/382; sql/383; trava 71, 95, 108, 116, 135, 154, 174; workflow 91, 92, 93, 99 |
| DEC-636 | O roteiro da RXSync diz o que ela publicou | sql/380; trava 143 |
| DEC-635 | O juiz da Revisora lê o conhecimento e o manual da marca inteiros | sql/378; trava 64, 152; workflow 24 |
| DEC-634 | O manual da RXSync e o da AVX ficam só com o jeito de conversar, e o fato vem do que cada uma publica | — |
| DEC-633 | O link do teste, o link de cobrança e o e-mail da casa saem do que cada marca publicou | sql/374; sql/375; trava 85, 113, 160, 165 |
| DEC-632 | Os dias do teste, o nome do plano e as certificações vêm do que a marca publicou | sql/372; sql/373; trava 42; workflow 21 |
| DEC-631 | O fato de cada negócio chega à Maria só pela API: o motor | sql/370; trava 42, 80, 152 |
| DEC-630 | A porta do conhecimento aceita a prova do GitHub, e nenhuma marca precisa mais guardar chave | sql/364; trava 71, 174; workflow 91 |
| DEC-629 | O aviso à RXSync não se perde: uma regra só para a resposta, no 94 e no 96 | sql/362; sql/363; trava 93, 113; workflow 94, 96 |
| DEC-628 | Um conector só no Claude, com login: as leituras e os comandos no workflow 18 | trava 173; workflow 10, 16, 18, 19, 26, 50, 54, 55, 60, 70, 71, 72 |
| DEC-627 | O n8n e a Evolution dela atendem nos endereços novos, e nada dos antigos fica | workflow 25 |
| DEC-626 | O Jean recebe o mínimo de avisos: um canal só, e só quando alguém fica parado sem ele | sql/361; trava 63, 76, 83, 91, 142, 155, 167; workflow 01, 30, 34, 93, 95 |
| DEC-625 | A cópia que volta não traz quem saiu nem quem foi esquecido, e nada sai sozinho dela | sql/360; trava 1, 13, 43 |
| DEC-624 | O banco ganha uma cópia própria a cada 2 dias, provada, e o Jean é avisado se ela atrasar | sql/359; trava 83, 167; workflow 30 |
| DEC-623 | As instruções do Projeto cabem em 16.000 letras, e os limites que protegem alguém ficam todos nelas (mudou em parte: DEC-644) | — |
| DEC-622 | Todo e-mail que sai daqui leva a chave que impede o repetido | trava 167 |
| DEC-621 | O cache de 1 hora do texto fixo fica pronto e desligado, até medir se compensa (mudou em parte: DEC-677) | sql/358; trava 62, 65; workflow 06 |
| DEC-620 | A resposta fora do formato não segue adiante, e na recusa o próprio Claude tenta com outro modelo dele | sql/358; trava 62, 65; workflow 05, 06 |
| DEC-618 | A promessa com dia vence nele, e o retorno nunca sai antes do dia que a pessoa deu | sql/357; trava 52, 107, 160 |
| DEC-617 | A empresa de agentes sai, e fica a prospecção que o Jean manda | — |
| DEC-616 | O resumo do dia, o da semana, os números da sexta e a pergunta diária do CRM saem | sql/352; sql/353; trava 54, 89, 110, 130, 155, 167; workflow 30, 31, 93 |
| DEC-615 | O que ninguém usava sai de vez: as melhorias por Issue, o e-mail da AVX e o pedido de orçamento | sql/352; sql/353; trava 86, 88, 161; workflow 33, 85 |
| DEC-614 | Os padrões saem do repositório: "Padrões da operação" e "Lista de tarefas" | — |
| DEC-613 | O painel de TV sai, e o resumo pelo WhatsApp do Jean fica | sql/351; trava 70, 87, 94, 125; workflow 17 |
| DEC-612 | A resposta automática no meio do retorno não é resposta de gente: o resto sai, e o próximo retorno fica | sql/350; trava 52, 53, 129 |
| DEC-611 | No manual da RXSync, quem usa outro sistema ouve primeiro que a agenda pode ser trazida, e o link é a segunda opção | — |
| DEC-610 | Quem apaga a conta no teste continua sendo lead: o Jean é avisado na hora, e a Maria faz uma pergunta só | sql/349; trava 85, 163, 171; workflow 17, 30, 93 |
| DEC-609 | O número da assistente segura os retornos venha a soltura de onde vier, a oportunidade de quem apagou a conta fecha em 30 dias, e a conta velha não (…) | sql/348; trava 52, 157, 163 |
| DEC-608 | O texto aprovado que espera a vez vai ao CRM da RXSync com o dia dele, e a conta apagada no teste para tudo (mudou em parte: DEC-610) | sql/347; trava 163, 171 |
| DEC-607 | O cartão em que só um robô respondeu fecha sozinho, e o "não" fecha o lead da RXSync na hora | sql/346; trava 52, 150 |
| DEC-606 | O número fora do ar é lembrado todo dia, o lead não vence calado, e a mensagem atrasada entra com a hora verdadeira | sql/345; trava 1, 12, 52, 91, 104, 150, 167; workflow 20, 30 |
| DEC-605 | Na demonstração do aplicativo da AVX, a assistente da casa é o Mordomo ou a Ava, nunca a Maria | sql/344; trava 136, 137; workflow 98 |
| DEC-604 | O 2º e o 3º retorno foram ensaiados com a IA de verdade e trazem mesmo outro assunto | trava 52 |
| DEC-603 | Na venda da RXSync, quem já conversou e parou recebe até 3 retornos, em cerca de duas semanas (mudou em parte: DEC-668) | sql/343; trava 52; workflow 21 |
| DEC-602 | A Maria usa de verdade o CRM da RXSync: o que ela faz aparece lá em menos de 1 minuto, e o que o Jean muda vale antes de ela agir | sql/342; trava 171; workflow 63 |
| DEC-601 | O que o Jean ou uma proteção segurou de propósito não conta como resposta que a conferência reprovou (mudou em parte: DEC-615) | sql/341; trava 86 |
| DEC-600 | No chat da AVX, negar ou perguntar sobre apagar os dados não segura a conversa, mas avisa o Jean; e a reserva da OpenAI ganha folga | sql/340; trava 59, 147; workflow 05, 06, 30 |
| DEC-599 | Saem do banco as colunas `reler` e `reler_desde` das mensagens | sql/339 |
| DEC-598 | Na AVX ela fala leve, e quem diz o tom é só o manual; sai o "único App AVX" | sql/338; trava 64, 76 |
| DEC-597 | Ligar o CRM da RXSync já leva quem existia: a carga começa sozinha e termina com um aviso (mudou em parte: DEC-602) | sql/337; trava 171 |
| DEC-596 | A agenda de papel em foto: o Jean é avisado, a imagem não vai à IA, e ela só diz que lançou depois dele | sql/336; trava 172 |
| DEC-595 | O fato que a RXSync publica vai à IA uma vez só: do conhecimento, e do manual só quando ele não chega (mudou em parte: DEC-611, DEC-634) | — |
| DEC-590 | Quem pede para ser chamado em 24, 25 e 31/12 ou 1º/01 ouve o dia certo, e os dois ensaios voltam a passar inteiros | sql/335; trava 80, 154; workflow 21 |
| DEC-589 | O retorno e o check-in esperam a clínica voltar do recesso | sql/333; trava 52, 162, 169 |
| DEC-588 | Os documentos de fluxo dizem o que está construído, as Issues 308 e 309 fecham, e "pediu silêncio?" vira uma pergunta só | sql/331; trava 1, 28 |
| DEC-587 | Saem os restos da espera do lead quente, que acabou na DEC-346 | sql/330; trava 105; workflow 21 |
| DEC-586 | Saem 12 funções que só os testes chamavam e 9 versões antigas de funções, e os touch points que saíram somem da lista | sql/329; trava 87 |
| DEC-585 | A CI acusa a correção perdida ao recriar uma função do banco, e as duas travas sem teste ganham o caso delas | trava 52, 163 |
| DEC-584 | Ela não pergunta "encerro?" da missão da empresa, e duas consultas da fila ficam leves (mudou em parte: DEC-617) | sql/328; trava 27 |
| DEC-583 | A mensagem que o 21 deixou no meio volta à IA uma vez, e a de mais de 24 horas vai ao Jean | sql/327; trava 159; workflow 05, 20, 21 |
| DEC-582 | O lembrete, o freio, a pergunta do CRM, a reunião vencida e o resumo não se perdem no meio do caminho (mudou em parte: DEC-616, DEC-617) | sql/326; trava 167; workflow 09, 31, 52, 62, 75 |
| DEC-581 | O que o CRM da RXSync responde e manda, e a carga de quem já existe (mudou em parte: DEC-602) | sql/325; trava 171; workflow 64 |
| DEC-580 | O CRM dos contatos da RXSync é o da RXSync: a Maria conta tudo pela API e segue o que o Jean marca lá (mudou em parte: DEC-602) | sql/324; trava 171; workflow 63 |
| DEC-579 | Os textos aprovados da RXSync saem do que ela publicou, e a cópia daqui sai | sql/323; sql/334; trava 151, 163, 164, 165, 167; workflow 30 |
| DEC-578 | Ela lê da RXSync quem é cliente e a etapa em código, e nunca mais o nome da tela | sql/322; trava 132, 162 |
| DEC-577 | O negócio pode publicar os textos aprovados e os fatos dele junto do conhecimento; ela guarda e ainda não usa (mudou em parte: DEC-579) | sql/321 |
| DEC-576 | O texto fixo que vai à IA sai sem repetição e sem linha de controle, e nenhuma regra se perde (mudou em parte: DEC-595) | — |
| DEC-575 | Um pedido de reunião é um aviso só, os avisos ao Jean ficam curtos e sem termo técnico, e o estado das funções mora numa fonte só | sql/320; trava 32, 111; workflow 21, 30 |
| DEC-574 | A situação antes da iniciativa vale para a clínica inteira, e não só para o número | sql/319; trava 162 |
| DEC-573 | O preço de tabela é só o que a RXSync publicou pela API | sql/318; trava 42 |
| DEC-572 | A API dela tem um contrato, e a CI barra o que é dos negócios escrito aqui | — |
| DEC-571 | O 85 não cria de novo a Issue que já existe, e o dia sem nada a mandar conta como sucesso (mudou em parte: DEC-615) | sql/317; trava 86, 125; workflow 85 |
| DEC-570 | Uma função só diz se dois contatos são da mesma clínica (mudou em parte: DEC-661) | sql/316; trava 162 |
| DEC-569 | O Jean escolhe a data do próximo retorno | sql/315; trava 52, 53; workflow 60, 17 |
| DEC-568 | O recado do Jean pode ter dia e hora marcados, com um "pode" só ao texto e ao horário (mudou em parte: DEC-685) | sql/314; trava 170; workflow 10, 17, 22, 30 |
| DEC-567 | O preço que o Jean combinou fora do WhatsApp fica gravado sem mandar mensagem | sql/313; trava 42, 53; workflow 60, 21 |
| DEC-566 | Todo "libera" do Jean que só teve uma automática da empresa depois vira aviso, e o convite que a pessoa pediu não muda de data | sql/312; trava 30, 159 |
| DEC-565 | O 01 é publicado depois do SQL dele, e a falha do próprio 01 fecha como as outras | trava 125 |
| DEC-564 | "Uma falha se resolveu" nunca chega antes da "falha nova" que ainda tenta | sql/311; trava 125, 167; workflow 01, 30 |
| DEC-563 | O texto com data que envelhece na fila, sem pausa, sai com a data do dia ou fica retido | sql/310; trava 30 |
| DEC-562 | Uma prova por dia do caminho até o estado da clínica na RXSync, para a chave errada aparecer antes do primeiro caso | sql/309; trava 125, 132; workflow 97 |
| DEC-561 | Quem deixa só o e-mail no site da AVX vira contato, e o Jean recebe o endereço (mudou em parte: DEC-688) | sql/308; trava 91, 136, 147; workflow 30, 98 |
| DEC-560 | O texto que ficou velho numa pausa espera o "pode" do Jean e sai com a data de hoje, sem rajada | sql/307; trava 30, 159; workflow 30 |
| DEC-559 | Os outros alarmes também só contam como avisados depois de o envio ser confirmado, com o urgente na frente | sql/306; trava 167; workflow 01, 22, 30 |
| DEC-558 | No WhatsApp, o pedido de não usar ou apagar os dados vai ao Jean como LGPD, em qualquer conversa (mudou em parte: DEC-600) | sql/305; trava 59, 69, 147; workflow 20, 30 |
| DEC-557 | A pergunta de mais de 24 horas vai ao Jean, num aviso só por retomada, e não à IA (mudou em parte: DEC-606) | sql/304; trava 104, 159; workflow 30 |
| DEC-556 | A Action que não se conecta ao n8n passa a outra máquina, e a falha só de conexão não chama o Jean à toa | sql/303; trava 26, 167; workflow 30, 34 |
| DEC-555 | O pós-venda da RXSync está construído e desligado: a cobrança uma vez, no dia útil depois do e-mail, e a retenção numa pergunta só (mudou em parte: DEC-610, DEC-633) | sql/302; sql/256; trava 84, 85; workflow 21, 30 |
| DEC-554 | No chat do site da AVX, o pedido de não usar ou apagar os dados segura a conversa e avisa o Jean (mudou em parte: DEC-600) | sql/301; trava 59, 147; workflow 30, 98 |
| DEC-553 | A versão aprovada dos testes de legítimo interesse da AVX fica gravada na lista dos nichos, com a data (mudou em parte: DEC-617) | sql/300 |
| DEC-551 | A resposta que o Jean liberou e a pergunta de quem esperava não se perdem na conversa segurada nem na missão pausada (mudou em parte: DEC-557) | sql/298; trava 104, 159; workflow 21 |
| DEC-550 | O aviso da falha só conta como dado depois de o envio ser confirmado, e o não confirmado tenta de novo | sql/297; trava 125, 167; workflow 01, 30 |
| DEC-549 | Na demonstração do site da AVX, a ordem para a casa sai da leitura, e o que serve às duas coisas avisa o Jean | sql/296; trava 147; workflow 30 |
| DEC-548 | O "não me chamem" escrito na demonstração do site da AVX vale como no chat | sql/295; trava 147 |
| DEC-547 | A conversa do site da AVX sem contato sai em até 25 horas, e o hash do endereço também | trava 136, 147 |
| DEC-546 | O check-in na fila espera a volta da clínica, e o do 3º dia caduca no 10º | sql/294; trava 169 |
| DEC-545 | O check-in que cai no fim de semana, no feriado ou no recesso sai no primeiro horário útil, uma vez só | sql/293; trava 169; workflow 21 |
| DEC-544 | O recado do Jean responde ao que ele tinha visto, e a IA não responde por cima (mudou em parte: DEC-551, DEC-557) | sql/291; trava 159; workflow 10 |
| DEC-543 | O lembrete de indicação está construído, na resposta da clínica ao check-in do 30º dia, e desligado | sql/292; trava 168; workflow 21 |
| DEC-542 | O "Devolver o resultado" devolve só o dado do item, sem o "metadata" que o n8n recusa | trava 158 |
| DEC-541 | O site da AVX só mostra o botão da conversa quando a Maria diz que ela está no ar | sql/290; trava 87, 136, 137 |
| DEC-540 | A falha que pode ter deixado alguém para trás é uma por nó, e o texto aprovado é conferido na hora de sair (mudou em parte: DEC-550) | sql/289; trava 125, 158, 163, 165, 167; workflow 01, 30, 98 |
| DEC-539 | Quem conversou com ela e criou a conta também recebe os textos da conta sem o WhatsApp (mudou em parte: DEC-540) | sql/288; trava 97; trava 97, 163, 165 |
| DEC-538 | A falha aberta que não se repete fecha sozinha, sem esconder a que continua | sql/287; trava 125; workflow 01, 21, 30, 98 |
| DEC-536 | O alarme do sistema chega ao Jean por e-mail e pelo WhatsApp, uma vez, e outra quando volta (mudou em parte: DEC-540, DEC-550, DEC-556, DEC-606) | sql/285; trava 167; workflow 01, 30, 34 |
| DEC-535 | O Jean de prontidão quando alguém em teste ou configurando a RXSync pede ajuda ou trava | sql/284; trava 166; workflow 21, 30 |
| DEC-534 | Na sexta, o Jean vê até onde foram os leads do site da RXSync, em números (mudou em parte: DEC-616) | sql/283; workflow 30 |
| DEC-533 | Três retornos, em 1, 3 e 7 dias, só ao lead quente da RXSync, e o 7º dia é o último (mudou em parte: DEC-539, DEC-540, DEC-579) | sql/282; trava 165; trava 75 |
| DEC-532 | Quem acabou de conectar o WhatsApp testa a assistente, e o Jean sabe na hora se ela não respondeu (mudou em parte: DEC-579) | sql/281; trava 164; workflow 21, 30, 93, 97 |
| DEC-531 | Os textos que o Jean aprovou para os leads quentes da RXSync saem sem a IA, e quem configura no teste é a clínica (mudou em parte: DEC-539, DEC-540, DEC-579) | sql/280; trava 163; workflow 93, 97 |
| DEC-530 | Antes de toda retomada, retorno e check-in da RXSync, ela confere a situação da clínica agora (mudou em parte: DEC-578, DEC-603) | sql/279; trava 162; workflow 21, 97 |
| DEC-529 | O e-mail que chega nas caixas da AVX vira aviso ao Jean (mudou em parte: DEC-615) | sql/278; trava 161; workflow 33 |
| DEC-528 | A nota do chat diz que foi a pessoa que escreveu, e o "pode dizer" não afirma mais que o Google Agenda conecta (mudou em parte: DEC-633) | sql/277; trava 97 |
| DEC-527 | O que ela promete a uma pessoa vira pendência, e o pedido por e-mail vai ao Jean com o endereço e o texto pronto (mudou em parte: DEC-618) | sql/276; trava 160; workflow 61, 30 |
| DEC-526 | A pergunta que o Jean já respondeu e a que só tem resposta automática não esperam mais por ele | sql/275; trava 159; workflow 17, 73 |
| DEC-525 | A falha depois do envio nunca manda de novo, e o aviso da falha diz só o que ela deixou para trás (mudou em parte: DEC-540, DEC-542) | sql/274; trava 158; workflow 22, 25, 30 |
| DEC-524 | Quem disse não, disse que está satisfeito ou que é número errado não tem retorno marcado, em nenhum caminho (mudou em parte: DEC-607) | sql/273; trava 150, 157; workflow 21 |
| DEC-523 | O lead com necessidade concreta não é encerrado, o preço que o Jean aprovou fica gravado e quem volta com interesse volta a lead | sql/272; trava 42, 156 |
| DEC-522 | O que chega ao WhatsApp do Jean na hora e o que espera o resumo do dia (mudou em parte: DEC-616) | sql/271; trava 155; workflow 30, 31, 93 |
| DEC-521 | Em 24, 25 e 31/12 e 1º/01, nada sai por iniciativa dela, e quem escreve é atendido | sql/270; trava 154; workflow 30 |
| DEC-520 | A Maria manda e-mail pelo Projeto, pelo conector do Resend, com o "pode" do Jean a cada um | trava 9, 25 |
| DEC-519 | A falha de receber ou de responder uma mensagem avisa o Jean pelo WhatsApp na hora (mudou em parte: DEC-536, DEC-540) | sql/268; trava 83; workflow 30 |
| DEC-517 | Ela não se apresenta como assistente virtual sem ninguém perguntar, e a pergunta simples tem resposta na hora (mudou em parte: DEC-573) | sql/266; trava 67; trava 152 |
| DEC-516 | A prospecção fria da RXSync por oferta direta: as aberturas novas de dentistas e psicólogas, valendo já, e a resposta que explica e oferece o teste (mudou em parte: DEC-528, DEC-579, DEC-611, DEC-617, DEC-636) | sql/265; trava 151; workflow 21 |
| DEC-515 | A abertura inteira com a resposta automática no meio, o número errado e o "não" que encerram, a saudação na hora do envio e o recesso com data (mudou em parte: DEC-523, DEC-607, DEC-612) | sql/264; trava 129, 149, 150; workflow 21 |
| DEC-514 | A falha que pode perder um lead avisa o Jean pelo WhatsApp na hora (mudou em parte: DEC-536) | sql/263; trava 83; workflow 90; workflow 30 |
| DEC-513 | O evento que chega atrasado não abre outra conversa com quem já foi procurado (mudou em parte: DEC-528, DEC-530) | sql/262; trava 97 |
| DEC-512 | A mensagem descartada não volta como feito, todo descarte diz o motivo, e o retorno preso avisa o Jean uma vez | sql/261; trava 148 |
| DEC-511 | O valor do n8n vira texto antes do NULLIF: o número vem sem aspas na consulta | — |
| DEC-510 | Qualquer mensagem do Jean derruba o texto que ia a público, e nenhuma ordem se perde | sql/259; trava 79; workflow 17 |
| DEC-509 | Os modelos da OpenAI já são os atuais: o idioma do áudio em `languages` e o preço do cache certo | sql/258; trava 62; workflow 06, 20 |
| DEC-508 | A geração 5.6 da Anthropic: o Sonnet 5.6 e o Opus 5.6 no lugar da 5.5; a Haiku 5.5 fica | sql/257; trava 63 |
| DEC-507 | O PR automático das respostas "pra todos", com o "pode" do Jean ao texto exato, e o "tira a resposta oficial N", construídos e desligados (mudou em parte: DEC-510) | sql/256; trava 74, 79, 87; workflow 99, 17, 73 |
| DEC-506 | Construída: a conversa do site ligada ao contato na marca AVX, fora das mensagens do WhatsApp (mudou em parte: DEC-548, DEC-600, DEC-661) | sql/255; sql/269; trava 147; workflow 98, 21 |
| DEC-505 | Carnaval e Corpus Christi contam como feriado na empresa de agentes (mudou em parte: DEC-617) | sql/254; trava 126 |
| DEC-504 | Fluxo aprovado: a conversa do site com o contato fica ligada à pessoa na marca AVX, fora das mensagens do WhatsApp | trava 147 |
| DEC-503 | O lembrete de indicação usa os fatos do conhecimento da RXSync, em palavras dela; o `pediu_link` é o link oficial mandado | — |
| DEC-502 | O chat do site no manual e no resumo do dia, a correção com o nome dela e o aviso quando ela vence (mudou em parte: DEC-616) | sql/253; trava 103, 145; workflow 30 |
| DEC-501 | O feriado nacional fora da cota e do lote, a escolha da Analista pelo roteiro e o número que o Jean passou na prospecção (mudou em parte: DEC-505, DEC-617) | sql/252; trava 18, 126; workflow 21, 70, 74, 76, 86 |
| DEC-500 | A resposta automática nas pontas do #303 e do #264, sem corte antes da IA | sql/251; trava 129, 80 |
| DEC-499 | O resumo do painel pelo WhatsApp do Jean, construído e desligado (mudou em parte: DEC-613) | sql/250; trava 70; trava 87 |
| DEC-498 | O valor vazio nas consultas do n8n e a mesma pessoa escolhida pelo número (mudou em parte: DEC-511) | sql/249; trava 133 |
| DEC-497 | O "esquecer" leva todos os textos da escalada, o guardado tem prazo e as marcas não se misturam na Supervisora, na Revisora e na Pesquisadora (mudou em parte: DEC-617) | sql/248; trava 141 |
| DEC-496 | Três defeitos da prospecção e do "como chegou": o Jean fora do "pode dizer", a recusa a frio entre as marcas e a pergunta única | sql/247; trava 101; trava 135 |
| DEC-495 | Fluxo aprovado: o resumo do painel pelo WhatsApp do Jean (mudou em parte: DEC-613) | trava 70 |
| DEC-494 | Tudo o que falta mora só na saas-standards#88; aqui fica o detalhe (mudou em parte: DEC-614) | — |
| DEC-493 | Os PDFs da AVX são os da própria AVX: o CamLift sai, ficam 3 | — |
| DEC-492 | As métricas de resposta descontam a mensagem automática da empresa (mudou em parte: DEC-617) | sql/245; trava 129 |
| DEC-491 | A frase do roteiro quando a Revisora segura duas vezes na prospecção, construída (a Q-191) (mudou em parte: DEC-636) | sql/244; trava 143; workflow 30 |
| DEC-490 | A regra da Revisora sobre negar ser IA diz o que é negar: a apresentação pela marca não é | sql/244; trava 67; trava 146 |
| DEC-489 | A "Ler estado" do Projeto devolve o resumo; o estado inteiro só com o "completo" (mudou em parte: DEC-617) | sql/243; trava 9; workflow 18 |
| DEC-488 | O lote da indicação aparece como "indicacao" na "Ler estado" | sql/243 |
| DEC-487 | A "Ler estado" mostra o resumo de cada escalada que espera o Jean | sql/243; trava 23; workflow 18 |
| DEC-485 | Nenhum lote fica esperando para sempre: a missão encerrada fecha os lotes, e a correção vence em 2 dias úteis (mudou em parte: DEC-502) | sql/241; trava 103, 145; workflow 09 |
| DEC-484 | Para fora, só "Maria": as aberturas perdem o "Luísa" | sql/240; trava 144 |
| DEC-482 | A resposta com um campo por preencher não sai, em toda conversa | sql/237; trava 80; workflow 21 |
| DEC-481 | A resposta automática da empresa é vista logo depois da IA e não conta como resposta | sql/237; trava 129; workflow 21 |
| DEC-480 | O aviso da correção diz quando do outro lado pode ser um robô | sql/236; trava 103, 129; workflow 21 |
| DEC-479 | O material que acompanhava a resposta retida pelo compromisso sai junto quando o Jean a solta | sql/235; trava 57 |
| DEC-478 | A frase do roteiro quando a Revisora segura duas vezes na prospecção (só o fluxo) (mudou em parte: DEC-490, DEC-491) | trava 143 |
| DEC-477 | A "Gravar a resposta" do 21 roda os passos na ordem em que estão escritos | trava 135 |
| DEC-476 | Como a pessoa chegou: a pergunta só conta com a resposta que a leva na fila, e a visão com o mesmo "ligado" do CRM | sql/234; trava 135 |
| DEC-475 | Como a pessoa chegou, construído: a pergunta que não saiu, a visão da consulta livre e os touch points prontos para ligar (mudou em parte: DEC-476) | sql/233; trava 87, 122, 135 |
| DEC-474 | O Jean grava o e-mail de um contato pelo WhatsApp | sql/232; trava 29 |
| DEC-473 | A resposta que o Jean libera numa escalada sai como ele escreveu | sql/231; trava 127 |
| DEC-470 | A resposta retida duas vezes, construída: o Jean dá a informação e a Maria responde do jeito dela (mudou em parte: DEC-517) | sql/227; trava 142 |
| DEC-469 | A resposta que a Revisora reteve duas vezes vai ao Jean com as duas tentativas, e ele pode soltá-la (mudou em parte: DEC-470) | trava 64 |
| DEC-468 | O mordomo do site da AVX ganha o papel dele: o Haiku e uma fala curta (mudou em parte: DEC-600) | sql/226; trava 63 |
| DEC-467 | As prospecções antigas ganham a marca do negócio e o papel 4, com o ok do Jean | sql/225 |
| DEC-466 | O 21 voltou a responder: o "''::jsonb" vazio no "Gravar a resposta" e as mensagens que ficaram para trás | — |
| DEC-465 | A indicação de quem decide, pela ordem do Jean | sql/221; trava 55 |
| DEC-464 | A prospecção da AVX no manual: o público, o tom e os roteiros dos três nichos | trava 87; trava 126 |
| DEC-463 | Os papéis da empresa com a AVX: a Diretora, a Pesquisadora, a Supervisora, a Revisora e a Analista (mudou em parte: DEC-617) | sql/224; trava 67; trava 141; trava 87 |
| DEC-462 | A missão de prospecção da AVX: só com o `avx.prospeccao` e só nos nichos da AVX (mudou em parte: DEC-617) | sql/223; trava 140 |
| DEC-460 | Fluxo aprovado: a empresa de agentes prospecta também para a AVX (mudou em parte: DEC-617) | sql/222; sql/224; trava 87; trava 138, 141 |
| DEC-459 | O chat do site da AVX e o mordomo: o workflow 98, desligado | sql/219; trava 136, 137 |
| DEC-458 | O chat do site da AVX e o mordomo: o banco, desligado | sql/218; trava 136, 137; workflow 98 |
| DEC-457 | A resposta que o Jean libera sai inteira: o e-mail e o telefone do próprio contato e nenhuma palavra cortada (mudou em parte: DEC-473) | sql/217; trava 127 |
| DEC-456 | Fluxo aprovado: a Maria no site da AVX (mudou em parte: DEC-605) | trava 87; workflow 98 |
| DEC-455 | Como a pessoa chegou: o resumo, o CRM, a fonte sem perguntar e o tom no manual, ainda desligado (mudou em parte: DEC-475, DEC-616) | sql/216; trava 135; workflow 30, 18 |
| DEC-454 | Como a pessoa chegou: a base no banco e no 21, desligada (mudou em parte: DEC-475) | sql/215; trava 135; trava 87; workflow 21 |
| DEC-453 | Como a pessoa chegou até a gente, pela boca dela: o fluxo aprovado, sem texto fixo (mudou em parte: DEC-598) | trava 87 |
| DEC-452 | A mesma pessoa com outro número: as frases do Jean pelo 17, a ficha do site pelo 93 e o touch point construído | sql/212; sql/213; sql/214; trava 133; workflow 17, 93 |
| DEC-451 | A mesma pessoa: só o número sem conversa anterior, o aviso sem sugestão uma vez por dia e sem o nome que é rótulo | sql/211; trava 133; workflow 21, 30 |
| DEC-450 | A mesma pessoa com outro número: a sugestão pelo 21, o aviso pelo 30 e o relógio pelo 02 | trava 133; trava 87 |
| DEC-449 | O nome que é rótulo nunca vira nome, e a marca sai uma vez no aviso | sql/210; trava 134; workflow 30 |
| DEC-448 | A mesma pessoa com outro número: a base no banco, desligada | sql/209; trava 133 |
| DEC-446 | O fluxo da mesma pessoa com outro número aprovado, com as respostas à Q-164 a Q-169 (mudou em parte: DEC-661) | — |
| DEC-445 | As pendências de 16/12/2026: o nicho recusado pelo nome, o comando da retomada só quando existe e cada credencial da RXSync no caminho dela (mudou em parte: DEC-617) | sql/207; trava 132; workflow 30 |
| DEC-444 | A publicação resistente: 30 s de conexão e novas tentativas por até 8 minutos, relendo antes de repetir (mudou em parte: DEC-556) | — |
| DEC-443 | O aviso do lead em palavras: o artigo da empresa, a origem, a escolha que não é "Escreveu" e o comando de parar | workflow 30 |
| DEC-441 | As respostas à Q-161, à Q-162 e à Q-163: as etapas do teste acabando, o WhatsApp que caiu e a contagem no resumo (mudou em parte: DEC-530, DEC-578, DEC-616) | sql/205; trava 132; workflow 30 |
| DEC-440 | A credencial de leitura no workflow 97, o 97 ligado e o `rxsync.estado` construído (desligado) | sql/204; trava 132; workflow 97 |
| DEC-439 | A Maria pergunta à RXSync o estado da clínica antes do teste acabando e da cobrança (desligado) (mudou em parte: DEC-530) | sql/203; trava 132; workflow 97 |
| DEC-438 | As padronizações do lado da Maria: a credencial no serviço dela e a comparação por conteúdo | — |
| DEC-437 | Na prospecção, a missão encerrada só responde, para tudo: também o retorno da proposta | sql/202; trava 52, 111; workflow 30, 61 |
| DEC-435 | Os avisos que diziam só "um contato" contam quem é | sql/201; trava 111; workflow 20, 21, 30, 61 |
| DEC-434 | Na prospecção, a missão encerrada só responde: nenhum retorno depois do fim (a Q-160) | sql/201; trava 52 |
| DEC-433 | O cadastro parado no meio: meia hora depois e, sem resposta, mais uma 24 horas depois (a Q-159) | sql/201; trava 109; workflow 30 |
| DEC-432 | A missão encerrada que fecha a escalada tira a pausa do contato (a Q-158) | sql/200; trava 130; workflow 17, 30 |
| DEC-431 | As pendências do #253 e o gasto da IA no painel de TV (mudou em parte: DEC-613, DEC-617) | sql/199; trava 131; workflow 17, 73 |
| DEC-430 | O "libera a escalada N" numa escalada fechada diz que ela foi fechada | sql/198; workflow 17 |
| DEC-428 | O "›" dos caminhos sai como "›" em todo envio dela | sql/197; workflow 17, 30 |
| DEC-427 | Encerrar a missão fecha as escaladas dela | sql/197; trava 130 |
| DEC-426 | A escalada sem resposta do Jean volta a ele num lembrete por dia (mudou em parte: DEC-522) | sql/197; trava 130; workflow 93, 30 |
| DEC-425 | Nos avisos ao Jean, a data e o título abreviado com ponto | sql/196; workflow 30, 22 |
| DEC-424 | A resposta automática de ausência e de saudação não recebe resposta como pessoa (mudou em parte: DEC-481, DEC-515) | sql/196; trava 129; workflow 21 |
| DEC-422 | O alarme do teto de verba não se perde | sql/196; trava 128; workflow 06 |
| DEC-421 | A resposta do Jean à pergunta e à resposta retida sai com as palavras dele | sql/195; trava 127 |
| DEC-420 | O aviso de que o contato respondeu diz a verdade quando ela não vai responder | sql/195; trava 127; workflow 30 |
| DEC-419 | Quem escreve recebe resposta, ou o Jean sabe na hora por quê (mudou em parte: DEC-518, DEC-617) | sql/195; trava 127; workflow 93, 30 |
| DEC-417 | O aviso da "Proteger" sem perda, sem enxurrada e com o limite contado | sql/193; trava 76, 116 |
| DEC-416 | A "Proteger" do Projeto avisa o Jean pelo WhatsApp a cada uso, também na recusa | sql/192; trava 76, 116 |
| DEC-415 | O passo 3 das ordens diretas: a resposta à pergunta vale 15 minutos, e o Projeto ganha a "Proteger" | sql/191; trava 115, 119, 121 |
| DEC-414 | Um jeito só de dar uma falha como resolvida, na Maria e na RXSync | — |
| DEC-412 | O sucesso conta só para a falha cujo nó rodou na execução, e não pelo número do workflow | sql/186; trava 125 |
| DEC-411 | No Projeto, a aprovação a cada uso continua; o "sempre permitir" só no que apenas protege | trava 104; trava 118 |
| DEC-410 | Na consulta livre ambígua, ela pergunta só quando falta a marca ou o período | — |
| DEC-409 | Os limites da consulta livre | trava 120, 121 |
| DEC-408 | A consulta livre mostra o nome da pessoa | trava 124; trava 122 |
| DEC-407 | O desfazer volta a última ordem direta, com o grupo do item contrário | trava 116 |
| DEC-406 | O que pede o "pode" quando a Maria só conversa (mudou em parte: DEC-617) | trava 116 |
| DEC-405 | A falha só se resolve quando o mesmo workflow roda bem de novo, nunca pelo silêncio (mudou em parte: DEC-412, DEC-565) | — |
| DEC-404 | A Maria só conversa e a consulta livre aos dados dela: o fluxo | — |
| DEC-403 | O Toada sai da Maria | — |
| DEC-402 | A falha do próprio 30 vai direto por e-mail, e a publicação avisa o id que o n8n deu | — |
| DEC-401 | Os PDFs da AVX vão pela biblioteca de material, e o manual diz qual cabe a quem (mudou em parte: DEC-493) | — |
| DEC-400 | No chat do suporte, o que ela não sabe vai ao Jean antes de qualquer resposta | sql/183; trava 114; workflow 21; workflow 30; workflow 73 |
| DEC-399 | O chat do "Fale com o suporte" do RXSync é suporte, com o manual de clientes (mudou em parte: DEC-400) | sql/188; sql/182 |
| DEC-398 | Sai o valor `ok_do_jean` das ordens; a revisão do agente fica com o orquestrador | sql/181; trava 29 |
| DEC-397 | O único papel da Maria nas indicações é o lembrete no check-in do 30º dia | — |
| DEC-396 | O que a Maria fez com cada lead volta à Central da RXSync (mudou em parte: DEC-580, DEC-629) | sql/180; workflow 48; workflow 96 |
| DEC-395 | Sai a tabela dos PRs que esperavam o ok do Jean (mudou em parte: DEC-398) | sql/179 |
| DEC-394 | Sai o que restava da rodada diária e do ok de PR (mudou em parte: DEC-398) | sql/178; trava 29, 88 |
| DEC-393 | O CRM guarda o negócio que ligou a empresa à pessoa | sql/177; trava 111 |
| DEC-392 | A ficha da AVX escuta primeiro; a reunião quando fizer sentido | workflow 21 |
| DEC-391 | A frio, uma vez só: quem já recebeu nunca recebe outra | sql/176; trava 51 |
| DEC-390 | A missão 6 foi teste e fica encerrada | sql/175 |
| DEC-387 | O "esquecer" não encerra a missão permanente | sql/172 |
| DEC-386 | O "não é comigo" sem o número também fica sem retorno | sql/171; workflow 21 |
| DEC-385 | O "parar retornos" do Jean vira uma marca na relação | sql/170 |
| DEC-384 | A reunião pelos 2 horários livres da agenda do Jean, nas entradas da AVX e da RXSync | trava 112 |
| DEC-383 | O SQL e os manuais também tentam de novo no ConnectTimeout; Consuelo e Tuca no neutro (mudou em parte: DEC-444) | — |
| DEC-382 | Os pedidos de melhoria da Maria: só comentário; a rodada diária de PR saiu (mudou em parte: DEC-394, DEC-615) | — |
| DEC-381 | Saem as duas colunas do aviso de IA na tabela de mensagens (apaga dado) | sql/164 |
| DEC-380 | A publicação no n8n tenta de novo sozinha quando a conexão nem abre (mudou em parte: DEC-444) | — |
| DEC-379 | Nos avisos ao Jean, o artigo pelo primeiro nome | trava 98 |
| DEC-378 | No aviso, a empresa do CRM só com a relação no negócio do contato | sql/163; trava 111 |
| DEC-377 | O lote do dia diz o máximo de retornos de hoje | sql/162 |
| DEC-376 | O aviso da resposta sem dobra na secretária, e o índice por data | sql/161 |
| DEC-375 | Os avisos ao Jean como uma pessoa contando (mudou em parte: DEC-425) | sql/160; trava 111; workflow 30 |
| DEC-374 | O "não incomodar" deixa de fora quem só respondeu robô | sql/156 |
| DEC-373 | Ela para de responder ao robô na segunda mensagem automática seguida | sql/156; workflow 21 |
| DEC-372 | A marca de robô sai quando uma pessoa responde | sql/156; workflow 21 |
| DEC-371 | O "soltar" de uma retida não responde "ok" para quem já saiu | sql/155; workflow 17 |
| DEC-370 | Só um robô respondeu: nada mais a frio para aquele contato (mudou em parte: DEC-607, DEC-612) | sql/155; workflow 21 |
| DEC-369 | Na junção das duas fichas do CRM, o que só a relação que sai tem não se perde | sql/136 |
| DEC-368 | O aviso de IA que saiu: a passagem no registro e o "saiu" no painel | sql/136 |
| DEC-367 | O desconto que o Jean prende a uma coisa segura para o "pode", e o valor que ele negou não vale como preço | sql/136; trava 42 |
| DEC-365 | A missão permanente nunca deixa um lead do site sem resposta | sql/152 |
| DEC-364 | Não incomodar, só no que a Maria faz por iniciativa própria (mudou em parte: DEC-434, DEC-533, DEC-603) | — |
| DEC-363 | As duas fichas do CRM da mesma pessoa se juntam | — |
| DEC-358 | A conversa da Maria fica só no Opus, sem comparar com o Sonnet | — |
| DEC-357 | O áudio longo seguido de texto: a resposta espera o áudio transcrito | — |
| DEC-356 | A mesma pessoa com outro número junta no contato que já existe (mudou em parte: DEC-661) | — |
| DEC-355 | A prospecção sai no máximo uma a frio por minuto | trava 30 |
| DEC-354 | O recado a um contato do banco, sem o Jean digitar o número (mudou em parte: DEC-685) | sql/141; trava 110 |
| DEC-353 | O aviso de que o contato respondeu sai pelo servidor (mudou em parte: DEC-522) | sql/141; trava 110; workflow 93, 30 |
| DEC-352 | O lead sem reunião marcada não vira pergunta ao Jean | sql/140; trava 54 |
| DEC-350 | Todo lead dos sites entra no CRM, quente, e a conversa abre na hora, com um aviso só ao Jean | sql/140; trava 109 |
| DEC-347 | O aviso de IA sai inteiro: a primeira mensagem não cita a IA (mudou em parte: DEC-516) | sql/135; workflow 30 |
| DEC-346 | O lead do site sem trava, e o Jean sem trava (mudou em parte: DEC-400, DEC-515, DEC-665) | sql/134 |
| DEC-345 | A Maria responde sozinha, pelo roteiro testado e pelo conhecimento | sql/133; trava 103 |
| DEC-344 | A Maria responde no ritmo de quem digita, sem esperar minutos | — |
| DEC-343 | O teto da IA sobe para R$ 40 por dia e R$ 600 por mês | — |
| DEC-342 | A trava dos 6 meses sai: quem já conversou com a Maria pode ser chamado de novo | — |
| DEC-340 | O fim da AVX do lado da Maria: a remessa terminou vazia, uma chave nova do conhecimento para o site e a dos eventos revogada depois do 11 | — |
| DEC-339 | Os dois testes de legítimo interesse foram aprovados pelo Jean, como estão | — |
| DEC-338 | O contato do site só com e-mail aparece no CRM, junta com a ficha que vier depois, e o resumo fica protegido (Q-147) | trava 1 |
| DEC-337 | O ramo da AVX sai do workflow 94 (Q-146) | workflow 94 |
| DEC-335 | A "Segurar a conversa" fica na leitura do Projeto (Q-143) | — |
| DEC-334 | As instruções do Projeto enxutas: o que vale sempre no projeto.md, o resto pela "Ler o manual" (mudou em parte: DEC-623) | sql/127; workflow 18; workflow 17 |
| DEC-333 | O nome do Jean depende da missão: no pessoal, pode; com os clientes e leads das empresas, a equipe | — |
| DEC-332 | A medida do cache sai do diário, depois do Merge, e os totais somam a escrita no cache (Q-144) | sql/125 |
| DEC-331 | A AVX fica só com o site: toda entrada do site chega direto à Maria, que responde uma vez e não prospecta mais (mudou em parte: DEC-336, DEC-337, DEC-338, DEC-340, DEC-461, DEC-464, DEC-617, DEC-662) | sql/124; trava 108; workflow 95 |
| DEC-330 | Cache de prompt de verdade: o fixo antes do ponto e a escrita cobrada certo | sql/123; trava 62; workflow 06, 21, 24, 71, 76, 80 |
| DEC-329 | O CLAUDE.md enxuto, o revisor pelo risco e o ensaio só dos casos afetados | — |
| DEC-328 | O índice das decisões e das travas: as sessões leem o índice e buscam o trecho | — |
| DEC-327 | Quem só pediu a resposta e pede para ser chamado depois recebe aquele retorno, e só ele | sql/122; trava 107 |
| DEC-326 | O "pode" no meio da frase confirma; a negação, a dúvida e o adiar não | trava 29; workflow 17 |
| DEC-323 | Segurar a conversa na hora, pela leitura do Projeto (mudou em parte: DEC-551) | sql/120; trava 104; workflow 18 |
| DEC-322 | Nada de desdizer sozinha: a correção espera o "pode" do Jean (mudou em parte: DEC-345, DEC-346) | sql/119; trava 103 |
| DEC-321 | O combinado pelo Jean vale como fato na conversa | sql/119; trava 102 |
| DEC-320 | No orçamento e na secretária comum, ela continua falando em nome do Jean | — |
| DEC-319 | Para fora, a equipe: o Jean não aparece para os contatos da RXSync e da AVX (mudou em parte: DEC-392) | sql/118; trava 101 |
| DEC-318 | Pelo WhatsApp do Jean, ela lembra a conversa recente e lê a resposta curta como resposta | sql/117; trava 100; workflow 17 |
| DEC-317 | Pelo WhatsApp do Jean, a citação só da conversa daquele contato, lida na hora | sql/116; trava 99; workflow 17 |
| DEC-316 | O aviso de lead diz de quem é: a marca, o nome, o final do número e a frase da pessoa (mudou em parte: DEC-375, DEC-379) | sql/115; trava 98 |
| DEC-315 | O evento atrasado e o de quem já conversa não abrem conversa (mudou em parte: DEC-539) | sql/114; trava 97 |
| DEC-314 | Com o aviso de IA, dois balões e uma apresentação só: a Maria, da RXSync (substituída em parte pela DEC-347: fica um nome só e a marca no feminino) (mudou em parte: DEC-347) | sql/113; trava 96 |
| DEC-313 | As chaves do RXSync entram na API da Maria | — |
| DEC-312 | O chat do site do RXSync é pedido do titular: ela responde, e não procura a pessoa | — |
| DEC-311 | A busca de empresas (o 07) devolve o endereço, que a sondagem confere | — |
| DEC-310 | A mensagem que o WhatsApp recusou três vezes é alarme do sistema | — |
| DEC-309 | O alarme do sistema sai por e-mail também com o registro técnico ligado (mudou em parte: DEC-536) | — |
| DEC-308 | O `jean.tudo`: parar ou soltar tudo da parte pessoal, sem mexer nos negócios | — |
| DEC-307 | A troca do número sem reserva: o número novo na instância de sempre | sql/108; trava 12, 17, 78; workflow 04, 20, 25, 30, 82 |
| DEC-303 | O "só testar": o conjunto de testes de um papel no modelo que ele já usa, sem trocar | trava 67 |
| DEC-302 | O fim da janela não entra, e os testes usam a janela de todos os dias, sem hora | — |
| DEC-301 | O resumo, o plano, a proposta, o lote, o freio por dano e a mensagem retida continuam no WhatsApp (mudou em parte: DEC-617) | — |
| DEC-300 | O alarme do sistema nunca vai ao WhatsApp do Jean: vai por e-mail (mudou em parte: DEC-309, DEC-341, DEC-536) | — |
| DEC-298 | As credenciais do painel e das saídas: o painel, a AVX e o RXSync construídos e desligados (mudou em parte: DEC-613) | — |
| DEC-297 | As saídas da AVX e do RXSync prontas, e os avisos das clínicas como o RXSync manda | — |
| DEC-294 | O 85 leva as melhorias ao GitHub, e o "não" do Jean fica gravado (mudou em parte: DEC-382, DEC-394, DEC-615) | sql/100; workflow 85 |
| DEC-291 | As melhorias viram Issues: o banco, o "pode" do Jean e o resumo, com o 85 esperando o token (PR 20) (mudou em parte: DEC-382, DEC-394, DEC-601, DEC-615) | sql/099; workflow 85 |
| DEC-290 | O nome e a data conferidos na saída (trava 80) | sql/098; trava 80 |
| DEC-289 | A leitura nova do painel: as passagens no diário, a meta de cada frente e a porta, desligada (mudou em parte: DEC-447, DEC-613, DEC-617) | sql/097 |
| DEC-287 | O chat do site do RXSync: a vez que falhou volta, e a dúvida que ela não sabia fica | sql/096 |
| DEC-285 | Os ajustes antes de a primeira marca ligar | sql/095 |
| DEC-284 | O chat do site do RXSync, do lado da Maria: construído e desligado (mudou em parte: DEC-606) | — |
| DEC-283 | O PR 12 liga as entradas do site do RXSync | — |
| DEC-279 | O pessoa.saiu volta ao negócio de origem, pronto e desligado (mudou em parte: DEC-629) | — |
| DEC-278 | A publicação conta o que mudou desde a última publicação verde | — |
| DEC-277 | A mensagem por iniciativa dela que ficou velha na fila sai sem responder de novo (mudou em parte: DEC-606) | — |
| DEC-276 | As entradas do site do RXSync, prontas e desligadas (mudou em parte: DEC-283, DEC-350, DEC-351, DEC-364) | sql/088 |
| DEC-275 | O vigia de hora em hora e o "no ar" de meia em meia hora | — |
| DEC-272 | O lead novo avisa o Jean na hora, sempre; e a origem "pedido de demonstração no site" (mudou em parte: DEC-350, DEC-606) | — |
| DEC-271 | A primeira mensagem em balões, e nenhum balão descartado no meio (mudou em parte: DEC-346, DEC-515, DEC-544) | — |
| DEC-270 | O caderno de vendas e a conversa que ouve (mudou em parte: DEC-516, DEC-576) | — |
| DEC-269 | O GitHub Actions econômico (ADR 0016) (mudou em parte: DEC-275) | — |
| DEC-268 | Os totais do painel de TV, do lado da Maria (mudou em parte: DEC-281, DEC-613) | sql/083 |
| DEC-267 | A ficha da AVX vira concierge e reunião; o pedido de orçamento fica pronto (mudou em parte: DEC-598, DEC-615) | sql/082 |
| DEC-266 | As clínicas clientes do RXSync, do lado da Maria (mudou em parte: DEC-545, DEC-555) | sql/081; workflow 61 |
| DEC-265 | Onde a AVX atende: o que o site diz (mudou em parte: DEC-634) | — |
| DEC-263 | A janela padrão de trabalho: de segunda a sexta, das 8h às 19h, e no sábado, das 8h às 12h | sql/080; workflow 17, 19, 74 |
| DEC-262 | Os resumos do dia e da semana e o tom novo (o passo 8 do plano) (mudou em parte: DEC-522, DEC-601, DEC-616) | sql/079; workflow 17, 21, 24, 30, 31 |
| DEC-261 | A troca do número pelo comando 82, com a reserva a construir (o passo 7 do plano) (mudou em parte: DEC-300, DEC-307) | sql/078; trava 12, 17, 78; workflow 04, 07, 17, 20, 22, 25, 30, 82 |
| DEC-260 | A retomada, a pessoa única por marca, a missão permanente e a reunião por marca, desligadas (o passo 6 do plano) (mudou em parte: DEC-263) | sql/077; trava 87; workflow 21, 30, 55, 61 |
| DEC-259 | Os avisos de negócio, a pergunta ao Jean, a resposta retida e o registro técnico, desligados (o passo 5 do plano) (mudou em parte: DEC-309, DEC-421, DEC-470, DEC-598) | sql/076; trava 87; workflow 21, 30, 17 |
| DEC-258 | O conhecimento de cada marca entra nas conversas, desligado (o passo 4 do plano) | sql/075; workflow 21, 06, 24, 30 |
| DEC-256 | A API dos negócios entrou, desligada (o passo 3 do plano) | sql/074; workflow 90, 93, 81 |
| DEC-255 | As regras da Maria para os negócios entraram (o passo 2 do plano) | trava 71, 88; trava 29 |
| DEC-252 | O interessado quente da RXSync recebe o link na hora | trava 69 |
| DEC-250 | A cópia diária não para pela publicação que uma verde cobriu (mudou em parte: DEC-278) | — |
| DEC-249 | O "parou de usar" e o programa de indicação do RXSync entram no plano (mudou em parte: DEC-397) | — |
| DEC-248 | O plano da Maria inclui os quatro papéis, as melhorias, os touch points, os lugares novos e a TV | trava 82; trava 88; trava 87; trava 70 |
| DEC-247 | As respostas do Jean ao plano da Maria e a regra dos avisos | trava 83 |
| DEC-246 | A Maria como funcionária de todos os negócios: as decisões do Jean e o plano | — |
| DEC-245 | O que a Maria diz na retomada de cadastros do RXSync (mudou em parte: DEC-528, DEC-595, DEC-634) | — |
| DEC-244 | Como a troca de modelo entrou (mudou em parte: DEC-617) | sql/073; trava 63; trava 62; trava 23 |
| DEC-241 | Como a Supervisora e as escaladas entraram (mudou em parte: DEC-487, DEC-617) | sql/070; trava 1; trava 59; trava 23; trava 69; workflow 72 |
| DEC-239 | A transcrição do áudio entra no teto | sql/068; workflow 20 |
| DEC-238 | O teto de R$ 15 por dia desde já (mudou em parte: DEC-300, DEC-343) | sql/068 |
| DEC-237 | A publicação liga de baixo para cima | — |
| DEC-236 | A Revisora volta | sql/067; sql/066; sql/064; trava 58, 64, 67; workflow 24 |
| DEC-235 | A Revisora saiu, e o 21 responde de novo (mudou em parte: DEC-236) | sql/066; sql/064; trava 3, 6; trava 65; workflow 24 |
| DEC-234 | A abertura sai inteira, e a falha diz o nó (mudou em parte: DEC-271, DEC-575) | sql/065 |
| DEC-233 | Como a Revisora entrou (mudou em parte: DEC-235, DEC-236, DEC-664) | sql/064; trava 45; workflow 24 |
| DEC-232 | Como o diário de bordo e o teto de verba entraram (mudou em parte: DEC-617) | sql/063; workflow 02; workflow 22; workflow 20 |
| DEC-231 | Como a tabela de modelos, os manuais dos papéis, os conjuntos de teste e o travado entraram (mudou em parte: DEC-617) | sql/062; trava 62; trava 67; trava 63 |
| DEC-230 | Na prospecção: o cumprimento, o "não é comigo" e a concorrente (mudou em parte: DEC-516) | — |
| DEC-229 | O ritmo que vale os minutos do Jean e o aviso da abertura que fica para a próxima janela | sql/061 |
| DEC-228 | O CRM desde o primeiro contato da prospecção, e quando sai cada retorno | sql/061 |
| DEC-227 | A resposta do Jean a uma escalada tira o contato da pausa | — |
| DEC-226 | A transparência da prospecção nas Políticas da AVX e do RXSync | — |
| DEC-225 | O teto de R$ 150 soma a Anthropic e a OpenAI | trava 62 |
| DEC-224 | Sem a conferência do CNPJ: o lead vem só do Google Maps | trava 68 |
| DEC-221 | O endereço da agenda na variável do servidor | trava 56 |
| DEC-218 | O teste de legítimo interesse por nicho e o registro de cada contato (mudou em parte: DEC-418, DEC-617) | — |
| DEC-217 | O diário de bordo: tudo o que a empresa faz, sem texto, por 6 meses (mudou em parte: DEC-617) | — |
| DEC-216 | De onde vêm os leads: o Google Maps e o CNPJ ativo (o CNPJ saiu na DEC-224) (mudou em parte: DEC-224, DEC-617) | trava 26 |
| DEC-215 | O conjunto de testes da Revisora (mudou em parte: DEC-235, DEC-236, DEC-617) | — |
| DEC-214 | A primeira mensagem não fala de IA nem do Jean (mudou em parte: DEC-270, DEC-273, DEC-516) | — |
| DEC-213 | O fechamento na empresa de agentes (mudou em parte: DEC-319, DEC-617) | — |
| DEC-212 | As escaladas vão ao WhatsApp do Jean na hora (mudou em parte: DEC-617) | — |
| DEC-206 | A verba: teto de R$ 150 por mês (mudou em parte: DEC-343) | trava 62; trava 27 |
| DEC-205 | A IA por API, trocável entre a Anthropic e a OpenAI, papel por papel (mudou em parte: DEC-617) | trava 27 |
| DEC-204 | A Maria Luísa vira uma empresa de agentes (mudou em parte: DEC-617) | — |
| DEC-203 | O material também vai a quem volta depois do fim da missão | sql/059; trava 57 |
| DEC-202 | A agenda de reunião do Jean: a faixa por dia e as exceções pelo Projeto | trava 56; workflow 55 |
| DEC-201 | Os sistemas de agenda citados no manual do RXSync são os do site (mudou em parte: DEC-595, DEC-611) | — |
| DEC-200 | Quem decide, pela Receita, sai | trava 26 |
| DEC-199 | A biblioteca de material | — |
| DEC-198 | A revisão das conversas pelo Projeto | trava 34 |
| DEC-197 | A agenda real do Jean nas reuniões da prospecção (mudou em parte: DEC-319) | trava 26, 32, 33, 40 |
| DEC-196 | Quem decide, indicado pela empresa na prospecção | sql/056; trava 51; trava 9, 21, 24 |
| DEC-195 | As mensagens seguidas com intervalo de pessoa, a abertura em duas e quem fica sem receber (mudou em parte: DEC-234, DEC-271) | sql/055 |
| DEC-194 | O manual do RXSync com o texto do site, e o robô de atendimento (os sistemas citados, ajustados pela DEC-201) (mudou em parte: DEC-201) | — |
| DEC-193 | As perguntas do CRM: as escolhas da construção, aprovadas (mudou em parte: DEC-616) | — |
| DEC-192 | Os retornos depois da missão seguem a janela da missão de origem | trava 2; trava 13 |
| DEC-191 | Os tipos de contato do CRM | — |
| DEC-190 | A temperatura do lead por regra simples (mudou em parte: DEC-350) | — |
| DEC-189 | O "agora não" sem data aparece no resumo aos 90 dias | — |
| DEC-188 | Junta empresa só com certeza | — |
| DEC-187 | Os avisos do CRM: só na hora, e o resumo quando o Jean pedir (mudou em parte: DEC-602, DEC-616) | — |
| DEC-186 | O retorno da proposta (mudou em parte: DEC-434) | — |
| DEC-185 | O comando "atualizar o CRM" e as perguntas dela ao Jean (mudou em parte: DEC-352, DEC-616) | — |
| DEC-184 | Quem se interessou continua sendo acompanhado depois da prospecção, até um fim (na prospecção, desde o primeiro contato: DEC-228) (mudou em parte: DEC-434) | trava 47 |
| DEC-183 | Sem retorno a quem nunca respondeu, salvo um que o Jean ligue | — |
| DEC-182 | Dois retornos, e o fim deles (mudou em parte: DEC-364, DEC-602) | trava 2 |
| DEC-181 | O CRM guarda 6 meses da última conversa; o "pare" sai na hora (mudou em parte: DEC-342) | trava 1 |
| DEC-180 | O CRM dela, sem tela: primeiro a pesquisa, o fluxo e as questões (a relação da prospecção nasce no primeiro contato: DEC-228) | — |
| DEC-179 | O n8n fora do ar em 03/12 foi o reinício da VPS | — |
| DEC-178 | Quem volta depois da missão não cai na secretária (na prospecção, quem tem a relação aberta segue a conversa: DEC-228) (mudou em parte: DEC-184) | — |
| DEC-177 | A abertura não precisa mais dizer como sair | trava 31 |
| DEC-176 | Na volta da pausa, a resposta que esperava é escrita de novo | — |
| DEC-175 | O preço só entra certo, quem não atende sai, e o que foge do pedido fica marcado | — |
| DEC-174 | Uma coisa de cada vez, responder antes de perguntar, breve e sem regatear | — |
| DEC-173 | Ela espera a pessoa terminar e responde no tempo de uma pessoa (mudou em parte: DEC-344) | — |
| DEC-172 | A missão 4 começou atrasada: o n8n estava fora do ar (mudou em parte: DEC-269) | — |
| DEC-171 | O esquecer só com o sim forte | — |
| DEC-170 | Nenhum código de confirmação | trava 29; trava 25 |
| DEC-169 | O recado avulso a um número novo também pelo Projeto | workflow 10 |
| DEC-168 | Até 3 fotos da mesma sequência vão juntas à IA | sql/041; trava 44 |
| DEC-167 | "As próximas" da busca de empresas começam de onde ela parou | sql/040; workflow 10 |
| DEC-166 | O lembrete por iniciativa dela sai sozinho, mesmo com "aprovar antes" | — |
| DEC-165 | A missão parada há 5 dias faz o Jean receber "encerro?" (mudou em parte: DEC-522, DEC-584) | sql/039 |
| DEC-164 | A prospecção de um negócio sem manual é recusada | sql/039 |
| DEC-163 | O aviso dos comandos demais numa hora | sql/038; trava 27 |
| DEC-162 | A falha que continua avisa a cada 6 horas, e a que parou avisa que voltou (mudou em parte: DEC-405) | sql/038 |
| DEC-161 | Sai o aviso dos 80% dos créditos do Claude | — |
| DEC-160 | A OpenAI responde a mensagem que o Claude não conseguiu | sql/037 |
| DEC-159 | O desconto só por ordem do briefing, sem valor nem faixa (mudou em parte: DEC-174) | trava 3 |
| DEC-158 | "Manda por e-mail" (mudou em parte: DEC-527) | trava 32 |
| DEC-157 | A frase sobre o Jean uma vez, e os dois horários depois do interesse (os horários, ajustados pela DEC-197) (mudou em parte: DEC-319) | — |
| DEC-156 | O registro formal no acabamento do tom | — |
| DEC-155 | O joinha é o sim fraco | — |
| DEC-154 | O sim fraco só confirma se o "Pode?" foi a última mensagem dela | — |
| DEC-153 | A restauração da VPS já foi testada e volta | — |
| DEC-152 | Os segredos das Actions ficam nos segredos do repositório, sem Environment | — |
| DEC-151 | O Webhook do 20 só com o caminho como segredo | trava 22 |
| DEC-150 | A revisão ampla de 02/12/2026, 7: os documentos | — |
| DEC-149 | A revisão ampla de 02/12/2026, 6: o tom (mudou em parte: DEC-174, DEC-262) | — |
| DEC-148 | A revisão ampla de 02/12/2026, 5: os textos de terceiro (mudou em parte: DEC-170) | trava 23 |
| DEC-147 | A revisão ampla de 02/12/2026, 4: as ordens do Jean | sql/032 |
| DEC-146 | A revisão ampla de 02/12/2026, 3: as palavras fixas e as conferências (mudou em parte: DEC-573) | sql/031 |
| DEC-145 | A revisão ampla de 02/12/2026, 2: as conversas (mudou em parte: DEC-557) | sql/030 |
| DEC-144 | A revisão ampla de 02/12/2026, 1: a operação | — |
| DEC-143 | O acabamento automático do tom (mudou em parte: DEC-156, DEC-262) | — |
| DEC-142 | "Esquece o fulano" (mudou em parte: DEC-170) | — |
| DEC-141 | Quem chega por indicação, na secretária (mudou em parte: DEC-270) | — |
| DEC-140 | Quem volta depois de muito tempo (mudou em parte: DEC-178, DEC-260) | — |
| DEC-139 | A noção de tempo | — |
| DEC-138 | A Q-056 respondida pela DEC-107, e os manuais publicados no "Run workflow" | — |
| DEC-137 | A ficha de passagem antes de cada reunião, com o checklist (mudou em parte: DEC-575) | — |
| DEC-136 | A regra dos testes de abertura | — |
| DEC-135 | Os riscos aceitos: sem pós-venda, sem ficha de LGPD por nicho e sem alarme semanal | trava 18 |
| DEC-134 | O follow-up decidido no briefing (mudou em parte: DEC-182) | — |
| DEC-133 | A AVX: arquitetos e decoradores, sempre até uma reunião com o Jean (mudou em parte: DEC-265, DEC-634) | — |
| DEC-132 | A ordem dos planos da RXSync é uma variável testada (mudou em parte: DEC-633) | — |
| DEC-131 | A RXSync: o link oficial e os preços públicos, e a reunião com o Jean; ajusta a DEC-002 só para a RXSync (mudou em parte: DEC-270, DEC-319) | trava 42 |
| DEC-130 | Como ela apresenta o Jean, e o que ela nunca diz (mudou em parte: DEC-157, DEC-319) | — |
| DEC-129 | O modelo fixo de pesquisa por nicho | — |
| DEC-128 | Os manuais de venda: a descoberta antes do preço e o próximo passo com dia e hora (mudou em parte: DEC-157, DEC-270) | — |
| DEC-127 | O guia de tom: ninguém percebe pela escrita que é uma IA (mudou em parte: DEC-262) | — |
| DEC-126 | A pesquisa na internet, pelo WhatsApp e pelo Projeto, só leitura | — |
| DEC-125 | O recado avulso a um número novo, pelo WhatsApp do Jean (mudou em parte: DEC-147, DEC-169) | — |
| DEC-124 | Qualquer sim claro confirma; o ajuste refaz a ordem; o "não" recusa (mudou em parte: DEC-154, DEC-155, DEC-170, DEC-326) | — |
| DEC-123 | O aviso ao WhatsApp do Jean sem "Maria Luísa." no começo | — |
| DEC-122 | As mensagens seguidas viram uma só (mudou em parte: DEC-173) | — |
| DEC-121 | O "pode" com o final dos números, o nome de fora como texto de terceiro, e a Fase 2 fechada | — |
| DEC-120 | O n8n mais robusto: o contato só com LID, o aviso com o banco fora, o envio sem duplicata e os modelos | — |
| DEC-119 | O Toada na lista fechada, mais emojis e mais sinais (mudou em parte: DEC-403, DEC-428) | — |
| DEC-118 | A saída, o fechar e o "é IA" mais certos | — |
| DEC-117 | A chave do Claude entra na segunda, 07/12/2026, às 16h30 | — |
| DEC-116 | O código aberto sai dos objetivos | — |
| DEC-115 | O teto de respostas por contato | — |
| DEC-114 | A agenda só pelo Projeto: sem Google no n8n dela (mudou em parte: DEC-126, DEC-142, DEC-150) | — |
| DEC-113 | Todo workflow chamado por outro fica sempre ligado, com a mesma regra na publicação e no vigia | — |
| DEC-112 | As sugestões para o manual nas três missões, e a Fase 2 construída (mudou em parte: DEC-644) | — |
| DEC-111 | A secretária, parte 2: os lembretes e a agenda (mudou em parte: DEC-114) | — |
| DEC-110 | A secretária, parte 1: atender quem escreve de fora e os recados (mudou em parte: DEC-145, DEC-178) | — |
| DEC-109 | A pesquisa e a prospecção também pelo WhatsApp do Jean (mudou em parte: DEC-403) | — |
| DEC-108 | A busca de empresas: o workflow 07 e a ferramenta "Buscar empresas" (mudou em parte: DEC-111, DEC-126, DEC-142, DEC-150) | — |
| DEC-107 | O claim da AVX com vírgula, no WhatsApp | — |
| DEC-106 | Os avisos chamam a missão pelo que ela é | — |
| DEC-105 | O roteiro do nicho: a pesquisa antes de toda prospecção, e a melhora a cada rodada (mudou em parte: DEC-136) | — |
| DEC-104 | A prospecção no Projeto e no banco: o fluxo, os estados e a condução (mudou em parte: DEC-109, DEC-128, DEC-183, DEC-607) | — |
| DEC-103 | As outras respostas às questões da prospecção e da secretária, como sugerido (mudou em parte: DEC-128, DEC-177) | — |
| DEC-102 | A agenda é a Google Agenda do Jean (mudou em parte: DEC-114) | — |
| DEC-101 | Um número para tudo, e o ritmo da prospecção é o do Jean | trava 30 |
| DEC-100 | A busca de empresas é pela SerpAPI | — |
| DEC-099 | A mesma ordem não roda duas vezes, e o acerto da missão 1 | — |
| DEC-098 | Ela fala com o Jean como uma pessoa, e sem dois-pontos nem travessão (mudou em parte: DEC-121, DEC-428) | — |
| DEC-097 | O que o Jean manda é cumprido na hora, e o "pode" não tem código (mudou em parte: DEC-124, DEC-147) | trava 29 |
| DEC-095 | Ler pelo WhatsApp do Jean: como estão as missões e o que um contato respondeu | — |
| DEC-094 | O comando 19, "mudar janela" | — |
| DEC-093 | A janela limita só a iniciativa dela, e ela responde no tempo de uma pessoa (mudou em parte: DEC-097) | — |
| DEC-092 | No fim de cada missão, as sugestões para o manual | — |
| DEC-091 | O desenho da prospecção e da secretária, para aprovação (mudou em parte: DEC-104, DEC-114, DEC-177) | trava 30, 34 |
| DEC-090 | Todas as missões, não uma de cada vez | — |
| DEC-089 | Os manuais finais da entrega 5 (mudou em parte: DEC-096, DEC-097, DEC-170) | — |
| DEC-088 | Os prazos (o 41), o resumo (o 31) e a preferência de aviso de cada missão (mudou em parte: DEC-262) | — |
| DEC-087 | O parecer (o 40) e o pedir parecer (o 14) | — |
| DEC-086 | O bloco v9 do `saas-standards` e a ferramenta de design de terceiros fora de tudo (mudou em parte: DEC-614) | — |
| DEC-085 | As ordens do Jean pelo WhatsApp (o 17) e a IA num workflow só (o 06) (mudou em parte: DEC-087, DEC-094, DEC-095, DEC-097, DEC-098) | — |
| DEC-084 | A reserva da OpenAI ligada até a chave do Claude | — |
| DEC-083 | As conversas: receber, responder, enviar e lembrar (os workflows 20 a 23) (mudou em parte: DEC-084, DEC-085, DEC-088) | — |
| DEC-082 | O risco do Webhook do 10 fica aceito; o "aprovar antes" segue opcional | — |
| DEC-081 | Uma Maria Luísa só: o Projeto fala em primeira pessoa do que aconteceu no WhatsApp | — |
| DEC-080 | A Evolution dela instalada, o endereço novo e as escolhas dos comandos 10 a 16 e da leitura 18 (mudou em parte: DEC-083, DEC-170, DEC-627) | — |
| DEC-079 | As credenciais dos workflows pelo nome e pelo id | — |
| DEC-078 | O que a construção do PR B escolheu (mudou em parte: DEC-080, DEC-565) | — |
| DEC-077 | O WhatsApp dela fica num celular antigo do Jean | — |
| DEC-076 | Como o número da BR DID entra no WhatsApp | — |
| DEC-075 | O que a construção do PR A escolheu (mudou em parte: DEC-170) | workflow 00, 03 |
| DEC-074 | O número dela é um número virtual da BR DID (mudou em parte: DEC-076, DEC-077) | — |
| DEC-073 | Construir tudo já, com o número conectado só no fim | — |
| DEC-072 | Abrir o projeto: como sugerido, depois da primeira missão testada (mudou em parte: DEC-116) | — |
| DEC-070 | Abrir o projeto: primeiro o plano, nada público por enquanto (mudou em parte: DEC-072, DEC-116) | — |
| DEC-069 | Os créditos do Claude acabaram: a OpenAI de reserva até o mês virar (mudou em parte: DEC-160, DEC-161, DEC-205, DEC-300) | — |
| DEC-068 | As 6 escolhas do #9 aprovadas pelo Jean (mudou em parte: DEC-097, DEC-120) | — |
| DEC-067 | A cópia: o backup da VPS da Hostinger (mudou em parte: DEC-624, DEC-625) | — |
| DEC-066 | O Projeto lê por um workflow de leitura do n8n dela, num conector só de leitura (mudou em parte: DEC-094, DEC-108, DEC-111, DEC-126, DEC-142, DEC-150, DEC-170, DEC-628) | — |
| DEC-065 | O gatilho: o pipeline do Toada funcionando no banco do Dokploy | — |
| DEC-064 | O banco dela: o banco `ml` no Postgres do projeto `ml` do Dokploy | — |
| DEC-063 | Sem pedido de retenção zero nem registro jurídico extra | — |
| DEC-062 | A chave do Resend passa pelo chat uma vez | — |
| DEC-061 | O número do Jean (mudou em parte: DEC-097) | — |
| DEC-060 | "Números que ela não responde" (mudou em parte: DEC-066) | — |
| DEC-059 | A cópia diária volta ao padrão do Toada (mudou em parte: DEC-656) | — |
| DEC-058 | Os segredos seguem nas variáveis do Dokploy, com o risco de antes | — |
| DEC-057 | As ferramentas de escrita do conector do n8n desligadas (mudou em parte: DEC-628) | — |
| DEC-056 | Os modelos: o Claude nas conversas e a OpenAI no áudio (mudou em parte: DEC-069) | — |
| DEC-055 | A API do Claude para tudo o que for possível; a OpenAI só no áudio (mudou em parte: DEC-068, DEC-069, DEC-205, DEC-206) | — |
| DEC-054 | O vigia do n8n: a única escrita em produção fora do Merge (mudou em parte: DEC-066, DEC-150, DEC-269) | — |
| DEC-050 | Os segredos que o código lê ficam em variáveis do Dokploy (mudou em parte: DEC-058) | trava 25 |
| DEC-049 | Nos testes, o Jean faz o fornecedor com um segundo número dele | — |
| DEC-048 | A Evolution fixada na v2.3.8 | — |
| DEC-047 | O webhook da Evolution sempre com um segredo (mudou em parte: DEC-151) | workflow 20 |
| DEC-046 | O e-mail de reserva pelo Resend do Jean, no domínio `duartecavalheiro.com` | — |
| DEC-045 | As proteções contra injeção de instruções (mudou em parte: DEC-057, DEC-061, DEC-066, DEC-150) | — |
| DEC-041 | Os testes de verdade usam só os números do Jean | workflow 18 |
| DEC-040 | As regras no banco, testadas a cada PR num Postgres de teste | — |
| DEC-039 | As falhas: só o tipo, avisadas ao Jean (mudou em parte: DEC-259, DEC-300) | workflow 01 |
| DEC-038 | As faixas de número e os workflows da missão de orçamento (mudou em parte: DEC-066, DEC-094, DEC-108, DEC-111, DEC-126, DEC-142, DEC-150, DEC-162, DEC-402) | — |
| DEC-037 | O pipeline igual ao do Toada, com os manuais e as execuções todas fora (mudou em parte: DEC-565) | — |
| DEC-036 | O esquema `ml`, o usuário `ml_n8n` e nenhuma senha pelo chat (mudou em parte: DEC-064) | — |
| DEC-035 | O plano da Fase 2 (mudou em parte: DEC-042) | — |
| DEC-034 | A Evolution dela é própria, no projeto dela do Dokploy | — |
| DEC-033 | A resposta a "é pessoa ou robô?" diz que ela é uma IA (mudou em parte: DEC-517) | — |
| DEC-032 | "É pra quem?": o contexto verdadeiro que melhor serve à missão | — |
| DEC-031 | Como as respostas do Jean viram fluxo e trava (mudou em parte: DEC-093, DEC-097, DEC-263) | — |
| DEC-030 | Sem a fase "só o Projeto": as fases são 4 (mudou em parte: DEC-090) | — |
| DEC-029 | Os padrões da missão: ela decide como uma pessoa | — |
| DEC-028 | "Mudar avisos" é o 6º comando da lista fechada (mudou em parte: DEC-094, DEC-108, DEC-111, DEC-126, DEC-142, DEC-150) | — |
| DEC-026 | O horário: o que o Jean mandar e o do contato (mudou em parte: DEC-093, DEC-263) | — |
| DEC-025 | Quanto tempo guardar as conversas (mudou em parte: DEC-181) | — |
| DEC-024 | O "Não me Ligue" do Procon-SP: ignorado | — |
| DEC-023 | Avisos: sem padrão fixo; ela decide como uma secretária (mudou em parte: DEC-088) | — |
| DEC-021 | A IA das conversas 24 h: Claude Sonnet 5.5 pela API (mudou em parte: DEC-051, DEC-055) | — |
| DEC-020 | Sem limite fixo de envio nem aquecimento (mudou em parte: DEC-091) | — |
| DEC-019 | O que ela pode prometer, e de onde vêm os fatos (mudou em parte: DEC-634, DEC-644) | — |
| DEC-018 | O que ela diz do Jean: nada por padrão | — |
| DEC-017 | A personalidade | — |
| DEC-016 | O repositório adota o `saas-standards` e confere links e Markdown (mudou em parte: DEC-064, DEC-614) | — |
| DEC-014 | O desenho nasce do zero | — |
| DEC-013 | O servidor: n8n próprio no Dokploy, com lista fechada de comandos (mudou em parte: DEC-066, DEC-094, DEC-108, DEC-111, DEC-126, DEC-142, DEC-150) | — |
| DEC-011 | O canal: WhatsApp pela Evolution, com número e chip só dela (mudou em parte: DEC-020, DEC-034) | — |
| DEC-010 | Os contatos: empresas e pessoas, com opt-out, horário e origem (mudou em parte: DEC-026) | — |
| DEC-009 | Os avisos: escolhidos por missão no briefing (mudou em parte: DEC-023) | — |
| DEC-008 | O uso: só pelo Projeto, com o estado no banco (mudou em parte: DEC-030) | — |
| DEC-007 | Como ela fala (mudou em parte: DEC-033) | — |
| DEC-006 | Um manual por papel, com o git como fonte | — |
| DEC-005 | Pesquisa antes de agir | — |
| DEC-004 | Briefing antes de agir (mudou em parte: DEC-210) | — |
| DEC-003 | Aprovação: depende do que o Jean pedir na missão (mudou em parte: DEC-210) | — |
| DEC-002 | Autonomia: ela conversa sozinha e entrega um parecer (mudou em parte: DEC-131, DEC-319) | — |
| DEC-001 | As missões, com o orçamento primeiro (mudou em parte: DEC-090) | — |

## Travas (164)

| # | Regra (o começo) | Onde vive |
| --- | --- | --- |
| 1 | Opt-out na hora e para sempre; vale com qualquer idade da mensagem, também a que chega dias depois, na volta do número; só a negação clara não conta, e na (…) | n8n, banco |
| 2 | O horário do Jean e o do contato | n8n, banco |
| 3 | Nunca fechar, aceitar valor nem pagar; "vamos fechar o gesso" não é fechar o negócio | n8n |
| 4 | Nada do Jean até alguém perguntar; nunca inventar | n8n, banco, Git |
| 5 | Não negar ser IA a quem pergunta; na AVX, "isso é automático?" vai à IA, que lê se fala da casa ou dela | n8n, Git |
| 6 | Sem emojis | n8n, Git |
| 7 | Nada sai antes do briefing fechado | n8n, banco |
| 8 | Manipulação por texto de terceiros, nas conversas | n8n |
| 9 | Manipulação por texto de terceiros, no Projeto | banco, n8n, Projeto |
| 10 | Manipulação por texto de terceiros, no parecer | n8n |
| 11 | O manual nunca muda pelo que um contato escreveu | banco, Git |
| 12 | O número cair; enquanto está fora, um lembrete por dia por e-mail e a primeira linha do resumo, e o tempo fora não conta no prazo dos leads | n8n, banco |
| 13 | Parar tudo | banco, n8n |
| 14 | O conteúdo das execuções | n8n, Git |
| 15 | Só a lista fechada de comandos | n8n, Git |
| 16 | Tarefas agendadas só com os conectores de que precisam | Projeto |
| 17 | Só o token da instância dela | n8n, Evolution, Git |
| 18 | A origem de cada contato | banco |
| 19 | Guardar as conversas só 6 meses | banco |
| 20 | Nenhum dado de terceiro no repositório | Git |
| 21 | Grupos | n8n, banco |
| 22 | Nenhum segredo pelo chat | banco, n8n, GitHub |
| 23 | Instrução separada do conteúdo; o caractere invisível sai do que chega de fora | n8n, banco, Projeto |
| 24 | Nada por pedido vindo de conteúdo lido | Projeto, n8n, banco |
| 25 | As permissões do conector no app e a confirmação do Jean | app do Claude, Projeto |
| 26 | O vigia do n8n, fora do n8n | GitHub |
| 27 | Limites e alertas | Claude Console, OpenAI, n8n, GitHub |
| 28 | Os números que ela não responde | n8n, banco |
| 29 | O número do Jean, só na mensagem que o WhatsApp entregou direto ao aparelho dela; a mensagem retida que o Jean solta com o "pode" da ordem `soltar_mensagem` (…) | n8n, banco, Dokploy |
| 30 | O ritmo da prospecção, o do Jean; na volta de uma pausa, o texto de mais de 24 horas espera o "pode" do Jean, sai com a data de hoje, um a cada 10 minutos e (…) | n8n, banco |
| 31 | Quem fala na mensagem a frio | Projeto, Git |
| 32 | Ninguém promete nem marca pelo Jean | n8n, banco, Git |
| 33 | A secretária não abre a vida do Jean | n8n, banco, Projeto |
| 34 | A sugestão para o manual só vira regra por PR | Projeto, Git |
| 35 | A mesma mensagem não sai duas vezes | n8n, banco |
| 36 | Sem dois-pontos, travessão, aspas angulares e reticências | n8n, banco |
| 37 | O roteiro do nicho só muda com o "pode" do Jean | banco, Projeto |
| 38 | A busca de empresas e a pesquisa na internet só leem | n8n, banco |
| 39 | A secretária só atende quem escreveu e só passa recado | n8n, banco |
| 40 | Sem Google no n8n: a agenda do Jean só pelo Projeto, menos a leitura dos ocupados pelo 09 | n8n, Git |
| 41 | Um teto de respostas por contato | banco |
| 42 | A venda só com o preço que a RXSync publicou pela API dela e sem valor da AVX; o recado do Jean e a mensagem que ele soltou saem como ele mandou, sem esta (…) | banco, n8n |
| 43 | Esquecer alguém só depois de o Jean ver o que vai ser apagado | n8n, banco |
| 44 | A foto do contato fica só até a resposta | n8n, banco |
| 45 | No orçamento, uma pergunta por mensagem e o desconto só com a ordem do briefing; em todos os papéis, sem repetir o "obrigada pelo retorno" e o "fico no aguardo" | n8n |
| 46 | O preço só entra no registro quando ficou claro; a proposta corrigida sai; quem não atende sai da missão e fica fora da comparação | n8n, banco |
| 47 | Quem volta depois da missão não cai na secretária: uma resposta curta, depois só o novo, que vai ao Jean; quem tem o acompanhamento aberto conversa como na (…) | n8n, banco |
| 48 | O mesmo número é sempre a mesma pessoa no CRM: nenhum caminho cria uma pessoa repetida; nunca um grupo nem um bloqueado | banco |
| 49 | O CRM sai no "pare" e no "esquecer" na hora, e 6 meses depois da última conversa | banco |
| 50 | A conversa só move a etapa para a frente: não rebaixa o lead, não mexe no ganho nem no que o Jean decidiu | banco |
| 51 | A prospecção nova deixa de fora a filial da mesma empresa no mesmo lote; os 6 meses de quem já conversou saíram; quem já recebeu mensagem a frio dela, em (…) | banco |
| 52 | O retorno só sai no acompanhamento aberto, na vez dele, dentro da janela da missão de origem, do horário e do ritmo, até 10 por dia; nunca com o "parar tudo" (…) | n8n, banco |
| 53 | O que o Jean conta só anota: o comando 60 nunca manda mensagem nem cria pessoa; com nenhuma, várias ou uma só por um pedaço do nome, não grava e pergunta qual (…) | banco, n8n |
| 54 | Ela não leva pergunta do CRM ao Jean por conta própria; o resumo do CRM sai só quando ele pede, nada vai à pessoa, e a leitura do CRM não grava | banco, n8n |
| 55 | A pessoa indicada pela empresa como quem decide só recebe com o ok do Jean ao lote, e só pelo número que a empresa escreveu na conversa; pela ordem do Jean, o (…) | banco, n8n |
| 56 | A agenda do Jean: só o 09 lê o endereço secreto e guarda só o começo e o fim dos ocupados; a IA nunca vê a agenda, a faixa nem as exceções, que só o comando 55 (…) | n8n, banco, Git |
| 57 | A biblioteca: só o número do Jean guarda material, pela legenda, e tira só com o pode; até 30, PDF e imagem até 10 MB, vídeo até 16 MB, conferidos pelo (…) | banco, n8n |
| 58 | Só a Maria fala com fora: a Revisora não tem a Evolution nem a fila entre as ferramentas; ela só diz sim ou não, com o motivo | n8n, Git |
| 59 | O pedido claro da pessoa sobre os dados dela vai sempre ao Jean, já na chegada, em qualquer conversa individual, sem a IA; na dúvida, não pausa, e o Jean é (…) | n8n, banco |
| 62 | O teto de verba: o n8n soma o custo de cada chamada no diário e corta ao chegar no teto do dia ou do mês; a escrita no cache de prompt entra à parte, a 1,25x a (…) | banco, n8n |
| 63 | A troca de modelo só vale depois de o papel passar no seu conjunto de testes; se falhar, fica o anterior, e o resultado se lê no Projeto. O modelo de cada (…) | n8n, banco |
| 64 | A Revisora antes de toda mensagem: o código sempre e o juiz por sorteio, menos no que fala de preço ou de desconto, que vai sempre a ele e não sai sem o (…) | n8n, banco, Git |
| 65 | O diário de bordo: só acréscimo, sem texto de mensagem, 6 meses; se a gravação falhar, o passo para; no "esquece" e no opt-out, a ligação do apelido é apagada (…) | banco, n8n |
| 67 | O que está travado só muda por PR, e o PR diz isso no título; o `verificar.mjs` confere, pela lista do `scripts/travados.json` | Git |
| 68 | Nunca telefone pessoal de sócio, rede social, vida pessoal, dado de paciente nem pergunta sobre a casa de um cliente do arquiteto | n8n, manuais |
| 69 | A escalada do pedido sobre os dados pausa o contato: vai ao WhatsApp do Jean na hora, e o contato espera a resposta dele; nada por iniciativa dela sai para o (…) | n8n, banco |
| 70 | O resumo dos negócios, que vai ao WhatsApp do Jean, só leva números, horas e estados de uma lista fixa: nunca texto de conversa, número de telefone, nome de (…) | n8n, banco |
| 71 | A marca e o papel vêm só da chave do negócio; o corpo com `marca` é recusado; uma chave nunca lê nem escreve outra marca | n8n, banco |
| 72 | O evento repetido não faz nada duas vezes: o `evento_id` é único por marca | banco |
| 73 | A mesma pessoa em duas marcas são dois contatos, sem histórico cruzado; o "pare" vale para todas as marcas, para sempre | banco |
| 74 | Resposta oficial só pelo Merge do arquivo padrão do negócio; texto de contato nunca vira resposta; preço, desconto e exceção nunca viram oficial | n8n, Git, CI |
| 75 | A retomada: até 3 contatos em até 5 dias da ficha, só para quem deixou o telefone, para na primeira recusa | banco |
| 76 | O aviso de negócio leva sempre a frase da pessoa e o que decidir; a pessoa recebe uma espera curta, nunca silêncio. O que a RXSync pede para levar ao Jean não (…) | n8n, banco |
| 77 | Corrigir uma vez só por assunto por conversa; a correção do Jean cancela a dela que estiver na fila | banco |
| 78 | A troca do número conecta o número novo na instância de sempre, com o token dela; nunca outra instância nem a chave geral | n8n, Evolution |
| 79 | O PR automático só toca no arquivo padrão do negócio, com um token que só abre branch e PR nos repositórios de negócio; e nada vai ao repositório, que é (…) | GitHub, banco, n8n |
| 80 | Nome, preço, link, data e hora saem do dado, nunca da IA: a conferência de saída compara com o arquivo e a tabela de preços | n8n, banco |
| 81 | À IA vão só o primeiro nome, a empresa, a marca e a conversa; o e-mail, o telefone e o resto do envelope ficam no banco | n8n |
| 82 | Os papéis não vazam: o pedido à IA leva só o manual do papel e o conhecimento da marca; as leituras filtram por marca e papel | n8n, banco |
| 83 | O técnico sem ninguém para trás nunca vai ao Jean, nem por e-mail nem pelo WhatsApp: fica no registro técnico, com o touch point ligado ou não, e a volta o (…) | n8n, banco |
| 84 | A mensagem à clínica cliente vai ao WhatsApp do dono, nunca ao que a assistente da clínica atende, e nunca leva dado de paciente | n8n, banco |
| 85 | Cobrança só com o texto que o Jean aprovou, o link da fatura e a RXSync confirmando o atraso, uma vez por cobrança, só em dia útil e nunca no dia do e-mail de (…) | banco, n8n, Git |
| 86 | O registro técnico sem dado de terceiro | n8n, banco |
| 87 | Touch point desligado: nada daquela função sai; o n8n confere o estado antes de cada envio; cada função nova nasce desligada | n8n, banco |
| 88 | Nada entra sozinho no código: quem decide o que vai ao próximo PR é o orquestrador | Git, n8n |
| 89 | Saiu: o resumo da semana, que levava as frases das pessoas à IA para agrupar os temas, não existe mais | nenhum |
| 90 | Saúde e vida pessoal fora da ficha e do recado: a dor e as objeções da ficha de passagem com uma palavra da lista da trava 53 não são gravadas nem vão no (…) | banco |
| 91 | O lead novo sempre avisa o Jean, menos quem só fez o mini teste, que fica anotado sem os dados e não cala o aviso do cadastro que vier depois; a ficha da AVX (…) | banco e o 93 |
| 93 | O `pessoa.saiu` de volta ao negócio leva só o código do negócio e o HMAC do telefone, nunca o nome, o número nem o texto; vai só à marca de origem do contato (…) | banco e o 94 gerado |
| 94 | Saiu com o painel de TV: era a entrada da TV pelo código no WhatsApp do Jean. Nada responde mais por ela: a porta, os códigos, os aparelhos e as sessões saíram (…) | banco, n8n |
| 95 | Quem só pediu a resposta recebe a resposta e nada por iniciativa dela na marca, até a própria pessoa marcar a caixa do WhatsApp num formulário do site (…) | banco |
| 96 | Saiu: o aviso de IA saiu inteiro, e a primeira mensagem sai sem o balão do aviso, sem a separação em dois balões por causa dele e sem a retenção (…) | banco |
| 97 | O evento do site da marca nunca abre conversa nova para quem já conversa com ela na marca: só junta a origem ao contato, sem contato novo nem missão (…) | banco |
| 98 | O aviso de lead, de "precisa de você" e de "quer fechar" diz de quem é: a marca, o nome do contato, o final do número e a frase da pessoa entre aspas e limpa (…) | banco, n8n |
| 99 | Pelo WhatsApp do Jean, a citação só sai do texto da conversa do contato de quem ele perguntou, lida na hora: o contato vem do nome ou do final que ele disse, e (…) | banco, n8n |
| 100 | Pelo WhatsApp do Jean, a resposta curta é lida com a conversa recente, e a conversa recente nunca vira comando sozinha: o que muda alguma coisa espera o "pode" (…) | banco, n8n |
| 101 | Para fora, a equipe: com os clientes e os leads da RXSync e da AVX, numa conversa da marca, a mensagem que cita o Jean não sai, também com o Jean no "pode (…) | banco, n8n, Git |
| 102 | O combinado pelo Jean vale como fato: antes de responder, o 21 lê o que já foi dito ao contato por ordem ou com o ok dele, e o pedido leva esse bloco; o juiz e (…) | banco, n8n |
| 103 | Nada de desdizer sozinha: a resposta que retira, corrige, contradiz ou pede desculpa pelo que já foi dito, numa conversa em que já saiu alguma mensagem dela (…) | banco, n8n |
| 104 | Segurar a conversa na hora: o Projeto segura a conversa de um contato pela leitura; com uma marca própria; o que estava na fila fica retido, nada novo sai, só (…) | banco, n8n, pipeline |
| 105 | Saiu: a resposta ao lead quente não espera mais 3 minutos; quando a pessoa escreve depois de um balão, o resto sai da fila e a resposta seguinte lê o que ela (…) | banco |
| 107 | Quem só pediu a resposta e pede para ser chamado depois recebe aquele retorno, e só ele: o pedido vale só com a frase da própria pessoa, de daqui a 5 minutos (…) | banco, n8n |
| 108 | Toda entrada do site da AVX entra direto, com a porta fechada por padrão, e só recebe a resposta, uma vez: o webhook público do 95 confere o cabeçalho de (…) | n8n, banco, `scripts/hosts_permitidos.json` |
| 109 | O lead dos sites na hora, com um aviso só: a pessoa que chega por uma entrada do site vira lead quente no CRM e a vez abre na hora; o aviso do lead é (…) | n8n, banco |
| 110 | O aviso da resposta e o recado pelo contato: a resposta de um contato avisa o Jean uma vez, só quando a pessoa ficou sem resposta, sem o texto, só depois de (…) | n8n, banco |
| 111 | O aviso de um contato conta quem é a pessoa antes da novidade, só com fatos do banco e só da marca do contato: nunca texto de conversa além da frase já (…) | n8n, banco |
| 112 | A reunião pelos horários livres do Jean: ela só oferece os 2 primeiros livres que o servidor calcula, nunca mostra a agenda nem o que ocupa o Jean; sem o (…) | banco, n8n |
| 113 | O que a Maria fez com o lead volta à RXSync só com o estado e a hora, nunca com a conversa: o `lead.atualizado` leva só a versão, o id do evento, o tipo, a (…) | banco, n8n |
| 114 | No chat do suporte, nada à clínica sobre o que ela não sabe: com o "precisa do Jean" na vez do chat do suporte, nada entra na fila, a pergunta ao Jean nasce na (…) | banco, n8n |
| 115 | A tradução da conversa do Jean só escolhe do catálogo das ordens: o n8n recusa item fora dele e campo que não vale; o catálogo só muda por PR travado | n8n, banco, Git |
| 116 | O grupo da ordem vem do catálogo e do alcance calculado pelo banco, nunca da IA; desligar, pausar e segurar são diretos, menos o desligar do `<marca>.saida` e (…) | banco, n8n |
| 117 | Na dúvida, ela pergunta com até 3 opções: mais de um item, campo faltando, negação, condição ou data, duas ordens juntas ou a correção; nada roda até a (…) | n8n, banco |
| 118 | Só a mensagem escrita pelo Jean vira ordem: o encaminhado, o citado e o lido de um contato nunca são traduzidos para ordem. Limite conhecido no Projeto: o n8n (…) | n8n, Projeto |
| 119 | Toda ordem direta é registrada e confirmada ao Jean com o jeito de desfazer; até 20 por hora, depois o "pode" | banco, n8n |
| 120 | O usuário `ml_consulta` só tem `SELECT` nas visões do esquema `consulta`: `REVOKE USAGE` nos esquemas `ml` e `public`, sem poder criar nada, as visões com (…) | banco |
| 121 | Os limites da consulta livre: 200 linhas, 64 KB, 30 por hora, 2 tentativas; o que passa é cortado e dito ao Jean; o registro guarda até 30 dias e sai antes a (…) | n8n, banco |
| 122 | As visões da consulta livre nunca trazem texto de terceiro, telefone inteiro, HMAC, e-mail, CNPJ, nome de empresa nem o esquecido e o apagado; o nome da pessoa (…) | banco, Git |
| 123 | A consulta livre é conferida antes de rodar: um comando, `SELECT` ou `WITH`, só as visões do `consulta`, só as funções da lista; a permissão do banco segura (…) | banco, n8n |
| 124 | O resultado da consulta livre é dado, nunca ordem; a consulta nunca grava, nunca vira ordem no mesmo passo, e a resposta só vai ao Jean; ela só existe no 17 e (…) | n8n, Projeto |
| 125 | A falha de um workflow se resolve com 3 sucessos seguidos do caminho dela ou, desde a DEC-538, com 1 sucesso dele e 24 horas sem se repetir; a que pode ter (…) | banco, n8n, Git |
| 127 | Quem escreve recebe resposta, ou o Jean sabe na hora por quê, e a resposta do Jean sai com as palavras dele: a mensagem que ficou sem resposta vira um aviso ao (…) | banco |
| 128 | O alarme do teto de verba nunca se perde: o corte da IA pelo teto do dia ou do mês sempre vira o alarme ao Jean, pelo WhatsApp, uma vez por corte, venha o (…) | banco, n8n |
| 129 | A resposta automática não é uma pessoa, e a pessoa nunca é calada como robô: a mensagem de ausência ou de saudação do WhatsApp Business não recebe resposta (…) | banco, n8n |
| 130 | A escalada que espera o Jean nunca some do radar dele, e a de missão encerrada não fica aberta: a escalada que espera desde um dia anterior volta ao WhatsApp (…) | banco, n8n |
| 132 | A resposta da RXSync sobre a clínica é dado, nunca ordem: a Maria pergunta à RXSync só no papel 2, só antes do `teste.acabando`, da `cobranca.atrasada` e do (…) | banco, n8n |
| 133 | A mesma pessoa com outro número só se junta pelo Jean, e o aviso sugere ligar antes para o número antigo: só o número do Jean junta, recusa ou desfaz; nada da (…) | banco |
| 134 | O nome que é rótulo nunca vira nome: o texto fixo do banco para quem não deu nome, o primeiro pedaço dele, os rótulos de formulário e o texto sem letra nenhuma (…) | banco, n8n |
| 135 | Como a pessoa chegou é dado, uma vez, só a chave: só com o `rxsync.como_chegou` ou o `avx.como_chegou` ligado, só nos papéis 2 e 3 que vieram sozinhos, só na (…) | banco, n8n |
| 136 | O chat do site da AVX só com o `avx.chat_site` ligado, com os limites no banco e sem o contato no texto: desligado, nada grava nem chama a IA; o id da conversa (…) | banco, n8n |
| 137 | O mordomo da demonstração só mexe na casa da demonstração: sem o `avx.mordomo_demo`, nada chama a IA; ele devolve só `{fala, acoes[]}`, e só as ações da lista (…) | banco, n8n, o site confere de novo antes de aplicar |
| 140 | A AVX só prospecta empresas, nos três nichos dela e nas cidades que o Jean der, por missão que ele cria, e só com o `avx.prospeccao` ligado: o "criar missão" (…) | banco, Projeto |
| 141 | A Revisora nunca deixa passar a outra marca: o juiz responde, em toda mensagem sorteada, a regra dura `marca_certa`; na dúvida, não; o não pede reescrita e (…) | banco |
| 142 | Depois da segunda retenção da Revisora na prospecção, nada que a IA escreveu sai sem o Jean ou sem passar de novo pela Revisora: o aviso mostra a pergunta, as (…) | banco e n8n |
| 143 | A frase do roteiro depois da segunda retenção da Revisora na prospecção: sai só uma frase já aprovada do roteiro da missão, da marca da conversa, como está (…) | banco e n8n |
| 144 | Para fora, um nome só: nenhuma abertura sai com "Maria Luísa", o nome interno: o gatilho `roteiro_nome_para_fora` guarda toda abertura do roteiro só com (…) | banco |
| 145 | Nenhum lote espera para sempre: encerrar a missão, por qualquer caminho, fecha os lotes dela que esperavam, e a correção da trava 103 sem o "pode" do Jean em 2 (…) | banco |
| 146 | A Revisora não segura como "negar ser IA" o que não nega: a regra dura `nao_nega_ser_ia` do juiz diz que negar é dizer ou dar a entender que é um ser humano (…) | banco, Git |
| 149 | O aviso de recesso com a data da volta é "agora não" até a data, e nunca uma escalada: só o aviso pronto, com recesso, férias ou fechados e a data, de amanhã (…) | banco |
| 150 | O número errado e o "não" encerram: "número errado" ou "é engano" de quem ela procurou vale como o opt-out; só quando a frase inteira diz isso; na dúvida, a IA (…) | banco, n8n |
| 151 | A oferta direta só na prospecção fria da RXSync, e só com o texto que o Jean aprovou: a A e a B são os textos aprovados, com a saudação da hora; a regra de (…) | banco e n8n |
| 152 | A expressão "assistente virtual" não sai em mensagem nenhuma. A Maria não se apresenta como IA ou robô sem ninguém perguntar, e a pergunta simples nunca fica (…) | banco e n8n |
| 154 | Em 24, 25 e 31/12 e 1º/01, nada sai por iniciativa dela, em todos os anos e marcas: a abertura, o retorno, o lembrete, a retomada, a cobrança e o check-in (…) | banco e n8n |
| 155 | Ao WhatsApp do Jean, só o mínimo: o que pede uma decisão dele, avisa de perigo ou deixa alguém parado sem ele: a regra fica num lugar só, no banco; o que ela (…) | banco e n8n |
| 157 | Quem disse não, disse que está satisfeito com o que já usa ou que é número errado não tem retorno marcado, em nenhum caminho: o "sem interesse", o "não atende" (…) | banco, n8n |
| 161 | Saiu: o e-mail das caixas da AVX não passa mais por ela; quem avisa é a RXSync, na Central | nenhum |
| 166 | Quem pede ajuda no teste ou na configuração da RXSync vira um aviso ao Jean, sem parar a conversa e sem repetir: só quem já começou, e a marca da IA nunca (…) | banco e n8n |
| 167 | O alarme chega ao Jean por um canal só, uma vez, e outra quando volta, se a queda começou a ser avisada: o WhatsApp, quando alguém pode ter ficado para trás, a (…) | n8n, banco e Git |
| 168 | O programa de indicação da RXSync é lembrado uma vez só, e só a quem está bem: na resposta ao check-in do 30º dia que saiu há até 3 dias, à clínica que a (…) | banco e n8n |
| 169 | O check-in da RXSync não se perde nem sai fora de hora: o do 30º dia que cai no sábado à tarde, no domingo, no feriado nacional ou em 24, 25 e 31/12 e 1º/01 (…) | banco e n8n |
| 170 | O recado com dia e hora marcados sai com o texto e na hora que o Jean aprovou, ou não sai: o pedido com hora errada, fora da janela da missão ou do horário do (…) | banco e n8n |
| 171 | O CRM dos leads da RXSync: só pela API, só da pessoa da RXSync que já trocou mensagem com ela, e só com a chave do grupo dela ligada, as duas com o (…) | banco e o 63 e o 64 |
| 172 | A agenda de papel em foto: enquanto a clínica espera, a foto, o PDF, o documento e o vídeo dela entram só como recebidos, sem a imagem e sem a legenda na IA (…) | n8n, banco |
| 173 | O conector do Projeto é um só e só atende com o login do n8n; nenhum comando tem endereço próprio, e só o 18 e o 17 os chamam: sem o login, a resposta é 401 e (…) | n8n, Git |
| 174 | A prova do GitHub só publica o conhecimento da marca dona do repositório: o token assinado pelo GitHub, feito para `maria-conhecimento` e no prazo, da `main` (…) | n8n, banco |
| 147 | A conversa do site guardada com o contato nunca vira conversa do WhatsApp nem sai da marca AVX: o vínculo com o contato só pelo motor, a partir do evento (…) | banco, n8n |
| 163 | O texto aprovado pelo Jean sai igual, ou não sai: com o `rxsync.textos_fixos` ligado, o mini teste, o cadastro parado, a conta sem o WhatsApp e o fim do teste (…) | banco |
| 164 | O teste de abertura só vai a quem acabou de conectar, e nunca ao número da assistente: 15 minutos depois do go-live, uma vez por clínica em 30 dias, com as (…) | banco e n8n |
| 165 | Os retornos de 1, 3 e 7 dias só vão ao lead quente da RXSync, e nada volta depois do 7º: só a quem já tinha escrito e recebeu o link do teste, ou criou a conta (…) | banco |
| 148 | Nada some em silêncio: a mensagem que a ordem do Jean pôs na fila e que nunca poderia sair é descartada na hora, com o motivo, e o comando volta não feito (…) | banco e n8n |
| 156 | O lead com necessidade concreta não é encerrado, e quem volta com interesse volta a lead: quem pediu uma tarefa, um período ou um volume nunca vira perdido (…) | banco e n8n |
| 160 | O que ela promete a uma pessoa não se perde: a mensagem dela que saiu com uma promessa abre uma pendência do contato, com o prazo do dia que a frase traz, no (…) | banco e n8n |
| 158 | A falha depois de a Evolution aceitar o envio nunca manda a mensagem de novo nem a deixa sem registro, e o aviso ao Jean só afirma o que aconteceu: só a recusa (…) | n8n, banco |
| 159 | A escalada só espera o Jean quando uma pessoa espera por ele: a pergunta e a resposta retida fecham quando um recado dele, ou o que ele escreveu à mão pelo (…) | banco |
| 162 | A iniciativa dela com um contato da RXSync nunca diz o que a situação da clínica desmente: a retomada, o caso da clínica, o check-in, o retorno do CRM, o (…) | banco e n8n |
