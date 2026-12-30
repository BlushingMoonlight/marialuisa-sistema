-- Teste: o dia que a frase promete e o dia que a pessoa deu (sql/357; DEC-618; travas 52, 107 e 160). Dados inventados.
-- A contagem dos retornos, dia a dia, fica no 357_retornos_dia_a_dia. As frases com e sem dia; o prazo; o retorno nunca antes do dia da pessoa, também quando a etapa muda; o retorno que saiu fecha o
-- "volto a falar no dia"; e as promessas que já estavam abertas, só com o prazo novo, sem aviso nem mensagem.
BEGIN;
-- 1. As frases, numa segunda-feira, 28/12/2026: o dia prometido, e o do "volto a falar com você".
CREATE TEMP TABLE casos (texto text, dia date, volta date);
INSERT INTO casos VALUES
  ('Combinado! Volto a falar com vocês no dia 18/01.', '2027-01-18', '2027-01-18'),
  ('Volto a falar com vocês a partir do dia 18/01, bom descanso!', '2027-01-18', '2027-01-18'),
  ('No dia 18/01 eu volto a falar com você.', '2027-01-18', '2027-01-18'),
  ('Falo com vocês em 18 de janeiro então', '2027-01-18', '2027-01-18'),
  ('Volto a falar com vocês lá pro dia 18', '2027-01-18', '2027-01-18'),
  ('Te chamo na segunda.', '2027-01-04', '2027-01-04'),
  ('Combinado, te chamo na segunda, dia 18/01.', '2027-01-18', '2027-01-18'),
  ('Te chamo na segunda, dia 18/01, combinado?', '2027-01-18', '2027-01-18'),
  ('Volto a falar depois do dia 6.', '2027-01-07', '2027-01-07'),
  ('A gente se fala no dia 16', '2027-01-16', '2027-01-16'),
  ('Vou confirmar e te respondo na quinta', '2026-12-31', NULL),
  ('A equipe te manda a proposta na sexta.', '2027-01-01', NULL),
  ('Volto com a proposta no dia 18/01', '2027-01-18', NULL),
  ('Vamos conversar no dia 18/01', '2027-01-18', '2027-01-18'),
  -- O passado, ou o que pode ser.
  ('Falamos no dia 20', NULL, NULL),
  ('Conversamos no dia 20', NULL, NULL),
  ('Voltamos a falar no dia 20', NULL, NULL),
  ('Retornamos o contato no dia 20', NULL, NULL),
  -- O dia de outra coisa, a pergunta, a oferta, a condição, o "não", o que já passou e a frase sem dia.
  ('Vou confirmar a agenda do dia 18/01 com a equipe e já te retorno', NULL, NULL),
  ('Te aviso se a gerente atende no dia 18/01', NULL, NULL),
  ('Te respondo em breve sobre a consulta do dia 18/01', NULL, NULL),
  ('Te mando a proposta do dia 18/01', NULL, NULL),
  ('Posso te chamar no dia 18/01?', NULL, NULL),
  ('Se quiser, te chamo no dia 18/01', NULL, NULL),
  ('Não volto a falar antes do dia 18/01', NULL, NULL),
  ('Beleza, volto no dia 25/12', NULL, NULL),
  ('Vou confirmar aqui e já volto a falar com você.', NULL, NULL);
DO $t$
DECLARE x record;
BEGIN
  FOR x IN SELECT * FROM casos LOOP
    ASSERT ml.dia_prometido(x.texto, '2026-12-28') IS NOT DISTINCT FROM x.dia, 'o dia de "' || x.texto || '": ' || COALESCE(ml.dia_prometido(x.texto, '2026-12-28')::text, 'nenhum');
    ASSERT ml.dia_da_volta_prometida(x.texto, '2026-12-28') IS NOT DISTINCT FROM x.volta, 'a volta de "' || x.texto || '"';
  END LOOP;
  -- 2. O prazo: o fim do expediente do dia, o dia útil seguinte (o sábado, o feriado), ou 1 dia útil.
  ASSERT ml.prazo_da_promessa('2026-12-28 15:00-03', 'Volto a falar com vocês no dia 18/01.') = '2027-01-18 19:00-03', 'o prazo do dia';
  ASSERT ml.prazo_da_promessa('2026-12-28 15:00-03', 'A gente se fala no dia 16') = '2027-01-18 19:00-03', 'o prazo no sábado';
  ASSERT ml.prazo_da_promessa('2026-12-28 15:00-03', 'Te respondo na sexta') = '2027-01-04 19:00-03', 'o prazo no feriado';
  ASSERT ml.prazo_da_promessa('2026-12-28 15:00-03', 'Já te retorno.') = '2026-12-29 15:00-03' AND ml.prazo_da_promessa('2026-12-28 15:00-03') = '2026-12-29 15:00-03', 'sem dia, 1 dia útil';
