-- Teste: o recado do Jean responde ao que a pessoa escreveu antes de ele ser escrito, em balões ou num só, e a IA não responde por
-- cima; vale até quando ele tinha visto a conversa (a hora da ordem, e não a do "pode"); o que chegou entre as duas vai à IA uma vez,
-- com o recado lido; o recado que não saiu, saiu só em parte ou ficou preso devolve a mensagem à IA, também depois de 1 dia; o "libera"
-- passa (sql/291, DEC-544, trava 159). Dados inventados.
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
-- Pelo WhatsApp: a ordem veio antes, e o "pode" pôs o recado na fila.
CREATE FUNCTION pg_temp.ordem(p_recado bigint, p_min numeric) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.lotes SET visto_ate = now() - make_interval(secs => p_min * 60) WHERE id = (SELECT lote_id FROM ml.mensagens WHERE id = p_recado) $f$;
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
  k := pg_temp.novo('002'); e := pg_temp.fala(k, 'Qual o valor?', 12);
  o := pg_temp.recado(k, dois, 8); e2 := pg_temp.fala(k, 'E tem fidelidade?', 7); PERFORM pg_temp.sai(o);
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e2, '2: a fila não chamou a IA para a de depois: ' || v;
  ASSERT pg_temp.ctx(e2) = 'true' AND pg_temp.rodada(k) = '(nada)', '2: a de depois não teve resposta, ou teve duas';

  -- 3. O recado de um balão só, na fila e depois de sair: o 21 não responde à de antes, e responde à de depois.
  k := pg_temp.novo('003'); e := pg_temp.fala(k, 'Qual o valor?', 5); o := pg_temp.recado(k, 'Fica 200 reais', 2);
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '3: o 21 responderia com o recado saindo: ' || pg_temp.ctx(e);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '3: a IA responderia por cima do recado de um balão';
  ASSERT pg_temp.rodada(k) = '(nada)', '3: a fila chamou a IA para o recado de um balão';
  e2 := pg_temp.fala(k, 'E tem fidelidade?', 0);
  ASSERT pg_temp.ctx(e2) = 'true' AND pg_temp.rodada(k) = '(nada)', '3: a de depois é do 21, uma vez';

  -- 4. A IA já tinha escrito a resposta quando o Jean mandou o recado: ela espera, e sai da fila com as partes quando ele sai.
  k := pg_temp.novo('004'); e := pg_temp.fala(k, 'Qual o valor?', 6); i := pg_temp.ia(k, 'O valor eu confirmo com a equipe', 5);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de) SELECT contato_id, numero_hmac, 'saida', 'já te falo', 'texto', 'na_fila', id FROM ml.mensagens WHERE id = i;
  o := pg_temp.recado(k, 'Fica 200 reais', 1);
  v := pg_temp.rodada(k);
  ASSERT v = 'enviar:' || o, '4: a resposta da IA saiu junto com o recado: ' || v;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = '(nada)' AND (SELECT bool_and(estado = 'descartada' AND motivo = 'jean_respondeu') FROM ml.mensagens WHERE id = i OR parte_de = i),
    '4: a resposta da IA saiu por cima do Jean: ' || v;
  -- A que o Jean soltou sai.
  k := pg_temp.novo('005'); e := pg_temp.fala(k, 'Qual o valor?', 6); i := pg_temp.ia(k, 'Tem sim', 5);
  UPDATE ml.mensagens SET liberada_pelo_jean = true WHERE id = i;
  o := pg_temp.recado(k, 'Fica 200 reais', 1); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '4: a mensagem que o Jean soltou não saiu';

  -- 5. O recado que não saiu devolve a mensagem à IA, uma vez, também o de um balão só.
  k := pg_temp.novo('006'); e := pg_temp.fala(k, 'Qual o valor?', 20); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e, '5: a pessoa ficou sem resposta: ' || v;
  ASSERT pg_temp.ctx(e) = 'true' AND pg_temp.rodada(k) = '(nada)', '5: o 21 não pode responder, ou a fila pediu de novo';
  -- E a resposta da IA que esperava por ele segue, sem outra.
  k := pg_temp.novo('007'); e := pg_temp.fala(k, 'Qual o valor?', 20); i := pg_temp.ia(k, 'Já te falo', 16.5); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '5: a resposta que esperava o recado não saiu, ou saíram duas';
  -- Com um segundo recado do Jean que saiu, a mensagem está respondida.
  k := pg_temp.novo('008'); e := pg_temp.fala(k, 'Qual o valor?', 20); o := pg_temp.recado(k, 'Fica 200 reais', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  o := pg_temp.recado(k, 'Fica 200 reais', 1); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT pg_temp.rodada(k) = '(nada)' AND pg_temp.ctx(e) = 'jean_respondeu', '5: o segundo recado não contou';

  -- 6. Saiu só em parte: o segundo balão falhou, e a mensagem volta à IA.
  k := pg_temp.novo('009'); e := pg_temp.fala(k, 'Qual o valor?', 5); o := pg_temp.recado(k, dois, 3); PERFORM pg_temp.sai(o);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio', enviada_em = NULL WHERE parte_de = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e AND pg_temp.ctx(e) = 'true', '6: o recado pela metade contou como resposta: ' || v;

  -- 7. O envio incerto pode ter saído: a IA não responde por cima (o Jean é avisado, DEC-525).
  k := pg_temp.novo('010'); e := pg_temp.fala(k, 'Qual o valor?', 7); o := pg_temp.recado(k, 'Fica 200 reais', 4);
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

  -- 10. Entre a ordem e o "pode" (o WhatsApp): o Jean dita "Fica 200 reais", a pessoa pergunta do cartão, e o "pode" vem depois. Sem a
  -- resposta na fila: a IA espera o recado e responde uma vez.
  k := pg_temp.novo('013'); e := pg_temp.fala(k, 'Qual o valor?', 12); e2 := pg_temp.fala(k, 'Aceita cartão?', 6);
  o := pg_temp.recado(k, 'Fica 200 reais', 3); PERFORM pg_temp.ordem(o, 9);
  ASSERT pg_temp.ctx(e2) = 'jean_respondeu', '10: a IA respondeu antes de o recado sair: ' || pg_temp.ctx(e2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute' WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e2 AND pg_temp.ctx(e2) = 'true', '10: a pergunta do meio ficou calada: ' || v;
  ASSERT pg_temp.rodada(k) = '(nada)', '10: a fila chamou a IA duas vezes';
  -- Com a resposta já na fila, escrita sem ler o recado: ela espera, dá lugar à nova, e a nova sai.
  k := pg_temp.novo('014'); e := pg_temp.fala(k, 'Qual o valor?', 12); e2 := pg_temp.fala(k, 'Aceita cartão?', 6); i := pg_temp.ia(k, 'O valor eu confirmo, e aceita cartão sim', 5);
  o := pg_temp.recado(k, 'Fica 200 reais', 3); PERFORM pg_temp.ordem(o, 9);
  v := pg_temp.rodada(k);
  ASSERT v = 'enviar:' || o, '10: a resposta escrita sem o recado saiu junto: ' || v;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL, tentou_em = NULL WHERE id = o;
  v := pg_temp.rodada(k);
  ASSERT v = 'reescrever:' || e2, '10: a pergunta do meio ficou calada, ou a resposta velha saiu: ' || v;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = i), '10: a resposta velha ficou na fila';
  i := pg_temp.ia(k, 'Aceita cartão sim', 0);
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '10: a resposta nova não saiu';
  -- Com o recado que falhou, a resposta que esperava sai, sem outra.
  k := pg_temp.novo('015'); e2 := pg_temp.fala(k, 'Aceita cartão?', 6); i := pg_temp.ia(k, 'Aceita sim', 5); o := pg_temp.recado(k, 'Fica 200 reais', 3); PERFORM pg_temp.ordem(o, 9);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'enviar:' || i, '10: com o recado que falhou, a resposta não saiu, ou saíram duas';
  -- A resposta que a IA ainda escrevia quando o recado entrou: a conferência espera 1 minuto por ela.
  k := pg_temp.novo('016'); e2 := pg_temp.fala(k, 'Aceita cartão?', 1); o := pg_temp.recado(k, 'Fica 200 reais', 0.5); PERFORM pg_temp.ordem(o, 5);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  i := pg_temp.ia(k, 'O valor eu confirmo', 0);
  ASSERT pg_temp.rodada(k) = '(nada)' AND ml.jean_ja_respondeu(e2) = 'depois', '10: a conferência não esperou a resposta em curso';
  UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE id = o;
  ASSERT pg_temp.rodada(k) = 'reescrever:' || e2, '10: depois de 1 minuto, a pergunta do meio ficou calada';

  -- 11. O Projeto não diz até onde o Jean leu: o que chegou nos 2 minutos antes do recado vai à IA; o de antes está respondido.
  k := pg_temp.novo('017'); e2 := pg_temp.fala(k, 'Aceita cartão?', 6.5); o := pg_temp.recado(k, 'Fica 200 reais', 5);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '4 minutes' WHERE id = o;
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e2, '11: o que chegou 90 segundos antes ficou calado: ' || v;
  k := pg_temp.novo('018'); e2 := pg_temp.fala(k, 'Aceita cartão?', 7.5); o := pg_temp.recado(k, 'Aceita sim', 5);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '4 minutes' WHERE id = o;
  ASSERT pg_temp.rodada(k) = '(nada)' AND pg_temp.ctx(e2) = 'jean_respondeu', '11: a IA respondeu por cima do que o Jean leu';
  -- À mão, pelo aparelho dela, ele está olhando a conversa: tudo o que chegou antes está respondido.
  k := pg_temp.novo('019'); e2 := pg_temp.fala(k, 'Aceita cartão?', 0.5);
  ASSERT (ml.jean_escreveu_do_aparelho((SELECT numero_hmac FROM ml.contatos WHERE id = k), '', 'APARELHO291', 'Aceita sim')->>'ok')::boolean, '11: o aparelho não gravou';
  ASSERT pg_temp.ctx(e2) = 'jean_respondeu' AND pg_temp.rodada(k) = '(nada)', '11: a IA respondeu por cima do que ele escreveu à mão';

  -- 12. O recado preso há 2 horas é retido, com o aviso ao Jean, e a mensagem volta à IA uma vez; antes disso, ele segura.
  k := pg_temp.novo('020'); e := pg_temp.fala(k, 'Qual o valor?', 100); o := pg_temp.recado(k, 'Fica 200 reais', 90);
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '12: soltou antes das 2 horas';
  k := pg_temp.novo('021'); e := pg_temp.fala(k, 'Qual o valor?', 140); o := pg_temp.recado(k, 'Fica 200 reais', 130);
  UPDATE ml.mensagens SET tentou_em = now() - interval '1 minute' WHERE id = o;
  SELECT string_agg(x.acao || ':' || COALESCE(x.motivo, ''), ' | ' ORDER BY x.acao DESC) INTO v FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT v LIKE 'retida:para Empresa 021, porque o seu recado ficou 2 horas%Fica 200 reais%| reescrever:%', '12: o recado preso não avisou, ou não devolveu a mensagem: ' || COALESCE(v, '(nada)');
  ASSERT (SELECT estado = 'retida' AND motivo = 'recado_preso' FROM ml.mensagens WHERE id = o), '12: o recado preso ainda pode sair por cima da IA';
  ASSERT pg_temp.ctx(e) = 'true' AND pg_temp.rodada(k) = '(nada)', '12: a IA não pode responder, ou foi chamada duas vezes';
  -- Com a resposta da IA na fila: nada do recado saiu, e ela sai, sem outra.
  k := pg_temp.novo('028'); e := pg_temp.fala(k, 'Qual o valor?', 140); i := pg_temp.ia(k, 'Já te falo', 135); o := pg_temp.recado(k, 'Fica 200 reais', 130);
  UPDATE ml.mensagens SET tentou_em = now() - interval '1 minute' WHERE id = o;
  v := pg_temp.rodada(k); ASSERT v = 'enviar:' || i || ',retida:' || o, '12: a resposta que esperava o recado preso não saiu: ' || v;
  -- Com tudo parado por horas, a fila que volta manda o recado, e não chama a IA antes dele.
  k := pg_temp.novo('022'); e := pg_temp.fala(k, 'Qual o valor?', 200); o := pg_temp.recado(k, 'Fica 200 reais', 190);
  v := pg_temp.rodada(k); ASSERT v = 'enviar:' || o, '12: a volta da fila chamou a IA antes do recado: ' || v;

  -- 13. O recado que falha tarde devolve a mensagem de até 24 horas; a mais velha vira aviso ao Jean, e a já respondida, nada.
  k := pg_temp.novo('023'); e := pg_temp.fala(k, 'Qual o valor?', 1380); o := pg_temp.recado(k, 'Fica 200 reais', 1370);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, '13: a mensagem de 23 horas ficou sem resposta: ' || v;
  k := pg_temp.novo('024'); e := pg_temp.fala(k, 'Qual o valor?', 1500); o := pg_temp.recado(k, 'Fica 200 reais', 1490);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  v := pg_temp.rodada(k); ASSERT v = '(nada)' AND EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE mensagem_id = e AND motivo = 'velha'), '13: a de mais de 24 horas ficou calada, ou foi respondida sozinha: ' || v;
  k := pg_temp.novo('025'); e := pg_temp.fala(k, 'Qual o valor?', 1380); o := pg_temp.recado(k, 'Fica 200 reais', 1370);
  i := pg_temp.ia(k, 'Fica 200', 1360); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = i;
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
  ASSERT pg_temp.rodada(k) = '(nada)', '13: respondeu de novo a quem já teve resposta';

  -- 14. O Jean mandou a IA responder depois do recado (o "libera" com orientação): a ordem dele vale, e a resposta dela sai.
  k := pg_temp.novo('026'); e := pg_temp.fala(k, 'Qual o valor?', 10); o := pg_temp.recado(k, 'Já te respondo', 5);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '4 minutes' WHERE id = o;
  ASSERT pg_temp.ctx(e) = 'jean_respondeu', '14: antes do libera';
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'retida', 'liberada', 'fica 200 reais', now());
  ASSERT pg_temp.ctx(e) = 'true', '14: o libera do Jean não passou: ' || pg_temp.ctx(e);
  i := ml.enfileirar_resposta(k, 'Fica 200 reais', 'texto');
  ASSERT (SELECT estado = 'usada' FROM ml.escaladas WHERE contato_id = k), '14: a orientação não foi gasta';
  v := pg_temp.rodada(k); ASSERT v = 'enviar:' || i, '14: a resposta pedida pelo Jean saiu da fila: ' || v;
