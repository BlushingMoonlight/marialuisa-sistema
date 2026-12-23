-- Dados inventados. Teste: a pergunta (e o "libera") de mais de 24 horas não é respondida sozinha, ao retomar a missão, ao soltar a conversa, na
-- fila e no 05: o Jean recebe um aviso só, com quantas e quais; a pergunta com só uma automática da empresa depois também vira aviso
-- (sql/304, DEC-557, travas 104 e 159). Roda as consultas de verdade do 21 e a do 22. No fim, uma retomada em massa: 15 missões e 80 conversas.
\set consulta_ctx `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Ler o contexto').parameters.query)"`
\set consulta_grava `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Gravar a resposta').parameters.query)"`
BEGIN;
SELECT set_config('teste.ctx', :'consulta_ctx', true) IS NOT NULL AND set_config('teste.grava', :'consulta_grava', true) IS NOT NULL AS lidas;
CREATE FUNCTION pg_temp.com_valores(q text, v text[]) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  FOR i IN REVERSE array_length(v, 1)..1 LOOP q := regexp_replace(q, '\$' || i || '(?![0-9])', quote_literal(v[i]), 'g'); END LOOP;
  RETURN rtrim(q, E'; \n');
END $f$;
-- O começo do 21: o contexto e a porta da supervisão. "vai", ou por que parou.
CREATE FUNCTION pg_temp.le(e bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE c jsonb; k bigint;
BEGIN
  EXECUTE 'SELECT c FROM (' || pg_temp.com_valores(current_setting('teste.ctx'), ARRAY[e::text, '', 'responder', '']) || E'\n) z' INTO c;
  IF NOT (c->>'ok')::boolean THEN RETURN c->>'motivo'; END IF;
  k := (c->>'contato_id')::bigint;
  IF ml.contato_segurado(k) THEN RETURN 'contato_segurado'; END IF;
  RETURN CASE WHEN ml.supervisao(e, k, 'responder')->>'caminho' = 'seguir' THEN 'vai' ELSE 'parou' END;
END $f$;
-- O fim do 21: grava o que a IA escreveu.
CREATE FUNCTION pg_temp.grava(e bigint, t text, p_estado text DEFAULT 'respondeu') RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v text[] := ARRAY['', '', '', '', '', '', 'respondeu', '', '', 'false', 'false', 'false', 'false', '', '', '', '', '', '', '',
                          '', '', '', '', '', '', '', '', '', '', '', '', '', 'false', '', 'false', 'false', '', '']; g jsonb;
BEGIN
  v[1] := e::text; v[2] := (SELECT contato_id FROM ml.mensagens WHERE id = e)::text; v[3] := t; v[7] := p_estado;
  EXECUTE 'SELECT g FROM (' || pg_temp.com_valores(current_setting('teste.grava'), v) || E'\n) z' INTO g;
  RETURN g;
END $f$;
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e304' || p)::bytea), 'hex');
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98765-' || lpad(p, 4, '0'),'numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em, enviada_em)
  VALUES (k, h, l, 'saida', 'Oi, bom dia, aqui é a Maria', 'texto', 'enviada', now() - interval '3 hours', now() - interval '3 hours');
  RETURN k;
