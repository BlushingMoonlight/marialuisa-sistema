-- Dados inventados. Teste: a volta de verdade da cerca, em 11/01, com a cota por horário ligada (sql/307, DEC-560; travas 30, 126 e 159). Duas frentes
-- com aberturas de 22/12 na fila; o Jean retoma a cerca pelo comando dele; as velhas esperam o "pode"; e a frente abre o lote do dia e
-- as novas saem, na cota de 5 por horário e 15 por dia. Com o "pode", as velhas saem com a data de hoje, dividindo a mesma cota.
BEGIN;
-- O relógio do teste, que anda (como o do 198): as funções do ml leem a ml.now() antes da pg_catalog.now(). O que nasce leva a hora dele.
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t307.agora')::timestamptz $$;
CREATE FUNCTION pg_temp.hora() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_TABLE_NAME = 'mensagens' THEN NEW.criada_em := ml.now(); ELSE NEW.criado_em := ml.now(); END IF; RETURN NEW; END $$;
CREATE TRIGGER a_hora BEFORE INSERT ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE TRIGGER a_hora BEFORE INSERT ON ml.lotes FOR EACH ROW EXECUTE FUNCTION pg_temp.hora();
CREATE FUNCTION pg_temp.relogio(p text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('t307.agora', p, true) $$;
CREATE TEMP TABLE saidas (contato bigint, mensagem bigint, acao text, texto text, quando timestamptz) ON COMMIT DROP;
-- O 22 de verdade, minuto a minuto (de tantos em tantos), até tal hora: a fila, a conferência antes de mandar (que conta a cota) e o envio.
CREATE FUNCTION pg_temp.fila_ate(p_ate timestamptz, p_passo interval) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f record;
BEGIN
  WHILE ml.now() < p_ate LOOP
    FOR f IN SELECT * FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(5, ARRAY['', ''])) z LOOP
      IF f.acao = 'enviar' THEN
        IF ml.reservar_envio(f.mensagem_id) THEN
          UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL WHERE id = f.mensagem_id;
          INSERT INTO saidas VALUES (f.contato_id, f.mensagem_id, 'enviar', f.texto, ml.now());
        ELSE UPDATE ml.mensagens SET enviando_em = NULL WHERE id = f.mensagem_id AND estado = 'na_fila'; END IF;
      ELSE INSERT INTO saidas VALUES (f.contato_id, f.mensagem_id, f.acao, f.motivo, ml.now()); END IF;
    END LOOP;
    PERFORM pg_temp.relogio((ml.now() + p_passo)::text);
  END LOOP;
END $$;
CREATE FUNCTION pg_temp.leads(p_cidade text, p_de int, p_ate int) RETURNS void LANGUAGE sql AS $$
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, estado)
  SELECT 'rxsync', 'clinicas', p_cidade, 'Lead Inventado ' || g, '55118' || lpad((8307000 + g)::text, 7, '0'), encode(sha256(('lead307-' || g)::bytea), 'hex'), 'lugar-307-' || g, ml.now(), 'com_ficha' FROM generate_series(p_de, p_ate) g $$;
CREATE FUNCTION pg_temp.lote(p_frente bigint) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES ((ml.now() AT TIME ZONE 'America/Sao_Paulo')::date, p_frente) ON CONFLICT DO NOTHING;
  RETURN ml.lote_do_dia(p_frente);