END
$t$;

-- Os casos de vários recados e do que segura a IA (a tabela da DEC-544). O pg_temp.saiu marca o recado como enviado.
CREATE FUNCTION pg_temp.saiu(p_recado bigint) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL, tentou_em = NULL WHERE id = p_recado $f$;
DO $t$
DECLARE k bigint; e bigint; e2 bigint; o bigint; o2 bigint; o3 bigint; i bigint; v text; c text; f boolean; n int := 100;
BEGIN
  -- 16. Dois recados seguidos, e nenhum viu a pergunta: os dois do Projeto, ou um de cada caminho; com e sem a resposta na fila. O último
  -- conferido devolve a pergunta, uma vez, e troca a resposta velha.
  FOREACH c IN ARRAY ARRAY['projeto, projeto', 'whatsapp, projeto', 'projeto, whatsapp'] LOOP
    FOREACH f IN ARRAY ARRAY[false, true] LOOP
      n := n + 1; k := pg_temp.novo(n::text); e := pg_temp.fala(k, 'Aceita cartão?', 5);
      i := CASE WHEN f THEN pg_temp.ia(k, 'O valor eu confirmo, e aceita sim', 4.8) END;
      o := pg_temp.recado(k, 'Fica 200 reais', 4.5); o2 := pg_temp.recado(k, 'E o prazo é 3 dias', 4);
      IF c LIKE 'whatsapp,%' THEN PERFORM pg_temp.ordem(o, 8); END IF;
      IF c LIKE '%, whatsapp' THEN PERFORM pg_temp.ordem(o2, 7); END IF;
      PERFORM pg_temp.saiu(o);
      v := pg_temp.rodada(k); ASSERT v = 'enviar:' || o2, format('16 (%s, %s): o primeiro recado chamou a IA antes do segundo: %s', c, f, v);
      PERFORM pg_temp.saiu(o2);
      v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, format('16 (%s, %s): os dois recados calaram a pessoa: %s', c, f, v);
      ASSERT i IS NULL OR (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = i), format('16 (%s): a resposta velha ficou', c);
      ASSERT pg_temp.ctx(e) = 'true' AND pg_temp.rodada(k) = '(nada)', format('16 (%s, %s): duas vezes, ou o 21 calado', c, f);
      -- Os dois já enviados quando a fila olha: também uma vez.
      n := n + 1; k := pg_temp.novo(n::text); e := pg_temp.fala(k, 'Aceita cartão?', 5); IF f THEN i := pg_temp.ia(k, 'Aceita sim', 4.8); END IF;
      o := pg_temp.recado(k, 'Fica 200 reais', 4.5); o2 := pg_temp.recado(k, 'E o prazo é 3 dias', 4); PERFORM pg_temp.saiu(o); PERFORM pg_temp.saiu(o2);
      v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, format('16 (%s, %s): juntos, os dois recados calaram a pessoa, ou chamaram duas vezes: %s', c, f, v);
    END LOOP;
  END LOOP;
  -- Três seguidos, também com o último falhando: o que saiu troca a resposta velha.
  FOREACH f IN ARRAY ARRAY[false, true] LOOP
    n := n + 1; k := pg_temp.novo(n::text); e := pg_temp.fala(k, 'Aceita cartão?', 5); i := pg_temp.ia(k, 'O valor eu confirmo', 4.8);
    o := pg_temp.recado(k, 'Fica 200 reais', 4.5); o2 := pg_temp.recado(k, 'E o prazo é 3 dias', 4.2); o3 := pg_temp.recado(k, 'Qualquer coisa me chama', 4);
    PERFORM pg_temp.saiu(o); PERFORM pg_temp.saiu(o2);
    IF f THEN UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o3; ELSE PERFORM pg_temp.saiu(o3); END IF;
    v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, format('16 (três, falhou %s): %s', f, v);
    ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = i) AND pg_temp.rodada(k) = '(nada)', '16 (três): a resposta velha ficou, ou foi duas vezes';
  END LOOP;
  -- O segundo já viu a pergunta: respondida.
  k := pg_temp.novo('150'); e := pg_temp.fala(k, 'Aceita cartão?', 9); o := pg_temp.recado(k, 'Fica 200 reais', 8); o2 := pg_temp.recado(k, 'Aceita sim', 4);
  PERFORM pg_temp.saiu(o); PERFORM pg_temp.saiu(o2);
  ASSERT pg_temp.rodada(k) = '(nada)' AND pg_temp.ctx(e) = 'jean_respondeu', '16: a IA respondeu ao que o segundo recado respondeu';

  -- Dois recados em balões, e a pessoa escreve depois dos dois: uma chamada só.
  k := pg_temp.novo('149'); PERFORM pg_temp.fala(k, 'Qual o valor?', 9); o := pg_temp.recado(k, E'Fica 200 reais\nsem fidelidade', 5); o2 := pg_temp.recado(k, E'O prazo é 3 dias\nme chama', 4);
  PERFORM pg_temp.sai(o); PERFORM pg_temp.sai(o2); e := pg_temp.fala(k, 'Aceita cartão?', 2);
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e AND pg_temp.rodada(k) = '(nada)', '16: dois recados em balões chamaram a IA duas vezes: ' || v;

  -- 17. Uma rodada ou outro lote que saiu depois não responde à pergunta; a correção da Maria, sim.
  k := pg_temp.novo('151'); e := pg_temp.fala(k, 'Aceita cartão?', 5); o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  o2 := pg_temp.recado(k, 'Novidade da semana', 3); UPDATE ml.lotes SET tipo = 'retomada' WHERE id = (SELECT lote_id FROM ml.mensagens WHERE id = o2); PERFORM pg_temp.saiu(o2);
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, '17: a rodada calou a pessoa: ' || v;
  k := pg_temp.novo('152'); e := pg_temp.fala(k, 'Aceita cartão?', 5); o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  o2 := pg_temp.recado(k, 'Aceita cartão sim', 3); INSERT INTO ml.correcoes (contato_id, lote_id) SELECT k, lote_id FROM ml.mensagens WHERE id = o2; PERFORM pg_temp.saiu(o2);
  ASSERT pg_temp.rodada(k) = '(nada)', '17: respondeu duas vezes depois da correção';

  -- 18. Enquanto a IA não pode escrever, nada se perde: a missão pausada, a conversa segurada e o contato pausado esperam, com a resposta
  -- na fila, e a pergunta volta quando liberar.
  FOREACH c IN ARRAY ARRAY['missao', 'segurada', 'pausado'] LOOP
    k := pg_temp.novo('16' || length(c)); e := pg_temp.fala(k, 'Aceita cartão?', 5); i := pg_temp.ia(k, 'Aceita sim', 4.8);
    o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
    IF c = 'missao' THEN UPDATE ml.missoes SET estado = 'pausada' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
    ELSIF c = 'segurada' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
    ELSE UPDATE ml.contatos SET pausado_em = now() WHERE id = k; END IF;
    v := pg_temp.rodada(k);
    ASSERT v = '(nada)' AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = i) AND (SELECT baloes_conferidos_em IS NULL FROM ml.mensagens WHERE id = o),
      format('18 (%s): a conferência gastou a vez com a IA parada: %s', c, v);
    UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
    UPDATE ml.contatos SET segurada_em = NULL, pausado_em = NULL WHERE id = k;
    v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, format('18 (%s): na volta, a pessoa ficou calada: %s', c, v);
  END LOOP;
  -- Quem saiu não é chamado.
  k := pg_temp.novo('153'); e := pg_temp.fala(k, 'Aceita cartão?', 5); o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
  ASSERT pg_temp.rodada(k) = '(nada)', '18: chamou a IA para quem saiu';

  -- 19. Tudo parado por mais de 1 dia depois de o recado sair: na volta, a pergunta nova dos balões é respondida, e a velha vira aviso.
  k := pg_temp.novo('154'); o := pg_temp.recado(k, E'Fica 200 reais\nqualquer dúvida me chama', 1700); PERFORM pg_temp.sai(o);
  UPDATE ml.mensagens SET enviada_em = now() - interval '28 hours' WHERE id = o OR parte_de = o;
  e := pg_temp.fala(k, 'Aceita cartão?', 300);
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, '19: depois de 1 dia parado, a pessoa ficou calada: ' || v;
  k := pg_temp.novo('155'); e := pg_temp.fala(k, 'Aceita cartão?', 1701); o := pg_temp.recado(k, 'Fica 200 reais', 1700); PERFORM pg_temp.saiu(o);
  v := pg_temp.rodada(k); ASSERT v = '(nada)' AND EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE mensagem_id = e AND motivo = 'velha'), '19: a pergunta de mais de 1 dia ficou calada sem aviso: ' || v;

  -- 20. Uma automática depois da pergunta: o 21 não escreveria, e o Jean é avisado.
  k := pg_temp.novo('156'); e := pg_temp.fala(k, 'Aceita cartão?', 5); e2 := pg_temp.fala(k, 'Olá! Estamos fora do horário', 4.9); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = e2;
  o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  v := pg_temp.rodada(k); ASSERT v = '(nada)' AND EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE mensagem_id = e AND motivo = 'automatica'), '20: a automática calou a pergunta: ' || v;

  -- 21. A resposta dela já tinha saído antes do recado: nada em dobro.
  k := pg_temp.novo('157'); e := pg_temp.fala(k, 'Aceita cartão?', 5); i := pg_temp.ia(k, 'Aceita sim', 4.8); PERFORM pg_temp.saiu(i);
  o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  ASSERT pg_temp.rodada(k) = '(nada)', '21: respondeu duas vezes';
  -- A que a IA não conseguiu responder antes: a fila a devolve, e o 05 não a chama também.
  k := pg_temp.novo('158'); e := pg_temp.fala(k, 'Aceita cartão?', 5); UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = e;
  o := pg_temp.recado(k, 'Fica 200 reais', 4); PERFORM pg_temp.saiu(o);
  v := pg_temp.rodada(k); ASSERT v = 'reescrever:' || e, '21: a que a IA não respondeu ficou calada: ' || v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.contato_id = k), '21: o 05 chamou a IA também';