END $f$;
CREATE FUNCTION pg_temp.fala(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida', now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.recado(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  WITH l AS (INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) SELECT c.missao_id, 'recado', true, now() FROM ml.contatos c WHERE c.id = k RETURNING id)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, l.id, 'saida', t, 'texto', 'na_fila', now() - make_interval(secs => p_min * 60) FROM ml.contatos c, l WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.missao(k bigint, p_acao text) RETURNS void LANGUAGE sql AS $f$
  SELECT ml.comando_pausar_missao(c.missao_id, p_acao, false, '{}', NULL) FROM ml.contatos c WHERE c.id = k $f$;
CREATE FUNCTION pg_temp.segura(k bigint) RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.comandos WHERE comando = 'segurar_conversa'; SELECT ml.segurar_conversa(k::text) $f$;
CREATE FUNCTION pg_temp.solta(k bigint) RETURNS jsonb LANGUAGE sql AS $f$ SELECT ml.soltar_conversas(c.missao_id, NULL) FROM ml.contatos c WHERE c.id = k $f$;
CREATE FUNCTION pg_temp.escalada(k bigint, e bigint) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, criada_em) VALUES (k, e, 'perguntar', 'pergunta', 'esperando', now() - interval '20 minutes') RETURNING id $f$;
-- O teste roda numa transação só, e o now() não anda: o que já aconteceu vai para trás, com a ordem mantida.
CREATE FUNCTION pg_temp.anda(k bigint, p interval) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p, tentou_em = tentou_em - p, enviando_em = enviando_em - p, sai_depois_de = sai_depois_de - p WHERE contato_id = k;
  UPDATE ml.escaladas SET criada_em = criada_em - p, liberada_em = liberada_em - p, usada_em = usada_em - p WHERE contato_id = k;
  UPDATE ml.contatos SET segurada_em = segurada_em - p WHERE id = k;
  UPDATE ml.perguntas_ao_jean SET guardada_em = guardada_em - p WHERE contato_id = k;
  UPDATE ml.missoes SET retomada_em = retomada_em - p WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k) $f$;
-- Uma rodada do 22, pela consulta inteira dele (o envio incluído): a ação e o número da mensagem.
CREATE FUNCTION pg_temp.rodada(k bigint) RETURNS TABLE(acao text, m bigint, t text) LANGUAGE sql AS $f$
  SELECT f.acao, COALESCE(f.entrada_id, f.mensagem_id), COALESCE(f.texto, f.motivo)
  FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(50, ARRAY['', ''])) f
  WHERE f.contato_id = k OR (f.contato_id IS NULL AND f.acao = 'conferir_resposta') $f$;
