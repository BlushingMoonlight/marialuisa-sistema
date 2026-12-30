-- Dados inventados. Teste: a resposta que o Jean liberou e a pergunta de quem esperava não se perdem com a conversa segurada e
-- solta nem com a missão pausada no meio, e a segunda execução do 21 não corta a resposta que está saindo (sql/298, DEC-551,
-- travas 104 e 159). Roda as consultas de verdade do 21 ("Ler o contexto" e "Gravar a resposta"), tiradas do n8n/21, com os
-- valores no texto, como o n8n põe. No fim, um sorteio de sequências de pausa, retomada, segurar, soltar, "libera" e balões.
\set consulta_ctx `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Ler o contexto').parameters.query)"`
\set consulta_grava `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Gravar a resposta').parameters.query)"`
BEGIN;
SELECT set_config('teste.ctx', :'consulta_ctx', true) IS NOT NULL AND set_config('teste.grava', :'consulta_grava', true) IS NOT NULL AS lidas;
CREATE FUNCTION pg_temp.com_valores(q text, v text[]) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  FOR i IN REVERSE array_length(v, 1)..1 LOOP q := regexp_replace(q, '\$' || i || '(?![0-9])', quote_literal(v[i]), 'g'); END LOOP;
  RETURN rtrim(q, E'; \n');
END $f$;
-- O começo do 21: o contexto e a orientação do Jean. "vai", ou por que parou.
CREATE FUNCTION pg_temp.le(e bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE c jsonb; k bigint;
BEGIN
  EXECUTE 'SELECT c FROM (' || pg_temp.com_valores(current_setting('teste.ctx'), ARRAY[e::text, '', 'responder', '']) || E'\n) z' INTO c;
  IF NOT (c->>'ok')::boolean THEN RETURN c->>'motivo'; END IF;
  k := (c->>'contato_id')::bigint;
  IF ml.contato_segurado(k) THEN RETURN 'contato_segurado'; END IF;
  RETURN CASE WHEN ml.orientacao_do_jean(e, k, 'responder')->>'caminho' = 'seguir' THEN 'vai' ELSE 'parou' END;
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
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e298' || p)::bytea), 'hex');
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
  SELECT f.acao, COALESCE(f.entrada_id, f.mensagem_id), f.texto
  FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(50, ARRAY['', ''])) f
  WHERE f.contato_id = k OR (f.contato_id IS NULL AND f.acao = 'conferir_resposta') $f$;