END
$t$;

-- 15. A hora da ordem vai do "pode" ao recado, e o Projeto não a escolhe.
DO $t$
DECLARE k bigint; r jsonb; o jsonb; b jsonb; c jsonb;
BEGIN
  k := pg_temp.novo('027'); PERFORM pg_temp.fala(k, 'Qual o valor?', 20);
  b := jsonb_build_object('origem', (SELECT missao_id::text FROM ml.contatos WHERE id = k), 'tipo_lote', 'recado');
  c := jsonb_build_array(jsonb_build_object('contato_id', k::text));
  PERFORM ml.criar_ordem_pendente('criar_missao', jsonb_build_object('briefing', b, 'contatos', c, 'mensagem', 'Fica 200 reais'));
  UPDATE ml.ordens_pendentes SET criada_em = now() - interval '8 minutes' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  o := ml.confirmar_ultima_ordem(true);
  ASSERT (o->>'ok')::boolean AND (o->'campos'->'briefing'->>'ordem_em')::timestamptz = now() - interval '8 minutes', '15: o pode não levou a hora: ' || o::text;
  r := ml.criar_missao_pelo_comando(o->'campos'->'briefing', o->'campos'->'contatos', o->'campos'->>'mensagem');
  ASSERT (r->>'ok')::boolean AND (SELECT visto_ate = now() - interval '8 minutes' FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), '15: o recado não guardou a hora: ' || r::text;
  r := ml.criar_missao_pelo_comando(b, c, 'Outro recado inventado');
  ASSERT (r->>'ok')::boolean AND (SELECT visto_ate IS NULL FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), '15: o recado do Projeto ganhou hora: ' || r::text;
  r := ml.criar_missao_pelo_comando(b || '{"ordem_em": "2020-01-01T00:00:00+00:00"}', c, 'Mais um recado inventado');
  ASSERT (r->>'ok')::boolean AND (SELECT visto_ate IS NULL FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), '15: a hora de fora valeu: ' || r::text;
