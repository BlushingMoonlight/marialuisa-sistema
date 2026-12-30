-- Teste: os retornos com o dia prometido, dia a dia (sql/357; DEC-618; travas 52, 53 e 160). Dados inventados.
-- O relógio é do teste: a ml.now() tapa a do banco, e cada dia passa às 9h, às 10h30 e às 15h. Os seis casos da revisão: 1. o retorno que diz um dia
-- não zera a conta (3 e fim); 2. a data do Jean fica; 3. quem testa ou é cliente não recebe; 4. duas promessas na mesma mensagem; 5. o fim de
-- semana, o feriado e a Sexta-feira Santa; 6. o passado não promete.
BEGIN;
SET LOCAL teste.agora = '2027-02-01 10:30-03';
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
CREATE OR REPLACE FUNCTION ml.hoje_tem_retorno() RETURNS boolean LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp AS $$
  SELECT extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo') < 6 AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) $$;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm');
SELECT ml.missao_permanente('rxsync');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
CREATE FUNCTION pg_temp.k(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ml.contatos WHERE nome = 'Pessoa Dia ' || p $$;
CREATE FUNCTION pg_temp.r(p text) RETURNS ml.relacoes LANGUAGE sql AS $$ SELECT x FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = pg_temp.k(p) AND x.tipo = 'venda_rxsync' $$;
CREATE FUNCTION pg_temp.fala(p text, p_direcao text, p_texto text, p_retorno boolean DEFAULT false) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em, retorno)
  SELECT c.id, c.numero_hmac, p_direcao, p_texto, CASE p_direcao WHEN 'saida' THEN 'enviada' ELSE 'recebida' END, ml.now(), CASE p_direcao WHEN 'saida' THEN ml.now() END, p_retorno
  FROM ml.contatos c WHERE c.id = pg_temp.k(p) RETURNING id $$;
-- A pessoa nova, que já respondeu, na etapa pedida.
CREATE FUNCTION pg_temp.nova(p text, p_etapa text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa Dia ' || p, '5500958' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), encode(sha256(('dia_a_dia' || p)::bytea), 'hex'),
    'site', 'inventado', 'base (teste)', 'contatado', true);
  PERFORM pg_temp.fala(p, 'saida', 'Oi (inventado)'); PERFORM pg_temp.fala(p, 'entrada', 'oi, me conta mais');
  IF (pg_temp.r(p)).id IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em) SELECT pessoa_id, 'venda_rxsync', p_etapa, id, ml.now() FROM ml.contatos WHERE id = pg_temp.k(p); END IF;
  UPDATE ml.relacoes SET etapa = p_etapa, aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0, retorno_base_em = ml.now() WHERE id = (pg_temp.r(p)).id;
  PERFORM ml.agendar_retorno((pg_temp.r(p)).id);