CREATE FUNCTION pg_temp.ve(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE(string_agg(acao || ':' || m, ','), '(nada)') FROM pg_temp.rodada(k) $f$;
CREATE FUNCTION pg_temp.saiu(p bigint) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL, tentou_em = NULL WHERE id = p $f$;

DO $t$
DECLARE k bigint; e bigint; e2 bigint; i bigint; o bigint; x bigint; v text; r jsonb; c text; n int := 0;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1 (item 250). Ela disse "vou confirmar", o Jean liberou, a IA escreveu, a conversa foi segurada antes de sair e depois solta: a ordem
  -- volta a valer, com a orientação, e a IA escreve de novo, uma vez.
  k := pg_temp.novo('1'); e := pg_temp.fala(k, 'Aceita cartão?', 60); PERFORM pg_temp.grava(e, 'Vou confirmar com a equipe'); PERFORM pg_temp.anda(k, '30 minutes');
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = criada_em WHERE contato_id = k AND estado = 'na_fila';
  x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x;
  r := ml.liberar_contato(x, 'Aceita só no débito'); ASSERT r->>'mensagem_id' = e::text AND pg_temp.le(e) = 'vai', '1: ' || r::text;
  PERFORM pg_temp.anda(k, '1 minute'); ASSERT (pg_temp.grava(e, 'Aceita no débito')->>'ok')::boolean, '1: o libera não gravou';
  PERFORM pg_temp.segura(k); PERFORM pg_temp.anda(k, '1 minute'); ASSERT pg_temp.ve(k) = '(nada)', '1: saiu com a conversa segurada';
  PERFORM pg_temp.solta(k);
  v := pg_temp.ve(k); ASSERT v = 'reescrever:' || e, '1: a resposta liberada sumiu ao soltar: ' || v;
  ASSERT pg_temp.le(e) = 'vai' AND ml.orientacao_do_jean(e, k, 'responder')->>'orientacao' = 'Aceita só no débito', '1: a orientação do Jean não voltou';
  ASSERT (pg_temp.grava(e, 'Só no débito')->>'ok')::boolean AND pg_temp.grava(e, 'Só no débito mesmo')->>'motivo' = 'ja_respondida', '1: não gravou, ou gravou duas';
  PERFORM pg_temp.anda(k, '10 minutes'); ASSERT pg_temp.ve(k) LIKE 'enviar:%', '1: a resposta não saiu';

  -- 2. O mesmo com as palavras do Jean, liberadas antes ou durante a conversa segurada: voltam à fila como ele escreveu, uma vez.
  FOREACH c IN ARRAY ARRAY['antes', 'durante'] LOOP
    n := n + 1; k := pg_temp.novo('2' || n); e := pg_temp.fala(k, 'Aceita cartão?', 60); PERFORM pg_temp.grava(e, 'Vou confirmar com a equipe'); PERFORM pg_temp.anda(k, '30 minutes');
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = criada_em WHERE contato_id = k AND estado = 'na_fila';
    x := pg_temp.escalada(k, e); IF c = 'durante' THEN PERFORM pg_temp.segura(k); PERFORM pg_temp.anda(k, '1 minute'); END IF;
    r := ml.liberar_contato(x, 'Aceita só no débito'); i := (r->>'na_fila')::bigint; ASSERT (r->>'palavras_do_jean')::boolean, '2: ' || r::text;
    IF c = 'antes' THEN PERFORM pg_temp.anda(k, '1 minute'); PERFORM pg_temp.segura(k); END IF;
    PERFORM pg_temp.anda(k, '10 minutes'); ASSERT pg_temp.ve(k) = '(nada)', '2: saiu com a conversa segurada';
    PERFORM pg_temp.solta(k); v := pg_temp.ve(k);
    ASSERT v = 'enviar:' || i AND (SELECT texto LIKE 'Aceita só no débito%' FROM ml.mensagens WHERE id = i), format('2 (%s): as palavras do Jean sumiram: %s', c, v);
    PERFORM pg_temp.saiu(i); PERFORM pg_temp.segura(k); PERFORM pg_temp.solta(k); ASSERT pg_temp.ve(k) = '(nada)', '2: saiu de novo';
  END LOOP;
  -- Se a pessoa escreveu depois, as palavras não saem fora de hora: a IA responde à mais nova, com a orientação.
  k := pg_temp.novo('23'); e := pg_temp.fala(k, 'Aceita cartão?', 60); x := pg_temp.escalada(k, e); r := ml.liberar_contato(x, 'Aceita só no débito'); PERFORM pg_temp.anda(k, '1 minute');
  PERFORM pg_temp.segura(k); e2 := pg_temp.fala(k, 'E pix?', 0); PERFORM pg_temp.solta(k); v := pg_temp.ve(k);
  ASSERT v = 'reescrever:' || e2 AND ml.orientacao_do_jean(e2, k, 'responder')->>'orientacao' = 'Aceita só no débito', '2: a conversa andou: ' || v;
  -- E, se o Jean respondeu por recado no meio, nada volta.
  k := pg_temp.novo('24'); e := pg_temp.fala(k, 'Aceita cartão?', 60); x := pg_temp.escalada(k, e); r := ml.liberar_contato(x, 'Aceita só no débito'); PERFORM pg_temp.anda(k, '9 minutes');
  PERFORM pg_temp.segura(k); o := pg_temp.recado(k, 'Aceita no débito e no pix', 3); PERFORM pg_temp.saiu(o); PERFORM pg_temp.solta(k);
  ASSERT pg_temp.ve(k) = '(nada)', '2: saiu por cima do recado do Jean';
  -- Quem saiu, o "parar tudo" e a lista de quem ela não responde continuam segurando.
  k := pg_temp.novo('25'); e := pg_temp.fala(k, 'Aceita cartão?', 60); x := pg_temp.escalada(k, e); r := ml.liberar_contato(x, 'Aceita só no débito'); PERFORM pg_temp.segura(k); PERFORM pg_temp.anda(k, '9 minutes');
  PERFORM pg_temp.solta(k); UPDATE ml.estado_geral SET parado = true; ASSERT pg_temp.ve(k) = '(nada)', '2: saiu com o parar tudo'; UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.bloqueios (numero_hmac) SELECT numero_hmac FROM ml.contatos WHERE id = k;
  ASSERT pg_temp.ve(k) = '(nada)', '2: mandou enviar';
  ASSERT (SELECT motivo = 'bloqueado' FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), '2: saiu para quem pediu para sair';

  -- 3. O "libera" dado com a conversa segurada, para a IA escrever: o 21 para, e a resposta vem ao soltar.
  k := pg_temp.novo('30'); e := pg_temp.fala(k, 'Aceita cartão?', 60); PERFORM pg_temp.grava(e, 'Vou confirmar com a equipe'); PERFORM pg_temp.anda(k, '30 minutes');
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = criada_em WHERE contato_id = k AND estado = 'na_fila';
  x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x; PERFORM pg_temp.segura(k); PERFORM ml.liberar_contato(x, 'Aceita só no débito');
  ASSERT pg_temp.le(e) = 'contato_segurado', '3: o 21 passou da porta'; PERFORM pg_temp.anda(k, '1 minute'); PERFORM pg_temp.solta(k);
  v := pg_temp.ve(k); ASSERT v = 'reescrever:' || e, '3: o libera com a conversa segurada se perdeu: ' || v;
  ASSERT (pg_temp.grava(e, 'Só no débito')->>'ok')::boolean AND pg_temp.ve(k) NOT LIKE '%reescrever%', '3: não gravou, ou foi pedida duas vezes';
  -- Com uma automática da empresa por último, o 21 não escreveria: o Jean é avisado, uma vez.
  k := pg_temp.novo('31'); e := pg_temp.fala(k, 'Aceita cartão?', 60); x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x;
  PERFORM pg_temp.segura(k); PERFORM ml.liberar_contato(x, 'Aceita só no débito'); e2 := pg_temp.fala(k, 'Olá! Estamos fora do horário', 0); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = e2;
  PERFORM pg_temp.solta(k); PERFORM pg_temp.ve(k); PERFORM pg_temp.anda(k, '3 minutes'); v := pg_temp.ve(k); ASSERT v LIKE 'conferir_resposta:%' AND pg_temp.ve(k) = '(nada)', '3: a automática calou o libera sem aviso: ' || v;

  -- 4. O primeiro balão saiu, e o segundo ficou preso na conversa segurada: ele sai ao soltar; se a pessoa escreveu no meio, não.
  FOREACH c IN ARRAY ARRAY['quieta', 'escreveu'] LOOP
    n := n + 1; k := pg_temp.novo('4' || n); e := pg_temp.fala(k, 'Aceita cartão?', 10); r := pg_temp.grava(e, E'Aceita sim\n\nQuer o link?'); PERFORM pg_temp.saiu((r->>'na_fila')::bigint);
    PERFORM pg_temp.segura(k); PERFORM pg_temp.anda(k, '10 minutes'); IF c = 'escreveu' THEN e2 := pg_temp.fala(k, 'E pix?', 1); END IF; PERFORM pg_temp.solta(k); v := pg_temp.ve(k);
    ASSERT v = CASE WHEN c = 'quieta' THEN 'enviar:' || (SELECT id FROM ml.mensagens WHERE parte_de = (r->>'na_fila')::bigint) ELSE 'reescrever:' || e2 END, format('4 (%s): %s', c, v);
  END LOOP;

  -- 5 (item 251). A missão pausada enquanto o 21 prepara: no silêncio (antes do contexto) e com a IA escrevendo. O Jean é avisado, e o
  -- 05 responde na volta, uma vez.
  FOREACH c IN ARRAY ARRAY['silencio', 'escrevendo'] LOOP
    n := n + 1; k := pg_temp.novo('5' || n); e := pg_temp.fala(k, 'Aceita cartão?', 2);
    IF c = 'escrevendo' THEN ASSERT pg_temp.le(e) = 'vai', '5'; END IF;
    PERFORM pg_temp.missao(k, 'pausar');
    IF c = 'escrevendo' THEN ASSERT pg_temp.grava(e, 'Aceita sim')->>'motivo' = 'fora_de_missao', '5: gravou com a missão pausada'; ELSE ASSERT pg_temp.le(e) = 'fora_de_missao', '5: leu com a missão pausada'; END IF;
    ASSERT (SELECT estado = 'sem_resposta_ia' FROM ml.mensagens WHERE id = e), format('5 (%s): a pergunta se perdeu na pausa', c);
    ASSERT ml.respostas_para_avisar()::text LIKE '%missao_pausada%', format('5 (%s): o Jean não foi avisado', c);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() y WHERE y.contato_id = k), '5: o 05 respondeu com a missão pausada';
    PERFORM pg_temp.missao(k, 'retomar'); PERFORM pg_temp.anda(k, '1 minute');
    ASSERT (SELECT count(*) = 1 FROM ml.retomar_sem_resposta_ia() y WHERE y.mensagem_id = e) AND pg_temp.le(e) = 'vai', format('5 (%s): na volta, ninguém respondeu', c);
    ASSERT (pg_temp.grava(e, 'Aceita sim')->>'ok')::boolean AND NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() y WHERE y.contato_id = k) AND pg_temp.ve(k) NOT LIKE '%reescrever%', format('5 (%s): duas vezes', c);
  END LOOP;
  -- O que não fica guardado: a missão encerrada, quem saiu, a que já teve resposta e a que está com o Jean.
  FOREACH c IN ARRAY ARRAY['encerrada', 'saiu', 'respondida', 'com o jean'] LOOP
    n := n + 1; k := pg_temp.novo('5' || n); e := pg_temp.fala(k, 'Aceita cartão?', 2);
    IF c = 'respondida' THEN PERFORM pg_temp.grava(e, 'Aceita sim'); ELSIF c = 'com o jean' THEN PERFORM pg_temp.escalada(k, e); ELSIF c = 'saiu' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k; END IF;
    PERFORM pg_temp.missao(k, CASE WHEN c = 'encerrada' THEN 'encerrar' ELSE 'pausar' END); PERFORM pg_temp.le(e);
    ASSERT (SELECT estado = 'recebida' FROM ml.mensagens WHERE id = e), format('5 (%s): guardou o que não devia', c);
  END LOOP;

  -- 6 (item 252). O "libera" dado com a missão pausada: a IA responde na volta, com a orientação, uma vez.
  k := pg_temp.novo('60'); e := pg_temp.fala(k, 'Aceita cartão?', 60); PERFORM pg_temp.grava(e, 'Vou confirmar com a equipe'); PERFORM pg_temp.anda(k, '30 minutes');
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = criada_em WHERE contato_id = k AND estado = 'na_fila';
  x := pg_temp.escalada(k, e); UPDATE ml.escaladas SET pela_maria = true WHERE id = x; PERFORM pg_temp.missao(k, 'pausar');
  r := ml.liberar_contato(x, 'Aceita só no débito'); ASSERT pg_temp.le((r->>'mensagem_id')::bigint) = 'fora_de_missao', '6: respondeu com a missão pausada';
  PERFORM pg_temp.missao(k, 'retomar'); PERFORM pg_temp.anda(k, '1 minute');
  ASSERT (SELECT count(*) = 1 FROM ml.retomar_sem_resposta_ia() y WHERE y.mensagem_id = e), '6: na volta, ninguém chamou a IA';
  ASSERT pg_temp.le(e) = 'vai' AND ml.orientacao_do_jean(e, k, 'responder')->>'orientacao' = 'Aceita só no débito' AND (pg_temp.grava(e, 'Só no débito')->>'ok')::boolean
     AND pg_temp.grava(e, 'Só no débito')->>'motivo' = 'ja_respondida', '6: a orientação se perdeu, ou foram duas';
  -- Segurada e solta dentro da pausa: também volta.
  k := pg_temp.novo('61'); e := pg_temp.fala(k, 'Aceita cartão?', 60); PERFORM pg_temp.segura(k); PERFORM pg_temp.missao(k, 'pausar'); PERFORM pg_temp.solta(k);
  v := pg_temp.ve(k); ASSERT v = 'reescrever:' || e AND pg_temp.le(e) = 'fora_de_missao', '6: solta na pausa: ' || v; PERFORM pg_temp.missao(k, 'retomar');
  ASSERT (SELECT count(*) = 1 FROM ml.retomar_sem_resposta_ia() y WHERE y.mensagem_id = e), '6: solta na pausa, a pergunta se perdeu';

  -- 7 (item 253). Duas execuções do 21 já escrevendo: a primeira grava, o primeiro balão sai, e a segunda é recusada sem tirar o segundo.
  k := pg_temp.novo('70'); e := pg_temp.fala(k, 'Aceita cartão?', 5); ASSERT pg_temp.le(e) = 'vai', '7';
  r := pg_temp.grava(e, E'Aceita sim\n\nQuer o link?'); i := (r->>'na_fila')::bigint; PERFORM pg_temp.saiu(i);
  ASSERT pg_temp.grava(e, 'Sim, aceita')->>'motivo' = 'ja_respondida', '7: gravou duas';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE parte_de = i), '7: sobrou meia resposta';
  -- A mensagem nova continua tirando da fila o que não saiu.
  e2 := pg_temp.fala(k, 'E pix?', 0); ASSERT (pg_temp.grava(e2, 'Pix também')->>'ok')::boolean, '7: a nova não gravou';
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE parte_de = i), '7: a mensagem nova não trocou a resposta';
END
$t$;

