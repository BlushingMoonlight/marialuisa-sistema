-- Teste: a carga do CRM da RXSync começa sozinha quando o Jean liga cada chave (sql/337, DEC-597, trava 171). Dados inventados. Ligar pelo comando
-- pede a carga só daquele grupo; o 63 a manda no ritmo de sempre; a falha no meio e a pessoa com erro continuam depois; o aviso sai uma vez, sem
-- nome; religar não repete; ninguém recebe mensagem, a prospecção segue como estava, e quem fica de fora continua de fora.
BEGIN;
-- Este aviso não vai mais ao Jean (DEC-626, teste 361): aqui ele volta a ir à fila, só para conferir o que ele diria e uma vez só.
CREATE OR REPLACE FUNCTION ml.aviso_so_informa(p_evento text, p_missao bigint, p_detalhe text) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT false';
CREATE OR REPLACE FUNCTION ml.aviso_e_tecnico(p_evento text) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('crm337' || p)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.contato(p text, p_origem text, p_missao bigint, p_dias integer DEFAULT 20) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (p_missao, 'pessoa', 'Pessoa ' || p, '5500900' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), p_origem, 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES
    (k, pg_temp.h(p), 'saida', 'segredo da conversa', 'enviada', now() - make_interval(days => p_dias), now() - make_interval(days => p_dias)),
    (k, pg_temp.h(p), 'entrada', 'segredo da conversa', 'recebida', now() - make_interval(days => p_dias - 1), NULL);
  RETURN k;
END $$;
-- Uma rodada do 63, com a RXSync respondendo o código pedido. Devolve quantos foram; o que esperava a vez já pode ir.
CREATE FUNCTION pg_temp.rodada(p_codigo integer DEFAULT 202) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE e jsonb; l text; n integer := 0;
BEGIN
  UPDATE ml.crm_pessoas SET proxima_em = now(); UPDATE ml.crm_fila SET proxima_em = now() WHERE estado = 'pendente'; UPDATE ml.crm_cargas SET proxima_em = now();
  FOR e IN SELECT x FROM jsonb_array_elements(ml.crm_a_enviar(20, '55999' || '99990000')->'envios') x LOOP
    n := n + 1;
    ASSERT e::text !~ 'segredo', 'o texto da conversa saiu';
    l := 'LEAD-' || lpad(CASE left(e->>'id', 1) WHEN 'p' THEN substr(e->>'id', 2) ELSE (SELECT pessoa_id::text FROM ml.crm_fila WHERE id = substr(e->>'id', 2)::bigint) END, 9, '0');
    PERFORM ml.crm_resultado(e->>'id', p_codigo, CASE WHEN p_codigo = 403 THEN '{"erro": "procurados_desligado"}'::jsonb WHEN p_codigo <> 202 THEN '{"erro": "desligado"}' ELSE jsonb_build_object('recebido', true, 'lead', l, 'novo', true, 'retrato', jsonb_build_object('lead', l, 'versao',
      1 + COALESCE((SELECT versao FROM ml.crm_pessoas WHERE lead = l), 0), 'relacao', 'lead', 'etapa_codigo', 'conversa', 'motivo_codigo', NULL, 'temperatura', 'morno', 'dono', 'maria',
      'acao_id', NULL, 'acao', NULL, 'acao_em', NULL, 'teste_fim', NULL, 'preco_combinado', NULL, 'cliente_id', NULL)) END);
  END LOOP;
  RETURN n;