END $$;
CREATE FUNCTION pg_temp.hora(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('teste.agora', p, true) $$;
-- Os dias passam, e o que a ml.retornos_a_fazer pede acontece: o retorno sai, com o texto do teste, ou a relação chega ao fim.
CREATE TEMP TABLE saiu (pessoa text, em timestamptz, o_que text);
CREATE FUNCTION pg_temp.passam(p text, p_dias integer, p_texto text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE d0 date := (ml.now() AT TIME ZONE 'America/Sao_Paulo')::date; x record; h text; v_id bigint := (pg_temp.r(p)).id;
BEGIN
  FOR i IN 1..p_dias LOOP
    FOREACH h IN ARRAY ARRAY['09:00', '10:30', '15:00'] LOOP
      PERFORM pg_temp.hora((d0 + i)::text || ' ' || h || '-03');
      FOR x IN SELECT * FROM ml.retornos_a_fazer(10) a WHERE a.relacao_id = v_id LOOP
        IF x.acao = 'retorno' AND ml.retorno_vale(v_id) THEN
          PERFORM pg_temp.fala(p, 'saida', p_texto, true); INSERT INTO saiu VALUES (p, ml.now(), 'retorno');
        ELSIF x.acao = 'fim' AND (ml.fim_dos_retornos(v_id)->>'ok')::boolean THEN INSERT INTO saiu VALUES (p, ml.now(), 'fim');
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.dias(p text) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(o_que || ' ' || to_char(em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM'), ', ' ORDER BY em) FROM saiu WHERE pessoa = p $$;

DO $t$
DECLARE e bigint; j jsonb; et text; m timestamptz; x record;
BEGIN
  -- 1. O retorno que diz um dia, toda vez, por 90 dias: 3 e fim, o mesmo de quem não diz dia nenhum; e nunca antes do dia dito.
  FOREACH et IN ARRAY ARRAY['conversando', 'interessado', 'lead', 'proposta_enviada'] LOOP
    PERFORM pg_temp.hora('2027-02-01 10:30-03');
    PERFORM pg_temp.nova('com ' || et, et); PERFORM pg_temp.fala('com ' || et, 'saida', 'Te chamo na quinta-feira, dia 11.');
    PERFORM pg_temp.passam('com ' || et, 90, 'Oi, tudo bem? Te chamo na segunda.');
    ASSERT (SELECT count(*) FILTER (WHERE o_que = 'retorno') = 3 AND count(*) FILTER (WHERE o_que = 'fim') = 1 AND max(em) FILTER (WHERE o_que = 'fim') = max(em) FROM saiu WHERE pessoa = 'com ' || et),
      '1. ' || et || ': não foram 3 e o fim: ' || pg_temp.dias('com ' || et);
    ASSERT (SELECT min(em) >= '2027-02-11 10:00-03' FROM saiu WHERE pessoa = 'com ' || et), '1. ' || et || ': saiu antes do dia dito: ' || pg_temp.dias('com ' || et);
    ASSERT (SELECT bool_and(extract(isodow FROM em) < 6) FROM saiu WHERE pessoa = 'com ' || et AND o_que = 'retorno'), '1. saiu no fim de semana';
    ASSERT (pg_temp.r('com ' || et)).volta_em IS NULL, '1. o dia dela virou a volta combinada';
  END LOOP;
  PERFORM pg_temp.hora('2027-02-01 10:30-03');
  PERFORM pg_temp.nova('sem', 'interessado'); PERFORM pg_temp.passam('sem', 90, 'Oi, tudo bem?');
  ASSERT (SELECT count(*) FILTER (WHERE o_que = 'retorno') = 3 AND count(*) FILTER (WHERE o_que = 'fim') = 1 FROM saiu WHERE pessoa = 'sem'), '1. o de sempre mudou: ' || pg_temp.dias('sem');
  -- O dia que a pessoa deu: também 3 e fim, o primeiro nele.
  PERFORM pg_temp.hora('2027-02-01 10:30-03');
  PERFORM pg_temp.nova('pessoa', 'interessado'); e := pg_temp.fala('pessoa', 'entrada', 'A gerente só volta no dia 24/02');
  ASSERT (ml.anotar_retorno_pedido(e, pg_temp.k('pessoa'), '2027-02-24')->>'ok')::boolean, '1. o dia da pessoa não valeu';
  PERFORM pg_temp.passam('pessoa', 90, 'Oi, tudo bem? Te chamo na segunda.');
  ASSERT (SELECT count(*) FILTER (WHERE o_que = 'retorno') = 3 AND count(*) FILTER (WHERE o_que = 'fim') = 1 AND min(em) = '2027-02-24 10:30-03' FROM saiu WHERE pessoa = 'pessoa'), '1. com o dia da pessoa: ' || pg_temp.dias('pessoa');
  -- Sem retorno por vir (a relação fechada), o dia dito não cria nenhum.
  PERFORM pg_temp.fala('sem', 'saida', 'Te chamo na segunda.');
  ASSERT (pg_temp.r('sem')).retorno_em IS NULL AND NOT (pg_temp.r('sem')).aberta, '1. o dia dito criou um retorno';

  -- 2. A data do Jean: nem o dia dela nem o da pessoa a troca ou apaga a marca, para antes ou para depois.
  PERFORM pg_temp.hora('2027-02-01 10:30-03');
  PERFORM pg_temp.nova('jean', 'interessado');
  j := ml.marcar_o_retorno((pg_temp.r('jean')).id, '2027-02-16'); ASSERT (j->>'ok')::boolean, '2. o Jean não marcou: ' || j::text;
  m := (pg_temp.r('jean')).retorno_marcado_em;
  FOREACH et IN ARRAY ARRAY['10/02', '25/02'] LOOP
    PERFORM pg_temp.fala('jean', 'saida', 'Volto a falar com você no dia ' || et || '.');
    e := pg_temp.fala('jean', 'entrada', 'A gerente só volta no dia ' || et);
    PERFORM ml.anotar_retorno_pedido(e, pg_temp.k('jean'), to_char(to_date(et || '/2027', 'DD/MM/YYYY'), 'YYYY-MM-DD'));
    ASSERT (pg_temp.r('jean')).retorno_marcado_em = m AND (pg_temp.r('jean')).retorno_em = m AND (pg_temp.r('jean')).volta_em IS NULL, '2. a data do Jean mudou com o dia ' || et;
  END LOOP;

  -- 3. Quem está em teste ou é cliente, com a volta marcada antes ou depois: nenhum retorno de venda.
  FOREACH et IN ARRAY ARRAY['em_teste', 'no_ar'] LOOP
    PERFORM pg_temp.hora('2027-02-01 10:30-03');
    PERFORM pg_temp.nova(et, 'lead'); e := pg_temp.fala(et, 'entrada', 'A gerente só volta no dia 10/02');
    PERFORM ml.anotar_retorno_pedido(e, pg_temp.k(et), '2027-02-10'); PERFORM pg_temp.fala(et, 'saida', 'Combinado, te chamo no dia 10/02.');
    INSERT INTO ml.situacoes_rxsync (contato_id, situacao, consultada_em) VALUES (pg_temp.k(et), et, ml.now()) ON CONFLICT (contato_id) DO UPDATE SET situacao = EXCLUDED.situacao, consultada_em = EXCLUDED.consultada_em;
    ASSERT ml.ja_passou_da_venda((pg_temp.r(et)).id), '3. o teste não montou a situação';
    ASSERT (pg_temp.r(et)).volta_em = '2027-02-10' AND NOT ml.data_do_retorno_escolhida((pg_temp.r(et)).id), '3. a volta marcada passou na frente da situação';
    PERFORM pg_temp.hora('2027-02-10 10:30-03');
    ASSERT (pg_temp.r(et)).retorno_em <= ml.now() AND NOT ml.retorno_vale((pg_temp.r(et)).id), '3. ' || et || ': o retorno de venda valeu';
  END LOOP;
  DELETE FROM ml.situacoes_rxsync WHERE contato_id = pg_temp.k('em_teste');
  ASSERT ml.data_do_retorno_escolhida((pg_temp.r('em_teste')).id), '3. sem o teste, a volta não vale mais';

  -- 4. Duas promessas na mesma mensagem: fica a que vence antes, nas duas ordens, e o retorno não fecha o "vou confirmar".
  FOREACH et IN ARRAY ARRAY['Volto a falar com você no dia 15/02. Vou confirmar com a equipe e te aviso.', 'Vou confirmar com a equipe e te aviso. A gente se fala no dia 15/02.'] LOOP
    PERFORM pg_temp.hora('2027-02-01 10:30-03');
    PERFORM pg_temp.nova('duas' || length(et), 'interessado'); PERFORM pg_temp.fala('duas' || length(et), 'saida', et);
    SELECT * INTO x FROM ml.promessas WHERE contato_id = pg_temp.k('duas' || length(et)) AND fechada_em IS NULL;
    ASSERT x.prometido ~ 'confirmar' AND x.prazo_em = '2027-02-02 10:30-03', '4. ficou a outra: ' || x.prometido || ' ' || x.prazo_em;
    PERFORM pg_temp.hora('2027-02-15 10:30-03'); PERFORM pg_temp.fala('duas' || length(et), 'saida', 'Oi, tudo bem?', true);
    ASSERT EXISTS (SELECT 1 FROM ml.promessas WHERE id = x.id AND fechada_em IS NULL), '4. o retorno fechou o "vou confirmar"';
  END LOOP;
  -- O dia que vence antes do "vou confirmar" fica, e mesmo assim o retorno não fecha.
  PERFORM pg_temp.hora('2027-02-01 20:30-03');
  PERFORM pg_temp.nova('noite', 'interessado'); PERFORM pg_temp.fala('noite', 'saida', 'Vou confirmar com a equipe e te aviso. Te chamo na terça-feira.');
  ASSERT (SELECT count(*) = 1 AND bool_and(prazo_em = '2027-02-02 19:00-03') FROM ml.promessas WHERE contato_id = pg_temp.k('noite')), '4. não ficou a que vence antes';
  PERFORM pg_temp.hora('2027-02-02 21:00-03'); PERFORM pg_temp.fala('noite', 'saida', 'Oi, tudo bem?', true);
  ASSERT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = pg_temp.k('noite') AND fechada_em IS NULL), '4. o retorno fechou a mensagem com o "vou confirmar"';

  -- 5. O sábado, o domingo, o feriado nacional e a Sexta-feira Santa: o dia útil seguinte, no dia da pessoa e no dela.
  FOR x IN SELECT * FROM (VALUES ('sabado', '2027-03-13', '2027-03-15'), ('domingo', '2027-03-14', '2027-03-15'), ('santa', '2027-03-26', '2027-03-29'), ('feriado', '2027-04-21', '2027-04-22')) v(n, dia, util) LOOP
    PERFORM pg_temp.hora('2027-03-01 10:30-03'); et := to_char(x.dia::date, 'DD/MM');
    PERFORM pg_temp.nova(x.n || ' p', 'interessado'); e := pg_temp.fala(x.n || ' p', 'entrada', 'A gerente só volta no dia ' || et);
    PERFORM ml.anotar_retorno_pedido(e, pg_temp.k(x.n || ' p'), x.dia);
    PERFORM pg_temp.nova(x.n || ' m', 'interessado'); PERFORM pg_temp.fala(x.n || ' m', 'saida', 'Volto a falar com você no dia ' || et || '.');
    ASSERT (pg_temp.r(x.n || ' p')).retorno_em = (x.util || ' 10:00-03')::timestamptz, '5. ' || x.n || ', o dia da pessoa: ' || (pg_temp.r(x.n || ' p')).retorno_em;
    ASSERT (pg_temp.r(x.n || ' m')).retorno_em = (x.util || ' 10:00-03')::timestamptz, '5. ' || x.n || ', o dia dela: ' || (pg_temp.r(x.n || ' m')).retorno_em;
    ASSERT (SELECT prazo_em = (x.util || ' 19:00-03')::timestamptz FROM ml.promessas WHERE contato_id = pg_temp.k(x.n || ' m')), '5. ' || x.n || ', o prazo da promessa';
  END LOOP;

  -- 6. O passado não promete e não muda a data.
  PERFORM pg_temp.hora('2027-02-01 10:30-03');
  FOREACH et IN ARRAY ARRAY['Falamos no dia 20', 'Conversamos no dia 20', 'Voltamos a falar no dia 20', 'A gente já se falou no dia 20'] LOOP
    PERFORM pg_temp.nova(et, 'interessado'); m := (pg_temp.r(et)).retorno_em; PERFORM pg_temp.fala(et, 'saida', et || '.');
    ASSERT (pg_temp.r(et)).retorno_em = m AND NOT EXISTS (SELECT 1 FROM ml.promessas p WHERE p.contato_id = pg_temp.k(et) AND p.prazo_em > '2027-02-03'), '6. o passado prometeu: ' || et;
  END LOOP;
  RAISE NOTICE 'dias: %', (SELECT string_agg(q.p || ': ' || pg_temp.dias(q.p), ' | ') FROM (SELECT DISTINCT pessoa AS p FROM saiu) q);
END $t$;
ROLLBACK;
