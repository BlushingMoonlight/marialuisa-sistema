-- Teste: a pergunta fecha quando o Jean responde por recado ou à mão pelo WhatsApp dela; a escalada só com resposta automática não
-- nasce, e as que existem fecham no Merge, sem mandar mensagem; a pergunta de verdade continua esperando (sql/275, DEC-526, trava
-- 159). Dados inventados.
BEGIN;
-- Um contato novo, com a abertura enviada agora; as falas entram com os segundos depois dela.
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e275' || p)::bytea), 'hex');
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98765-1' || p,'numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em, enviada_em)
  VALUES (k, h, l, 'saida', 'Oi, bom dia. Maria Luísa aqui', 'texto', 'enviada', now() - interval '1 hour', now() - interval '1 hour');
  RETURN k;
END $f$;
CREATE FUNCTION pg_temp.fala(k bigint, t text, s numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida', now() - interval '1 hour' + make_interval(secs => s) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.recado(k bigint, t text, p_estado text) RETURNS bigint LANGUAGE sql AS $f$
  WITH l AS (INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) SELECT c.missao_id, 'recado', true, now() FROM ml.contatos c WHERE c.id = k RETURNING id)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  SELECT k, c.numero_hmac, l.id, 'saida', t, 'texto', p_estado, CASE WHEN p_estado = 'enviada' THEN now() END FROM ml.contatos c, l WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.esc(k bigint, p_msg bigint, p_saida text, p_tipo text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo) VALUES (k, p_msg, p_saida, p_tipo) RETURNING id $f$;
CREATE FUNCTION pg_temp.esta(e bigint) RETURNS text LANGUAGE sql AS $f$ SELECT estado || COALESCE(':' || fechada_por, '') FROM ml.escaladas WHERE id = e $f$;

