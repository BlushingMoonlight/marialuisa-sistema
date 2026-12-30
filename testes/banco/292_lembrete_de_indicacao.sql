-- Teste: o lembrete do programa de indicação (sql/292; DEC-543; trava 168): construído e desligado; só na resposta da clínica no ar e
-- paga ao check-in do 30º dia; uma vez só; e tudo o que o segura. Dados inventados.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT COALESCE(current_setting(''teste.parado'', true), '''') = ''sim''';
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$ SELECT encode(sha256(convert_to('ind292-' || p, 'UTF8')), 'hex') $f$;
-- Uma clínica no ar e paga que recebeu o check-in do 30º dia há 2 horas; devolve o contato.
CREATE FUNCTION pg_temp.clinica(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, negocio_interesse, ref_externa, ref_clinica)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Ana Inventada', '5511934572' || lpad(ascii(p)::text, 3, '0'), pg_temp.h(p), 'cliente', 'Inventado', 'Inventada', 'respondeu', 'rxsync', 2, 'rxsync', 'CLI-292-' || p, 'CLI-292-' || p) RETURNING id INTO k;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em, motivo, acabou_em)
  VALUES (k, 'rxsync', 'cliente.golive', now() - interval '30 days', now() - interval '27 days', NULL, 'fim', 2, now() - interval '125 minutes', 'tres_contatos', now() - interval '125 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa, criada_em, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Oi, como está indo com a assistente?', 'enviada', 'retomada', now() - interval '2 hours', now() - interval '2 hours');
  INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao, whatsapp, em_dia, em_uso) VALUES (k, now() - interval '3 hours', now() - interval '3 hours', 'no_ar', true, true, true);
  RETURN k;
