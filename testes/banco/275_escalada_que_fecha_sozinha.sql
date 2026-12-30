-- Teste: a pergunta fecha quando o Jean responde por recado ou à mão pelo WhatsApp dela; a escalada só com resposta automática não
-- nasce; a pergunta de verdade continua esperando (sql/275, DEC-526, trava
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
  r := ml.escalar_pedido_de_dados(k, m); e := (r->>'escalada_id')::bigint;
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
  r := ml.registrar_retida(k, m, 'revisora_reteve', '', 'Sou a Maria', 'nao_inventa', NULL);
  ASSERT (r->>'calar')::boolean AND r->>'evento' IS NULL AND r->>'espera' = '', 'a retida do robô avisaria: ' || r::text;
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}'::jsonb, k, m);
  ASSERT r->>'aviso' IS NULL AND (r->>'ok')::boolean, 'o robô virou aviso: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k) AND (SELECT pausado_em IS NULL AND so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o robô deixou rastro';
  -- O pedido sobre os dados escala sempre.
  ASSERT (ml.escalar_pedido_de_dados(k, m)->>'escalada_id') IS NOT NULL, 'não escalou o pedido de dados';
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

ROLLBACK;