CREATE FUNCTION pg_temp.ve(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE(string_agg(acao || ':' || m, ','), '(nada)') FROM pg_temp.rodada(k) $f$;
CREATE FUNCTION pg_temp.saiu(p bigint) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL, tentou_em = NULL WHERE id = p $f$;

-- Uma volta: o 05 (se pedido) e o 22 inteiro, com o 21 atrás, de todas as conversas, como em produção (5 por rodada). Conta o que sai.
CREATE TEMP TABLE saidas (contato bigint, acao text, texto text) ON COMMIT DROP;
CREATE FUNCTION pg_temp.volta(p_05 boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f record; q bigint[] := '{}'; e bigint; c bigint;
BEGIN
  IF p_05 THEN q := ARRAY(SELECT mensagem_id FROM ml.retomar_sem_resposta_ia()); END IF;
  FOR f IN SELECT * FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(5, ARRAY['', ''])) z LOOP
    IF f.acao = 'enviar' THEN PERFORM pg_temp.saiu(f.mensagem_id); INSERT INTO saidas VALUES (f.contato_id, 'enviar', f.texto);
    ELSIF f.acao = 'reescrever' THEN q := q || f.entrada_id;
    ELSE INSERT INTO saidas VALUES (f.contato_id, 'aviso', f.motivo); END IF;
  END LOOP;
  FOREACH e IN ARRAY q LOOP
    c := (SELECT contato_id FROM ml.mensagens WHERE id = e);
    CONTINUE WHEN pg_temp.le(e) <> 'vai' OR (ml.calar_resposta_automatica(e, c, false)->>'calar')::boolean;
    PERFORM pg_temp.grava(e, 'Aceita sim');
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.passa(p interval) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p, tentou_em = tentou_em - p, enviando_em = enviando_em - p, sai_depois_de = sai_depois_de - p;
  UPDATE ml.escaladas SET criada_em = criada_em - p, liberada_em = liberada_em - p, usada_em = usada_em - p;
  UPDATE ml.contatos SET segurada_em = segurada_em - p WHERE segurada_em IS NOT NULL;
  UPDATE ml.perguntas_ao_jean SET guardada_em = guardada_em - p;
  UPDATE ml.missoes SET retomada_em = retomada_em - p WHERE retomada_em IS NOT NULL $f$;
CREATE FUNCTION pg_temp.respondeu(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em, enviada_em)
  SELECT k, c.numero_hmac, 'saida', t, 'texto', 'enviada', now() - make_interval(secs => p_min * 60), now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;

DO $t$
DECLARE k bigint; k2 bigint; e bigint; e2 bigint; x bigint; i bigint; v text; r jsonb; c text; n int := 0; dia CONSTANT numeric := 1440;
  auto CONSTANT text := 'Olá! No momento estamos fora do horário de atendimento. Retornaremos em breve.';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada';
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1. A retomada, pelos três jeitos de a pergunta estar esperando. A de 20 dias vira um aviso; a de 5 horas é respondida.
  FOREACH c IN ARRAY ARRAY['05', 'fila', 'libera'] LOOP
    n := n + 1; TRUNCATE saidas; k := pg_temp.novo('1' || n); k2 := pg_temp.novo('2' || n); PERFORM pg_temp.missao(k, 'pausar'); PERFORM pg_temp.missao(k2, 'pausar');
    e := pg_temp.fala(k, 'Aceita cartão?', 20 * dia); e2 := pg_temp.fala(k2, 'Aceita cartão?', 300);
    IF c = '05' THEN UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id IN (e, e2);
    ELSIF c = 'fila' THEN PERFORM ml.enfileirar_resposta(k, 'Aceita sim', 'texto'), ml.enfileirar_resposta(k2, 'Aceita sim', 'texto');
      UPDATE ml.mensagens m SET criada_em = (SELECT y.criada_em FROM ml.mensagens y WHERE y.id IN (e, e2) AND y.contato_id = m.contato_id) WHERE m.contato_id IN (k, k2) AND m.estado = 'na_fila';
    ELSE PERFORM pg_temp.respondeu(k, 'Vou confirmar com a equipe', 20 * dia - 1), pg_temp.respondeu(k2, 'Vou confirmar com a equipe', 299);
      INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', 'Aceita sim', now() - interval '19 days'), (k2, e2, 'perguntar', 'pergunta', 'liberada', 'Aceita sim', now() - interval '4 hours');
      PERFORM pg_temp.le(e), pg_temp.le(e2); END IF;
    PERFORM pg_temp.missao(k, 'retomar'), pg_temp.missao(k2, 'retomar'); PERFORM pg_temp.passa('1 minute'); PERFORM pg_temp.volta(true);
    ASSERT NOT EXISTS (SELECT 1 FROM saidas WHERE acao = 'aviso'), format('1 (%s): avisou antes de juntar', c);
    FOR i IN 1..5 LOOP PERFORM pg_temp.passa('6 minutes'); PERFORM pg_temp.volta(i = 5); END LOOP;
    SELECT string_agg(acao || ' ' || CASE contato WHEN k THEN 'velha' WHEN k2 THEN 'nova' ELSE texto END, ' | ' ORDER BY acao) INTO v FROM saidas;
    ASSERT v = 'aviso perguntas_ao_jean 1. Pergunta de mais de 24 horas, Empresa 1' || n || ' (20 dias) | enviar nova', format('1 (%s): %s', c, v);
    PERFORM pg_temp.missao(k, 'encerrar'), pg_temp.missao(k2, 'encerrar');
  END LOOP;

  -- 2. Ele decide: o "libera" de agora, numa pergunta de 20 dias, vale; o recado também; e, se a pessoa escreveu de novo, vale a mensagem nova.
  k := pg_temp.novo('30'); e := pg_temp.fala(k, 'Aceita cartão?', 20 * dia); ASSERT pg_temp.le(e) = 'pergunta_velha', '2: respondeu a uma pergunta de 20 dias';
  x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x; PERFORM ml.liberar_contato(x, 'Aceita sim');
  ASSERT pg_temp.le(e) = 'vai', '2: o libera de agora não valeu: ' || pg_temp.le(e);
  k := pg_temp.novo('31'); e := pg_temp.fala(k, 'Aceita cartão?', 20 * dia); PERFORM ml.guardar_para_o_jean(e, 'velha'); PERFORM pg_temp.recado(k, 'Aceita sim', 0);
  k2 := pg_temp.novo('32'); e2 := pg_temp.fala(k2, 'Aceita cartão?', 20 * dia); PERFORM ml.guardar_para_o_jean(e2, 'velha'); e2 := pg_temp.fala(k2, 'E pix?', 0);
  ASSERT pg_temp.le(e2) = 'vai', '2: a mensagem nova não foi respondida';
  UPDATE ml.perguntas_ao_jean SET guardada_em = now() - interval '3 minutes' WHERE dito_em IS NULL; UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE contato_id IN (k, k2) AND criada_em > now() - interval '1 minute';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_para_avisar()), '2: avisou do que já se resolveu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE dito_em IS NULL), '2: avisou do que já se resolveu';
  UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada';

  -- 3. A conversa segurada e solta, com 20 dias: também vira aviso, uma vez, mesmo soltando de novo. Quem pediu para sair e a segurada não entram.
  TRUNCATE saidas; k := pg_temp.novo('40'); e := pg_temp.fala(k, 'Aceita cartão?', 20 * dia); PERFORM pg_temp.segura(k); ASSERT NOT ml.guardar_para_o_jean(e, 'velha'), '3: a segurada entrou no aviso';
  FOR i IN 1..2 LOOP PERFORM pg_temp.solta(k); PERFORM pg_temp.volta(false); PERFORM pg_temp.passa('3 minutes'); PERFORM pg_temp.volta(false); PERFORM pg_temp.segura(k); END LOOP;
  ASSERT (SELECT count(*) = 1 AND bool_and(acao = 'aviso') FROM saidas), '3: ' || COALESCE((SELECT string_agg(acao || ' ' || texto, ' | ') FROM saidas), '(nada)');
  PERFORM pg_temp.solta(k); INSERT INTO ml.bloqueios (numero_hmac) SELECT numero_hmac FROM ml.contatos WHERE id = k; ASSERT NOT ml.guardar_para_o_jean(e, 'velha'), '3: avisou de quem pediu para sair';
  UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada';
  -- Fora da janela da missão (a que só abre daqui a 3 dias), retomada ou solta: o aviso vem do mesmo jeito, a qualquer hora em que o teste rode.
  FOREACH c IN ARRAY ARRAY['retomada', 'solta'] LOOP
    n := n + 1; TRUNCATE saidas; k := pg_temp.novo('4' || n); e := pg_temp.fala(k, 'Aceita cartão?', 20 * dia); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
    UPDATE ml.missoes SET janela = jsonb_build_object('dias', jsonb_build_array(extract(isodow FROM (now() AT TIME ZONE 'America/Sao_Paulo') + interval '3 days')::int), 'inicio', '08:00', 'fim', '19:00')
    WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
    ASSERT NOT ml.dentro_da_janela((SELECT mi.janela FROM ml.missoes mi JOIN ml.contatos y ON y.missao_id = mi.id WHERE y.id = k), now()), '3: a janela estava aberta';
    IF c = 'retomada' THEN PERFORM pg_temp.missao(k, 'pausar'); PERFORM pg_temp.missao(k, 'retomar'); ELSE PERFORM pg_temp.segura(k); PERFORM pg_temp.solta(k); END IF;
    FOR i IN 1..3 LOOP PERFORM pg_temp.volta(true); PERFORM pg_temp.passa('3 minutes'); END LOOP;
    SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
    ASSERT v = 'aviso perguntas_ao_jean 1. Pergunta de mais de 24 horas, Empresa 4' || n || ' (20 dias)', format('3 (%s, fora da janela): %s', c, COALESCE(v, '(nada)'));
    PERFORM pg_temp.missao(k, 'encerrar');
  END LOOP;

  -- Quem escreveu depois de a missão acabar, com a IA fora por mais de 24 horas: também vira aviso. E, com duas missões, o aviso diz a de cada uma.
  TRUNCATE saidas; k := pg_temp.novo('45'); k2 := pg_temp.novo('46'); UPDATE ml.missoes SET apelido = 'o orçamento do piso' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k); UPDATE ml.missoes SET apelido = 'o orçamento do forro' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k2);
  PERFORM pg_temp.missao(k, 'encerrar'); e := pg_temp.fala(k, 'Vocês ainda precisam do orçamento?', 2 * dia); UPDATE ml.mensagens SET estado = 'sem_resposta_ia', depois_da_missao = true WHERE id = e;
  FOR i IN 1..3 LOOP PERFORM pg_temp.volta(true); PERFORM pg_temp.passa('3 minutes'); END LOOP;
  SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
  ASSERT v = 'aviso perguntas_ao_jean 1. Pergunta de mais de 24 horas, Empresa 45 (2 dias)', '3 (depois da missão): ' || COALESCE(v, '(nada)');
  TRUNCATE saidas; e := pg_temp.fala(k, 'Alguém?', 1.5 * dia); UPDATE ml.mensagens SET estado = 'sem_resposta_ia', depois_da_missao = true WHERE id = e; e := pg_temp.fala(k2, 'Aceita cartão?', 3 * dia); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
  FOR i IN 1..3 LOOP PERFORM pg_temp.volta(true); PERFORM pg_temp.passa('3 minutes'); END LOOP;
  SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
  ASSERT v = 'aviso perguntas_ao_jean 2. Pergunta de mais de 24 horas. O orçamento do piso, Empresa 45 (1 dia). O orçamento do forro, Empresa 46 (3 dias)', '3 (duas missões): ' || COALESCE(v, '(nada)');
  PERFORM pg_temp.missao(k2, 'encerrar');
  -- 4 (item 255). A missão pausada, e só uma automática depois da pergunta comum ou do "libera": na volta, um aviso, e nada sai à pessoa.
  FOREACH c IN ARRAY ARRAY['pergunta', 'libera antes', 'libera depois'] LOOP
    n := n + 1; TRUNCATE saidas; k := pg_temp.novo('5' || n); e := pg_temp.fala(k, 'Aceita cartão?', 10);
    IF c = 'pergunta' THEN UPDATE ml.mensagens SET criada_em = now() - interval '9 minutes', enviada_em = now() - interval '9 minutes' WHERE contato_id = k AND direcao = 'saida';
    ELSE PERFORM pg_temp.respondeu(k, 'Vou confirmar com a equipe', 9); x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x; END IF;
    PERFORM pg_temp.missao(k, 'pausar'); IF c = 'pergunta' THEN PERFORM pg_temp.le(e); END IF;
    IF c = 'libera antes' THEN r := ml.liberar_contato(x, 'Aceita sim'); PERFORM pg_temp.le((r->>'mensagem_id')::bigint); END IF;
    e2 := pg_temp.fala(k, auto, 7); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e2;   -- o que a entrada faz na pausa
    IF c = 'libera depois' THEN r := ml.liberar_contato(x, 'Aceita sim'); PERFORM pg_temp.le((r->>'mensagem_id')::bigint); END IF;
    PERFORM pg_temp.missao(k, 'retomar'); PERFORM pg_temp.passa('1 minute'); PERFORM pg_temp.volta(true);
    FOR i IN 1..4 LOOP PERFORM pg_temp.passa('6 minutes'); PERFORM pg_temp.volta(true); END LOOP;
    SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
    ASSERT v = 'aviso perguntas_ao_jean 1. Só chegou uma resposta automática depois da pergunta, Empresa 5' || n || ' (hoje)', format('4 (%s): %s', c, COALESCE(v, '(nada)'));
    PERFORM pg_temp.missao(k, 'encerrar');
  END LOOP;
  -- 4b (DEC-566). O mesmo com o "libera" sem orientação e com o das outras escaladas, antes e depois da automática, e na missão da empresa.
  CREATE OR REPLACE FUNCTION ml.frente_trabalha(p_frente bigint) RETURNS boolean LANGUAGE sql STABLE AS $f$ SELECT current_setting('t304.frente', true) = 'sim' $f$;
  FOREACH c IN ARRAY ARRAY['pergunta|antes|', 'pergunta|depois|', 'lgpd|depois|Pode responder que apagamos', 'preco|depois|', 'preco|antes|Aceita sim', 'excecao|depois|Aceita sim', 'preco|depois|Aceita sim|empresa'] LOOP
    n := n + 1; TRUNCATE saidas; k := pg_temp.novo('5' || n); e := pg_temp.fala(k, 'Aceita cartão?', 10); x := pg_temp.escalada(k, e);
    IF c LIKE 'pergunta%' THEN PERFORM pg_temp.respondeu(k, 'Vou confirmar com a equipe', 9); UPDATE ml.escaladas SET pela_maria = true WHERE id = x;
    ELSE UPDATE ml.mensagens SET criada_em = now() - interval '9 minutes', enviada_em = now() - interval '9 minutes' WHERE contato_id = k AND direcao = 'saida';
      UPDATE ml.escaladas SET tipo = split_part(c, '|', 1), saida = 'escalar' WHERE id = x; UPDATE ml.contatos SET pausado_em = now() - interval '8 minutes' WHERE id = k; END IF;
    PERFORM pg_temp.missao(k, 'pausar'), set_config('t304.frente', 'nao', true);
    IF c LIKE '%empresa' THEN UPDATE ml.missoes SET da_empresa = true WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k); END IF;
    FOR i IN 1..2 LOOP
      IF (i = 1) = (split_part(c, '|', 2) = 'antes') THEN r := ml.liberar_contato(x, NULLIF(split_part(c, '|', 3), '')); ASSERT (r->>'ok')::boolean, '4b: ' || r::text;
        IF r->>'mensagem_id' IS NOT NULL THEN PERFORM pg_temp.le((r->>'mensagem_id')::bigint); END IF;
      ELSE e2 := pg_temp.fala(k, auto, 7); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e2; END IF;
    END LOOP;
    PERFORM set_config('t304.frente', 'sim', true); UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
    ASSERT (SELECT mi.estado = 'em_andamento' FROM ml.missoes mi JOIN ml.contatos o ON o.missao_id = mi.id WHERE o.id = k), '4b: a missão não voltou';
    PERFORM pg_temp.passa('1 minute'); PERFORM pg_temp.volta(true);
    FOR i IN 1..3 LOOP PERFORM pg_temp.passa('6 minutes'); PERFORM pg_temp.volta(true); END LOOP;
    SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
    ASSERT v = 'aviso perguntas_ao_jean 1. Só chegou uma resposta automática depois da pergunta, Empresa 5' || n || ' (hoje)', format('4b (%s): %s', c, COALESCE(v, '(nada)'));
    UPDATE ml.missoes SET da_empresa = false WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k); PERFORM pg_temp.missao(k, 'encerrar');
  END LOOP;
