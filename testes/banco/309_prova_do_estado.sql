-- Teste: a prova diária do caminho até o estado na RXSync (sql/309; DEC-562; travas 125 e 132). Só com o rxsync.estado ligado; a
-- primeira na hora, e depois uma por dia, a partir das 9h; só o 404 "desconhecido" serve; o passageiro tenta até 15 minutos; a ruim
-- para o 97 uma vez e volta em 6 horas; a boa fecha só a falha que as provas abriram; nada de evento, contato, mensagem nem IA.
BEGIN;
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
ALTER TABLE ml.falhas ALTER primeira_em SET DEFAULT ml.now();
ALTER TABLE ml.falhas ALTER ultima_em SET DEFAULT ml.now();
CREATE FUNCTION pg_temp.em(p timestamptz) RETURNS void LANGUAGE sql AS $f$ SELECT set_config('teste.agora', p::text, true) $f$;
CREATE FUNCTION pg_temp.pede() RETURNS boolean LANGUAGE sql AS $f$ SELECT ml.rxsync_a_consultar() @> '[{"id": "prova", "corpo": {"tipo": "lead", "ref": "prova-do-caminho"}}]' $f$;
CREATE FUNCTION pg_temp.volta(p_codigo integer, p_corpo jsonb) RETURNS text LANGUAGE sql AS $f$ SELECT ml.rxsync_resposta('prova', 'prova-do-caminho', p_codigo, p_corpo) $f$;
-- O 01, depois de o 97 parar com erro, e as linhas de tudo o que a prova não pode tocar.
CREATE FUNCTION pg_temp.falhou() RETURNS void LANGUAGE sql AS $f$ SELECT ml.registrar_falha('97 - API - Ler estado da RXSync', 'Conferir a decisão', 'NodeOperationError') $f$;
CREATE FUNCTION pg_temp.abertas() RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.falhas WHERE resolvida_em IS NULL AND workflow_nome LIKE '97 - %' $f$;
CREATE FUNCTION pg_temp.tudo() RETURNS text LANGUAGE sql AS $f$ SELECT concat_ws(',', (SELECT count(*) FROM ml.api_eventos), (SELECT count(*) FROM ml.contatos), (SELECT count(*) FROM ml.mensagens),
  (SELECT count(*) FROM ml.retomadas), (SELECT count(*) FROM ml.situacoes_rxsync), (SELECT count(*) FROM ml.origens_do_contato), (SELECT count(*) FROM ml.lotes)) $f$;
