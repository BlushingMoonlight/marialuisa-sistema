-- Teste do sql/333 (DEC-589; travas 52, 162 e 169): com a clínica em recesso, o retorno do CRM e o check-in esperam o dia da volta, saem
-- uma vez só e não gastam a vez; a data da pessoa e a do Jean valem mais; sem o campo, nada muda. O relógio é de mentira. Dados inventados.
BEGIN;
-- A coluna da data do Jean é do sql/315; aqui, só se ele ainda não entrou.
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_marcado_em timestamptz;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.em(p timestamptz) RETURNS void LANGUAGE sql AS $f$ SELECT set_config('teste.agora', p::text, true) $f$;
CREATE FUNCTION pg_temp.clinica(p text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, ref_clinica, marca, papel_negocio)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Clínica Inventada ' || p, '55000' || '00333' || lpad(ascii(p)::text, 3, '0'), encode(sha256(convert_to('volta333' || p, 'UTF8')), 'hex'), 'cliente', 'ensaio', 'ensaio', 'respondeu', true,
          'CLI-333-' || p, 'CLI-333-' || p, 'rxsync', 2) RETURNING id $f$;
-- A RXSync responde a tudo o que foi perguntado: a volta, quando p_volta ainda não chegou. O teste em curso, para o retorno valer.
CREATE FUNCTION pg_temp.responde(p_volta date, p_teste_fim text DEFAULT '2027-12-31') RETURNS void LANGUAGE sql AS $f$
  SELECT ml.guardar_situacao(s.contato_id, k.ref_clinica, 200, jsonb_build_object('tipo', 'clinica', 'ref', k.ref_clinica, 'relacao', 'lead', 'etapa_codigo', 'teste', 'teste_fim', p_teste_fim,
    'no_ar_desde', '2026-01-01', 'whatsapp_conectado', true, 'cobranca', 'sem_cobranca', 'agenda_volta_em', CASE WHEN p_volta > (ml.now() AT TIME ZONE 'America/Sao_Paulo')::date THEN p_volta END))
  FROM ml.situacoes_rxsync s JOIN ml.contatos k ON k.id = s.contato_id WHERE s.consultada_em IS NULL $f$;