END
$t$;

-- 5. A retomada em massa: 15 missões pausadas, 80 conversas de várias idades (6 numa missão, 5 ou 6 nas outras) e uma abertura à espera em cada missão,
-- retomadas uma por minuto. Quem recebe, o quê, e quantos avisos o Jean recebe.
CREATE TEMP TABLE massa (contato bigint PRIMARY KEY, missao bigint, tipo text, idade interval, abertura boolean) ON COMMIT DROP;
DO $t$
DECLARE k bigint; e bigint; m bigint; h text; s int; j int; t text; mi bigint[] := '{}'; ho numeric; i int; v text;
  -- As idades, em horas: 3 de menos de 24, e 5 de 1 a 20 dias.
  idades CONSTANT numeric[] := ARRAY[2, 9, 22, 25, 72, 168, 312, 480];
  tipos CONSTANT text[] := ARRAY['na pausa', 'na fila', 'libera antigo', 'libera de hoje', 'respondida', 'escreveu de novo', 'so automatica', 'pediu para sair', 'segurada', 'na pausa'];
BEGIN
  TRUNCATE saidas;
  FOR s IN 1..15 LOOP
    k := pg_temp.novo((600 + s)::text); m := (SELECT missao_id FROM ml.contatos WHERE id = k); mi := mi || m; INSERT INTO massa VALUES (k, m, 'abertura', NULL, true);
    -- A abertura que esperava na fila.
    UPDATE ml.mensagens SET estado = 'na_fila', enviada_em = NULL, criada_em = now() WHERE contato_id = k; PERFORM pg_temp.missao(k, 'pausar');
  END LOOP;
  FOR s IN 0..79 LOOP
    m := mi[1 + s % 15]; t := tipos[1 + s % 10]; ho := idades[1 + (s / 10)]; h := encode(sha256(('massa' || s)::bytea), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    SELECT m, 'empresa', 'Inventada ' || (s + 1), '551198766' || lpad(s::text, 4, '0'), h, 'indicacao_jean', 'teste', 'teste', 'respondeu', true, 'avx', c.papel_negocio FROM ml.contatos c WHERE c.missao_id = m LIMIT 1 RETURNING id INTO k;
    INSERT INTO massa VALUES (k, m, t, make_interval(secs => (ho * 3600)::int), false);
    PERFORM pg_temp.respondeu(k, 'Oi, aqui é a Maria', ho * 60 + 2); e := pg_temp.fala(k, 'Aceita cartão?', ho * 60);
    IF t IN ('na pausa', 'segurada', 'pediu para sair', 'escreveu de novo', 'so automatica') THEN UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e; END IF;
    IF t = 'na fila' THEN PERFORM ml.enfileirar_resposta(k, 'Aceita sim', 'texto'); UPDATE ml.mensagens SET criada_em = now() - make_interval(secs => (ho * 3600 - 60)::int) WHERE contato_id = k AND estado = 'na_fila';
    ELSIF t LIKE 'libera%' THEN PERFORM pg_temp.respondeu(k, 'Vou confirmar com a equipe', ho * 60 - 1);
      INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', 'Aceita sim', CASE WHEN t = 'libera antigo' THEN now() - make_interval(secs => (ho * 3600 - 600)::int) ELSE now() - interval '30 minutes' END);
      PERFORM pg_temp.le(e);
    ELSIF t = 'respondida' THEN PERFORM pg_temp.respondeu(k, 'Aceita sim', ho * 60 - 1);
    ELSIF t = 'escreveu de novo' THEN e := pg_temp.fala(k, 'Oi, ainda aceita?', 40); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
    ELSIF t = 'so automatica' THEN e := pg_temp.fala(k, 'Olá! No momento estamos fora do horário de atendimento. Retornaremos em breve.', ho * 60 - 1); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
    ELSIF t = 'pediu para sair' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k; INSERT INTO ml.bloqueios (numero_hmac) VALUES (h);
    ELSIF t = 'segurada' THEN PERFORM pg_temp.segura(k); END IF;
  END LOOP;
  -- As estatísticas do que esta transação criou: sem elas, o plano feito com as tabelas vazias leva minutos, conforme o dia do banco.
  ANALYZE ml.mensagens, ml.contatos, ml.missoes, ml.lotes, ml.escaladas, ml.bloqueios, ml.perguntas_ao_jean;
  -- As 15, uma por minuto, com o 22 entre elas.
  FOR s IN 1..15 LOOP PERFORM ml.comando_pausar_missao(mi[s], 'retomar', false, '{}', NULL); PERFORM pg_temp.volta(false); PERFORM pg_temp.passa('1 minute'); END LOOP;
  -- O 05 na hora cheia, e mais de 1 hora de fila, até o 05 seguinte.
  PERFORM pg_temp.volta(true); FOR s IN 1..15 LOOP PERFORM pg_temp.passa('5 minutes'); PERFORM pg_temp.volta(s = 12); END LOOP;
  FOR v IN SELECT format('%s | %s | conversas %s | mensagens %s | pessoas %s', x.tipo, CASE WHEN x.tipo = 'abertura' THEN '' WHEN x.idade < interval '24 hours' THEN 'menos de 24 h' ELSE 'mais de 24 h' END,
             count(DISTINCT x.contato), count(z.contato), count(DISTINCT z.contato)) FROM massa x LEFT JOIN saidas z ON z.contato = x.contato AND z.acao = 'enviar' GROUP BY x.tipo, x.idade < interval '24 hours' ORDER BY 1
  LOOP RAISE INFO '%', v; END LOOP;
  FOR v IN SELECT acao || ' ' || texto FROM saidas WHERE acao = 'aviso' LOOP RAISE INFO '%', v; END LOOP;
  -- As aberturas saem como sempre, uma por missão.
  ASSERT (SELECT count(*) = 15 AND count(DISTINCT z.contato) = 15 FROM saidas z JOIN massa x ON x.contato = z.contato AND x.abertura WHERE z.acao = 'enviar'), '5: as aberturas mudaram';
  -- Recebe quem perguntou há menos de 24 horas, quem escreveu de novo e quem teve o "libera" de hoje: uma mensagem cada um; e ninguém mais.
  ASSERT NOT EXISTS (SELECT 1 FROM massa x LEFT JOIN LATERAL (SELECT count(*) AS n FROM saidas z WHERE z.contato = x.contato AND z.acao = 'enviar') z ON true WHERE NOT x.abertura
    AND z.n <> CASE WHEN x.tipo IN ('escreveu de novo', 'libera de hoje') OR (x.tipo IN ('na pausa', 'na fila', 'libera antigo') AND x.idade < interval '24 hours') THEN 1 ELSE 0 END),
    '5: saiu mensagem a mais ou a menos: ' || (SELECT string_agg(DISTINCT x.tipo || ' ' || x.idade, ', ') FROM massa x LEFT JOIN LATERAL (SELECT count(*) AS n FROM saidas z WHERE z.contato = x.contato AND z.acao = 'enviar') z ON true WHERE NOT x.abertura
    AND z.n <> CASE WHEN x.tipo IN ('escreveu de novo', 'libera de hoje') OR (x.tipo IN ('na pausa', 'na fila', 'libera antigo') AND x.idade < interval '24 hours') THEN 1 ELSE 0 END);
  -- Cada pergunta velha, e a que só teve a automática, aparece num aviso, uma vez; e são poucos avisos.
  ASSERT NOT EXISTS (SELECT 1 FROM massa x JOIN ml.contatos c ON c.id = x.contato WHERE NOT x.abertura AND (SELECT count(*) FROM saidas z WHERE z.acao = 'aviso' AND z.texto LIKE '%, ' || c.nome || ' (%')
    <> CASE WHEN x.tipo = 'so automatica' OR (x.tipo IN ('na pausa', 'na fila', 'libera antigo') AND x.idade > interval '24 hours') THEN 1 ELSE 0 END), '5: uma pergunta ficou fora do aviso, ou foi avisada duas vezes';
  ASSERT (SELECT count(*) <= 3 FROM saidas WHERE acao = 'aviso'), '5: rajada de avisos';
END
$t$;
ROLLBACK;
