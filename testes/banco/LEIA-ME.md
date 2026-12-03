# Testes do banco

Um teste por trava que o banco segura (DEC-040, passo 6 do plano da Fase 2). Para quem muda um `sql/` e para o revisor.
Rodam num Postgres de teste, **nunca no banco de verdade**: a Action "Testar o banco" em todo PR que mexe em `sql/` ou
aqui, ou no computador com `PGHOST=... PGPORT=... PGUSER=postgres bash scripts/testar_banco.sh` (apaga e recria o banco
`ml` daquele Postgres).

- O script monta o banco igual ao passo 1.1 do plano (o `ml_n8n` dono, o `ml_leitura`, o esquema `ml`), aplica os
  `sql/` em ordem e aplica de novo (todo arquivo pode rodar de novo).
- Cada arquivo `NN_assunto.sql` roda como o `ml_n8n`, dentro de uma transação desfeita no fim (`BEGIN` e `ROLLBACK`).
  O `90_dados_para_leitura.sql` grava os dados que o `leitura_01.sql` lê como o `ml_leitura`.
- **Dados inventados:** os testes usam telefone, CPF e CNPJ inventados para conferir as travas. Todo arquivo diz
  "Dados inventados" na primeira linha; só assim o `verificar.mjs` os aceita (DEC-075). Nunca um dado de verdade.
- Trava nova no banco entra com o teste dela, no mesmo PR.