END
$f$;
CREATE FUNCTION pg_temp.diz(k bigint, p_texto text, p_ha interval DEFAULT '1 minute', p_auto text DEFAULT NULL) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, automatica) SELECT id, numero_hmac, 'entrada', p_texto, 'recebida', now() - p_ha, p_auto FROM ml.contatos WHERE id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.ela(k bigint, p_texto text, p_estado text DEFAULT 'enviada', p_ha interval DEFAULT '0') RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) SELECT id, numero_hmac, 'saida', p_texto, p_estado, now() - p_ha, CASE p_estado WHEN 'enviada' THEN now() - p_ha END FROM ml.contatos WHERE id = k RETURNING id $f$;
DO $t$
DECLARE k bigint; o bigint; m bigint; x text; aprovado text := 'Que bom que está ajudando. Se conhecer outra clínica que possa gostar, tem o link de indicação no painel, quando a clínica indicada paga a primeira mensalidade e passam 7 dias, você ganha 1 mês grátis';
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.indicacao'), 'construído e desligado (trava 87)';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  k := pg_temp.clinica('a'); m := pg_temp.diz(k, 'Tá ajudando bastante, obrigada!');
  ASSERT ml.pode_lembrar_da_indicacao(k, m) IS FALSE, 'desligado, deixou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.indicacao';
  ASSERT ml.pode_lembrar_da_indicacao(k, m), 'a resposta boa ao check-in não deixou';

  -- Uma vez só: a caminho, dito, e por outro contato da mesma conta; outro assunto dela não conta.
  PERFORM pg_temp.ela(k, 'Que bom, qualquer coisa me chama'); m := pg_temp.diz(k, 'Pode deixar', '0'); ASSERT ml.pode_lembrar_da_indicacao(k, m), 'a segunda resposta';
  o := pg_temp.ela(k, aprovado, 'na_fila'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'em dobro com a da fila';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'teste' WHERE id = o; ASSERT ml.pode_lembrar_da_indicacao(k, m), 'a que não saiu contou';
  o := pg_temp.ela(k, aprovado); ASSERT (SELECT count(*) = 1 FROM ml.lembretes_de_indicacao WHERE contato_id = k AND mensagem_id = o), 'não anotou';
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND iniciativa IS NULL; ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'disse duas vezes';
  o := pg_temp.clinica('b'); UPDATE ml.contatos SET ref_clinica = 'CLI-292-a' WHERE id = o; ASSERT NOT ml.pode_lembrar_da_indicacao(o, pg_temp.diz(o, 'Tudo ótimo')), 'a mesma conta por outro número';
  FOREACH x IN ARRAY ARRAY['Posso te indicar o melhor horário?', 'O mês de teste acabou', 'A clínica está no ar', 'Quem indicou o RXSync pra vocês?'] LOOP ASSERT NOT ml.fala_da_indicacao(x), 'contou como lembrete: ' || x; END LOOP;

  -- O que segura, um de cada vez, na mesma clínica.
  k := pg_temp.clinica('c'); m := pg_temp.diz(k, 'Muito bom'); ASSERT ml.pode_lembrar_da_indicacao(k, m), 'a base do teste';
  PERFORM set_config('teste.parado', 'sim', true); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'o dia sem iniciativa'; PERFORM set_config('teste.parado', '', true);
  FOREACH x IN ARRAY ARRAY['numero_da_assistente_em = now()', 'segurada_em = now()', 'pausado_em = now()', 'so_responder = true', 'estado = ''sem_interesse''', 'estado = ''agora_nao''', 'estado = ''precisa_do_jean''', 'marca = ''avx'''] LOOP
    BEGIN
      EXECUTE 'UPDATE ml.contatos SET ' || x || ' WHERE id = $1' USING k;
      ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'não segurou: ' || x;
      RAISE EXCEPTION USING ERRCODE = 'ZZ001';
    EXCEPTION WHEN SQLSTATE 'ZZ001' THEN NULL; END;
  END LOOP;
  FOREACH x IN ARRAY ARRAY['situacao = ''em_teste''', 'situacao = NULL', 'em_dia = false', 'em_dia = NULL', 'whatsapp = false', 'consultada_em = NULL', 'consultada_em = now() - interval ''4 days'''] LOOP
    BEGIN
      EXECUTE 'UPDATE ml.situacoes_rxsync SET ' || x || ' WHERE contato_id = $1' USING k;
      ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'não está no ar e paga: ' || x;
      RAISE EXCEPTION USING ERRCODE = 'ZZ001';
    EXCEPTION WHEN SQLSTATE 'ZZ001' THEN NULL; END;
  END LOOP;
  FOREACH x IN ARRAY ARRAY['whatsapp.caiu', 'cobranca.atrasada', 'cliente.cancelamento', 'cliente.parou'] LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k, 'rxsync', x, now(), now(), now()) RETURNING id INTO o;
    ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'com o problema aberto: ' || x; DELETE FROM ml.retomadas WHERE id = o;
  END LOOP;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'perguntar', 'pergunta'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'a pergunta que espera o Jean'; DELETE FROM ml.escaladas WHERE contato_id = k;
  INSERT INTO ml.ajudas_avisadas (contato_id, passo, sinal, mensagem_id) VALUES (k, 'agenda', 'travou', m); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'a ajuda da semana'; DELETE FROM ml.ajudas_avisadas WHERE contato_id = k;
  INSERT INTO ml.promessas (contato_id, tipo, prometido, prometida_em, prazo_em) VALUES (k, 'retorno', 'Vou ver com a equipe', now(), now()); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'a promessa aberta'; DELETE FROM ml.promessas WHERE contato_id = k;
  -- A conversa que já estava aberta quando o check-in saiu, e a que já foi para outro assunto.
  o := pg_temp.diz(k, 'Como mudo o horário?', '5 hours'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'a conversa aberta'; DELETE FROM ml.mensagens WHERE id = o;
  o := pg_temp.ela(k, 'Boa'); PERFORM pg_temp.ela(k, 'Mais uma coisa'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'a conversa que seguiu'; DELETE FROM ml.mensagens WHERE id >= o AND contato_id = k;
  ASSERT ml.pode_lembrar_da_indicacao(k, m), 'depois de tudo resolvido';

  -- A resposta que não vale: com problema, automática, de antes do check-in, e o check-in que não é o do 30º dia ou é velho.
  FOREACH x IN ARRAY ARRAY['Deu erro na agenda', 'Quero falar com uma pessoa', 'Não tenho interesse', 'Tá ótimo, mas vou cancelar', 'Gostei, só achei caro', 'A mensalidade tá cara', 'Está ajudando, mas tive um problema ontem',
      'Um paciente reclamou', 'Tenho uma reclamação', 'Ela errou o horário', 'Mais ou menos', 'Não tive problema, só um erro na segunda', 'Sem problema nenhum, mas ficou caro'] LOOP o := pg_temp.diz(k, x, '0'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, o), 'com problema: ' || x; DELETE FROM ml.mensagens WHERE id = o; END LOOP;
  FOREACH x IN ARRAY ARRAY['Sem problema nenhum', 'Nenhum erro até agora', 'Não tive nenhum problema, tá ótimo', 'Muito bom, não tenho do que reclamar', 'Zero reclamação', 'Cara, tá muito bom', 'Não achei caro, vale a pena', 'Tá ajudando demais'] LOOP o := pg_temp.diz(k, x, '0'); ASSERT ml.pode_lembrar_da_indicacao(k, o), 'barrou a resposta boa: ' || x; DELETE FROM ml.mensagens WHERE id = o; END LOOP;
  o := pg_temp.diz(k, 'No momento não estamos', '0', 'texto'); ASSERT NOT ml.pode_lembrar_da_indicacao(k, o), 'a resposta automática'; DELETE FROM ml.mensagens WHERE id = o;
  ASSERT NOT ml.pode_lembrar_da_indicacao(k, NULL) AND NOT ml.pode_lembrar_da_indicacao(NULL, m), 'sem a mensagem';
  UPDATE ml.retomadas SET passo = 1 WHERE contato_id = k; ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'o check-in do 3º dia'; UPDATE ml.retomadas SET passo = 2 WHERE contato_id = k;
  UPDATE ml.mensagens SET enviada_em = now() - interval '4 days' WHERE contato_id = k AND direcao = 'saida'; ASSERT NOT ml.pode_lembrar_da_indicacao(k, m), 'o check-in de 4 dias atrás';

  -- Um erro na anotação nunca impede a mensagem de ficar marcada como enviada, também com o lembrete desligado.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.indicacao';
  k := pg_temp.clinica('e'); o := pg_temp.ela(k, aprovado, 'na_fila');
  ALTER TABLE ml.lembretes_de_indicacao ADD CONSTRAINT erro_de_teste CHECK (false) NOT VALID;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = o;
  ASSERT (SELECT estado = 'enviada' FROM ml.mensagens WHERE id = o) AND NOT EXISTS (SELECT 1 FROM ml.lembretes_de_indicacao WHERE contato_id = k), 'o erro da anotação segurou o envio';
END
$t$;
ROLLBACK;