DO $t$
DECLARE antes text; i integer; bom jsonb := '{"erro": "desconhecido"}';
BEGIN
  PERFORM pg_temp.em('2027-03-10 21:40-03');
  DELETE FROM ml.falhas; DELETE FROM ml.estado_workflows WHERE workflow = 97 AND chave = 'prova_do_estado';
  antes := pg_temp.tudo();
  -- 1. Desligado, nada; ligado, na primeira rodada, e de novo só se não houve resposta.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  ASSERT ml.rxsync_a_consultar() = '[]' AND NOT EXISTS (SELECT 1 FROM ml.estado_workflows WHERE workflow = 97 AND chave = 'prova_do_estado'), 'desligado perguntou';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.estado');
  ASSERT pg_temp.pede(), 'a primeira não saiu'; ASSERT pg_temp.pede(), 'sem resposta, não perguntou de novo';
  ASSERT pg_temp.volta(404, bom) = 'prova_boa', 'a boa';
  ASSERT NOT pg_temp.pede() AND pg_temp.abertas() = 0, 'perguntou duas vezes';
  -- 2. Uma por dia, a partir das 9h.
  PERFORM pg_temp.em('2027-03-11 08:59-03'); ASSERT NOT pg_temp.pede(), 'antes das 9h';
  PERFORM pg_temp.em('2027-03-11 09:00-03'); ASSERT pg_temp.pede(), 'a do dia seguinte não saiu';
  -- 3. O passageiro: até 15 minutos; se passa, conta como boa; se não, falha uma vez.
  FOREACH i IN ARRAY ARRAY[0, 429, 500, 502] LOOP ASSERT pg_temp.volta(i, NULL) = 'tentar_de_novo', 'o ' || i; END LOOP;
  ASSERT pg_temp.pede() AND pg_temp.volta(404, bom) = 'prova_boa', 'a que se resolveu sozinha';
  PERFORM pg_temp.em('2027-03-12 09:00-03'); ASSERT pg_temp.pede(), 'a do dia 12';
  PERFORM pg_temp.em('2027-03-12 09:14-03'); ASSERT pg_temp.volta(0, NULL) = 'tentar_de_novo', 'aos 14 minutos';
  PERFORM pg_temp.em('2027-03-12 09:15-03'); ASSERT pg_temp.volta(0, NULL) = 'prova_falhou', 'aos 15 minutos';
  PERFORM pg_temp.falhou();
  FOR i IN 16..40 LOOP PERFORM pg_temp.em(('2027-03-12 09:' || i || '-03')::timestamptz); ASSERT NOT pg_temp.pede(), 'perguntou a cada minuto'; END LOOP;
  -- 4. Em 6 horas, de novo: a falha se repete, e o Jean sabe uma vez pelo aviso da que continua; a boa fecha.
  PERFORM pg_temp.em('2027-03-12 15:15-03'); ASSERT pg_temp.pede() AND pg_temp.volta(401, '{"erro": "chave"}') = 'prova_falhou', 'a chave errada'; PERFORM pg_temp.falhou();
  ASSERT pg_temp.abertas() = 1 AND (SELECT vezes = 2 FROM ml.falhas), 'abriu duas falhas';
  ASSERT (SELECT array_agg(v.evento) = '{falha_continua}' FROM ml.vigiar_falhas_e_comandos() v), 'a que continua';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()), 'repetiu o aviso';
  PERFORM pg_temp.em('2027-03-12 21:15-03'); ASSERT pg_temp.pede() AND pg_temp.volta(404, bom) = 'prova_boa', 'a consertada';
  ASSERT (SELECT array_agg(v.evento) = '{falha_voltou}' FROM ml.vigiar_falhas_e_comandos() v) AND pg_temp.abertas() = 0, 'a boa não fechou a falha';
  -- 5. O que nunca vale como prova: a consulta desligada, o corpo errado, a resposta de verdade e o 404 do n8n sem o workflow.
  PERFORM pg_temp.em('2027-03-13 09:00-03');
  FOR i IN 1..5 LOOP
    ASSERT pg_temp.pede(), 'não pediu ' || i;
    ASSERT pg_temp.volta((ARRAY[503, 400, 200, 404, 404])[i], (ARRAY['{"erro": "desligado"}', '{"erro": "campo"}', '{"tipo": "lead", "ref": "prova-do-caminho"}', '{"code": 404, "message": "webhook"}', NULL]::jsonb[])[i]) = 'prova_falhou', 'valeu ' || i;
    PERFORM pg_temp.em(ml.now() + interval '6 hours');
  END LOOP;
  ASSERT pg_temp.volta(404, bom) = 'ignorado', 'a resposta fora de hora valeu';
  -- 6. A falha que também veio de uma pergunta de verdade, ou de antes, a prova boa não fecha.
  DELETE FROM ml.falhas; DELETE FROM ml.estado_workflows WHERE workflow = 97 AND chave = 'prova_do_estado';
  PERFORM pg_temp.falhou(); PERFORM pg_temp.em(ml.now() + interval '1 hour');
  ASSERT pg_temp.pede() AND pg_temp.volta(404, bom) = 'prova_boa' AND (SELECT sucessos_seguidos = 0 FROM ml.falhas), 'fechou a de antes';
  DELETE FROM ml.falhas; DELETE FROM ml.estado_workflows WHERE workflow = 97 AND chave = 'prova_do_estado';
  ASSERT pg_temp.pede() AND pg_temp.volta(401, NULL) = 'prova_falhou', 'a ruim'; PERFORM pg_temp.falhou(); PERFORM pg_temp.falhou();
  PERFORM pg_temp.em(ml.now() + interval '6 hours');
  ASSERT pg_temp.pede() AND pg_temp.volta(404, bom) = 'prova_boa' AND (SELECT sucessos_seguidos = 0 FROM ml.falhas), 'fechou a de uma pergunta de verdade';
  -- 7. A RXSync muda por mais de um dia: o 97 minuto a minuto, com o sinal de sucesso em toda rodada que termina bem, e o 01 de hora em
  -- hora. Uma falha só, que nunca fecha antes de ela voltar.
  DELETE FROM ml.falhas; DELETE FROM ml.estado_workflows WHERE workflow = 97 AND chave = 'prova_do_estado';
  PERFORM pg_temp.em('2027-03-15 09:00-03');
  FOR i IN 1..1800 LOOP
    IF pg_temp.pede() THEN
      IF pg_temp.volta(CASE WHEN i % 2 = 0 THEN 0 ELSE 502 END, NULL) = 'prova_falhou' THEN PERFORM pg_temp.falhou();
      ELSE PERFORM ml.marcar_sucesso(97::smallint, 'exec' || i, '{"rodaram": ["Ler as perguntas", "Perguntar à RXSync", "Gravar a decisão", "Conferir a decisão"], "fora": []}'); END IF;
    END IF;
    IF i % 60 = 47 THEN ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'disse que voltou no minuto ' || i; END IF;
    PERFORM pg_temp.em(ml.now() + interval '1 minute');
  END LOOP;
  ASSERT (SELECT count(*) = 1 AND bool_and(resolvida_em IS NULL AND vezes = 5) FROM ml.falhas), 'as falhas da RXSync muda: ' || (SELECT jsonb_agg(to_jsonb(f)) FROM ml.falhas f)::text;
  PERFORM pg_temp.em(ml.now() + interval '6 hours');
  ASSERT pg_temp.pede() AND pg_temp.volta(404, bom) = 'prova_boa', 'a volta';
  ASSERT (SELECT array_agg(v.evento) = '{falha_voltou}' FROM ml.vigiar_falhas_e_comandos() v), 'a volta de verdade não fechou';
  -- 8. Nada além da linha dela, também com um erro nela.
  ASSERT pg_temp.tudo() = antes, 'criou algo: ' || antes || ' e ' || pg_temp.tudo();
  UPDATE ml.estado_workflows SET valor = 'estragado' WHERE workflow = 97 AND chave = 'prova_do_estado';
  ASSERT ml.rxsync_a_consultar() = '[]', 'um erro na prova parou as perguntas';
END
$t$;
ROLLBACK;