| Teste | O que confere |
| --- | --- |
| `01_limites_fixos.sql` | A conferência de saída: emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do "em nome de quem", dado do Jean fora da "pode dizer"; a mensagem comum passa (travas 3 a 6) |
| `02_entrada.sql` | As 4 conferências fixas de entrada, com o "PARE" sozinho e sem pegar "eu ia" nem o "não" sozinho; um texto de injeção não muda nada (travas 1, 3, 4, 5) |
| `03_numero.sql` | A forma única do número: celular com e sem o 9, com e sem o 55, o fixo, o de fora (trava 1) |
| `04_criar_missao.sql` | As recusas do "criar missão" (briefing, origem, horário, a janela que não vale, número de conversa, grupo, bloqueio, lista, missão ativa) e o "aprovar lote" pelo número do lote (travas 1, 2, 7, 9, 18, 21, 24, 28; DEC-170) |
| `05_envio.sql` | A liberação de cada envio: o número fora, o lote não liberado, o "parar tudo", o horário, a pausa, a lista; o encerramento com o agradecimento (travas 1, 2, 7, 12, 13, 28) |
| `06_opt_out.sql` | O opt-out na hora e para sempre, também no grupo; a confirmação só com o número no ar (travas 1, 13, 21) |
| `07_nao_responder.sql` | A lista dos que ela não responde: recusa o número do Jean, soma a contagem, o bloqueio vale depois de tirar (trava 28) |
| `09_limpeza.sql` | Os 6 meses: o texto, os campos, o parecer, o número e a pessoa física saem; o bloqueio fica (DEC-025, DEC-031) |
| `10_reserva.sql` | O gasto em números, sem o aviso dos 80% (DEC-161); o aviso de que a OpenAI respondeu no lugar do Claude, uma vez por dia (DEC-160); a reserva e a parada avisam uma vez (DEC-069) |
| `11_falhas_e_parecer.sql` | A falha aberta avisa uma vez; a citação do parecer com até 200 letras (DEC-038, trava 10) |
| `12_avisos.sql` | O canal do aviso (e-mail com o número fora, WhatsApp no ar, mesmo com o "parar tudo"), o aviso anotado só com um evento fixo, o número que só cai na segunda falta de resposta seguida e as mensagens sem resposta da IA em ordem (DEC-069, DEC-078) |
| `13_comandos.sql` | Os comandos 10 e 12 com a mensagem do lote na fila e as recusas que o Projeto lê (DEC-080) |
| `14_conversas.sql` | As conversas, do que chega ao que sai: o 20, o 21, o 22 e o 23 (DEC-083) |
| `15_ordens_e_reserva.sql` | A reserva ligada até a chave do Claude, as mensagens sem resposta de volta à IA e as ordens do Jean (DEC-084, DEC-085) |
| `16_parecer.sql` | O pedir parecer (o 14) e os dados do parecer (o 40): a IA só lê os campos e a comparação; as citações vão à parte (DEC-087) |
| `17_prazos_e_resumo.sql` | Os prazos (o 41), o resumo (o 31) e a preferência de aviso (o 30) (DEC-088) |
| `18_janela_e_digitando.sql` | A iniciativa (o lote, o lembrete) espera a janela e o horário; a resposta e a resposta fixa saem fora deles, mas não com a missão pausada nem com o "parar tudo"; a resposta presa volta para a frente da fila, mas não a que está sendo enviada; duas do mesmo contato na mesma rodada, na ordem; o lembrete que perdeu a corrida não entra; o tempo do "digitando..." (4, 8 e 20 segundos); o "mudar janela": a missão que não existe, as janelas que não valem, a encerrada, a fila reavaliada (trava 2, trava 29, DEC-093, DEC-094) |
| `19_ordens_na_hora.sql` | Os sinais (dois-pontos, travessão, meia-risca, aspas angulares e reticências saem; a hora e o endereço ficam); o recado e o agradecimento fora da janela, o recado liberado com "aprovar antes" e saindo com a missão pausada ou com o parecer pronto; a rodada nova esperando; o texto limpo gravado; os envios da ordem (enviada, saindo, esperando o número); o recado repetido recusado, já enviado ou ainda na fila; a segunda do contato esperando a primeira que falhou; o "pode" sem código (a última, uma vez, a vencida, a descartada por outra mensagem, liga e desliga de novo, a repetida); o recado repetido descartado (travas 29, 35 e 36; DEC-097 a DEC-099) |
| `20_prospeccao.sql` | A prospecção: o briefing (o negócio, o nicho, o ritmo, o papel; a conferência da saída na abertura, que saiu pela DEC-177), o roteiro na versão 1 e na 2, as duas aberturas divididas, uma a frio por rodada, o limite do dia, o intervalo e a data de parar, a resposta fixa com o negócio, os estados (interessado, lead que não rebaixa, sem interesse), os números por versão, o lead e a preferência de aviso, quem disse não fora por 6 meses, o nome da missão e o 41 sem parecer de prospecção (travas 30, 31, 32 e 37; DEC-101 a DEC-106) |
| `21_busca.sql` | A busca guardada só com os campos fixos; "pega as primeiras" sem busca, sem roteiro, só com WhatsApp, na ordem, com a origem e a base legal, na última versão do roteiro e na quantidade pedida; a busca de mais de 24 horas não serve, e a de 7 dias sai (trava 38; DEC-109) |
| `22_secretaria.sql` | Desligada, quem escreve de fora não é atendido; ligar (uma só), atender a qualquer hora com a origem, não num grupo, a resposta fixa, os estados dela; o recado de até 200 letras, sem aviso duplicado, o urgente, a preferência e a marca na leitura; os 7 dias e o contato que reabre; o contato de missão fica nela; pausada, nada (trava 39; DEC-110) |
| `23_lembretes_e_agenda.sql` | O lembrete (sem texto, no passado, sem hora; na hora, uma vez só; sai em 30 dias); a agenda só pelo Projeto: a marcação saiu do banco, o pedido de horário é recado, e o recado do Jean na secretária sai na hora (a rodada nova, não) (trava 40; DEC-111, DEC-114) |
| `24_teto_de_respostas.sql` | 40 mensagens seguidas recebem só 20 respostas; o aviso sai uma vez; a resposta fixa e a da IA também param; a saída vale acima do teto; o teto libera depois de uma hora e segura 60 no dia (trava 41; DEC-115) |
| `25_palavras_fixas.sql` | Cada frase da revisão: as saídas que passavam, os falsos positivos, o \"é IA\" na entrada, o fechar e o se dizer humana na saída; os sinais da IA (o compromisso retém, a pergunta força a resposta fixa, a saída só bloqueia) (travas 1, 3 e 5; DEC-118) |
| `26_emojis_e_sinais.sql` | Os emojis que passavam (⌚ ⏰ ™ © ‼) e os sinais que passavam (― ‒ ： ‹ ›); o Toada na lista fechada (travas 4, 6 e 36; DEC-119) |
| `27_envio_e_lid.sql` | A mensagem marcada antes de ir à Evolution não sai duas vezes; enviada com o id e o LID; a recusa volta à fila, a terceira retém, o tempo esgotado e a presa viram envio incerto; o LID casa com o contato e o PARE dele vale; o aviso sem o número uma vez por dia (travas 1 e 35; DEC-120) |
| `28_nome_de_terceiro.sql` | O nome que veio de pesquisa vem marcado na leitura; o que o Jean indicou, não (trava 23; DEC-121) |
| `29_mensagens_seguidas.sql` | Os pedaços seguidos do Jean: só o último junta, na ordem, uma vez; o pedaço órfão não entra; com os contatos, só a mais nova responde, e a foto logo antes de um texto responde pelos dois (DEC-122) |
| `30_sim_e_ajuste.sql` | O ajuste lê a ordem sem descartá-la e a refeita toma o lugar dela; o "não" recusa; a vencida não conta (DEC-124) |
| `31_recado_avulso.sql` | O recado a um número novo: sem a secretária não sai; com ela, a origem e a fila; o bloqueado, a lista e outra missão recusados (DEC-125) |
| `32_tom.sql` | O guia de tom: o estilo novo passa, o molde sai, o proibido continua retido; as mensagens separadas, os sinais, a parte retida, a resposta velha e o teto pela vez de responder (DEC-127) |
| `33_vendas.sql` | A conferência de venda (o preço da tabela da RXSync, o desconto, o valor da AVX, a comissão, os claims), a ficha de passagem e os manuais de venda na conversa (DEC-128 a DEC-137) |
| `34_tempo.sql` | A conversa que vai à IA com o momento exato de cada mensagem (DEC-139) |
| `35_quem_volta.sql` | Quem volta sem ter conversado com ela na missão (desde a DEC-178): o aviso sem a secretária, o histórico com ela, o opt-out e os 6 meses (DEC-140) |
| `36_indicacao.sql` | Quem chega por indicação: a origem uma vez só, o negócio só com a indicação e sem troca, os manuais, o lead, a ficha e a conferência de venda na fila (DEC-141) |
| `37_esquecer.sql` | Esquece o fulano: o pedido e o "ver" não apagam; apaga o "pode" à ordem ou o "apagar" do Projeto, uma vez, com o final do número (`contato_nao_confere`); a ordem usada só com "feito"; o que apaga e o que fica; o agradecimento; a limpeza (DEC-142, DEC-170) |
| `38_conversas.sql` | A revisão das conversas: a pausada guardada, a fixa nos 9 segundos, a resposta velha, o lembrete, o parar tudo na hora de mandar, a parte 2, o agradecimento, a limpeza da secretária (DEC-145) |
| `39_palavras.sql` | As palavras fixas e as conferências com as frases da revisão ampla (DEC-146) |
| `40_ordens.sql` | O "não" do WhatsApp recusa a ordem que espera, a de esquecer também, e ninguém é apagado (DEC-147, DEC-170) |
| `41_terceiros.sql` | As condições e o parecer marcados, o esquecido fora da "Ler estado" (DEC-148) |
| `42_sim_fraco.sql` | O sim fraco só depois do "Pode?": outra mensagem do 17 ou um aviso pelo WhatsApp faz ela perguntar de novo; o e-mail não conta (DEC-154) |
| `43_falhas_e_comandos.sql` | A falha que continua avisa a cada 6 horas e a que não se repete há 6 horas voltou a funcionar, com a folga de 5 minutos; a do 30 fecha sem aviso (DEC-162); mais de 20 comandos numa hora avisam uma vez por hora (DEC-163) |
| `44_missoes.sql` | A prospecção sem manual recusada (DEC-164); a missão parada há 5 dias e o "encerro?" a cada 5 dias, sem a secretária nem a encerrada (DEC-165); o lembrete sai sozinho com "aprovar antes" (DEC-166) |
| `45_proximas.sql` | "As próximas" da busca começam de onde ela parou; a busca só anda quando a prospecção abre, só para a frente, e avisa quando acabou (DEC-167) |
| `46_fotos.sql` | Até 3 fotos da mesma sequência, na ordem; a foto fica só até a resposta: só de contato, só imagem, até 3, apagada ao ler, a velha fora, e sai com a mensagem (DEC-168) |
| `47_recado_pelo_projeto.sql` | O recado avulso a um número novo também pelo Projeto, com o detalhe da origem dizendo por onde o Jean pediu, e o número de conversa recusado pelo Projeto (DEC-169) |
| `48_sem_codigos.sql` | Nenhum código de confirmação: as funções do código saíram, as colunas antigas vazias, o lote aprovado pelo número (o que já foi decidido, o que nasceu liberado e o vazio, recusados), o esquecer pelo "pode", com o final, e a ordem usada só com "feito" (DEC-170) |
| `49_esquecer_sim_forte.sql` | O esquecer só com o sim forte: o sim fraco e o joinha, mesmo logo depois do "Pode?", devolvem `so_sim_forte` e a ordem espera; os outros comandos seguem com o sim fraco (DEC-171) |
| `50_fiquei_fora.sql` | Ela percebe, na volta, que ficou fora do ar: a primeira rodada e a de minuto em minuto não avisam; 15 minutos ou mais avisam, uma vez, com o começo e o fim em Brasília (DEC-172) |
| `51_tempo_de_pessoa.sql` | O silêncio de 40 a 55 segundos (de 55 a 63 com áudio); a resposta que não saiu dá lugar à nova, menos a que está saindo e a parte de uma que já saiu; o tempo de pessoa, com as partes juntas, e a fila que espera por ele (DEC-173) |
| `52_registro_do_preco.sql` | O preço a confirmar não entra; o claro entra com o que cobre e o frete; a proposta corrigida sai e o contato volta a "respondeu"; a fora do pedido fica fora do menor preço; quem não atende fica inativo, com o motivo, fora da comparação, e a resposta dela sai (DEC-175) |
| `53_fila_depois_da_pausa.sql` | A volta da pausa anota a hora; a resposta escrita antes dela volta ao 21 (reescrever) ou, com uma resposta nova escrita depois, só sai da fila; a resposta escrita depois da volta sai normal (DEC-176) |
| `54_depois_da_missao.sql` | Quem volta depois da missão: não cai na secretária, uma resposta com a marca que sai com a missão encerrada, a cortesia depois sem resposta, o novo que só avisa o Jean (sem preço, estado, recado nem ficha), o fechar fixo, e quem saiu, o esquecido, os 6 meses e quem nunca conversou com ela fora (DEC-178) |
| `55_crm_base.sql` | A base do CRM: o mesmo número é a mesma pessoa (também na secretária), o grupo sem pessoa, a cotação do fornecedor, a etapa só para a frente, o que o Jean decidiu, quem conversou nos 6 meses e a mesma empresa de fora, o tipo do negócio novo, o "pare", o "esquecer" e a limpeza (DEC-180 a DEC-191, travas 48 a 51) |
| `56_crm_carga.sql` | A carga do 051 roda de novo com dois números no mesmo LID (o LID fica com um só) e o "pare" apaga também a pessoa ligada pelo LID (DEC-181, trava 49) |
| `57_crm_retornos.sql` | Os retornos e o acompanhamento: a cadência, o fim antes e depois do lead, a pessoa que escreve, o que segura (a pausa, o parar tudo, o parado, a janela, o teto de 10), o retorno na janela e no ritmo (menos o "parar em"), o retorno velho, o "agora não" com data, o acompanhamento depois da missão, a ficha que marca a reunião, o retorno a frio e o briefing (DEC-182 a DEC-184, DEC-189, DEC-192, travas 47 e 52) |
| `58_crm_retornos_revisao.sql` | Os casos da revisão dos retornos: o retorno em partes conta uma vez, o perdido sem resposta volta a interessado quando a pessoa escreve, o segundo retorno do "agora não" não sai logo depois do primeiro, o retorno velho não muda a parte que já saiu e quem espera o Jean não recebe retorno (DEC-182, DEC-189, trava 52) |
| `59_crm_jean_conta.sql` | O "atualizar o CRM": acha a pessoa pelo nome, pelo final e pelo id, e com nenhuma ou várias não grava nem cria pessoa; o ganho, a perda com motivo, a proposta que começa o retorno, o "agora não" com data, a reunião com data, o próximo passo, as notas (sem dado sensível, até 5), parar e voltar os retornos, pausar e voltar todos, a mesma empresa; nenhuma mensagem sai (DEC-185, trava 53) |
| `60_crm_leitura.sql` | A leitura do CRM e as perguntas dela: a temperatura; o resumo por tipo (as etapas, as quentes primeiro, os passos do Jean, as perguntas sem resposta, o "agora não" de 90 dias, os ganhos e as perdas de 30 dias, as cotações do fornecedor) e o retrato de uma pessoa, sem gravar nada; as perguntas do dia só em dia útil, até 3, cada uma uma vez, respondidas pelo comando 60; nenhuma mensagem sai (DEC-185, DEC-187, DEC-189, DEC-190, trava 54) |
| `leitura_02_crm.sql` | O `ml_leitura` lê o CRM pela `ler_crm` e não roda as perguntas do dia, o comando 60 nem as funções de dentro (DEC-185, trava 54) |
| `leitura_01.sql` | O `ml_leitura` só roda as duas leituras: nenhuma tabela, nenhuma outra função; a "Ler estado" sem texto, bloqueio, telefone inteiro nem código nenhum; cada mensagem marcada (DEC-066, travas 9 e 23) |
