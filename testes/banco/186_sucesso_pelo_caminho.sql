-- Teste: o sucesso conta só para a falha aberta cujo nó rodou nessa execução (DEC-412, trava 125). Dados inventados.
-- Os cenários: o caminho diário que falha enquanto o outro gatilho dá certo nunca fecha; o subworkflow chamado por
-- vários lugares; o webhook com uma ação quebrada; a falha sem nó; o sinal antigo; a lista ruim; o nó fora de qualquer
-- caminho até o sinal (o "Parar com alerta" do 95, o "Devolver o resultado").
BEGIN;
DO $t$
DECLARE n integer;
BEGIN
  DELETE FROM ml.falhas;

  -- 1. Dois gatilhos (o 31: de hora em hora e de 10 em 10 minutos): o caminho de hora em hora falha no "Montar o resumo"
  -- e o de 10 minutos roda bem o dia inteiro. Nunca fecha.
  PERFORM ml.registrar_falha('31 - Avisos - Resumo', 'Montar o resumo', 'Erro:500');
  FOR i IN 1..12 LOOP
    PERFORM ml.marcar_sucesso(31::smallint, 'dez-' || i, '["De 10 em 10 minutos","Ler o que mudou","Avisar o que mudou"]');
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'o outro gatilho fechou a falha do diário';
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '31 - %' AND resolvida_em IS NULL) = 0, 'o outro gatilho contou';
  -- O caminho dela roda bem 3 vezes: fecha, uma vez, com o nó. A do 31 avisa o Jean (DEC-582), e por isso espera 1 hora sem se repetir (DEC-538).
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours' WHERE workflow_nome LIKE '31 - %' AND resolvida_em IS NULL;
  FOR i IN 1..3 LOOP
    PERFORM ml.marcar_sucesso(31::smallint, 'hora-' || i, '["De hora em hora","Montar o resumo","Mandar o resumo"]');
  END LOOP;
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe = '31 - Avisos - Resumo (Erro:500) no nó Montar o resumo';
  ASSERT n = 1, 'o caminho dela não fechou';

  -- 2. O subworkflow (o 22, chamado pelo 21 e de minuto em minuto): falha no "Mandar a mídia" (o pedaço da mídia); os
  -- chamados só de texto rodam bem, mas não passam por ele. Só a mídia que vai bem fecha.
  PERFORM ml.registrar_falha('22 - Conversas - Enviar', 'Mandar a mídia', 'NodeApiError:400');
  PERFORM ml.marcar_sucesso(22::smallint, 's-1', '["Enviar agora","Mandar o texto"]');
  PERFORM ml.marcar_sucesso(22::smallint, 's-2', '["A cada minuto","Mandar o texto"]');
  PERFORM ml.marcar_sucesso(22::smallint, 's-3', '["Enviar agora","Mandar o texto"]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '22 - %'), 'o texto fechou a falha da mídia';
  -- Uma mídia vai bem e a falha volta no meio: zera; depois 3 seguidas fecham.
  PERFORM ml.marcar_sucesso(22::smallint, 's-4', '["Enviar agora","Mandar a mídia"]');
  PERFORM ml.registrar_falha('22 - Conversas - Enviar', 'Mandar a mídia', 'NodeApiError:400');
  PERFORM ml.marcar_sucesso(22::smallint, 's-5', '["A cada minuto","Mandar a mídia"]');
  PERFORM ml.marcar_sucesso(22::smallint, 's-6', '["Enviar agora","Mandar a mídia"]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '22 - %'), 'fechou com 2 depois da falha';
  -- A que pode ter deixado alguém para trás espera 1 hora sem se repetir (DEC-538, teste 287).
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours' WHERE resolvida_em IS NULL;
  PERFORM ml.marcar_sucesso(22::smallint, 's-7', '["Enviar agora","Mandar a mídia"]');
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '22 - %' AND v.evento = 'falha_voltou') = 1, 'não fechou com 3 da mídia';

  -- 3. O webhook de muitas ações (o 20): a ação do áudio quebrada ("Transcrever o áudio") e as de texto boas. Duas falhas
  -- abertas no mesmo workflow, cada uma com o caminho dela: a do texto fecha, a do áudio fica.
  PERFORM ml.registrar_falha('20 - Conversas - Receber mensagem', 'Transcrever o áudio', 'NodeApiError:500');
  PERFORM ml.registrar_falha('20 - Conversas - Receber mensagem', 'Gravar a mensagem', 'NodeApiError:503');
  FOR i IN 1..5 LOOP
    PERFORM ml.marcar_sucesso(20::smallint, 'w-' || i, '["Receber da Evolution","Gravar a mensagem","Chamar o 21"]');
  END LOOP;
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours' WHERE resolvida_em IS NULL;
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe LIKE '20 - %Gravar a mensagem') = 1, 'a do texto não fechou';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND no = 'Transcrever o áudio' AND resolvida_em IS NULL), 'o texto fechou a do áudio';
  -- A mesma execução que passa pelo sinal por dois caminhos (o primeiro sem o nó, o segundo com) conta uma vez.
  PERFORM ml.marcar_sucesso(20::smallint, 'w-9', '["Receber da Evolution"]');
  PERFORM ml.marcar_sucesso(20::smallint, 'w-9', '["Receber da Evolution","Transcrever o áudio"]');
  PERFORM ml.marcar_sucesso(20::smallint, 'w-9', '["Receber da Evolution","Transcrever o áudio"]');
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND resolvida_em IS NULL) = 1, 'a mesma execução contou duas vezes';

  -- 4. A falha sem nó (o erro antes de qualquer nó) conta pelo workflow, como antes: não há caminho com que comparar.
  PERFORM ml.registrar_falha('41 - Parecer - Vigiar prazos', '', 'Erro');
  PERFORM ml.marcar_sucesso(41::smallint, 'p-1', '["Todo dia"]');
  -- O sinal antigo (sem os nós), enquanto a publicação não troca: conta só para a sem nó.
  PERFORM ml.marcar_sucesso(41::smallint, 'p-2', '{}');
  PERFORM ml.marcar_sucesso(20::smallint, 'w-10', '{}');
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '41 - %' AND resolvida_em IS NULL) = 2, 'a sem nó não contou pelo workflow';
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND resolvida_em IS NULL) = 1, 'o sinal antigo contou para a falha de um caminho';
  -- A lista ruim não quebra o sinal (o workflow segue) e só conta para a sem nó.
  PERFORM ml.marcar_sucesso(41::smallint, 'p-3', 'isto não é json');
  PERFORM ml.marcar_sucesso(20::smallint, 'w-11', '{"no":"Transcrever o áudio"}');
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '41 - %' AND resolvida_em IS NULL) = 3, 'a lista ruim quebrou a sem nó';
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND resolvida_em IS NULL) = 1, 'a lista ruim contou';
  -- O sucesso de outro workflow com o mesmo nome de nó não conta.
  PERFORM ml.marcar_sucesso(21::smallint, 'o-1', '["Transcrever o áudio"]');
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND resolvida_em IS NULL) = 1, 'o outro workflow contou';

  -- 5. O nó fora de qualquer caminho até o sinal (DEC-412): o "Parar com alerta" do 95 e o "Devolver o resultado" de
  -- depois do sinal nunca entram nos que rodaram até ele; vêm na lista fixa "fora", e a falha deles conta pelo workflow. A que
  -- pode ter perdido alguém, como a do 95, só com o nó de prova (DEC-538).
  PERFORM ml.registrar_falha('95 - API - Ficha do site da AVX', 'Parar com alerta (gravar)', 'NodeOperationError');
  PERFORM ml.registrar_falha('25 - Conversas - Falar com a Evolution', 'Devolver o resultado', 'Erro');
  FOR i IN 1..2 LOOP
    PERFORM ml.marcar_sucesso(95::smallint, 'f-' || i, '{"rodaram":["Receber a ficha","Gravar a ficha"],"fora":["Parar com alerta (gravar)"]}');
    PERFORM ml.marcar_sucesso(25::smallint, 'e-' || i, '{"rodaram":["Receber o pedido","Mandar"],"fora":["Devolver o resultado"]}');
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe ~ '^(95|25) - '), 'fechou com 2';
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours' WHERE resolvida_em IS NULL;
  PERFORM ml.marcar_sucesso(95::smallint, 'f-3', '{"rodaram":["Conferir a ficha","Gravar a ficha"],"fora":["Parar com alerta (gravar)"]}');
  PERFORM ml.marcar_sucesso(25::smallint, 'e-3', '{"rodaram":["Receber o pedido"],"fora":["Devolver o resultado"]}');
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND (v.detalhe LIKE '95 - %Parar com alerta (gravar)' OR v.detalhe LIKE '25 - %Devolver o resultado')) = 2, 'o fora do caminho não fechou com 3 do workflow';
  -- O "fora" de um workflow não vale para a falha do caminho de outro nó: a do áudio do 20 continua esperando o nó dela.
  PERFORM ml.marcar_sucesso(20::smallint, 'w-20', '{"rodaram":["Receber da Evolution"],"fora":["Parar com alerta"]}');
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND resolvida_em IS NULL) = 1, 'o fora contou para a falha de um caminho';

  -- A conta guarda só os ids das execuções.
  ASSERT (SELECT bool_and(sucessos_execucoes ~ '^[A-Za-z0-9,-]{0,124}$') FROM ml.falhas), 'o sinal guardou outra coisa';
END
$t$;
ROLLBACK;
