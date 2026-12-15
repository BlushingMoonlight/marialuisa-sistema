-- Dados inventados. Teste: o sql/196 (DEC-422 a DEC-425; travas 126, 128 e 129).
--   1. O alarme do teto: o 70, o 76 e o 83 (a ml.verba_livre() sem avisar) não gastam o alarme; o 06 (true) avisa uma
--      vez por corte; o corte sem alarme por mais de 5 minutos sai pelo 01; quando a verba volta, as marcas saem.
--   2. A cota repartida: com duas frentes esperando, as 5 do horário vão por vez (3 e 2), nunca mais de 5; a frente
--      sozinha usa as 5.
--   3. A resposta automática: a ausência e a saudação do WhatsApp Business são reconhecidas; a pessoa, não; a resposta
--      dela à primeira mensagem automática não sai, e a resposta automática não tira a marca do robô.
--   4. A data nos avisos: "hoje" ou "em DD/MM", nunca "ontem".
BEGIN;
-- O relógio do teste: uma quarta-feira às 9h de Brasília (o horário da manhã), para a cota não depender da hora em que o
-- teste roda. As funções do ml leem a ml.now() antes da pg_catalog.now().
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT timestamptz '2026-12-16 09:00-03' $$;
DO $t$
DECLARE
  r jsonb; ev record; n int; f1 bigint; f2 bigint; m1 bigint; m2 bigint; l1 bigint; l2 bigint; k bigint; mt bigint;
  ids1 bigint[] := '{}'; ids2 bigint[] := '{}'; v_id bigint; i int; ok1 int := 0; ok2 int := 0; s bigint;