DO $t$
DECLARE k bigint; k2 bigint; e bigint; e2 bigint; m bigint; m2 bigint; r jsonb; h text;
  auto1 text := 'Olá! Seja bem-vindo(a) à Clínica Inventada. Para que possamos te atender da melhor forma, poderia nos informar o seu nome.';
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- ---------- 1. O Jean respondeu ----------
  -- Por recado: na fila ainda não fecha; quando sai, fecha.
  k := pg_temp.novo('001'); m := pg_temp.fala(k, 'Vocês atendem apartamento pequeno?', 600);
  r := ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL); e := (SELECT max(id) FROM ml.escaladas WHERE contato_id = k);
  ASSERT r->>'evento' = 'pergunta_ao_jean' AND pg_temp.esta(e) = 'esperando', 'a pergunta de uma pessoa não nasceu';
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k;
  m2 := pg_temp.recado(k, 'Atendemos sim', 'na_fila');
  ASSERT pg_temp.esta(e) = 'esperando', 'fechou com o recado ainda na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
  ASSERT pg_temp.esta(e) = 'fechada:jean_respondeu' AND (SELECT estado = 'respondeu' FROM ml.contatos WHERE id = k), 'o recado não fechou: ' || pg_temp.esta(e);
  -- A pergunta seguinte da mesma pessoa abre outra, e o recado de antes não a fecha.
  m := pg_temp.fala(k, 'E casa na praia?', 700);
  PERFORM ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL); e2 := (SELECT max(id) FROM ml.escaladas WHERE contato_id = k);
  ASSERT e2 <> e AND pg_temp.esta(e2) = 'esperando' AND NOT ml.recado_responde(m2, e2), 'o recado velho fechou a pergunta nova';
  -- O recado que falhou, o recusado e a resposta da própria Maria não fecham.
  PERFORM pg_temp.recado(k, 'Casa também', 'retida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) SELECT k, numero_hmac, 'saida', 'Já te falo', 'texto', 'enviada', now() FROM ml.contatos WHERE id = k;
  ASSERT pg_temp.esta(e2) = 'esperando', 'fechou sem resposta do Jean';
  -- À mão, pelo WhatsApp dela.
  SELECT numero_hmac INTO h FROM ml.contatos WHERE id = k;
  r := ml.jean_escreveu_do_aparelho(h, '', 'APARELHO275', 'Casa na praia também, sim');
  ASSERT (r->>'ok')::boolean AND pg_temp.esta(e2) = 'fechada:jean_respondeu', 'a resposta à mão não fechou: ' || r::text;
  -- A resposta retida fecha igual; a de outro contato, não.
  k2 := pg_temp.novo('002'); m := pg_temp.fala(k2, 'Que site é esse?', 600); e := pg_temp.esc(k2, m, 'perguntar', 'retida');
  PERFORM pg_temp.recado(k, 'Outra coisa', 'enviada');
  ASSERT pg_temp.esta(e) = 'esperando', 'o recado a outra pessoa fechou';
  PERFORM pg_temp.recado(k2, 'O nosso site', 'enviada');
  ASSERT pg_temp.esta(e) = 'fechada:jean_respondeu', 'a retida não fechou';
  -- O "libera" da fechada diz por quê.
  r := ml.liberar_contato(e, 'diga que sim');
  ASSERT r->>'motivo' = 'fechada' AND r->>'fechada_por' = 'jean_respondeu', 'o libera: ' || r::text;
  -- A que pausa (LGPD, exceção) não fecha com um recado: só com o "libera".
  k := pg_temp.novo('003'); m := pg_temp.fala(k, 'Quero saber quais dados meus vocês têm', 600);
  r := ml.escalar_contato(k, m, 'escalar', 'lgpd', 'Pedido sobre os dados'); e := (r->>'escalada_id')::bigint;
  PERFORM pg_temp.recado(k, 'Já te respondo sobre isso', 'enviada');
  ASSERT pg_temp.esta(e) = 'esperando' AND (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o recado fechou o pedido de LGPD';

  -- O recado de dois balões escrito antes da pergunta: o segundo nasce na hora de sair, e não a responde; o de depois responde.
  k := pg_temp.novo('060'); m2 := pg_temp.recado(k, E'Oi, tudo certo por aí?\nSegue o material que combinamos', 'na_fila');
  m := pg_temp.fala(k, 'Vocês atendem no sábado?', 600); PERFORM ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL); e := (SELECT max(id) FROM ml.escaladas WHERE contato_id = k);
  PERFORM ml.separar_abertura(m2);
  ASSERT (SELECT count(*) = 1 AND min(id) > m FROM ml.mensagens WHERE parte_de = m2), 'o recado não virou dois balões';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE parte_de = m2;
  ASSERT pg_temp.esta(e) = 'esperando', 'o segundo balão do recado de antes fechou a pergunta';
  m2 := pg_temp.recado(k, E'Atendemos sim\nDas 9h às 12h', 'na_fila'); PERFORM ml.separar_abertura(m2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
  ASSERT pg_temp.esta(e) = 'fechada:jean_respondeu', 'o recado de dois balões de depois não fechou';
  -- A confirmação e a recusa do horário de uma reunião não respondem a outra pergunta.
  FOR i IN 1..2 LOOP
    k := pg_temp.novo(lpad((60 + i)::text, 3, '0')); m := pg_temp.fala(k, 'Atendem em Itapema?', 600);
    PERFORM ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL); e := (SELECT max(id) FROM ml.escaladas WHERE contato_id = k);
    m2 := pg_temp.recado(k, 'Tudo certo, a conversa com a equipe ficou confirmada', 'na_fila');
    UPDATE ml.lotes SET liberado = false, decidido_em = NULL WHERE id = (SELECT lote_id FROM ml.mensagens WHERE id = m2);
    INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, lote_id, vence_em)
    SELECT k, c.missao_id, now() + make_interval(days => 3, hours => i), now() + make_interval(days => 3, hours => i, mins => 30), true, x.lote_id, now() + interval '2 days'
    FROM ml.contatos c, ml.mensagens x WHERE c.id = k AND x.id = m2;
    IF i = 1 THEN
      UPDATE ml.lotes SET liberado = true, decidido_em = now() WHERE id = (SELECT lote_id FROM ml.mensagens WHERE id = m2);
    ELSE
      UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = (SELECT lote_id FROM ml.mensagens WHERE id = m2);
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'recusada' WHERE id = m2;
      m2 := (SELECT x.id FROM ml.mensagens x JOIN ml.reservas rs ON rs.lote_recusa_id = x.lote_id WHERE rs.contato_id = k);
      ASSERT m2 IS NOT NULL AND (SELECT texto LIKE 'Esse horário não vai dar%' FROM ml.mensagens WHERE id = m2), 'a recusa do horário ficou sem a marca';
    END IF;
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
    ASSERT pg_temp.esta(e) = 'esperando', 'a mensagem do horário fechou outra pergunta: ' || i;
  END LOOP;

  -- ---------- 2. A que não nasce ----------
  k := pg_temp.novo('004'); m := pg_temp.fala(k, auto1, 4);
  ASSERT ml.so_automatica(k, m) AND ml.so_automatica(k), 'não reconheceu a resposta automática';
  ASSERT ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL) IS NULL AND ml.perguntar_ao_jean(k, m, 'retida', 'x', 'nao_inventa') IS NULL, 'a pergunta do robô nasceu';
  r := ml.escalar_contato(k, m, 'pausar', 'excecao', 'Só resposta automática');
  ASSERT r->>'caminho' = 'parar' AND NOT (r->>'avisar')::boolean, 'a exceção do robô: ' || r::text;
  r := ml.registrar_retida(k, m, 'revisora_reteve', '', 'Sou a Maria', 'nao_inventa', NULL);
  ASSERT (r->>'calar')::boolean AND r->>'evento' IS NULL AND r->>'espera' = '', 'a retida do robô avisaria: ' || r::text;
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}'::jsonb, k, m);
  ASSERT r->>'aviso' IS NULL AND (r->>'ok')::boolean, 'o robô virou aviso: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k) AND (SELECT pausado_em IS NULL AND so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o robô deixou rastro';
  -- O preço, o desconto, a LGPD, a hostil e o risco de bloqueio escalam sempre.
  FOR r IN SELECT to_jsonb(x) FROM unnest(ARRAY['preco', 'desconto_ou_pagamento', 'lgpd', 'hostil', 'risco_de_bloqueio']) x LOOP
    DELETE FROM ml.escaladas WHERE contato_id = k;
    ASSERT (ml.escalar_contato(k, m, 'escalar', r #>> '{}', 'x')->>'escalada_id') IS NOT NULL, 'não escalou: ' || r::text;
  END LOOP;
  -- A pessoa que escreve depois é pessoa: a pergunta dela nasce.
  k := pg_temp.novo('005'); PERFORM pg_temp.fala(k, auto1, 4); m := pg_temp.fala(k, 'Oi, sou a recepção. Vocês atendem aos sábados?', 900);
  ASSERT NOT ml.so_automatica(k) AND ml.perguntar_ao_jean(k, m, 'pergunta', NULL, NULL) IS NOT NULL, 'a pergunta da pessoa não nasceu';
  -- Na dúvida, é pessoa: a rápida e curta, a que mostra que leu, o áudio e o contato que nunca escreveu.
  FOR r IN SELECT jsonb_build_object('t', t, 's', s) FROM (VALUES ('Quem é?', 3), ('Bom dia, não tenho interesse', 5), ('De onde vocês pegaram meu número?', 6), ('Quanto custa para uma casa de 200 metros?', 20)) v(t, s) LOOP
    k := pg_temp.novo(lpad((6 + (r->>'s')::int)::text, 3, '0')); m := pg_temp.fala(k, r->>'t', (r->>'s')::numeric);
    ASSERT NOT ml.so_automatica(k, m), 'tomou uma pessoa por robô: ' || (r->>'t');
  END LOOP;
  k := pg_temp.novo('050'); ASSERT NOT ml.so_automatica(k), 'quem nunca escreveu';
  m := pg_temp.fala(k, auto1, 4); UPDATE ml.mensagens SET tipo = 'audio' WHERE id = m; ASSERT NOT ml.so_automatica(k), 'o áudio';
END
$t$;

-- ---------- 3. As que já esperam, com o próprio sql/275 rodando de novo ----------
DELETE FROM ml.escaladas;
UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL;
CREATE TEMP TABLE casos (nome text, e bigint, k bigint, espera text) ON COMMIT DROP;
DO $t$
DECLARE k bigint; m bigint; h text;
  auto1 text := 'Olá! Seja bem-vindo(a) à Clínica Inventada. Para que possamos te atender da melhor forma, poderia nos informar o seu nome.';
  auto2 text := 'O consultório agradece sua mensagem. Estamos em período de recesso, retornamos dia 11/01. Deixe seu nome e recado.';
BEGIN
  -- A exceção que pausou, só com o robô; a segunda fala esperava a IA.
  k := pg_temp.novo('101'); PERFORM pg_temp.fala(k, auto2, 7); m := pg_temp.fala(k, auto2, 8);
  UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = m; UPDATE ml.contatos SET pausado_em = now(), pausa = 'supervisora' WHERE id = k;
  INSERT INTO casos VALUES ('exceção do robô', pg_temp.esc(k, m, 'pausar', 'excecao'), k, 'fechada:so_automatica');
  -- A retida do robô, e a pessoa que apareceu e seguiu a conversa depois.
  k := pg_temp.novo('102'); m := pg_temp.fala(k, auto1, 5);
  INSERT INTO casos VALUES ('retida do robô, com pessoa depois', pg_temp.esc(k, m, 'perguntar', 'retida'), k, 'fechada:so_automatica');
  PERFORM pg_temp.fala(k, 'Oi, sou a secretária. Como posso ajudar?', 1800);
  -- A pausada em que uma pessoa escreveu durante a pausa: ela ainda espera o Jean.
  k := pg_temp.novo('103'); m := pg_temp.fala(k, auto2, 7); UPDATE ml.contatos SET pausado_em = now(), pausa = 'supervisora' WHERE id = k;
  INSERT INTO casos VALUES ('pausada com pessoa', pg_temp.esc(k, m, 'pausar', 'excecao'), k, 'esperando');
  PERFORM pg_temp.fala(k, 'Oi, pode falar comigo', 1800);
  -- Respondida por recado e à mão antes do Merge.
  k := pg_temp.novo('104'); PERFORM pg_temp.fala(k, auto1, 4); m := pg_temp.fala(k, 'Qual site?', 600);
  INSERT INTO casos VALUES ('respondida', pg_temp.esc(k, m, 'perguntar', 'retida'), k, 'fechada:jean_respondeu');
  PERFORM pg_temp.recado(k, 'Esse aqui', 'enviada'); UPDATE ml.escaladas SET estado = 'esperando', fechada_em = NULL, fechada_por = NULL WHERE contato_id = k;
  -- As de verdade: a pergunta sem resposta, a que só a Maria acompanhou ("vou confirmar") e o recado de antes dela.
  k := pg_temp.novo('105'); PERFORM pg_temp.recado(k, 'Oi', 'enviada'); m := pg_temp.fala(k, 'Atendem em Itajaí?', 600);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) SELECT k, numero_hmac, 'saida', 'vou confirmar isso', 'texto', 'enviada', now() FROM ml.contatos WHERE id = k;
  INSERT INTO casos VALUES ('pergunta de verdade', pg_temp.esc(k, m, 'perguntar', 'pergunta'), k, 'esperando');
  k := pg_temp.novo('106'); m := pg_temp.fala(k, auto1, 4);
  INSERT INTO casos VALUES ('LGPD', pg_temp.esc(k, m, 'escalar', 'lgpd'), k, 'esperando');
END
$t$;
CREATE TEMP TABLE antes ON COMMIT DROP AS SELECT count(*) AS n, count(*) FILTER (WHERE estado = 'na_fila') AS fila FROM ml.mensagens WHERE direcao = 'saida';
\ir ../../sql/275_escalada_que_fecha_sozinha.sql
\ir ../../sql/275_escalada_que_fecha_sozinha.sql
DO $t$
DECLARE linha record;
BEGIN
  FOR linha IN SELECT * FROM casos LOOP ASSERT pg_temp.esta(linha.e) = linha.espera, linha.nome || ': ' || pg_temp.esta(linha.e); END LOOP;
  ASSERT (SELECT a.n = count(*) AND a.fila = count(*) FILTER (WHERE m.estado = 'na_fila') FROM antes a, ml.mensagens m WHERE m.direcao = 'saida' GROUP BY a.n, a.fila), 'o Merge mexeu na fila';
  -- O robô: sem a pausa, marcado, e a mensagem dele não volta à IA; a pessoa pausada continua pausada.
  ASSERT (SELECT k.pausado_em IS NULL AND k.so_robo_em IS NOT NULL FROM ml.contatos k JOIN casos c ON c.k = k.id WHERE c.nome = 'exceção do robô'), 'a pausa ou a marca do robô';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x JOIN casos c ON c.k = x.contato_id), 'a fala do robô voltou à IA';
  ASSERT (SELECT k.so_robo_em IS NULL FROM ml.contatos k JOIN casos c ON c.k = k.id WHERE c.nome = 'retida do robô, com pessoa depois'), 'marcou a pessoa como robô';
  ASSERT (SELECT k.pausado_em IS NOT NULL FROM ml.contatos k JOIN casos c ON c.k = k.id WHERE c.nome = 'pausada com pessoa'), 'soltou quem espera o Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') f JOIN casos c ON c.k = f.contato_id WHERE f.acao IN ('enviar', 'reescrever')), 'algo ia sair';
END
$t$;
ROLLBACK;