END $$;
SELECT pg_temp.relogio('2026-12-22 09:00-03');
DO $t$
DECLARE r jsonb; f1 bigint; f2 bigint; ro bigint; mt bigint; lt bigint; v bigint[]; n int; o jsonb; x text;
  ta CONSTANT text := 'Bom dia! Podemos falar amanhã, dia 23/12, sobre as mensagens da clínica fora do horário?';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.estado_geral SET parado = false; UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'clinicas', 1, ta) RETURNING id INTO ro;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id) VALUES ('em_andamento', 'Teste da abertura', 'clínicas', 'RXSync', false, 'rxsync', 1, ro) RETURNING id INTO mt;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (mt, 'TST307', 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (lt, encode(sha256('roteiro307'::bytea), 'hex'), 'saida', NULL, 'enviada', ml.now() - interval '1 day');
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = ml.now() WHERE id = mt;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"}, {"negocio": "rxsync", "nicho": "clinicas", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}]}'::jsonb))); ASSERT (r->>'ok')::boolean, 'ligar: ' || r::text;
  f1 := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo'); f2 := (SELECT id FROM ml.frentes WHERE cidade = 'Vila Inventada');
  INSERT INTO ml.planos (semana, motivo, caminho, estado, frentes) VALUES (1, 'semana', 'um_por_um', 'valendo', jsonb_build_array(jsonb_build_object('frente', f1, 'decisao', 'manter', 'contatos_dia', 4), jsonb_build_object('frente', f2, 'decisao', 'manter', 'contatos_dia', 4)));

  -- 22/12: as duas frentes abrem o lote, 4 aberturas cada, e a cerca é pausada antes de saírem.
  PERFORM pg_temp.leads('Cidade Exemplo', 1, 4), pg_temp.leads('Vila Inventada', 5, 8); r := pg_temp.lote(f1); ASSERT (r->>'na_fila')::int = 4, '22/12: ' || r::text; r := pg_temp.lote(f2); ASSERT (r->>'na_fila')::int = 4, '22/12: ' || r::text;
  v := ARRAY(SELECT m.id FROM ml.mensagens m WHERE m.estado = 'na_fila' AND m.lote_id IS NOT NULL ORDER BY m.id); ASSERT cardinality(v) = 8, 'as velhas: ' || cardinality(v);
  ASSERT (ml.bora_trabalhar('{"acao": "pausar"}')->>'ok')::boolean, 'pausar'; PERFORM pg_temp.fila_ate('2026-12-22 09:10-03', '5 minutes');
  ASSERT NOT EXISTS (SELECT 1 FROM saidas), 'saiu com a cerca pausada: ' || (SELECT string_agg(acao || ' ' || texto, ' | ') FROM saidas);

  -- 11/01, segunda, 8h: o Jean retoma. As 8 ficam presas em dois lotes; as frentes abrem o lote do dia, inteiro, e as novas saem no mesmo dia.
  PERFORM pg_temp.relogio('2027-01-11 08:00-03'); r := ml.bora_trabalhar('{"acao": "retomar"}'); ASSERT (r->>'ok')::boolean, 'retomar: ' || r::text;
  ASSERT (SELECT count(*) = 8 AND count(DISTINCT l.id) = 2 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id AND l.velho_em IS NOT NULL AND NOT l.liberado WHERE m.id = ANY (v)), 'a volta da cerca não segurou as 8';
  PERFORM pg_temp.leads('Cidade Exemplo', 11, 14), pg_temp.leads('Vila Inventada', 15, 18);
  r := pg_temp.lote(f1); ASSERT (r->>'na_fila')::int = 4, 'com as velhas esperando o pode, a frente 1 não abriu o lote inteiro: ' || r::text;
  r := pg_temp.lote(f2); ASSERT (r->>'na_fila')::int = 4, 'com as velhas esperando o pode, a frente 2 não abriu o lote inteiro: ' || r::text;
  PERFORM pg_temp.fila_ate('2027-01-11 12:00-03', '3 minutes');
  SELECT count(*) FILTER (WHERE mensagem = ANY (v) AND acao = 'enviar'), string_agg(DISTINCT texto, ' | ') FILTER (WHERE acao <> 'enviar') INTO n, x FROM saidas WHERE acao = 'enviar' OR texto LIKE 'textos_velhos%';
  ASSERT n = 0, 'uma velha saiu sem o pode'; ASSERT x LIKE 'textos_velhos 8 mensagens %(4 aberturas)%(4 aberturas)%, pode)', 'o aviso: ' || COALESCE(x, '(nada)');
  ASSERT (SELECT count(*) = 5 FROM saidas WHERE acao = 'enviar') AND (SELECT count(*) = 5 FROM ml.abordagens WHERE dia = '2027-01-11' AND horario = 'manha'), 'a manhã não saiu com 5 novas: ' || (SELECT count(*) FROM saidas WHERE acao = 'enviar');
  -- 12h: o "pode". As 3 novas que faltam e as velhas dividem a tarde e o fim da tarde: 5 e 5 (15 no dia); a última, no dia seguinte.
  o := ml.confirmar_ultima_ordem(true); r := ml.aprovar_lote((o->'campos'->>'lote_id')::bigint, 'aprovar'); ASSERT (r->>'lotes')::int = 2, 'o pode: ' || r::text;
  PERFORM pg_temp.fila_ate('2027-01-11 19:30-03', '3 minutes');
  ASSERT (SELECT max(q.n) <= 5 AND sum(q.n) = 15 FROM (SELECT count(*) AS n FROM ml.abordagens WHERE dia = '2027-01-11' GROUP BY horario) q), 'o dia: ' || (SELECT string_agg(q.h || ' ' || q.n, ', ') FROM (SELECT horario AS h, count(*) AS n FROM ml.abordagens GROUP BY 1) q);
  ASSERT (SELECT count(*) = 8 AND count(DISTINCT mensagem) = 8 FROM saidas WHERE acao = 'enviar' AND NOT mensagem = ANY (v)), 'as novas não saíram todas: ' || (SELECT count(*) FROM saidas WHERE acao = 'enviar' AND NOT mensagem = ANY (v));
  PERFORM pg_temp.relogio('2027-01-12 08:00-03'); PERFORM pg_temp.fila_ate('2027-01-12 19:30-03', '3 minutes');
  ASSERT (SELECT count(DISTINCT mensagem) = 8 FROM saidas WHERE acao = 'enviar' AND mensagem = ANY (v)), 'as velhas não saíram todas: ' || (SELECT count(*) FROM saidas WHERE acao = 'enviar' AND mensagem = ANY (v));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.abordagens GROUP BY dia, horario HAVING count(*) > 5), 'passou de 5 no horário';
  -- Cada velha com a data do dia em que saiu, e nunca duas em menos de 10 minutos.
  ASSERT NOT EXISTS (SELECT 1 FROM saidas s WHERE s.mensagem = ANY (v) AND s.acao = 'enviar' AND s.texto NOT LIKE '%amanhã, dia ' || to_char(s.quando AT TIME ZONE 'America/Sao_Paulo' + interval '1 day', 'DD/MM') || ', sobre%'), 'a data: ' || (SELECT string_agg(DISTINCT texto, ' | ') FROM saidas WHERE mensagem = ANY (v));
  ASSERT NOT EXISTS (SELECT 1 FROM (SELECT quando - lag(quando) OVER (ORDER BY quando) AS d FROM saidas WHERE mensagem = ANY (v) AND acao = 'enviar') q WHERE q.d < interval '9 minutes'), 'rajada';
END
$t$;
ROLLBACK;
