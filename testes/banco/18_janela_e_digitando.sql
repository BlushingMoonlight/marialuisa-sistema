-- Teste: a janela só limita a iniciativa dela, o tempo do "digitando..." e o "mudar janela" (DEC-093, DEC-094). Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('janela1', 'UTF8')), 'hex');
  amanha jsonb := jsonb_build_array(((extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int) % 7) + 1);
  r jsonb; m bigint; k bigint; l bigint; ini bigint; resp bigint; fixa bigint; lembrete bigint; n integer;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- A janela da missão é só amanhã: agora, ela está fora da janela.
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','a AVX','aprovar_antes',false,
         'janela', jsonb_build_object('dias', amanha, 'inicio', '08:00', 'fim', '18:00')),
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-7801','numero_hmac',hx,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint; l := (r->>'lote_id')::bigint;
  ASSERT m IS NOT NULL, 'missão não criada: ' || r::text;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;

  -- 1. A iniciativa (a primeira mensagem, de lote) espera a janela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k, hx, l, 'saida', 'Oi', 'na_fila') RETURNING id INTO ini;
  ASSERT ml.liberar_envio(ini)->>'motivo' = 'fora_do_horario', 'a primeira mensagem saiu fora da janela';
  -- O lembrete (fora de lote, a quem nunca escreveu) também espera.
  lembrete := ml.enfileirar_resposta(k, 'Oi de novo', 'texto');
  ASSERT NOT ml.e_resposta(lembrete), 'o lembrete contou como resposta';
  ASSERT ml.liberar_envio(lembrete)->>'motivo' = 'fora_do_horario', 'o lembrete saiu fora da janela';
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id IN (ini, lembrete);

  -- 2. O contato escreve: a resposta sai a qualquer hora, sem esperar a janela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, hx, 'entrada', 'Tenho sim', 'texto', 'recebida');
  resp := ml.enfileirar_resposta(k, 'Que bom, quanto fica?', 'texto');
  ASSERT ml.e_resposta(resp), 'a resposta não contou como resposta';
  ASSERT (ml.liberar_envio(resp)->>'liberar')::boolean, 'a resposta ficou presa na janela';
  fixa := ml.enfileirar_resposta(k, ml.texto_fixo('robo', 'a AVX'), 'fixa');
  ASSERT (ml.liberar_envio(fixa)->>'liberar')::boolean, 'a resposta fixa ficou presa na janela';
  -- Também fora do horário do contato.
  UPDATE ml.contatos SET horario_atendimento = jsonb_build_object('dias', amanha) WHERE id = k;
  ASSERT (ml.liberar_envio(resp)->>'liberar')::boolean, 'a resposta ficou presa no horário do contato';
  -- Mas a missão pausada segura a resposta, e as outras travas continuam valendo.
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  ASSERT ml.liberar_envio(resp)->>'motivo' = 'missao_pausada', 'a resposta saiu com a missão pausada';
  PERFORM ml.encerrar_missao(m, 'retomar', false, NULL);
  PERFORM ml.parar_tudo(true);
  ASSERT ml.liberar_envio(resp)->>'motivo' = 'parar_tudo', 'a resposta saiu com o parar tudo';
  PERFORM ml.parar_tudo(false);
  -- A resposta que esperava a janela volta para a frente da fila: a mesma instrução do 009, e ela sai na fila.
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = fixa;
  UPDATE ml.mensagens SET tentou_em = now() - interval '1 minute' WHERE id = resp;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = resp), 'a resposta saiu antes dos 5 minutos';
  UPDATE ml.mensagens m SET tentou_em = NULL
  WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.tentou_em IS NOT NULL AND ml.e_resposta(m.id) AND ml.pode_reavaliar(m.id);
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = resp AND f.acao = 'enviar'),
    'a resposta presa pela janela não saiu depois da instrução do 009';
  -- Entregue ao 22, ela está sendo enviada: não volta para a frente da fila (não sai duas vezes).
  ASSERT NOT ml.pode_reavaliar(resp), 'a mensagem sendo enviada pode ser reavaliada';
  -- Enquanto ela é enviada, nada mais do mesmo contato sai (a ordem não troca).
  fixa := ml.enfileirar_resposta(k, 'Outra resposta', 'texto');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = fixa), 'saiu outra do contato durante o envio';
  PERFORM ml.marcar_enviada(resp, NULL, NULL);
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = fixa AND f.acao = 'enviar'), 'a seguinte não saiu depois';
  PERFORM ml.marcar_enviada(fixa, NULL, NULL);
  -- Duas na fila do mesmo contato: saem na mesma rodada, a mais velha primeiro (o 22 manda uma de cada vez, DEC-097).
  resp := ml.enfileirar_resposta(k, 'Primeira', 'texto');
  fixa := ml.enfileirar_resposta(k, 'Segunda', 'texto');
  ASSERT (SELECT array_agg(f.mensagem_id) FROM ml.fila_para_enviar(5, ARRAY['', '']) f) = ARRAY[resp, fixa], 'a rodada não pegou as duas, na ordem';
  PERFORM ml.marcar_enviada(fixa, NULL, NULL);
  -- A primeira falhou (a Evolution recusou): a seguinte do contato espera a nova tentativa dela.
  UPDATE ml.mensagens SET tentou_em = now() - interval '3 minutes', enviando_em = now() - interval '3 minutes' WHERE id = resp;
  fixa := ml.enfileirar_resposta(k, 'Terceira', 'texto');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = fixa), 'a terceira passou a primeira que falhou';
  PERFORM ml.marcar_enviada(resp, NULL, NULL);
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = fixa;
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  -- O lembrete que perdeu a corrida (o contato escreveu enquanto a IA pensava) não entra.
  ASSERT ml.gravar_resposta(NULL, k, 'Oi, conseguiu ver?', NULL, NULL, NULL, NULL)->>'motivo' = 'contato_escreveu', 'o lembrete entrou depois de o contato escrever';

  -- 3. O "digitando...": de 4 a 20 segundos, proporcional ao tamanho.
  ASSERT ml.tempo_digitando('') = 4000, 'o mínimo não é 4 s';
  ASSERT ml.tempo_digitando(NULL) = 4000, 'texto vazio sem o mínimo';
  ASSERT ml.tempo_digitando(repeat('a', 100)) = 8000, '100 letras não deram 8 s';
  ASSERT ml.tempo_digitando(repeat('a', 2000)) = 20000, 'o máximo não é 20 s';

  -- 4. O "mudar janela".
  ASSERT ml.mudar_janela(m + 1000, '{"inicio":"08:00","fim":"18:00"}')->>'motivo' = 'missao_invalida', 'missão que não existe';
  ASSERT ml.mudar_janela(m, NULL)->>'motivo' = 'janela_invalida', 'janela vazia aceita';
  ASSERT ml.mudar_janela(m, '{}')->>'motivo' = 'janela_invalida', 'janela {} aceita';
  ASSERT ml.mudar_janela(m, '{"inicio":"08:00"}')->>'motivo' = 'janela_invalida', 'janela sem o fim aceita';
  ASSERT ml.mudar_janela(m, '{"dias":[1,2]}')->>'motivo' = 'janela_invalida', 'janela só com os dias aceita';
  ASSERT ml.mudar_janela(m, '{"inicio":"18:00","fim":"08:00"}')->>'motivo' = 'janela_invalida', 'início depois do fim aceito';
  ASSERT ml.mudar_janela(m, '{"inicio":"8h","fim":"18:00"}')->>'motivo' = 'janela_invalida', 'hora fora da forma aceita';
  ASSERT ml.mudar_janela(m, '{"inicio":"08:00","fim":"18:00","dias":[8]}')->>'motivo' = 'janela_invalida', 'dia 8 aceito';
  ASSERT (SELECT count(*) FROM ml.comandos WHERE comando = 'mudar_janela' AND NOT feito) = 8, 'as recusas não foram anotadas';
  ASSERT (SELECT janela->>'inicio' FROM ml.missoes WHERE id = m) = '08:00' AND (SELECT janela->'dias' FROM ml.missoes WHERE id = m) = amanha,
    'a recusa mudou a janela';
  -- A iniciativa na fila, presa pela janela; a janela nova (o dia todo, todos os dias) a reavalia na hora.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, tentou_em)
  VALUES (k, hx, l, 'saida', 'Rodada', 'na_fila', now()) RETURNING id INTO ini;
  -- E uma que está sendo enviada (entregue ao 22 agora): essa não volta para a frente.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, tentou_em, enviando_em)
  VALUES (k, hx, 'saida', 'Sendo enviada', 'na_fila', now(), now()) RETURNING id INTO lembrete;
  ASSERT ml.liberar_envio(ini)->>'motivo' = 'fora_do_horario', 'a iniciativa saiu antes de mudar a janela';
  r := ml.mudar_janela(m, '{"inicio":"00:00","fim":"23:59","dias":[1,2,3,4,5,6,7]}');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila')::int = 1, 'a janela válida foi recusada: ' || r::text;
  ASSERT (SELECT tentou_em FROM ml.mensagens WHERE id = ini) IS NULL, 'a fila não foi reavaliada';
  ASSERT (SELECT tentou_em FROM ml.mensagens WHERE id = lembrete) IS NOT NULL, 'a que está sendo enviada voltou para a frente';
  UPDATE ml.mensagens SET estado = 'enviada' WHERE id = lembrete;
  ASSERT (SELECT feito FROM ml.comandos WHERE comando = 'mudar_janela' ORDER BY id DESC LIMIT 1), 'o comando feito não foi anotado';
  -- O comando só aceita a janela com hora; para o resto não depender da hora em que o teste roda, a janela passa a ser
  -- todos os dias, sem hora (Q-131 → DEC-302).
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = m;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = ini AND f.acao = 'enviar'),
    'a mensagem que cabe na janela nova não saiu pela fila';
  -- Sem os dias: vale todo dia.
  r := ml.mudar_janela(m, '{"inicio":"09:00","fim":"17:00"}');
  ASSERT (r->>'ok')::boolean AND NOT ((SELECT janela FROM ml.missoes WHERE id = m) ? 'dias'), 'a janela sem dias não foi gravada assim';
  -- A missão encerrada recusa.
  PERFORM ml.encerrar_missao(m, 'encerrar', false, NULL);
  ASSERT ml.mudar_janela(m, '{"inicio":"08:00","fim":"18:00"}')->>'motivo' = 'missao_encerrada', 'mudou a janela de missão encerrada';

  -- 5. A ordem pelo WhatsApp espera o "pode" (trava 29).
  r := ml.criar_ordem_pendente('mudar_janela', '{"missao_id": 1, "janela": {"inicio":"08:00","fim":"18:00"}}');
  ASSERT (r->>'ok')::boolean, 'a ordem "mudar janela" não foi guardada';
  ASSERT (ml.confirmar_ultima_ordem()->>'comando') = 'mudar_janela', 'o "pode" não devolveu a ordem';
END
$t$;
ROLLBACK;