END $t$;

CREATE FUNCTION pg_temp.rel(p text, p_etapa text, p_responde boolean DEFAULT true, p_marca text DEFAULT 'rxsync') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint; h text := encode(sha256(('dia357' || p)::bytea), 'hex'); t text := 'venda_' || p_marca;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente(p_marca), 'pessoa', 'Pessoa ' || p, '5500957' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), h, 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, h, 'saida', 'Oi (inventado)', 'enviada', now());
  IF p_responde THEN INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'oi, me conta mais', 'recebida'); END IF;
  SELECT x.id INTO r FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k AND x.tipo = t;
  IF r IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em) SELECT pessoa_id, t, p_etapa, id, CASE WHEN p_responde THEN now() END FROM ml.contatos WHERE id = k RETURNING id INTO r; END IF;
  UPDATE ml.relacoes SET etapa = p_etapa, aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0, retorno_base_em = now() WHERE id = r;
  PERFORM ml.agendar_retorno(r); RETURN r;
END $$;
CREATE FUNCTION pg_temp.fala(p text, p_direcao text, p_texto text, p_retorno boolean DEFAULT false) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, retorno)
  SELECT k.id, k.numero_hmac, p_direcao, p_texto, CASE p_direcao WHEN 'saida' THEN 'enviada' ELSE 'recebida' END, CASE p_direcao WHEN 'saida' THEN clock_timestamp() END, p_retorno
  FROM ml.contatos k WHERE k.nome = 'Pessoa ' || p RETURNING id $$;