END $$;
CREATE FUNCTION pg_temp.avisos() RETURNS integer LANGUAGE sql AS $$ SELECT count(*)::integer FROM ml.falhas_a_avisar WHERE evento = 'carga_do_crm' $$;
CREATE FUNCTION pg_temp.ultimo() RETURNS jsonb LANGUAGE sql AS $$ SELECT detalhe::jsonb FROM ml.falhas_a_avisar WHERE evento = 'carga_do_crm' ORDER BY id DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.quebra() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.numero_hmac = pg_temp.h('veio7') THEN RAISE EXCEPTION 'quebrou'; END IF; RETURN NEW; END $$;
DO $t$
DECLARE rx bigint := ml.missao_permanente('rxsync'); mi bigint; sec bigint; mavx bigint; r jsonb; n integer; total integer := 0; antes text; depois text; v text;
BEGIN
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = true;
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'pausada', 'teste', 'teste', 'a RXSync', true) RETURNING id INTO mi;
  INSERT INTO ml.missoes (papel, marca, papel_negocio, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('secretaria', 'jean', 1, 'encerrada', 'teste', 'teste', 'o Jean', false) RETURNING id INTO sec;
  mavx := ml.missao_permanente('avx');
  FOR n IN 1..25 LOOP PERFORM pg_temp.contato('veio' || n, 'site', rx); END LOOP;
  FOR n IN 1..3 LOOP PERFORM pg_temp.contato('fria' || n, 'pesquisa', mi); END LOOP;
  -- Quem nunca vai: a AVX, o pessoal do Jean, a lista do não, quem pediu para sair, o teste nosso e quem não fala com ela há mais de 5 meses.
  PERFORM pg_temp.contato('avx', 'site', mavx); PERFORM pg_temp.contato('jean', 'procurou_o_jean', sec); PERFORM pg_temp.contato('lista', 'site', rx); PERFORM pg_temp.contato('saiu', 'site', rx);
  PERFORM pg_temp.contato('teste', 'site', rx); PERFORM pg_temp.contato('antiga', 'site', rx, 170);
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h('lista'), '0001');
  UPDATE ml.contatos SET nao_conta_em = now() WHERE numero_hmac = pg_temp.h('teste');
  PERFORM ml.registrar_saida(pg_temp.h('saiu'));
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida'); UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.crm', 'rxsync.crm_procurados');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_cargas), 'pediu a carga sem a chave';
  SELECT (SELECT count(*) FROM ml.mensagens) || ' ' || (SELECT count(*) FROM ml.lotes) || ' ' || (SELECT count(*) FROM ml.retomadas) || ' ' || (SELECT string_agg(id || estado, ',' ORDER BY id) FROM ml.missoes)
    || (SELECT to_jsonb(g)::text FROM ml.estado_geral g) || (SELECT string_agg(nome || ligado, ',' ORDER BY nome) FROM ml.touch_points WHERE nome !~ '^rxsync.crm') INTO antes;

  -- 1. Pelo comando do Jean, a segunda chave sozinha não pede nada; a primeira pede só quem veio (e, com a segunda já ligada, também a dela).
  ASSERT (ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm_procurados"}')->>'ok')::boolean AND NOT EXISTS (SELECT 1 FROM ml.crm_cargas), 'a segunda sozinha';
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "rxsync.crm_procurados"}');
  ASSERT (ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm"}')->>'ok')::boolean, 'não ligou';
  ASSERT (SELECT array_agg(quem) = ARRAY['veio'] AND bool_and(comecou_em IS NULL) FROM ml.crm_cargas) AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas), 'só o pedido';

  -- 2. Uma pessoa com erro não para as outras, e a carga não termina sem ela.
  CREATE TRIGGER quebra BEFORE INSERT ON ml.crm_pessoas FOR EACH ROW EXECUTE FUNCTION pg_temp.quebra();
  n := pg_temp.rodada();
  ASSERT n = 20 AND (SELECT count(*) FROM ml.crm_pessoas) = 24 AND (SELECT comecou_em IS NULL AND tentativas = 1 FROM ml.crm_cargas), 'o ritmo ou a falha: ' || n;
  FOR n IN 1..5 LOOP PERFORM pg_temp.rodada(); END LOOP;
  ASSERT pg_temp.avisos() = 1 AND pg_temp.ultimo() = '{"quem": "veio", "parada": true}'::jsonb, 'a carga que não anda avisa uma vez: ' || pg_temp.avisos();
  DROP TRIGGER quebra ON ml.crm_pessoas;
  PERFORM pg_temp.rodada();
  ASSERT (SELECT comecou_em IS NOT NULL AND terminou_em IS NULL FROM ml.crm_cargas) AND (SELECT count(*) FROM ml.crm_pessoas) = 25, 'a que faltava não entrou';

  -- 3. A RXSync fora do ar e a chave desligada no meio: nada se perde, e continua depois.
  PERFORM pg_temp.rodada(503); ASSERT pg_temp.avisos() = 1, 'disse que terminou com a RXSync fora';
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "rxsync.crm"}');
  n := pg_temp.rodada();
  ASSERT n = 0 AND pg_temp.avisos() = 1, 'mandou com a chave desligada';
  PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm"}');
  LOOP n := pg_temp.rodada(); total := total + 1; EXIT WHEN n = 0 OR total > 30; ASSERT n <= 20, 'passou do ritmo'; END LOOP;
  ASSERT (SELECT count(*) = 50 AND bool_and(estado = 'entregue' AND carga) AND count(DISTINCT mensagem_id) = 50 FROM ml.crm_fila), 'os fatos: ' || ml.crm_andamento()::text;
  ASSERT (SELECT terminou_em IS NOT NULL FROM ml.crm_cargas) AND pg_temp.avisos() = 2 AND pg_temp.ultimo() = '{"quem": "veio", "foram": 25, "recusadas": 0, "erros": 0}'::jsonb, 'o aviso do fim: ' || pg_temp.ultimo()::text;
  PERFORM pg_temp.rodada(); ASSERT pg_temp.avisos() = 2, 'avisou de novo';
  FOREACH v IN ARRAY ARRAY['avx', 'jean', 'lista', 'saiu', 'teste', 'antiga', 'fria1'] LOOP
    ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h(v)), 'foi quem não podia: ' || v;
  END LOOP;

  -- 4. Religar: nada vai outra vez, e nenhum aviso repetido.
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "rxsync.crm"}'); PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm"}');
  n := pg_temp.rodada();
  ASSERT n = 0 AND pg_temp.avisos() = 2 AND (SELECT count(*) FROM ml.crm_fila) = 50 AND (SELECT terminou_em IS NOT NULL FROM ml.crm_cargas), 'religar repetiu';

  -- 5. Quem ela procurou: a segunda chave pede só a dela; o que a RXSync recusa é contado, e religar leva de novo.
  PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm_procurados"}');
  ASSERT (SELECT terminou_em IS NOT NULL FROM ml.crm_cargas WHERE quem = 'veio') AND (SELECT terminou_em IS NULL FROM ml.crm_cargas WHERE quem = 'procurada'), 'pediu a de quem veio outra vez';
  ASSERT pg_temp.rodada(403) = 3 AND pg_temp.rodada() = 0, 'as recusadas';
  ASSERT pg_temp.avisos() = 3 AND pg_temp.ultimo() = '{"quem": "procurada", "foram": 0, "recusadas": 3, "erros": 0}'::jsonb, 'o aviso das recusadas: ' || pg_temp.ultimo()::text;
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "rxsync.crm_procurados"}'); PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.crm_procurados"}');
  FOR n IN 1..4 LOOP PERFORM pg_temp.rodada(); END LOOP;
  ASSERT pg_temp.avisos() = 4 AND (pg_temp.ultimo()->>'foram')::int = 3 AND (pg_temp.ultimo()->>'recusadas')::int = 0, 'religar não levou as recusadas: ' || pg_temp.ultimo()::text;

  -- 6. Nenhuma mensagem, lote ou retomada nasceu, e a prospecção, as pausas e as outras chaves estão como estavam. O aviso não leva nome nem número.
  SELECT (SELECT count(*) FROM ml.mensagens) || ' ' || (SELECT count(*) FROM ml.lotes) || ' ' || (SELECT count(*) FROM ml.retomadas) || ' ' || (SELECT string_agg(id || estado, ',' ORDER BY id) FROM ml.missoes)
    || (SELECT to_jsonb(g)::text FROM ml.estado_geral g) || (SELECT string_agg(nome || ligado, ',' ORDER BY nome) FROM ml.touch_points WHERE nome !~ '^rxsync.crm') INTO depois;
  ASSERT antes = depois, 'a carga mexeu em mais alguma coisa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE evento = 'carga_do_crm' AND (detalhe ~ 'Pessoa|5500900|LEAD' OR missao_id IS NOT NULL)), 'o aviso levou dado de pessoa';
  -- O aviso sai pelo 01, com a confirmação, e nunca vai para o resumo do dia.
  ASSERT EXISTS (SELECT 1 FROM ml.avisos_da_rodada() a WHERE a.evento = 'carga_do_crm' AND a.detalhe LIKE 'juntas [%'), 'o 01 não pegou o aviso';
END
$t$;
ROLLBACK;