-- 8. O sorteio: sequências de pausa, retomada, segurar, soltar, "libera", perguntas, recados, balões e execuções do 21 que começam,
-- pensam e gravam em ordem qualquer. Depois tudo volta, a fila anda, e cada pessoa tem de ter uma resposta à última pergunta, inteira.
DO $t$
DECLARE k bigint; e bigint; x bigint; i bigint; a text; f record; r jsonb; s int; p int; ult bigint; n int; falta text; hist text; pens bigint[]; q bigint;
BEGIN
  UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada';
  PERFORM setseed(0.298);
  FOR s IN 1..15 LOOP
    k := pg_temp.novo((2000 + s)::text); hist := ''; n := 0; pens := '{}'; ult := pg_temp.fala(k, 'Pergunta 0?', 0); pens := pens || ult; IF pg_temp.le(ult) <> 'vai' THEN pens := '{}'; END IF;
    FOR p IN 1..(4 + floor(random() * 9))::int LOOP
      PERFORM pg_temp.anda(k, '2 minutes');
      a := (ARRAY['pausar', 'retomar', 'segurar', 'soltar', 'grava', 'grava', 'grava baloes', 'vou confirmar', 'libera', 'libera maria', 'fala', 'fila', 'fila', 'recado', '05'])[1 + floor(random() * 15)::int];
      hist := hist || ' > ' || a;
      IF a IN ('pausar', 'retomar') THEN PERFORM pg_temp.missao(k, a);
      ELSIF a = 'segurar' THEN PERFORM pg_temp.segura(k);
      ELSIF a = 'soltar' THEN PERFORM pg_temp.solta(k);
      ELSIF a IN ('grava', 'grava baloes', 'vou confirmar') AND cardinality(pens) > 0 THEN
        e := pens[1]; pens := pens[2:];
        r := pg_temp.grava(e, CASE a WHEN 'grava' THEN 'Uma resposta' WHEN 'vou confirmar' THEN 'Vou confirmar com a equipe' ELSE E'Uma parte\n\nE outra parte' END);
        IF a = 'vou confirmar' AND (r->>'ok')::boolean AND NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k AND estado = 'esperando') THEN PERFORM pg_temp.escalada(k, e); END IF;
      ELSIF a LIKE 'libera%' THEN
        x := (SELECT max(id) FROM ml.escaladas WHERE contato_id = k AND estado = 'esperando');
        IF x IS NOT NULL THEN
          n := 0; r := CASE WHEN a = 'libera' THEN ml.liberar_contato(x, 'Pode ser na terça') ELSE ml.responder_retida(x, 'Pode ser na terça') END;
          IF NOT (r->>'ok')::boolean THEN UPDATE ml.escaladas SET pela_maria = true WHERE id = x; r := ml.liberar_contato(x, 'Pode ser na terça'); END IF;
          IF (r->>'mensagem_id') IS NOT NULL AND pg_temp.le((r->>'mensagem_id')::bigint) = 'vai' THEN pens := pens || (r->>'mensagem_id')::bigint; END IF;
        END IF;
      ELSIF a = 'fala' THEN
        ult := pg_temp.fala(k, 'Pergunta ' || p || '?', 0); n := 0;
        IF (SELECT mi.estado = 'pausada' FROM ml.missoes mi JOIN ml.contatos c ON c.missao_id = mi.id WHERE c.id = k) THEN UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = ult;   -- o que a entrada faz (DEC-145)
        ELSIF random() < 0.2 THEN PERFORM pg_temp.missao(k, 'pausar'); PERFORM pg_temp.le(ult); hist := hist || ' (pausa no silêncio)';
        ELSIF (ml.quem_responde(ult)->>'responder')::boolean AND pg_temp.le(ult) = 'vai' THEN pens := pens || ult; END IF;
      ELSIF a = 'recado' THEN PERFORM pg_temp.recado(k, 'Um recado inventado', 0);
      ELSIF a = '05' THEN FOR q IN SELECT mensagem_id FROM ml.retomar_sem_resposta_ia() y WHERE y.contato_id = k LOOP IF pg_temp.le(q) = 'vai' THEN pens := pens || q; END IF; END LOOP;
      ELSIF a = 'fila' THEN
        FOR f IN SELECT * FROM pg_temp.rodada(k) LOOP
          IF f.acao = 'enviar' THEN PERFORM pg_temp.saiu(f.m); ELSIF f.acao = 'reescrever' AND pg_temp.le(f.m) = 'vai' THEN pens := pens || f.m; ELSIF f.acao IN ('retida', 'conferir_resposta') THEN n := n + 1; END IF;
        END LOOP;
      END IF;
    END LOOP;
    -- Tudo volta, e o que estava no ar termina.
    PERFORM pg_temp.solta(k); IF (SELECT mi.estado = 'pausada' FROM ml.missoes mi JOIN ml.contatos c ON c.missao_id = mi.id WHERE c.id = k) THEN PERFORM pg_temp.missao(k, 'retomar'); END IF;
    FOR p IN 1..14 LOOP
      PERFORM pg_temp.anda(k, '6 minutes');
      FOREACH e IN ARRAY pens LOOP PERFORM pg_temp.grava(e, 'A resposta final'); END LOOP; pens := '{}';
      FOR q IN SELECT mensagem_id FROM ml.retomar_sem_resposta_ia() y WHERE y.contato_id = k LOOP IF pg_temp.le(q) = 'vai' THEN pens := pens || q; END IF; END LOOP;
      FOR f IN SELECT * FROM pg_temp.rodada(k) LOOP
        IF f.acao = 'enviar' THEN PERFORM pg_temp.saiu(f.m); ELSIF f.acao = 'reescrever' AND pg_temp.le(f.m) = 'vai' THEN pens := pens || f.m; ELSIF f.acao IN ('retida', 'conferir_resposta') THEN n := n + 1; END IF;
      END LOOP;
    END LOOP;
    -- Respondida por ela ou pelo Jean; ou o Jean foi avisado, também pela escalada que espera por ele.
    falta := CASE WHEN n = 0 AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k AND m.direcao = 'saida' AND m.id > ult AND m.estado = 'enviada')
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas z WHERE z.contato_id = k AND z.estado = 'esperando' AND z.mensagem_id >= ult) THEN 'a última pergunta ficou sem resposta' END;
    -- O "libera" virou resposta: nenhum fica por usar, e, usado, algo saiu depois dele.
    IF falta IS NULL AND n = 0 AND EXISTS (SELECT 1 FROM ml.escaladas z WHERE z.contato_id = k AND z.liberada_em IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k AND m.direcao = 'saida' AND m.estado = 'enviada' AND m.criada_em >= z.liberada_em)) THEN falta := 'o libera do Jean se perdeu'; END IF;
    -- Meia resposta: o primeiro balão saiu, e o segundo não, sem a pessoa ter escrito depois.
    IF falta IS NULL AND n = 0 AND EXISTS (SELECT 1 FROM ml.mensagens b JOIN ml.mensagens h ON h.id = b.parte_de WHERE b.contato_id = k AND h.estado = 'enviada' AND b.estado <> 'enviada'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k AND y.id > h.id AND y.parte_de IS DISTINCT FROM h.id AND y.estado IN ('enviada', 'recebida', 'sem_resposta_ia'))) THEN falta := 'sobrou meia resposta'; END IF;
    -- Nunca duas respostas da IA à mesma pergunta, fora o que o "libera" pediu.
    IF falta IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.mensagens m2 ON m2.contato_id = m.contato_id AND m2.id > m.id
         WHERE m.contato_id = k AND m.direcao = 'saida' AND m2.direcao = 'saida' AND m.estado = 'enviada' AND m2.estado = 'enviada' AND m.lote_id IS NULL AND m2.lote_id IS NULL AND m.parte_de IS NULL AND m2.parte_de IS NULL
           AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k AND y.direcao = 'entrada' AND y.id BETWEEN m.id AND m2.id)
           AND NOT EXISTS (SELECT 1 FROM ml.escaladas z WHERE z.contato_id = k AND z.liberada_em > m.criada_em AND z.liberada_em <= m2.criada_em)) THEN falta := 'duas respostas à mesma pergunta'; END IF;
    ASSERT falta IS NULL, format('8 (sorteio %s): %s:%s | %s', s, falta, hist,
      (SELECT string_agg(m.id || ' ' || m.direcao || ' ' || m.estado || ' ' || COALESCE(m.motivo, '') || ' ' || left(m.texto, 20), '; ' ORDER BY m.id) FROM ml.mensagens m WHERE m.contato_id = k));
    PERFORM pg_temp.missao(k, 'encerrar');
  END LOOP;
END
$t$;
ROLLBACK;
