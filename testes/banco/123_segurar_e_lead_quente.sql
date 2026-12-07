-- Teste: segurar a conversa na hora e reler antes de responder ao lead quente (sql/120, DEC-323 e DEC-324, travas 104
-- e 105). O resto do incidente de 07/12/2026: o Projeto segura a fila de um contato sem esperar a aprovação, com uma
-- marca própria (segurada_em) que só o "retomar" do comando 12 limpa; a pausa aprovada da missão também segura; a
-- resposta ao lead quente espera e volta ao 21 se a conversa andou depois da mensagem que ela responde. Dados inventados.
BEGIN;
DO $t$
DECLARE
  rx bigint; rx2 bigint; me bigint; k bigint; k2 bigint; k3 bigint; k4 bigint; kp bigint; kd bigint; l bigint; lp bigint;
  v bigint; v2 bigint; o bigint; op bigint; op2 bigint; e bigint; e2 bigint; es bigint; r jsonb; n integer; i integer;
  h text := encode(sha256('segurar123-1'::bytea), 'hex'); h2 text := encode(sha256('segurar123-2'::bytea), 'hex');
  h3 text := encode(sha256('segurar123-3'::bytea), 'hex'); h4 text := encode(sha256('segurar123-4'::bytea), 'hex');
  hp text := encode(sha256('segurar123-5'::bytea), 'hex'); hd text := encode(sha256('segurar123-6'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO rx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Clínica Inventada', '5548988' || '776655', h, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Outra Clínica Inventada', '5548988' || '776656', h2, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k, h, 'saida', 'Oi', 'texto', 'enviada', now() - interval '1 hour');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'Que ótimo', 'texto', 'recebida') RETURNING id INTO es;

  -- 1. Segurar (trava 104): a resposta em duas partes e a mensagem de um lote na fila ficam retidas, na hora; o recado
  -- do Jean que estava na fila continua; o outro contato, também.
  v := ml.enfileirar_resposta(k, E'Desculpa, eu me adiantei\n\nNo teste, a secretária lança', 'texto');
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k, h, l, 'saida', 'Um recado que estava na fila', 'texto', 'na_fila') RETURNING id INTO o;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'retomada', true, now()) RETURNING id INTO lp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k, h, lp, 'saida', 'Uma rodada nova que estava na fila', 'texto', 'na_fila') RETURNING id INTO op;
  v2 := ml.enfileirar_resposta(k2, 'A resposta da outra conversa', 'texto');
  r := ml.segurar_conversa(k::text);
  ASSERT (r->>'ok')::boolean AND (r->>'retidas')::int = 3, 'segurar: ' || r::text;
  ASSERT (SELECT segurada_em IS NOT NULL AND pausado_em IS NULL AND pausa IS NULL FROM ml.contatos WHERE id = k), 'a conversa não ficou segurada pela marca própria';
  ASSERT ml.contato_segurado(k) AND NOT ml.contato_segurado(k2), 'a "Ler a supervisão" não vê a conversa segurada';
  ASSERT (SELECT bool_and(estado = 'retida' AND motivo = 'segurada') FROM ml.mensagens WHERE id = v OR parte_de = v OR id = op), 'a fila do contato não ficou retida';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = o), 'segurou o recado do Jean';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = v2), 'segurou a outra conversa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.contato_id = k AND f.mensagem_id <> o), 'a fila mandou ao contato segurado';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  -- A resposta nova sai; a mensagem nova de um lote fica retida; o recado novo do Jean entra e sai (DEC-241).
  v := ml.enfileirar_resposta(k, 'Uma resposta nova', 'texto');
  ASSERT (SELECT estado = 'descartada' AND motivo = 'contato_segurado' FROM ml.mensagens WHERE id = v), 'a resposta nova entrou na fila do segurado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k, h, lp, 'saida', 'Outra da rodada', 'texto', 'na_fila') RETURNING id INTO op2;
  ASSERT (SELECT estado = 'retida' AND motivo = 'segurada' FROM ml.mensagens WHERE id = op2), 'a mensagem nova do lote entrou na fila do segurado';
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k, h, l, 'saida', 'Desconsidere a mensagem anterior', 'texto', 'na_fila') RETURNING id INTO o;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = o AND f.acao = 'enviar'), 'o recado do Jean não saiu para o segurado';
  -- As recusas ficam anotadas.
  ASSERT ml.segurar_conversa('0')->>'motivo' = 'nao_achei' AND ml.segurar_conversa('x')->>'motivo' = 'contato_invalido', 'o contato inválido';
  ASSERT (SELECT count(*) FROM ml.comandos WHERE comando = 'segurar_conversa' AND NOT feito AND motivo IN ('nao_achei', 'contato_invalido')) >= 2, 'a recusa não ficou anotada';

  -- 2. As outras liberações não soltam a conversa segurada: a ml.liberar_contato solta a pausa da Supervisora, e a
  -- marca do Projeto fica.
  PERFORM ml.pausar_contato(k, 'supervisora');
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'pausar', 'hostil') RETURNING id INTO e;
  ASSERT (ml.liberar_contato(e, 'pode seguir')->>'ok')::boolean IS NOT FALSE, 'liberar a escalada';
  ASSERT (SELECT pausado_em IS NULL AND segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a ml.liberar_contato soltou a conversa segurada';
  v := ml.enfileirar_resposta(k, 'A resposta depois da escalada', 'texto');
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = v), 'depois da escalada, a resposta saiu ao segurado';

  -- 3. Soltar um contato numa missão pausada solta só o contato: a missão continua pausada. O que era de um lote volta
  -- para a fila; a resposta velha sai; a última mensagem do contato sem resposta volta ao 21 (pela ml.reler_quentes).
  ASSERT (ml.comando_pausar_missao(rx, 'pausar', false, '{}', NULL)->>'ok')::boolean, 'pausar a missão';
  PERFORM ml.segurar_conversa(k2::text);
  -- A pessoa escreveu enquanto a conversa estava segurada (o 21 parou na "Ler a supervisão").
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND lote_id = l AND estado = 'na_fila';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'Então tá, aguardo', 'texto', 'recebida') RETURNING id INTO es;
  r := ml.comando_pausar_missao(rx, 'retomar', false, ARRAY[k], NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'soltos')::int = 1 AND (r->>'voltaram')::int = 2 AND (r->>'vai_responder')::int = 1, 'soltar: ' || r::text;
  ASSERT (SELECT estado = 'pausada' FROM ml.missoes WHERE id = rx), 'soltar um contato retomou a missão inteira';
  ASSERT (SELECT segurada_em IS NULL AND responder_ao_soltar = es FROM ml.contatos WHERE id = k), 'o contato não foi solto';
  ASSERT ml.contato_segurado(k2), 'soltou o outro contato';
  ASSERT (SELECT bool_and(estado = 'na_fila') FROM ml.mensagens WHERE id IN (op, op2)), 'o lote não voltou para a fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'retida' AND motivo = 'segurada'), 'ficou mensagem retida';
  ASSERT EXISTS (SELECT 1 FROM ml.reler_quentes() x WHERE x.acao = 'reescrever' AND x.contato_id = k AND x.entrada_id = es AND x.motivo = 'conversa_solta'), 'a última mensagem não voltou ao 21';
  ASSERT (SELECT responder_ao_soltar IS NULL FROM ml.contatos WHERE id = k), 'voltaria ao 21 de novo';
  -- A missão pausada, sem escolhidos, retoma como sempre; a conversa segurada continua segurada.
  r := ml.comando_pausar_missao(rx, 'retomar', false, '{}', NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'ainda_seguradas')::int = 1 AND ml.contato_segurado(k2), 'retomar a missão: ' || r::text;
  -- Com a missão em andamento, o retomar sem escolhidos solta os segurados dela; sem ninguém segurado, não passa.
  r := ml.comando_pausar_missao(rx, 'retomar', false, '{}', NULL);
  ASSERT (r->>'soltos')::int = 1 AND NOT ml.contato_segurado(k2), 'soltar todos: ' || r::text;
  ASSERT (ml.comando_pausar_missao(rx, 'retomar', false, '{}', NULL)->>'ok')::boolean IS NOT TRUE, 'o retomar sem ninguém segurado passou com a missão em andamento';
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id IN (k, k2) AND estado = 'na_fila';

  -- 4. Na missão da empresa, o "retomar" solta a conversa segurada; o resto do comando 12 continua recusado (DEC-242).
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO me;
  UPDATE ml.missoes SET da_empresa = true WHERE id = me;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (me, 'empresa', 'Academia Inventada', '5548988' || '776660', hd, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO kd;
  PERFORM ml.segurar_conversa(kd::text);
  ASSERT ml.comando_pausar_missao(me, 'pausar', false, '{}', NULL)->>'motivo' = 'missao_da_empresa', 'o 12 pausou a missão da empresa';
  r := ml.comando_pausar_missao(me, 'retomar', false, ARRAY[kd], NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'soltos')::int = 1 AND NOT ml.contato_segurado(kd), 'a missão da empresa não soltou: ' || r::text;

  -- 5. Até 10 por hora; a recusa fica anotada.
  INSERT INTO ml.comandos (comando, missao_id, feito, motivo) SELECT 'segurar_conversa', rx, true, NULL FROM generate_series(1, 10);
  ASSERT ml.segurar_conversa(k::text)->>'motivo' = 'limite_hora', 'passou do limite de 10 por hora';
  ASSERT NOT ml.contato_segurado(k), 'segurou acima do limite';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'segurar_conversa' AND NOT feito AND motivo = 'limite_hora'), 'o limite não ficou anotado';
  DELETE FROM ml.comandos WHERE comando = 'segurar_conversa';

  -- 6. A pausa aprovada da missão já segura a fila na hora: a resposta na fila não sai; o recado do Jean sai.
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'o Jean', false) RETURNING id INTO rx2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx2, 'empresa', 'Loja Inventada', '5548988' || '776657', hp, 'indicacao_jean', 'teste', 'teste', true) RETURNING id INTO kp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (kp, hp, 'entrada', 'Temos sim', 'texto', 'recebida');
  v := ml.enfileirar_resposta(kp, 'Obrigada, vou passar ao Jean', 'texto');
  ASSERT (ml.comando_pausar_missao(rx2, 'pausar', false, '{}', NULL)->>'ok')::boolean, 'a pausa da missão';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = v AND f.acao = 'enviar'), 'a pausa aprovada não segurou a resposta';

  -- 7. O lead quente (trava 105): o estado, a frase ("perfeito" e "fechado" também) e a resposta a um recado do Jean;
  -- "bom dia" não.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx, 'empresa', 'Consultório Inventado', '5548988' || '776658', h3, 'pesquisa', 'teste', 'teste', true, 'respondeu') RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx, 'empresa', 'Estúdio Inventado', '5548988' || '776659', h4, 'pesquisa', 'teste', 'teste', true, 'respondeu') RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k4, h4, 'entrada', 'Bom dia, tudo bem?', 'texto', 'recebida') RETURNING id INTO e;
  ASSERT NOT ml.lead_quente(k4), 'o bom dia virou lead quente';
  UPDATE ml.mensagens SET texto = 'Perfeito' WHERE id = e;
  ASSERT ml.lead_quente(k4), 'o "perfeito" não é lead quente';
  UPDATE ml.mensagens SET texto = 'Fechado então' WHERE id = e;
  ASSERT ml.lead_quente(k4), 'o "fechado" não é lead quente';
  UPDATE ml.mensagens SET texto = 'Bom dia, tudo bem?' WHERE id = e;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k3, h3, 'entrada', 'Quero testar, manda o link', 'texto', 'recebida') RETURNING id INTO e;
  ASSERT ml.lead_quente(k3), 'o "quero testar" não é lead quente';
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k4;
  ASSERT ml.lead_quente(k4), 'o interessado não é lead quente';
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k4;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  VALUES (k4, h4, l, 'saida', 'O recado do Jean', 'texto', 'enviada', now() - interval '10 minutes');
  UPDATE ml.mensagens SET criada_em = now() - interval '5 minutes' WHERE contato_id = k4 AND direcao = 'entrada';
  ASSERT ml.lead_quente(k4), 'a resposta ao recado do Jean não é lead quente';

  -- 8. A resposta ao lead quente espera 3 minutos e fica para reler, com a mensagem que ela responde; a do contato
  -- comum, não. A fila não manda a que ainda vai ser relida.
  v := ml.enfileirar_resposta(k3, E'Claro, segue o link\n\nQualquer dúvida me chama', 'texto');
  n := ml.esperar_o_lead_quente(k3, e::text);
  ASSERT n = 2 AND (SELECT bool_and(reler AND reler_desde = e AND sai_depois_de >= now() + interval '3 minutes') FROM ml.mensagens WHERE id = v OR parte_de = v), 'não esperou: ' || n;
  v2 := ml.enfileirar_resposta(k2, 'Uma resposta comum', 'texto');
  ASSERT ml.esperar_o_lead_quente(k2, '') = 0, 'o contato comum esperou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reler_quentes()), 'releu antes da hora';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = v), 'a fila mandou antes da hora';
  -- Mesmo com a hora vencida, a fila não manda a que ainda vai ser relida (só a ml.reler_quentes solta).
  UPDATE ml.mensagens SET sai_depois_de = now() - interval '1 second', criada_em = now() - interval '4 minutes' WHERE id = v OR parte_de = v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = v), 'a fila mandou a resposta que ainda ia ser relida';
  -- Na hora, sem nada novo: segue para a fila.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reler_quentes()), 'a releitura sem nada novo voltou ao 21';
  ASSERT (SELECT bool_and(NOT reler AND estado = 'na_fila') FROM ml.mensagens WHERE id = v OR parte_de = v), 'a releitura sem nada novo tirou a resposta';
  -- Com um recado do Jean depois dela: sai da fila, inteira, e volta ao 21 com a última mensagem do contato.
  UPDATE ml.mensagens SET reler = true WHERE id = v OR parte_de = v;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k3, h3, l, 'saida', 'O teste sai sem custo', 'texto', 'na_fila');
  ASSERT EXISTS (SELECT 1 FROM ml.reler_quentes() x WHERE x.mensagem_id = v AND x.acao = 'reescrever' AND x.entrada_id = e AND x.contato_id = k3), 'o recado do Jean não fez reler';
  ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'conversa_andou') FROM ml.mensagens WHERE id = v OR parte_de = v), 'a resposta velha ficou na fila';
  -- A resposta nova, já com o recado no pedido, não volta ao 21 de novo pelo mesmo recado.
  v := ml.enfileirar_resposta(k3, 'Isso, o teste sai sem custo', 'texto');
  PERFORM ml.esperar_o_lead_quente(k3, e::text);
  UPDATE ml.mensagens SET sai_depois_de = now() - interval '1 second' WHERE id = v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.reler_quentes()), 'o mesmo recado fez reler sem fim';
  ASSERT (SELECT estado = 'na_fila' AND NOT reler FROM ml.mensagens WHERE id = v), 'a resposta nova saiu da fila';
  UPDATE ml.mensagens SET estado = 'descartada' WHERE id = v;
  -- A mensagem do contato que chegou enquanto a IA escrevia (antes da resposta entrar na fila, depois da que ela
  -- responde) também faz reler: a comparação é com a mensagem respondida, não com a resposta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k3, h3, 'entrada', 'Ah, e funciona no celular?', 'texto', 'recebida') RETURNING id INTO e2;
  v := ml.enfileirar_resposta(k3, 'Segue o link', 'texto');
  PERFORM ml.esperar_o_lead_quente(k3, e::text);
  UPDATE ml.mensagens SET sai_depois_de = now() - interval '1 second' WHERE id = v;
  ASSERT EXISTS (SELECT 1 FROM ml.reler_quentes() x WHERE x.mensagem_id = v AND x.acao = 'reescrever' AND x.entrada_id = e2), 'a mensagem que chegou enquanto a IA escrevia não fez reler';
  -- Com mensagem nova do contato depois da resposta: também.
  v := ml.enfileirar_resposta(k3, 'Funciona, sim', 'texto');
  PERFORM ml.esperar_o_lead_quente(k3, e2::text);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k3, h3, 'entrada', 'E no tablet?', 'texto', 'recebida') RETURNING id INTO e;
  UPDATE ml.mensagens SET sai_depois_de = now() - interval '1 second' WHERE id = v;
  ASSERT EXISTS (SELECT 1 FROM ml.reler_quentes() x WHERE x.mensagem_id = v AND x.acao = 'reescrever' AND x.entrada_id = e), 'a mensagem nova não fez reler';
END
$t$;
ROLLBACK;