CREATE FUNCTION pg_temp.k(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ml.contatos WHERE nome = 'Pessoa ' || p $$;
CREATE FUNCTION pg_temp.as10(d date) RETURNS timestamptz LANGUAGE sql AS $$ SELECT (d + time '10:00') AT TIME ZONE 'America/Sao_Paulo' $$;
CREATE TEMP TABLE guardado (o_que text PRIMARY KEY, v jsonb);
DO $t$
DECLARE
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; d date := ml.dia_de_falar(hoje + 21); dm text := to_char(d, 'DD/MM');
  r bigint; e bigint; j jsonb; antes timestamptz; et text; n integer;
BEGIN
  -- 3. A pessoa dá o dia, em cada etapa da conversa: o próximo retorno fica nele.
  FOREACH et IN ARRAY ARRAY['conversando', 'interessado', 'lead', 'proposta_enviada'] LOOP
    r := pg_temp.rel('357 ' || et, et);
    SELECT retorno_em INTO antes FROM ml.relacoes WHERE id = r;
    ASSERT antes < pg_temp.as10(d), 'o retorno de sempre viria antes';
    e := pg_temp.fala('357 ' || et, 'entrada', 'A gerente só volta no dia ' || dm);
    -- O dia que a IA inventa, ou um antes do dado, não vale.
    ASSERT ml.anotar_retorno_pedido(e, pg_temp.k('357 ' || et), (d - 1)::text)->>'motivo' = 'nao_e_so_responder', et || ': valeu um dia antes do que a pessoa deu';
    ASSERT ml.anotar_retorno_pedido(e, pg_temp.k('357 ' || et), (d + 20)::text)->>'motivo' = 'nao_e_so_responder', et || ': valeu um dia que a pessoa não deu';
    j := ml.anotar_retorno_pedido(e, pg_temp.k('357 ' || et), d::text);
    ASSERT (j->>'ok')::boolean AND (j->>'para_em')::timestamptz = pg_temp.as10(d), et || ': o dia não valeu, ' || j::text;
    ASSERT (SELECT retorno_em = pg_temp.as10(d) AND volta_em = d AND etapa = et FROM ml.relacoes WHERE id = r), et || ': o retorno não ficou no dia';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_pedidos WHERE contato_id = pg_temp.k('357 ' || et)), et || ': abriu um pedido à parte';
    -- A resposta dela e a conversa que segue não trazem o retorno para antes.
    PERFORM pg_temp.fala('357 ' || et, 'saida', 'Combinado. Volto a falar com vocês no dia ' || dm || '.');
    PERFORM pg_temp.fala('357 ' || et, 'saida', 'Te chamo no dia ' || to_char(d - 7, 'DD/MM') || '.');
    PERFORM pg_temp.fala('357 ' || et, 'entrada', 'Obrigada!');
    ASSERT (SELECT retorno_em >= pg_temp.as10(d) FROM ml.relacoes WHERE id = r), et || ': a conversa trouxe o retorno para antes do dia';
  END LOOP;

  -- 4. A etapa avança, e o dia continua; o do "agora não" acaba quando ela volta com interesse.
  PERFORM ml.mover_etapa_pela_conversa(pg_temp.k('357 conversando'), 'interessado');
  ASSERT (SELECT etapa = 'interessado' AND volta_em = d AND retorno_em = pg_temp.as10(d) FROM ml.relacoes WHERE contato_id = pg_temp.k('357 conversando')), 'a etapa nova apagou o dia';
  r := pg_temp.rel('357 agora', 'agora_nao');
  UPDATE ml.relacoes SET volta_em = d WHERE id = r;
  PERFORM ml.mover_etapa_pela_conversa(pg_temp.k('357 agora'), 'interessado');
  ASSERT (SELECT etapa = 'interessado' AND volta_em IS NULL FROM ml.relacoes WHERE id = r), 'o dia do "agora não" ficou';

  -- 5. Só a Maria disse o dia: vale também. O dia perto demais não antecipa o retorno.
  r := pg_temp.rel('357 ela', 'interessado');
  SELECT retorno_em INTO antes FROM ml.relacoes WHERE id = r;
  PERFORM pg_temp.fala('357 ela', 'saida', 'Te chamo no dia ' || to_char(hoje + 1, 'DD/MM') || '.');
  ASSERT (SELECT retorno_em >= antes FROM ml.relacoes WHERE id = r), 'o dia perto antecipou o retorno';
  UPDATE ml.promessas SET fechada_em = now(), fechada_por = 'jean' WHERE contato_id = pg_temp.k('357 ela');
  PERFORM pg_temp.fala('357 ela', 'saida', 'Volto a falar com vocês no dia ' || dm || '.');
  ASSERT (SELECT retorno_em = pg_temp.as10(d) FROM ml.relacoes WHERE id = r), 'o dia que ela disse não virou a data';

  -- 6. A promessa vence no dia; a nova, sem dia, vence antes e passa a valer; o "vou confirmar" não fecha com o retorno.
  ASSERT (SELECT prazo_em = ml.prazo_da_promessa(now(), 'Volto a falar no dia ' || dm) AND prazo_em >= pg_temp.as10(d) FROM ml.promessas
          WHERE contato_id = pg_temp.k('357 ela') AND fechada_em IS NULL), 'o prazo não é o do dia prometido';
  PERFORM pg_temp.fala('357 ela', 'saida', 'Vou confirmar com a equipe e te aviso.');
  ASSERT (SELECT count(*) = 1 AND bool_and(prazo_em < pg_temp.as10(d) AND prometido ~ 'confirmar') FROM ml.promessas WHERE contato_id = pg_temp.k('357 ela') AND fechada_em IS NULL),
    'a promessa sem dia ficou escondida atrás da outra';
  PERFORM pg_temp.fala('357 ela', 'saida', 'Oi, tudo bem por aí?', true);
  ASSERT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = pg_temp.k('357 ela') AND fechada_em IS NULL), 'o retorno fechou o "vou confirmar"';

  -- 7. O retorno que saiu fecha o "volto a falar no dia"; a resposta comum, não.
  PERFORM pg_temp.rel('357 fecha', 'interessado');
  PERFORM pg_temp.fala('357 fecha', 'saida', 'Volto a falar com vocês no dia ' || dm || '.');
  PERFORM pg_temp.fala('357 fecha', 'saida', 'Imagina, bom descanso!');
  ASSERT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = pg_temp.k('357 fecha') AND fechada_em IS NULL), 'a resposta comum fechou';
  PERFORM pg_temp.fala('357 fecha', 'saida', 'Oi, a gerente já voltou?', true);
  ASSERT (SELECT count(*) = 1 AND bool_and(fechada_por = 'retorno') FROM ml.promessas WHERE contato_id = pg_temp.k('357 fecha')), 'o retorno não fechou a promessa com dia';

  -- 8. As que já estavam abertas, com o prazo de antes: uma ainda sem aviso, uma já avisada, uma sem dia.
  FOREACH et IN ARRAY ARRAY['357 aberta', '357 avisada', '357 sem dia'] LOOP
    PERFORM pg_temp.rel(et, 'interessado');
    PERFORM pg_temp.fala(et, 'saida', CASE et WHEN '357 sem dia' THEN 'Vou confirmar com a equipe e te aviso.' ELSE 'Volto a falar com vocês no dia ' || dm || '.' END);
  END LOOP;
  UPDATE ml.promessas SET prazo_em = now() - interval '1 hour' WHERE contato_id IN (pg_temp.k('357 aberta'), pg_temp.k('357 avisada'), pg_temp.k('357 sem dia'));
  UPDATE ml.promessas SET avisada_em = now() - interval '1 minute' WHERE contato_id = pg_temp.k('357 avisada');
  INSERT INTO guardado SELECT 'promessas', jsonb_agg(to_jsonb(p) - 'prazo_em' ORDER BY p.id) FROM ml.promessas p;
  INSERT INTO guardado SELECT 'mensagens', to_jsonb(count(*)) FROM ml.mensagens;
  INSERT INTO guardado SELECT 'relacoes', jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM ml.relacoes x;
