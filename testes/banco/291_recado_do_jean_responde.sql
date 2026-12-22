-- Teste: o recado do Jean responde ao que a pessoa escreveu antes de ele ser escrito, em balões ou num só, e a IA não responde por
-- cima; o que a pessoa escreve depois segue o caminho de sempre; o recado que não saiu, ou saiu só em parte, devolve a mensagem à IA
-- (sql/291, DEC-544, trava 159). Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e291' || p)::bytea), 'hex');
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98765-2' || p,'numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em, enviada_em)
  VALUES (k, h, l, 'saida', 'Oi, bom dia, aqui é a Maria', 'texto', 'enviada', now() - interval '3 hours', now() - interval '3 hours');
  RETURN k;
END $f$;
-- Os minutos atrás em que cada uma entrou.
CREATE FUNCTION pg_temp.fala(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida', now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.recado(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  WITH l AS (INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) SELECT c.missao_id, 'recado', true, now() FROM ml.contatos c WHERE c.id = k RETURNING id)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, l.id, 'saida', t, 'texto', 'na_fila', now() - make_interval(secs => p_min * 60) FROM ml.contatos c, l WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.ia(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, 'saida', t, 'texto', 'na_fila', now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
-- O recado em balões sai inteiro: o primeiro separa, e cada um é marcado como enviado há pouco.
CREATE FUNCTION pg_temp.sai(p_recado bigint) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM ml.separar_abertura(p_recado);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute' WHERE id = p_recado OR parte_de = p_recado;
END $f$;
-- O que a fila devolve deste contato numa rodada: a ação e a mensagem.
CREATE FUNCTION pg_temp.rodada(k bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  SELECT string_agg(x.acao || ':' || COALESCE(x.entrada_id, x.mensagem_id), ',' ORDER BY x.mensagem_id) INTO v
  FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  RETURN COALESCE(v, '(nada)');
END $f$;
CREATE FUNCTION pg_temp.ctx(e bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE(c->>'motivo', c->>'ok') FROM (SELECT ml.contexto_da_resposta(e, NULL) AS c) x $f$;

DO $t$
DECLARE k bigint; e bigint; e2 bigint; o bigint; i bigint; v text;
  dois text := E'Fica 200 reais o período todo\nqualquer dúvida me chama';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 1. O recado em balões saiu inteiro: a mensagem de antes está respondida, e a fila não chama o 21.
  k := pg_temp.novo('001'); e := pg_temp.fala(k, 'Qual o valor?', 5);
  ASSERT pg_temp.ctx(e) = 'true', 'sem recado, o 21 não responde: ' || pg_temp.ctx(e);
  o := pg_temp.recado(k, dois, 3); PERFORM pg_temp.sai(o);
  v := pg_temp.rodada(k);
  ASSERT v = '(nada)', '1: a fila chamou a IA para o que o Jean já respondeu: ' || v;
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '1: o 21 responderia por cima: ' || pg_temp.ctx(e);
  ASSERT NOT ml.baloes_saindo(k), '1: a conversa ficou presa nos balões';
  -- O que a pessoa escreve depois segue o caminho de sempre.
  e2 := pg_temp.fala(k, 'E tem fidelidade?', 0);
  ASSERT (ml.quem_responde(e2)->>'responder')::boolean AND pg_temp.ctx(e2) = 'true', '1: o que veio depois ficou sem resposta';

  -- 2. A pessoa escreveu depois de o recado ser escrito e antes do primeiro balão: o Jean não tinha visto, e a IA responde uma vez.
  k := pg_temp.novo('002'); e := pg_temp.fala(k, 'Qual o valor?', 9);
  o := pg_temp.recado(k, dois, 8); e2 := pg_temp.fala(k, 'E tem fidelidade?', 7); PERFORM pg_temp.sai(o);
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e2, '2: a fila não chamou a IA para a de depois: ' || v;
  ASSERT pg_temp.ctx(e2) = 'true' AND pg_temp.rodada(k) = '(nada)', '2: a de depois não teve resposta, ou teve duas';

  -- 3. O recado de um balão só, na fila e depois de sair: o 21 não responde à de antes, e responde à de depois.
  k := pg_temp.novo('003'); e := pg_temp.fala(k, 'Qual o valor?', 0.3); o := pg_temp.recado(k, 'Fica 200 reais', 0.1);
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '3: o 21 responderia com o recado saindo: ' || pg_temp.ctx(e);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.ctx(e) = 'jean_respondeu' AND pg_temp.rodada(k) = '(nada)', '3: a IA responderia por cima do recado de um balão';
  e2 := pg_temp.fala(k, 'E tem fidelidade?', 0);
  ASSERT pg_temp.ctx(e2) = 'true' AND pg_temp.rodada(k) = '(nada)', '3: a de depois é do 21, uma vez';

  -- 4. A IA já tinha escrito a resposta quando o Jean mandou o recado: ela espera, e sai da fila com as partes quando ele sai.
  k := pg_temp.novo('004'); e := pg_temp.fala(k, 'Qual o valor?', 2); i := pg_temp.ia(k, 'O valor eu confirmo com a equipe', 1.5);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de) SELECT contato_id, numero_hmac, 'saida', 'já te falo', 'texto', 'na_fila', id FROM ml.mensagens WHERE id = i;
  o := pg_temp.recado(k, 'Fica 200 reais', 1);
  v := pg_temp.rodada(k);
  ASSERT v = 'enviar:' || o, '4: a resposta da IA saiu junto com o recado: ' || v;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = '(nada)' AND (SELECT bool_and(estado = 'descartada' AND motivo = 'jean_respondeu') FROM ml.mensagens WHERE id = i OR parte_de = i),
    '4: a resposta da IA saiu por cima do Jean: ' || v;
  -- A que o Jean soltou sai.
  k := pg_temp.novo('005'); e := pg_temp.fala(k, 'Qual o valor?', 2); i := pg_temp.ia(k, 'Tem sim', 1.5);
  UPDATE ml.mensagens SET liberada_pelo_jean = true WHERE id = i;
  o := pg_temp.recado(k, 'Fica 200 reais', 1); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '4: a mensagem que o Jean soltou não saiu';

  -- 5. O recado que não saiu devolve a mensagem à IA, uma vez, também o de um balão só.
  k := pg_temp.novo('006'); e := pg_temp.fala(k, 'Qual o valor?', 17); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e, '5: a pessoa ficou sem resposta: ' || v;
  ASSERT pg_temp.ctx(e) = 'true' AND pg_temp.rodada(k) = '(nada)', '5: o 21 não pode responder, ou a fila pediu de novo';
  -- E a resposta da IA que esperava por ele segue, sem outra.
  k := pg_temp.novo('007'); e := pg_temp.fala(k, 'Qual o valor?', 17); i := pg_temp.ia(k, 'Já te falo', 16.5); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '5: a resposta que esperava o recado não saiu, ou saíram duas';
  -- Com um segundo recado do Jean que saiu, a mensagem está respondida.
  k := pg_temp.novo('008'); e := pg_temp.fala(k, 'Qual o valor?', 17); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  o := pg_temp.recado(k, 'Fica 200 reais', 1); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.rodada(k) = '(nada)' AND pg_temp.ctx(e) = 'jean_respondeu', '5: o segundo recado não contou';

  -- 6. Saiu só em parte: o segundo balão falhou, e a mensagem volta à IA.
  k := pg_temp.novo('009'); e := pg_temp.fala(k, 'Qual o valor?', 5); o := pg_temp.recado(k, dois, 3); PERFORM pg_temp.sai(o);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio', enviada_em = NULL WHERE parte_de = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e AND pg_temp.ctx(e) = 'true', '6: o recado pela metade contou como resposta: ' || v;

  -- 7. O envio incerto pode ter saído: a IA não responde por cima (o Jean é avisado, DEC-525).
  k := pg_temp.novo('010'); e := pg_temp.fala(k, 'Qual o valor?', 5); o := pg_temp.recado(k, 'Fica 200 reais', 4);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = o;
  ASSERT pg_temp.rodada(k) = '(nada)' AND pg_temp.ctx(e) = 'jean_respondeu', '7: a IA respondeu com o recado incerto';

  -- 8. A correção que a Maria escreveu também vai num lote de recado, e não é resposta do Jean.
  k := pg_temp.novo('011'); e := pg_temp.fala(k, 'Qual o valor?', 5); o := pg_temp.recado(k, 'Corrigindo o que eu disse', 4);
  INSERT INTO ml.correcoes (contato_id, lote_id) SELECT k, lote_id FROM ml.mensagens WHERE id = o;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT ml.jean_ja_respondeu(e) IS NULL AND pg_temp.ctx(e) = 'true', '8: a correção contou como resposta do Jean';

  -- 9. O 05: a mensagem que a IA não conseguiu responder não volta depois do recado, e espera enquanto ele sai, sem gastar a vez.
  k := pg_temp.novo('012'); e := pg_temp.fala(k, 'Qual o valor?', 5); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
  o := pg_temp.recado(k, 'Fica 200 reais', 1);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e), '9: o 05 chamou a IA com o recado saindo';
  ASSERT (SELECT tentativas = 0 AND estado = 'sem_resposta_ia' FROM ml.mensagens WHERE id = e),
    '9: a espera pelo recado gastou a tentativa';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e), '9: o 05 chamou a IA depois do recado';
  ASSERT (SELECT estado = 'recebida' FROM ml.mensagens WHERE id = e),
    '9: a mensagem respondida pelo Jean ficou esperando a IA';
END
$t$;
ROLLBACK;