-- De meia em meia hora, com a RXSync respondendo; devolve as horas em que a vez (o check-in ou o retorno) saiu.
CREATE FUNCTION pg_temp.saidas(p_vez bigint, p_rel bigint, p_de timestamptz, p_ate timestamptz, p_volta date) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v timestamptz := p_de; s text[] := '{}'; b boolean;
BEGIN
  WHILE v < p_ate LOOP
    PERFORM pg_temp.em(v); PERFORM ml.pedir_situacoes();
    -- O retorno é da venda: com o teste em andamento ele para (DEC-603), e aqui o teste já acabou.
    PERFORM pg_temp.responde(p_volta, CASE WHEN p_vez IS NULL THEN '2026-12-10' ELSE '2027-12-31' END);
    IF p_vez IS NOT NULL THEN b := EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(20) f WHERE f.retomada_id = p_vez AND f.acao = 'contato');
    ELSE
      b := EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = p_rel AND f.acao = 'retorno');
      IF b THEN UPDATE ml.relacoes SET retorno_em = NULL WHERE id = p_rel; END IF;
    END IF;
    IF b THEN s := s || to_char(v AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'); END IF;
    UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE detalhe ? 'escrevendo'; -- A IA escreveu: a marca sai, como na ml.gravar_retomada (sql/393).
    v := v + interval '30 minutes';
  END LOOP;
  RETURN array_to_string(s, ', ');
END
$f$;
DO $t$
DECLARE k bigint; v bigint; rel bigint; m bigint; s text; x record; v_msgs bigint;
BEGIN
  PERFORM pg_temp.em('2026-12-20 00:00-03');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome IN ('rxsync.checkin', 'rxsync.conhecimento', 'rxsync.estado', 'rxsync.retomada');
  UPDATE ml.missoes SET janela = ml.janela_padrao() WHERE id = ml.missao_permanente('rxsync');
  SELECT count(*) INTO v_msgs FROM ml.mensagens;

  -- 1. O check-in: o do 30º dia no recesso, no prazo e além do 40º dia; o do 3º, com a volta antes e depois do 10º dia; e sem recesso.
  FOR x IN SELECT * FROM (VALUES
      ('A', 1, '2026-12-28 00:00-03'::timestamptz, '2027-01-05'::date, '05/01 10:00', 'o 30º dia no recesso'),
      ('B', 1, '2026-12-28 00:00-03', NULL, '28/12 08:00', 'o 30º dia sem recesso'),
      ('C', 1, '2026-12-28 00:00-03', '2027-01-09', '', 'a volta depois do 40º dia'),
      ('D', 0, '2026-12-28 00:00-03', '2026-12-30', '30/12 10:00', 'o 3º dia, com a volta logo'),
      ('E', 0, '2026-12-28 00:00-03', '2027-01-11', '', 'o 3º dia, com a volta depois do 10º'),
      ('F', 1, '2026-12-28 00:00-03', '2027-01-02', '02/01 10:00', 'a volta num sábado de manhã')) q(p, passo, dia, volta, espera, qual) LOOP
    PERFORM pg_temp.em(x.dia - interval '1 day'); k := pg_temp.clinica(x.p);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em)
    VALUES (k, 'rxsync', 'cliente.golive', x.dia - CASE x.passo WHEN 0 THEN interval '3 days' ELSE interval '30 days' END, x.dia, x.dia, 'ativa', x.passo, CASE x.passo WHEN 1 THEN x.dia - interval '27 days' END) RETURNING id INTO v;
    s := pg_temp.saidas(v, NULL, x.dia, '2027-01-14 00:00-03', x.volta);
    ASSERT s = x.espera, x.qual || ': saiu em "' || s || '", e não em "' || x.espera || '"';
    ASSERT (SELECT CASE x.p WHEN 'C' THEN motivo = 'prazo' WHEN 'E' THEN passo = 1 AND estado = 'ativa' WHEN 'D' THEN passo = 1 ELSE motivo = 'tres_contatos' END FROM ml.retomadas WHERE id = v), 'o fim do caso: ' || x.qual;
  END LOOP;

  -- Quem criou a conta tem o prazo da Política (DEC-668): a volta depois do 7º dia não gera retorno.
  -- 2. O retorno do CRM: espera; a data que a pessoa deu vale mais; o fim dos retornos não espera.
  FOR x IN SELECT * FROM (VALUES ('G', 'recesso dentro dos 7 dias', '29/12 10:00'), ('M', 'recesso além do 7º dia', ''), ('H', 'aberta', '28/12 10:00'), ('I', 'a pessoa deu o dia', '28/12 10:00'), ('K', 'o Jean marcou o dia', '28/12 10:00')) q(p, qual, espera) LOOP
    PERFORM pg_temp.em('2026-12-23 09:00-03'); k := pg_temp.clinica(x.p);
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) SELECT k, numero_hmac, 'entrada', 'oi', 'texto', 'recebida', ml.now() FROM ml.contatos WHERE id = k;
    UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
    SELECT rl.id INTO rel FROM ml.relacoes rl JOIN ml.tipos_crm t ON t.chave = rl.tipo AND t.retornos AND t.negocio = 'rxsync' WHERE rl.contato_id = k LIMIT 1;
    ASSERT rel IS NOT NULL, 'sem a relação do CRM';
    UPDATE ml.relacoes SET etapa = 'interessado', retorno_em = '2026-12-28 10:00-03', retornos_feitos = 0, retornos_parados = false, aberta = true, volta_em = CASE x.p WHEN 'I' THEN date '2026-12-28' END WHERE id = rel;
    IF x.p = 'K' THEN UPDATE ml.relacoes SET retorno_marcado_em = '2026-12-28 10:00-03' WHERE id = rel; END IF;
    s := pg_temp.saidas(NULL, rel, '2026-12-28 09:30-03', '2027-01-07 00:00-03', CASE WHEN x.p = 'G' THEN date '2026-12-29' WHEN x.p <> 'H' THEN date '2027-01-05' END);
    ASSERT s = x.espera, x.qual || ': o retorno saiu em "' || s || '", e não em ' || x.espera;
    ASSERT (SELECT retornos_feitos = 0 AND retorno_quedas = 0 FROM ml.relacoes WHERE id = rel), 'gastou a vez: ' || x.qual;
    ASSERT (x.p IN ('G', 'M')) = EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto = 'A clínica está fechada: o retorno espera até ' || CASE x.p WHEN 'G' THEN '29/12' ELSE '05/01' END), 'a linha do tempo: ' || x.qual;
  END LOOP;

  -- 3. O que já estava na fila também espera, sem gastar a vez; a resposta a quem escreveu, não.
  PERFORM pg_temp.em('2026-12-28 09:00-03'); k := pg_temp.clinica('J');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em) VALUES (k, 'rxsync', 'cliente.golive', '2026-12-25 00:00-03', '2026-12-28 00:00-03', '2027-01-24 00:00-03', 'ativa', 1, '2026-12-28 08:59-03') RETURNING id INTO v;
  m := ml.enfileirar_resposta(k, 'Tudo certo por aí?', 'texto'); UPDATE ml.mensagens SET iniciativa = 'retomada', criada_em = '2026-12-28 09:00-03' WHERE id = m;
  -- O padrão da coluna usa a hora de verdade: a da pergunta é a do relógio do teste.
  PERFORM ml.pedir_situacao(k); UPDATE ml.situacoes_rxsync SET pedida_em = ml.now() WHERE contato_id = k;
  s := ml.liberar_envio(m)::text; ASSERT s::jsonb->>'motivo' = 'conferindo_situacao', 'a mensagem na fila não perguntou: ' || s;
  PERFORM pg_temp.responde('2027-01-05');
  s := ml.liberar_envio(m)::text; ASSERT NOT (s::jsonb->>'liberar')::boolean AND (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = m), 'o check-in da fila saiu no recesso: ' || s || (SELECT row_to_json(q)::text FROM ml.situacoes_rxsync q WHERE contato_id = k);
  ASSERT (SELECT passo = 0 AND estado = 'ativa' FROM ml.retomadas WHERE id = v), 'o da fila gastou a vez';
  s := pg_temp.saidas(v, NULL, '2026-12-29 08:00-03', '2027-01-07 00:00-03', '2027-01-05'); ASSERT s = '', 'o do 3º dia saiu depois do 10º: ' || s;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) SELECT k, numero_hmac, 'entrada', 'uma dúvida', 'texto', 'recebida', ml.now() FROM ml.contatos WHERE id = k;
  PERFORM pg_temp.em('2026-12-28 09:05-03'); m := ml.enfileirar_resposta(k, 'Te ajudo sim', 'texto');
  ASSERT ml.conferir_situacao(m) = 'ok', 'a resposta a quem escreveu esperou';

  -- O retorno que a própria pessoa pediu, já escrito e na fila, sai no recesso; o mesmo retorno sem o pedido, ou com ele cancelado, espera.
  PERFORM pg_temp.em('2026-12-28 09:00-03'); k := pg_temp.clinica('L');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) SELECT k, numero_hmac, 'entrada', 'me chama amanhã às 9h', 'texto', 'recebida', '2026-12-27 09:00-03' FROM ml.contatos WHERE id = k RETURNING id INTO v;
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  SELECT rl.id INTO rel FROM ml.relacoes rl JOIN ml.tipos_crm t ON t.chave = rl.tipo AND t.retornos AND t.negocio = 'rxsync' WHERE rl.contato_id = k LIMIT 1;
  UPDATE ml.relacoes SET etapa = 'interessado', retorno_em = '2026-12-28 09:00-03', retornos_feitos = 0, retornos_parados = false, aberta = true, volta_em = NULL WHERE id = rel;
  m := ml.enfileirar_resposta(k, 'Oi! Como combinamos, voltei', 'texto'); UPDATE ml.mensagens SET retorno = true, criada_em = ml.now() WHERE id = m;
  PERFORM ml.pedir_situacao(k); UPDATE ml.situacoes_rxsync SET pedida_em = ml.now() WHERE contato_id = k; PERFORM pg_temp.responde('2027-01-05');
  ASSERT ml.conferir_situacao(m) = 'texto', 'o retorno da regra saiu no recesso';
  INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, para_em, com_hora, mensagem_id, usado_em) VALUES (k, v, '2026-12-28 09:00-03', true, m, ml.now());
  ASSERT ml.retorno_pedido_aberto(k) IS NULL AND ml.data_do_retorno_escolhida(rel) AND ml.conferir_situacao(m) = 'ok', 'o retorno que a pessoa pediu se perdeu no recesso';
  s := ml.liberar_envio(m)::text; ASSERT (s::jsonb->>'liberar')::boolean, 'o retorno pedido não saiu: ' || s;
  UPDATE ml.retornos_pedidos SET cancelado_em = ml.now() WHERE contato_id = k; ASSERT ml.conferir_situacao(m) = 'texto', 'o pedido cancelado valeu';
  UPDATE ml.retornos_pedidos SET cancelado_em = NULL WHERE contato_id = k; UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now() WHERE id = m;
  ASSERT NOT ml.data_do_retorno_escolhida(rel), 'o pedido já atendido segurou a data do retorno seguinte';
  k := (SELECT id FROM ml.contatos WHERE ref_clinica = 'CLI-333-J');

  -- 4. O valor que não é um dia dos próximos 60 não vale, e a resposta velha também não.
  FOR x IN SELECT * FROM (VALUES ('"amanhã"'::jsonb), ('"2027-02-30"'), ('"2026-12-01"'), ('"2027-06-01"'), ('20270105'), ('null'), ('{"a": 1}')) q(valor) LOOP
    UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
    PERFORM ml.guardar_situacao(k, 'CLI-333-J', 200, jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-333-J', 'relacao', 'lead', 'etapa_codigo', 'teste', 'agenda_volta_em', x.valor));
    ASSERT ml.clinica_volta_em(k) IS NULL AND (SELECT situacao IS NOT NULL FROM ml.situacoes_rxsync WHERE contato_id = k), 'valeu: ' || x.valor;
  END LOOP;
  UPDATE ml.situacoes_rxsync SET agenda_volta_em = '2027-01-05', consultada_em = ml.now() - interval '46 minutes' WHERE contato_id = k;
  ASSERT ml.clinica_volta_em(k) IS NULL, 'a resposta velha valeu';
  UPDATE ml.situacoes_rxsync SET consultada_em = ml.now() WHERE contato_id = k; ASSERT ml.clinica_volta_em(k) = '2027-01-05 10:00-03', 'a de agora não valeu';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado'; ASSERT ml.clinica_volta_em(k) IS NULL, 'desligado, valeu';
END $t$;
ROLLBACK;