END $t$;
\i sql/357_a_data_que_ela_prometeu.sql
DO $t$
DECLARE d date := ml.dia_de_falar((now() AT TIME ZONE 'America/Sao_Paulo')::date + 21); j jsonb;
BEGIN
  ASSERT (SELECT bool_and(prazo_em >= pg_temp.as10(d)) FROM ml.promessas WHERE contato_id IN (pg_temp.k('357 aberta'), pg_temp.k('357 avisada'))), 'o prazo das abertas não mudou';
  ASSERT (SELECT prazo_em < now() FROM ml.promessas WHERE contato_id = pg_temp.k('357 sem dia')), 'a sem dia mudou de prazo';
  ASSERT (SELECT v FROM guardado WHERE o_que = 'promessas') = (SELECT jsonb_agg(to_jsonb(p) - 'prazo_em' ORDER BY p.id) FROM ml.promessas p), 'mudou mais do que o prazo';
  ASSERT (SELECT v FROM guardado WHERE o_que = 'mensagens') = (SELECT to_jsonb(count(*)) FROM ml.mensagens), 'apareceu mensagem';
  ASSERT (SELECT v FROM guardado WHERE o_que = 'relacoes') = (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM ml.relacoes x), 'mexeu nos retornos já marcados';
  -- O aviso sai só da sem dia; com o dia passado, ele leva o dia. Só na hora em que o aviso sai.
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = true;
  UPDATE ml.promessas SET avisada_em = now() WHERE avisada_em IS NULL AND contato_id NOT IN (pg_temp.k('357 aberta'), pg_temp.k('357 avisada'), pg_temp.k('357 sem dia'));
  IF extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo') < 6 AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) AND ml.dentro_da_janela(ml.janela_padrao(), now()) THEN
    SELECT jsonb_agg(a.detalhe::jsonb) INTO j FROM ml.promessas_a_avisar() a WHERE a.aviso = 'promessa_vencida';
    ASSERT jsonb_array_length(j) = 1 AND (j->0->>'contato')::bigint = pg_temp.k('357 sem dia') AND NOT j->0 ? 'dia', 'os avisos: ' || j::text;
    UPDATE ml.promessas SET prazo_em = now() - interval '1 hour' WHERE contato_id = pg_temp.k('357 aberta');
    SELECT jsonb_agg(a.detalhe::jsonb) INTO j FROM ml.promessas_a_avisar() a WHERE a.aviso = 'promessa_vencida';
    ASSERT j->0->>'dia' = to_char(d, 'DD/MM'), 'o aviso sem o dia: ' || COALESCE(j::text, 'nenhum');
  END IF;
END $t$;
ROLLBACK;