BEGIN
  -- ---------- 1. O alarme do teto ----------
  -- O gasto do mês passa do teto (o diário só cresce; a linha fica só neste teste).
  -- No começo do mês (fora do dia de hoje, para o teto do dia não cortar junto).
  INSERT INTO ml.diario (em, papel, operacao, resultado, custo_usd, custo_reais, resumo)
  VALUES ('2026-12-02 15:00-03', 'maria', 'chat', 'ok', 0, (SELECT teto_mes_reais + 1 FROM ml.verba WHERE id), 'gasto inventado do teste');
  -- O 70 chega primeiro: corta e marca o corte, sem avisar e sem gastar o alarme (o defeito de 15/12/2026).
  r := ml.verba_livre();
  ASSERT (r->>'ok')::boolean = false AND r->>'motivo' = 'teto_do_mes', 'o 70 não viu o teto: ' || r::text;
  ASSERT (r->>'avisar')::boolean = false, 'o 70 recebeu o avisar';
  ASSERT (SELECT cortada = 'mes' AND avisada IS NULL FROM ml.verba WHERE id), 'o corte sem marca, ou o alarme gasto pelo 70';
  -- O 06 vem depois e avisa, uma vez.
  r := ml.verba_livre(true);
  ASSERT (r->>'avisar')::boolean, 'o 06 não avisou o teto depois do 70: ' || r::text;
  r := ml.verba_livre(true);
  ASSERT (r->>'avisar')::boolean = false, 'o 06 avisou duas vezes o mesmo corte';
  ASSERT (SELECT count(*) FROM ml.diario WHERE operacao = 'teto' AND resultado = 'cortou') = 1, 'o corte com duas linhas no diário';
  -- O 01 não repete o que o 06 já avisou.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento LIKE 'teto_do_%'), 'o 01 repetiu o alarme';
  -- O corte só do 70 (o 06 não rodou): o 01 avisa depois de 5 minutos, uma vez.
  UPDATE ml.verba SET avisada = NULL, cortada_em = ml.now() - interval '2 minutes' WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento LIKE 'teto_do_%'), 'o 01 não esperou o 06';
  UPDATE ml.verba SET cortada_em = ml.now() - interval '6 minutes' WHERE id;
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento = 'teto_do_mes';
  ASSERT n = 1, 'o 01 não avisou o corte sem alarme: ' || n;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento LIKE 'teto_do_%'), 'o 01 avisou duas vezes';
  ASSERT ml.aviso_do_sistema('teto_do_mes', '') AND ml.canal_do_aviso('teto_do_mes', '') = 'email', 'o teto não é alarme por e-mail';
  -- A verba volta (o teto sobe neste teste): as duas marcas saem; o próximo corte avisa de novo.
  UPDATE ml.verba SET teto_mes_reais = teto_mes_reais + 1000 WHERE id;
  ASSERT ml.verba_livre_agora(), 'a verba não voltou';
  ASSERT (SELECT cortada IS NULL AND avisada IS NULL FROM ml.verba WHERE id), 'as marcas ficaram';
  UPDATE ml.verba SET teto_mes_reais = teto_mes_reais - 1000 WHERE id;
  ASSERT (ml.verba_livre(true)->>'avisar')::boolean, 'o corte novo não avisou';

  -- ---------- 2. A cota repartida ----------
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('nicho_teste', 'rxsync', 'nicho de teste') ON CONFLICT (nicho) DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Cidade Exemplo') RETURNING id INTO f1;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Vila Inventada') RETURNING id INTO f2;
  UPDATE ml.cerca SET estado = 'ligada' WHERE id;
  ASSERT ml.frente_trabalha(f1) AND ml.frente_trabalha(f2), 'as frentes do teste não trabalham';
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f1) RETURNING id INTO m1;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f2) RETURNING id INTO m2;
  ASSERT (SELECT bool_and(estado = 'em_andamento') FROM ml.missoes WHERE id IN (m1, m2)), 'as missões do teste não andam';
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST196A', 'primeiro', true) RETURNING id INTO l1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m2, 'TST196B', 'primeiro', true) RETURNING id INTO l2;
  -- A frente 1 tem 8 primeiras mensagens na fila, mais velhas; a frente 2, 4.
  FOR i IN 1..8 LOOP
    INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado)
    VALUES (l1, encode(sha256(('t196a' || i)::bytea), 'hex'), 'saida', NULL, 'na_fila') RETURNING id INTO v_id;
    ids1 := ids1 || v_id;
  END LOOP;
  FOR i IN 1..4 LOOP
    INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado)
    VALUES (l2, encode(sha256(('t196b' || i)::bytea), 'hex'), 'saida', NULL, 'na_fila') RETURNING id INTO v_id;
    ids2 := ids2 || v_id;
  END LOOP;
  ASSERT ml.horario_de_abordagem(ml.now()) = 'manha', 'o relógio do teste não está na manhã';
  -- A fila, da mais velha para a mais nova, como o 22: a frente 1 não gasta o horário inteiro.
  FOREACH v_id IN ARRAY ids1 || ids2 LOOP
    IF NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id) THEN
      IF v_id = ANY (ids1) THEN ok1 := ok1 + 1; ELSE ok2 := ok2 + 1; END IF;
    END IF;
  END LOOP;
  -- Uma segunda volta na fila (o 22 tenta de novo): nada passa das 5.
  FOREACH v_id IN ARRAY ids1 || ids2 LOOP
    IF NOT EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = v_id) AND NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id) THEN
      IF v_id = ANY (ids1) THEN ok1 := ok1 + 1; ELSE ok2 := ok2 + 1; END IF;
    END IF;
  END LOOP;
  ASSERT ok1 + ok2 = 5, 'o horário passou de 5 ou sobrou: ' || ok1 || ' + ' || ok2;
  ASSERT ok1 BETWEEN 2 AND 3 AND ok2 BETWEEN 2 AND 3, 'a cota não foi repartida: frente 1 ' || ok1 || ', frente 2 ' || ok2;
  ASSERT ml.cota_do_horario_cheia(), 'o horário cheio liberaria';
  -- A frente sozinha usa as 5: no horário seguinte, sem a frente 2 esperando (pausada), a frente 1 leva todas.
  DELETE FROM ml.abordagens;
  UPDATE ml.frentes SET estado = 'freada' WHERE id = f2;
  ok1 := 0;
  FOREACH v_id IN ARRAY ids1 LOOP
    IF NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id) THEN ok1 := ok1 + 1; END IF;
  END LOOP;
  ASSERT ok1 = 5, 'a frente sozinha não usou as 5: ' || ok1;
  -- A mensagem que não é da empresa não tem frente: é sempre a vez (só o horário conta).
  ASSERT ml.vez_da_frente(-1), 'sem frente, não era a vez';

  -- ---------- 3. A resposta automática ----------
  ASSERT ml.resposta_automatica('Olá! No momento não estamos disponíveis. Retornaremos o seu contato assim que possível.') = 'ausencia', 'a ausência padrão';
  ASSERT ml.resposta_automatica('Obrigado pela mensagem! Nosso horário de atendimento é de segunda a sexta, das 8h às 18h.') = 'ausencia', 'o horário de atendimento';
  ASSERT ml.resposta_automatica('Estamos fora do horário de atendimento. Em breve retornaremos.') = 'ausencia', 'fora do horário';
  ASSERT ml.resposta_automatica('Esta é uma mensagem automática.') = 'ausencia', 'a mensagem automática';
  ASSERT ml.resposta_automatica('Olá, seja bem-vindo à Clínica Exemplo! Como podemos ajudar?') = 'saudacao', 'a saudação';
  ASSERT ml.resposta_automatica('Olá! Obrigada por entrar em contato com a Clínica Exemplo.') = 'saudacao', 'a saudação com obrigada';
  ASSERT ml.resposta_automatica('Oi, tudo bem. Como funciona?') IS NULL, 'a pessoa virou robô';
  ASSERT ml.resposta_automatica('Não estou podendo agora, me chama amanhã') IS NULL, 'a pessoa na primeira pessoa virou robô';
  ASSERT ml.resposta_automatica('Quem fala? Não entendi') IS NULL, 'a pergunta de uma pessoa virou robô';
  ASSERT ml.resposta_automatica(NULL) IS NULL AND ml.resposta_automatica('') IS NULL, 'o texto vazio';

  -- A conversa: a abertura saiu, a ausência chegou e a resposta dela (gravada pelo 21) não sai, já na primeira.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio)
  VALUES ('em_andamento', 'Teste', 'clínicas', 'RXSync', false, 'rxsync', 4) RETURNING id INTO mt;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (mt, 'empresa', 'Clínica Exemplo', '5500000' || '196001', encode(sha256('t196k'::bytea), 'hex'), 'pesquisa', 'teste', 'teste')
  RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, encode(sha256('t196k'::bytea), 'hex'), 'entrada', 'Olá! No momento não estamos disponíveis. Retornaremos o seu contato assim que possível.', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, encode(sha256('t196k'::bytea), 'hex'), 'saida', 'Resposta inventada da IA.', 'na_fila') RETURNING id INTO s;
  ASSERT ml.entrada_automatica(k) = 'ausencia', 'a ausência na conversa';
  -- A IA não viu o robô (o 21 chama a desmarcar): o banco vê, marca e a resposta não sai; a marca fica.
  ASSERT ml.desmarcar_so_robo(k) = false, 'a resposta automática tirou a marca';
  ASSERT (SELECT so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a resposta automática não marcou o robô';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'resposta_automatica' FROM ml.mensagens WHERE id = s), 'a resposta à ausência saiu';
  -- Uma pessoa responde depois: a marca sai e a conversa segue (DEC-372).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, encode(sha256('t196k'::bytea), 'hex'), 'entrada', 'Oi, aqui é da recepção. Pode falar.', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, encode(sha256('t196k'::bytea), 'hex'), 'saida', 'Outra resposta inventada.', 'na_fila') RETURNING id INTO s;
  ASSERT ml.desmarcar_so_robo(k), 'a pessoa não tirou a marca';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = s), 'a resposta à pessoa não ficou na fila';

  -- ---------- 4. A data nos avisos ----------
  ASSERT ml.quando_foi(timestamptz '2026-12-16 08:00-03', timestamptz '2026-12-16 18:00-03') = 'hoje', 'hoje';
  ASSERT ml.quando_foi(timestamptz '2026-12-15 08:00-03', timestamptz '2026-12-16 18:00-03') = 'em 15/12', 'o dia antes virou ontem';
  ASSERT ml.quando_foi(timestamptz '2026-12-02 08:00-03', timestamptz '2026-12-16 18:00-03') = 'em 02/12', 'a data de semanas';
  ASSERT ml.quando_foi(timestamptz '2025-11-30 08:00-03', timestamptz '2026-12-16 18:00-03') = 'em 30/11/2025', 'outro ano';
  ASSERT ml.quando_foi(NULL) IS NULL, 'sem data';
END
$t$;
ROLLBACK;