END
$t$;
-- 22 a 29. Nunca duas respostas à mesma mensagem: a consulta inteira do "Pegar a fila" do 22, e as duas camadas.
CREATE FUNCTION pg_temp.consulta(k bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE(string_agg(f.acao || ':' || f.motivo, ' | '), '(nada)')
  FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(5, ARRAY['', ''])) f
  WHERE f.contato_id = k AND f.acao <> 'enviar' $f$;
DO $t$
DECLARE k bigint; e bigint; o bigint; o2 bigint; i bigint; v text; c text; r jsonb; n int := 170; mi bigint;
BEGIN
  -- 22. A conversa segurada, o recado que falha, fica incerto ou sai sem ter visto a pergunta, e a conversa solta: uma chamada.
  FOREACH c IN ARRAY ARRAY['falhou', 'incerto', 'saiu', 'viu', 'dois baloes'] LOOP
    n := n + 1; k := pg_temp.novo(n::text); SELECT missao_id INTO mi FROM ml.contatos WHERE id = k;
    e := pg_temp.fala(k, 'Aceita cartão?', CASE WHEN c IN ('viu') THEN 9 ELSE 5 END); UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
    o := pg_temp.recado(k, CASE WHEN c = 'dois baloes' THEN E'Fica 200 reais\nme chama' ELSE 'Fica 200 reais' END, 4);
    IF c = 'falhou' THEN UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o;
    ELSIF c = 'incerto' THEN UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = o;
    ELSIF c = 'dois baloes' THEN PERFORM pg_temp.sai(o); e := pg_temp.fala(k, 'E pix?', 2);
    ELSE PERFORM pg_temp.saiu(o); END IF;
    ASSERT pg_temp.consulta(k) = '(nada)', format('22 (%s): chamou com a conversa segurada', c);
    PERFORM ml.soltar_conversas(mi, NULL);
    v := pg_temp.consulta(k) || ' / ' || pg_temp.consulta(k);
    ASSERT v = CASE WHEN c = 'viu' THEN '(nada) / (nada)' ELSE 'reescrever:depois_do_recado / (nada)' END, format('22 (%s): duas chamadas, ou nenhuma: %s', c, v);
  END LOOP;

  -- 23. O lead quente, com a resposta à espera da releitura.
  FOREACH c IN ARRAY ARRAY['nao viu', 'viu', 'falhou'] LOOP
    n := n + 1; k := pg_temp.novo(n::text); e := pg_temp.fala(k, 'Aceita cartão?', CASE WHEN c = 'viu' THEN 9 ELSE 5 END); i := pg_temp.ia(k, 'Aceita sim', 4.8);
    UPDATE ml.mensagens SET reler = true, reler_desde = i, sai_depois_de = now() - interval '1 minute' WHERE id = i;
    o := pg_temp.recado(k, 'Fica 200 reais', 4);
    ASSERT pg_temp.consulta(k) = '(nada)' AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = i), format('23 (%s): a releitura não esperou o recado', c);
    IF c = 'falhou' THEN UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = o; ELSE PERFORM pg_temp.saiu(o); END IF;
    v := pg_temp.consulta(k) || ' / ' || pg_temp.consulta(k);
    ASSERT v = CASE WHEN c = 'nao viu' THEN 'reescrever:depois_do_recado / (nada)' ELSE '(nada) / (nada)' END, format('23 (%s): %s', c, v);
    -- A que valia segue para sair; a que o Jean respondeu, ou que foi trocada, não.
    ASSERT (SELECT estado = 'na_fila' AND NOT reler FROM ml.mensagens WHERE id = i) = (c = 'falhou'), format('23 (%s): a resposta velha ficou no estado errado', c);
  END LOOP;

  -- 24. A proteção de fundo: duas execuções do 21 para a mesma mensagem gravam uma resposta só; a trocada, os balões, o texto aprovado e a
  -- mensagem nova não contam, e o "libera" passa.
  k := pg_temp.novo('190'); e := pg_temp.fala(k, 'Aceita cartão?', 5);
  r := ml.gravar_resposta(e, k, E'Aceita sim\n\nquer o link?', NULL, NULL, NULL, 'respondeu'); ASSERT (r->>'ok')::boolean, '24: a primeira não entrou: ' || r::text;
  ASSERT (SELECT count(*) = 2 FROM ml.mensagens WHERE contato_id = k AND lote_id IS NULL AND direcao = 'saida' AND estado = 'na_fila'), '24: os balões da resposta não entraram';
  ASSERT ml.gravar_resposta(e, k, 'Sim, aceita', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', '24: duas respostas com a primeira na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  ASSERT ml.gravar_resposta(e, k, 'Sim, aceita', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', '24: duas respostas com a primeira enviada';
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', 'aceita só débito', now());
  ASSERT (ml.gravar_resposta(e, k, 'Só no débito', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, '24: o libera do Jean não passou';
  ASSERT ml.gravar_resposta(e, k, 'Só no débito mesmo', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', '24: o libera passou duas vezes';
  e := pg_temp.fala(k, 'E pix?', 0);
  ASSERT (ml.gravar_resposta(e, k, 'Pix também', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, '24: a mensagem nova ficou sem resposta';
  -- A trocada, a retida e o texto aprovado (iniciativa) não calam a pessoa.
  FOREACH c IN ARRAY ARRAY['descartada', 'retida', 'iniciativa'] LOOP
    n := n + 1; k := pg_temp.novo(n::text); e := pg_temp.fala(k, 'Aceita cartão?', 5); i := pg_temp.ia(k, 'Uma mensagem inventada', 4);
    IF c = 'iniciativa' THEN PERFORM ml.marcar_iniciativa(i, 'retomada'); ELSE UPDATE ml.mensagens SET estado = c, motivo = 'substituida' WHERE id = i; END IF;
    ASSERT (ml.gravar_resposta(e, k, 'Aceita sim', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, format('24 (%s): a pessoa ficou calada', c);
  END LOOP;

  -- O "libera" que a IA não usou (ela falhou), com uma pergunta nova e um recado que não a viu: a conferência não espera por ele sem fim.
  k := pg_temp.novo('192'); e := pg_temp.fala(k, 'Qual o valor?', 30);
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', '200 reais', now() - interval '20 minutes');
  e := pg_temp.fala(k, 'Aceita cartão?', 5); o := pg_temp.recado(k, 'Já te respondo', 4); PERFORM pg_temp.saiu(o);
  ASSERT pg_temp.consulta(k) = 'reescrever:depois_do_recado', '24: o libera parado calou a pessoa';
  UPDATE ml.escaladas SET liberada_em = now() - interval '1 minute' WHERE contato_id = k; UPDATE ml.mensagens SET baloes_conferidos_em = NULL WHERE id = o;
  ASSERT pg_temp.consulta(k) = '(nada)' AND (SELECT baloes_conferidos_em IS NULL FROM ml.mensagens WHERE id = o), '24: a conferência não esperou a IA que escreve pelo libera';

  -- O "libera" depois de dois recados, e a IA falhou: uma chamada só.
  k := pg_temp.novo('193'); e := pg_temp.fala(k, 'Qual o valor?', 20); o := pg_temp.recado(k, 'Já te respondo', 16); o2 := pg_temp.recado(k, 'Um minuto', 14); PERFORM pg_temp.saiu(o); PERFORM pg_temp.saiu(o2);
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', '200 reais', now() - interval '10 minutes');
  ASSERT pg_temp.consulta(k) = 'reescrever:depois_do_recado', '24: dois recados e o libera chamaram duas vezes, ou nenhuma';
  -- A resposta do "libera", segurada antes de sair e solta depois: a ordem do Jean continua valendo.
  k := pg_temp.novo('194'); SELECT missao_id INTO mi FROM ml.contatos WHERE id = k; e := pg_temp.fala(k, 'Qual o valor?', 20); o := pg_temp.recado(k, 'Já te respondo', 16); PERFORM pg_temp.saiu(o);
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', '200 reais', now() - interval '10 minutes');
  ASSERT (ml.gravar_resposta(e, k, 'Fica 200 reais', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, '24: o libera não gravou';
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k; UPDATE ml.mensagens SET estado = 'retida', motivo = 'segurada' WHERE contato_id = k AND estado = 'na_fila';
  PERFORM ml.soltar_conversas(mi, NULL);
  v := pg_temp.consulta(k) || ' / ' || pg_temp.consulta(k);
  ASSERT v ~ '^reescrever:[a-z_]+ / \(nada\)$', '24: a resposta do libera, segurada e solta, sumiu ou foi pedida duas vezes: ' || v;

  k := pg_temp.novo('195'); SELECT missao_id INTO mi FROM ml.contatos WHERE id = k; e := pg_temp.fala(k, 'Qual o valor?', 20); o := pg_temp.recado(k, 'Já te respondo', 16);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = o;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', '200 reais', now() - interval '10 minutes');
  PERFORM ml.gravar_resposta(e, k, 'Fica 200 reais', NULL, NULL, NULL, 'respondeu');
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k; UPDATE ml.mensagens SET estado = 'retida', motivo = 'segurada' WHERE contato_id = k AND estado = 'na_fila';
  PERFORM ml.soltar_conversas(mi, NULL);
  v := pg_temp.consulta(k) || ' / ' || pg_temp.consulta(k);
  ASSERT v = 'reescrever:conversa_solta / (nada)', '24: a releitura e a conferência devolveram a mesma mensagem: ' || v;

  -- 26. A resposta que o Jean liberou nunca se perde: a Maria disse "vou confirmar", ele liberou, e a resposta saiu da fila antes de
  -- sair (a missão pausada e retomada, ou mais de 24 horas). Com as palavras dele, com a resposta dela, e com um texto aprovado no meio.
  FOREACH c IN ARRAY ARRAY['palavras, pausa', 'maria, pausa', 'maria, 24 horas', 'maria, texto aprovado'] LOOP
    n := n + 1; k := pg_temp.novo(n::text); SELECT missao_id INTO mi FROM ml.contatos WHERE id = k;
    e := pg_temp.fala(k, 'Aceita cartão?', 60); i := pg_temp.ia(k, 'Vou confirmar com a equipe', 59); PERFORM pg_temp.saiu(i);
    INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, criada_em) VALUES (k, e, 'perguntar', 'pergunta', 'esperando', now() - interval '58 minutes') RETURNING id INTO o;
    IF c LIKE 'maria%' THEN UPDATE ml.escaladas SET pela_maria = true WHERE id = o; END IF;
    r := ml.liberar_contato(o, 'Aceita sim, em até 3 vezes'); ASSERT (r->>'ok')::boolean AND (r->>'palavras_do_jean')::boolean = (c LIKE 'palavras%'), format('26 (%s): o libera: %s', c, r);
    IF c = 'maria, texto aprovado' THEN PERFORM ml.marcar_iniciativa(ml.enfileirar_resposta(k, 'Um texto aprovado inventado', 'texto'), 'retomada'); END IF;
    IF NOT (r->>'palavras_do_jean')::boolean THEN
      ASSERT (ml.gravar_resposta(e, k, 'Aceita, em até 3 vezes', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, format('26 (%s): a resposta liberada não gravou', c);
    END IF;
    ASSERT ml.gravar_resposta(e, k, 'De novo', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', format('26 (%s): duas respostas com a liberada na fila', c);
    IF c <> 'maria, texto aprovado' THEN
      UPDATE ml.escaladas SET liberada_em = now() - interval '30 minutes', usada_em = now() - interval '29 minutes' WHERE id = o;
      UPDATE ml.mensagens SET criada_em = now() - CASE WHEN c LIKE '%24 horas' THEN interval '25 hours' ELSE interval '29 minutes' END WHERE contato_id = k AND estado = 'na_fila';
      IF c LIKE '%24 horas' THEN
        UPDATE ml.mensagens SET criada_em = now() - interval '27 hours' WHERE id IN (e, i); UPDATE ml.escaladas SET liberada_em = now() - interval '26 hours', usada_em = now() - interval '25 hours' WHERE id = o;
      ELSE UPDATE ml.missoes SET retomada_em = now() - interval '1 minute' WHERE id = mi; END IF;
      SELECT string_agg(x.acao, ',') INTO v FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
      ASSERT v = 'reescrever', format('26 (%s): a velha não voltou à IA: %s', c, COALESCE(v, '(nada)'));
      -- Com mais de 24 horas do "libera", o 21 para, e o Jean é avisado (DEC-557).
      ASSERT pg_temp.ctx(e) = CASE WHEN c LIKE '%24 horas' THEN 'pergunta_velha' ELSE 'true' END, format('26 (%s): o 21: %s', c, pg_temp.ctx(e));
      CONTINUE WHEN c LIKE '%24 horas';
      ASSERT (ml.gravar_resposta(e, k, 'Aceita, em até 3 vezes', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, format('26 (%s): a resposta que o Jean liberou se perdeu calada', c);
    END IF;
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
    ASSERT ml.gravar_resposta(e, k, 'De novo', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', format('26 (%s): duas respostas depois de a liberada sair', c);
  END LOOP;

  -- 27. Meia resposta: com o primeiro balão enviado, a segunda execução do 21 para antes de tirar o segundo da fila.
  k := pg_temp.novo('196'); e := pg_temp.fala(k, 'Aceita cartão?', 1); i := (ml.gravar_resposta(e, k, E'Aceita sim\n\nquer o link?', NULL, NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  PERFORM pg_temp.saiu(i);
  r := ml.quem_responde(e); IF (r->>'responder')::boolean THEN PERFORM ml.tirar_respostas_na_fila(k); END IF;
  ASSERT r->>'motivo' = 'ja_respondida' AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE parte_de = i), '27: a pessoa ficou com meia resposta: ' || r::text;
  e := pg_temp.fala(k, 'E pix?', 0); ASSERT (ml.quem_responde(e)->>'responder')::boolean, '27: a mensagem nova ficou sem resposta';

  -- 28. A recusada que pedia o Jean: o texto não entra, e o aviso vai, uma vez.
  k := pg_temp.novo('197'); e := pg_temp.fala(k, 'Aceita cartão?', 1); PERFORM ml.gravar_resposta(e, k, 'Aceita sim', NULL, NULL, NULL, 'respondeu');
  r := ml.gravar_resposta(e, k, 'Vou confirmar com a equipe', NULL, NULL, NULL, 'precisa_do_jean');
  ASSERT r->>'motivo' = 'ja_respondida' AND r->>'aviso' = 'precisa_do_jean' AND (SELECT estado = 'precisa_do_jean' FROM ml.contatos WHERE id = k), '28: o aviso ao Jean se perdeu: ' || r::text;
  ASSERT (SELECT count(*) = 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), '28: o texto recusado entrou';
  ASSERT ml.gravar_resposta(e, k, 'Vou confirmar', NULL, NULL, NULL, 'precisa_do_jean')->>'aviso' IS NULL, '28: avisou duas vezes';

  -- 29. A primeira resposta em envio incerto conta: pode ter saído, e o Jean já é avisado; o "libera" depois dela passa.
  k := pg_temp.novo('198'); e := pg_temp.fala(k, 'Aceita cartão?', 9); i := pg_temp.ia(k, 'Aceita sim', 8); UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = i;
  ASSERT ml.gravar_resposta(e, k, 'Sim', NULL, NULL, NULL, 'respondeu')->>'motivo' = 'ja_respondida', '29: o incerto não contou, e podem chegar duas';
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k, e, 'perguntar', 'pergunta', 'liberada', 'aceita', now());
  ASSERT (ml.gravar_resposta(e, k, 'Aceita', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean, '29: o libera depois do incerto não passou';

  -- 25. O recado retido na conferência de saída (o emoji, o "sou uma pessoa"): o aviso diz que ela responde à pessoa.
  k := pg_temp.novo('191'); e := pg_temp.fala(k, 'Aceita cartão?', 5); o := pg_temp.recado(k, 'Aceita sim 🙂', 2);
  SELECT x.motivo INTO v FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k AND x.acao = 'retida';
  ASSERT v LIKE '%tinha emoji%eu respondo a ela enquanto isso. Essa não sai assim', '25: o aviso do recado retido: ' || COALESCE(v, '(nada)');
  ASSERT pg_temp.consulta(k) = 'reescrever:depois_do_recado', '25: o aviso prometeu, e a pessoa ficou calada';
END
$t$;
ROLLBACK;
