-- Teste: em 24, 25 e 31/12 e 1º/01, nada sai por iniciativa dela, e quem escreve é respondido (sql/270; DEC-521; trava
-- 154). O calendário de verdade; as datas que se remarcam; e "hoje" como um desses dias: a abertura, o retorno, o
-- lembrete, a retomada e a cobrança esperam; a resposta, o recado e quem pediu o contato pelo formulário saem. E a
-- abertura segurada, ou solta pelo Jean, sai com a saudação da hora do envio. Dados inventados.
BEGIN;
-- ---------- O calendário de verdade (o testar_banco.sh o deixa desligado nos outros testes) ----------
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT ml.dia_sem_iniciativa_de_verdade(p_dia) $$;
DO $t$
DECLARE a integer; p bigint; rel bigint; v timestamptz;
BEGIN
  FOR a IN 2026..2040 LOOP
    ASSERT ml.dia_sem_iniciativa(make_date(a, 12, 24)) AND ml.dia_sem_iniciativa(make_date(a, 12, 25))
       AND ml.dia_sem_iniciativa(make_date(a, 12, 31)) AND ml.dia_sem_iniciativa(make_date(a, 1, 1)), 'os quatro dias de ' || a;
    ASSERT NOT ml.dia_sem_iniciativa(make_date(a, 12, 23)) AND NOT ml.dia_sem_iniciativa(make_date(a, 12, 26))
       AND NOT ml.dia_sem_iniciativa(make_date(a, 12, 30)) AND NOT ml.dia_sem_iniciativa(make_date(a, 1, 2)), 'um dia a mais em ' || a;
    FOR v IN SELECT ml.depois_do_dia_sem_iniciativa(make_timestamptz(x.y, x.m, x.d, 23, 30, 0, 'America/Sao_Paulo'))
             FROM (VALUES (a, 12, 24), (a, 12, 25), (a, 12, 31), (a, 1, 1)) x(y, m, d) LOOP
      ASSERT NOT ml.dia_sem_iniciativa((v AT TIME ZONE 'America/Sao_Paulo')::date) AND NOT ml.feriado_nacional((v AT TIME ZONE 'America/Sao_Paulo')::date)
         AND extract(isodow FROM v AT TIME ZONE 'America/Sao_Paulo') < 6 AND (v AT TIME ZONE 'America/Sao_Paulo')::time = time '23:30', 'não é o próximo dia útil: ' || v;
    END LOOP;
  END LOOP;
  ASSERT ml.depois_do_dia_sem_iniciativa('2026-12-24 10:00-03') = '2026-12-28 10:00-03', 'o Natal de 2026';
  ASSERT ml.depois_do_dia_sem_iniciativa('2026-12-31 10:00-03') = '2027-01-04 10:00-03', 'o Ano-Novo de 2027';
  ASSERT ml.depois_do_dia_sem_iniciativa('2026-12-23 10:00-03') = '2026-12-23 10:00-03' AND ml.depois_do_dia_sem_iniciativa(NULL) IS NULL, 'o dia comum mudou';
  -- 1h da manhã do dia 26 em UTC ainda é dia 25 em Brasília.
  ASSERT ml.depois_do_dia_sem_iniciativa('2026-12-26 01:00+00') = '2026-12-28 22:00-03', 'a hora de Brasília';
  -- Os prazos: o de 2 dias aberto no dia 23 vai até o fim do dia 28; o que não passa por esses dias fica igual.
  ASSERT ml.prazo_sem_os_dias_parados('2026-12-23 10:00-03', interval '2 days') = '2026-12-28 23:59-03', 'o prazo do Natal';
  ASSERT ml.prazo_sem_os_dias_parados('2026-12-10 10:00-03', interval '2 days') = '2026-12-12 10:00-03', 'o prazo comum mudou';
  ASSERT ml.dias_parados_ate('2026-12-28') = 4 AND ml.dias_parados_ate('2026-12-29') = 0 AND ml.dias_parados_ate('2026-12-26') = 0
     AND ml.dias_parados_ate('2027-01-04') = 4 AND ml.dias_parados_ate('2026-12-14') = 0, 'os dias parados';
  -- O gatilho: a data que cai num desses dias se remarca, venha de onde vier.
  INSERT INTO ml.pessoas (tipo, nome, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES ('pessoa', 'Pessoa Inventada', encode(sha256('dia270-0'::bytea), 'hex'), 'pesquisa', 'Inventado', 'Inventada') RETURNING id INTO p;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, aberta, retorno_em) VALUES (p, 'venda_rxsync', 'interessado', true, '2026-12-25 15:00-03') RETURNING id INTO rel;
  ASSERT (SELECT retorno_em FROM ml.relacoes WHERE id = rel) = '2026-12-28 15:00-03', 'o retorno do Natal não se remarcou';
  UPDATE ml.relacoes SET retorno_em = '2026-12-30 15:00-03' WHERE id = rel;
  ASSERT (SELECT retorno_em FROM ml.relacoes WHERE id = rel) = '2026-12-30 15:00-03', 'o retorno do dia comum mudou';
END
$t$;

-- ---------- "Hoje" é um desses dias ----------
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE
AS $$ SELECT p_dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date $$;
DO $t$
DECLARE
  todo jsonb := '{"dias":[1,2,3,4,5,6,7]}'; m bigint; mo bigint; l bigint; lr bigint; i integer; h text[]; k bigint[] := '{}'; v bigint;
  ab bigint; ret bigint; rel bigint; pedida bigint; resp bigint; rec bigint; cont bigint; rt bigint; rf bigint; form bigint; r jsonb;
  g text; seg bigint; solta bigint; f record;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false, ia_parada = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.entrada', 'rxsync.retomada', 'rxsync.conhecimento', 'jean.tudo');
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, todo, 1, false) RETURNING id INTO m;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, marca, papel_negocio, janela, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'Jean', 'orcamento', 'jean', 1, todo, false) RETURNING id INTO mo;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'recado', true, now()) RETURNING id INTO lr;
  -- 1: abertura; 2: retorno vencido; 3: escreve hoje; 4: cobrança; 5: recado; 6: retomada; 7: formulário; 8: o
  -- orçamento a lembrar; 9: a abertura em duas partes, com a primeira já fora; 10 e 11: as aberturas seguradas.
  FOR i IN 1..11 LOOP
    h[i] := encode(sha256(convert_to('dia270-' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (CASE WHEN i = 8 THEN mo ELSE m END, 'pessoa', 'Pessoa Inventada ' || i, '55119342700' || lpad(i::text, 2, '0'), h[i], 'pesquisa', 'Inventado', 'Inventada',
            CASE WHEN i IN (1, 9, 10, 11) THEN 'a_contatar' ELSE 'contatado' END, CASE WHEN i = 8 THEN 'jean' ELSE 'rxsync' END, CASE WHEN i = 8 THEN 1 ELSE 4 END) RETURNING id INTO v;
    k := k || v;
  END LOOP;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k[1], h[1], l, 'saida', 'Uma abertura inventada.', 'na_fila') RETURNING id INTO ab;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em, enviada_em)
  SELECT k[x], h[x], l, 'saida', 'Uma abertura inventada.', 'enviada', now() - interval '10 days', now() - interval '10 days' FROM unnest(ARRAY[2, 3, 4, 5]) x;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  SELECT k[x], h[x], 'entrada', 'Uma dúvida inventada.', 'recebida', now() - interval '9 days' FROM unnest(ARRAY[2, 4, 5]) x;
  UPDATE ml.relacoes SET etapa = 'interessado', aberta = true, retornos_feitos = 0, retornos_parados = false, retorno_base_em = now() - interval '8 days',
    retorno_em = now() - interval '2 days' WHERE contato_id = k[2] AND tipo = 'venda_rxsync' RETURNING id INTO rel;
  ASSERT rel IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) q WHERE q.acao = 'retorno') AND NOT ml.retorno_vale(rel), 'o retorno seria escrito';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (k[2], h[2], 'saida', 'Um retorno inventado.', 'na_fila', true) RETURNING id INTO ret;
  -- A mensagem por iniciativa dela a quem já escreveu um dia.
  pedida := ml.enfileirar_resposta(k[4], 'Uma cobrança inventada.', 'texto');
  PERFORM ml.marcar_iniciativa(pedida, 'cobranca');
  FOREACH v IN ARRAY ARRAY[ab, ret, pedida] LOOP
    ASSERT ml.liberar_envio(v)->>'motivo' = 'dia_sem_iniciativa', 'a fila soltou a iniciativa: ' || ml.liberar_envio(v)::text;
    ASSERT NOT ml.reservar_envio(v), 'a porta de saída soltou a iniciativa';
  END LOOP;
  ASSERT (SELECT bool_and(estado = 'na_fila') FROM ml.mensagens WHERE id IN (ab, ret, pedida)), 'o dia parado tirou algo da fila';

  -- Quem escreve hoje é respondido, e o recado do Jean sai.
  r := ml.receber_e_atender(h[3], h[3], false, 'Oi, como funciona?', 'texto', '{}', NULL, NULL);
  ASSERT r->>'acao' = 'ia', 'a mensagem não foi à IA: ' || r::text;
  resp := ml.enfileirar_resposta(k[3], 'Uma resposta inventada.', 'texto');
  ASSERT (ml.liberar_envio(resp)->>'liberar')::boolean AND ml.reservar_envio(resp), 'quem escreveu ficou sem resposta: ' || ml.liberar_envio(resp)::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k[5], h[5], lr, 'saida', 'Um recado inventado do Jean.', 'na_fila') RETURNING id INTO rec;
  ASSERT (ml.liberar_envio(rec)->>'liberar')::boolean AND ml.reservar_envio(rec), 'o recado do Jean não saiu: ' || ml.liberar_envio(rec)::text;
  -- A segunda parte de uma mensagem que já saiu não fica pela metade.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, enviada_em) VALUES (k[9], h[9], l, 'saida', 'A primeira parte.', 'enviada', now()) RETURNING id INTO v;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, parte_de) VALUES (k[9], h[9], l, 'saida', 'A segunda parte.', 'na_fila', v) RETURNING id INTO cont;
  ASSERT NOT ml.espera_o_dia(cont), 'a segunda parte ficou para trás';

  -- A retomada espera e a data dela se remarca; o formulário do site é um pedido, e a primeira resposta sai.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[6], 'rxsync', 'mini_teste.concluido', now() - interval '1 hour', now() - interval '1 hour', 'ativa', 0, now()) RETURNING id INTO rt;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[7], 'rxsync', 'formulario.enviado', now() - interval '1 hour', now() - interval '1 hour', 'ativa', 0, now()) RETURNING id INTO rf;
  ASSERT (SELECT proximo_em > now() + interval '10 hours' FROM ml.retomadas WHERE id = rt), 'a retomada não se remarcou';
  ASSERT (SELECT proximo_em <= now() FROM ml.retomadas WHERE id = rf), 'a resposta ao formulário foi adiada';
  ALTER TABLE ml.retomadas DISABLE TRIGGER zz_retomada_fora_do_dia_parado;
  UPDATE ml.retomadas SET proximo_em = now() WHERE id = rt;
  ALTER TABLE ml.retomadas ENABLE TRIGGER zz_retomada_fora_do_dia_parado;
  CREATE TEMP TABLE vezes ON COMMIT DROP AS SELECT * FROM ml.retomadas_a_fazer(10);
  ASSERT NOT EXISTS (SELECT 1 FROM vezes WHERE retomada_id = rt AND acao = 'contato'), 'a retomada seria escrita';
  ASSERT EXISTS (SELECT 1 FROM vezes WHERE retomada_id = rf AND acao = 'contato'), 'quem pediu o contato ficou sem resposta';
  form := ml.enfileirar_resposta(k[7], 'Uma resposta inventada ao formulário.', 'texto');
  PERFORM ml.marcar_iniciativa(form, 'retomada');
  ASSERT NOT ml.espera_o_dia(form), 'a resposta ao formulário ficou na fila';
  UPDATE ml.retomadas SET passo = 2 WHERE id = rf;
  ASSERT ml.espera_o_dia(form), 'a segunda vez do formulário é iniciativa dela';

  -- O aviso ao Jean não espera: o WhatsApp da clínica que caiu há mais de 1 hora e a mensalidade em aberto, uma vez por caso.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN (ml.touch_point_da_retomada('rxsync', 'whatsapp.caiu'), ml.touch_point_da_retomada('rxsync', 'cobranca.atrasada'));
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em, detalhe)
  VALUES (k[4], 'rxsync', 'whatsapp.caiu', now() - interval '2 hours', now() - interval '2 hours', 'ativa', 0, now(), '{}'),
         (k[5], 'rxsync', 'cobranca.atrasada', now() - interval '2 hours', now() - interval '2 hours', 'ativa', 0, now(), '{"dias": 5}'),
         (k[1], 'rxsync', 'whatsapp.caiu', now() - interval '20 minutes', now() - interval '20 minutes', 'ativa', 0, now(), '{}');
  UPDATE ml.retomadas SET estado_rxsync = 'seguir' WHERE contato_id IN (k[1], k[4], k[5]);
  CREATE TEMP TABLE dia ON COMMIT DROP AS SELECT * FROM ml.retomadas_a_fazer(10);
  ASSERT (SELECT count(*) = 2 AND bool_and(acao = 'aviso' AND (detalhe::jsonb->>'dia_parado')::boolean) AND bool_and(contato_id IN (k[4], k[5])) FROM dia),
    'os avisos do dia parado: ' || (SELECT COALESCE(string_agg(d::text, ' '), 'nenhum') FROM dia d);
  ASSERT (SELECT bool_and(passo = 0 AND proximo_em > now()) FROM ml.retomadas WHERE contato_id IN (k[4], k[5])), 'a vez da clínica contou no dia parado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(10)), 'o aviso do dia parado se repetiu';

  -- O lembrete do orçamento: hoje não.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em)
  VALUES (k[8], h[8], 'saida', 'Um pedido inventado.', 'enviada', now() - interval '60 hours', now() - interval '60 hours');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar()), 'o lembrete sairia hoje';

  -- ---------- Passou o dia ----------
  EXECUTE 'CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $f$ SELECT false $f$';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() q WHERE q.contato_id = k[8]), 'o lembrete de um dia comum não sai';
  -- No primeiro dia útil depois, sai também o que venceria no dia parado.
  EXECUTE 'CREATE OR REPLACE FUNCTION ml.dias_parados_ate(p_dia date) RETURNS integer LANGUAGE sql STABLE AS $f$ SELECT 4 $f$';
  UPDATE ml.mensagens SET enviada_em = now() - interval '6 days' WHERE contato_id = k[8];
  ASSERT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() q WHERE q.contato_id = k[8]), 'o lembrete que venceu no dia parado se perdeu';
  ASSERT ml.liberar_envio(ab)->>'motivo' IS DISTINCT FROM 'dia_sem_iniciativa' AND NOT ml.espera_o_dia(ret), 'o dia comum continua parado';

  -- A 2ª vez do WhatsApp sai à clínica, e o Jean, que já soube no dia parado, não recebe o aviso de novo.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE estado = 'na_fila';
  UPDATE ml.retomadas SET passo = 1, proximo_em = now() WHERE contato_id = k[4];
  CREATE TEMP TABLE volta ON COMMIT DROP AS SELECT * FROM ml.retomadas_a_fazer(10) q WHERE q.contato_id = k[4];
  ASSERT (SELECT count(*) = 1 AND bool_and(acao = 'contato') FROM volta), 'a volta do WhatsApp caído: ' || (SELECT COALESCE(string_agg(d::text, ' '), 'nada') FROM volta d);

  -- ---------- A abertura segurada sai com a saudação da hora ----------
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE estado = 'na_fila';
  -- Escrita com a saudação de outra hora do dia, seja qual for a hora do teste.
  g := CASE WHEN ml.saudacao_da_hora('bom dia', now()) = 'bom dia' THEN 'boa noite' ELSE 'bom dia' END;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k[10], h[10], l, 'saida', 'Oi, ' || g || '! Aqui é a Maria, da RXSync.', 'na_fila') RETURNING id INTO seg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, motivo) VALUES (k[11], h[11], l, 'saida', 'Oi, ' || g || '! Aqui é a Maria, da RXSync.', 'retida', 'conferencia') RETURNING id INTO solta;
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k[10];
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'segurada' WHERE id = seg;
  ASSERT (ml.soltar_conversas(m, ARRAY[k[10]])->>'voltaram')::integer = 1, 'a segurada não voltou à fila';
  FOR i IN 1..2 LOOP
    IF i = 2 THEN ASSERT (ml.soltar_mensagem(m, solta)->>'ok')::boolean, 'a retida não se soltou'; END IF;
    v := CASE i WHEN 1 THEN seg ELSE solta END;
    SELECT * INTO f FROM ml.fila_para_enviar(20, '{}') q WHERE q.mensagem_id = v;
    ASSERT f.acao = 'enviar' AND f.texto = 'Oi, ' || ml.saudacao_da_hora('bom dia', now()) || '! Aqui é a Maria, da RXSync.',
      'a saudação da abertura solta (' || i || '): ' || COALESCE(f.acao || ' ' || COALESCE(f.texto, f.motivo), 'não saiu: ' || ml.liberar_envio(v)::text);
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '2 hours' WHERE id = v;
  END LOOP;
END
$t$;
ROLLBACK;
