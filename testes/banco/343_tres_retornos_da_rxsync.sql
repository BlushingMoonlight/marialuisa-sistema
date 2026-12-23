-- Teste: até 3 retornos na venda da RXSync a quem já conversou (sql/343, DEC-603, trava 52). Dados inventados. Quem nunca respondeu, o robô, a AVX e
-- o "agora não" ficam como estavam; as datas (2, 6 e 14 dias, em dia útil e sem feriado); o que para; nada é antecipado, e a pausa da prospecção segura.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT COALESCE(to_char(p_dia, 'MM-DD') IN ('12-24', '12-25', '12-31', '01-01'), false) AND NOT (COALESCE(current_setting('teste.hoje_livre', true), '') = 'sim' AND p_dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date) $$;
CREATE FUNCTION pg_temp.rel(p text, p_etapa text, p_responde boolean DEFAULT true, p_marca text DEFAULT 'rxsync') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint; h text := encode(sha256(('ret343' || p)::bytea), 'hex'); t text := 'venda_' || p_marca;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente(p_marca), 'pessoa', 'Pessoa ' || p, '5500901' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), h, 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, h, 'saida', 'Oi (inventado)', 'enviada', now());
  IF p_responde THEN INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'oi, me conta mais', 'recebida'); END IF;
  SELECT x.id INTO r FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k AND x.tipo = t;
  IF r IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em) SELECT pessoa_id, t, p_etapa, id, CASE WHEN p_responde THEN now() END FROM ml.contatos WHERE id = k RETURNING id INTO r; END IF;
  UPDATE ml.relacoes SET etapa = p_etapa, aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0, retorno_base_em = now() WHERE id = r;
  PERFORM ml.agendar_retorno(r); RETURN r;
END $$;
-- Pronto para sair agora, com tantos feitos.
CREATE FUNCTION pg_temp.vence(r bigint, n integer) RETURNS void LANGUAGE sql AS $$ UPDATE ml.relacoes SET aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = n, retorno_em = now() - interval '1 minute' WHERE id = r $$;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm');
-- As duas existem antes de a janela abrir: criada depois, uma nasceria com o horário comercial, e o teste só passaria de dia.
SELECT ml.missao_permanente('rxsync'), ml.missao_permanente('avx');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento', pausada_pela = NULL WHERE id IN (ml.missao_permanente('rxsync'), ml.missao_permanente('avx'));
CREATE TEMP TABLE g (nome text PRIMARY KEY, v bigint);
-- O que é de "hoje" no teste não depende do dia nem da hora em que ele roda: o teste escolhe. A função de verdade é conferida no fim.
CREATE OR REPLACE FUNCTION ml.hoje_tem_retorno() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT COALESCE(current_setting('teste.parado', true), '') <> 'sim' $$;
DO $t$
DECLARE r bigint; k bigint; v timestamptz; n integer; base timestamptz; caso text; x bigint; c jsonb; saidas bigint;
BEGIN
  -- 1. Quem tem 3, e quem fica como estava.
  r := pg_temp.rel('ana', 'interessado'); INSERT INTO g VALUES ('ana', r); ASSERT ml.retornos_maximos(r) = 3, 'quem conversou não tem 3';
  x := pg_temp.rel('muda', 'lead', false); ASSERT ml.retornos_maximos(x) = 0, 'o lead que nunca respondeu mudou'; x := pg_temp.rel('fria', 'contatado', false); ASSERT ml.retornos_maximos(x) = 0, 'quem ela procurou mudou';
  x := pg_temp.rel('avx', 'interessado', true, 'avx'); ASSERT ml.retornos_maximos(x) = 1, 'a AVX mudou'; x := pg_temp.rel('depois', 'agora_nao'); ASSERT ml.retornos_maximos(x) = 1, 'o "agora não" mudou';
  x := pg_temp.rel('robo', 'conversando'); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE direcao = 'entrada' AND contato_id = (SELECT contato_id FROM ml.relacoes WHERE id = x);
  ASSERT ml.retornos_maximos(x) = 1, 'o robô ganhou retorno';
  UPDATE ml.missoes SET retornos = 0 WHERE id = ml.missao_permanente('rxsync'); ASSERT ml.retornos_maximos(r) = 0, 'passou por cima do briefing sem retorno'; UPDATE ml.missoes SET retornos = NULL WHERE id = ml.missao_permanente('rxsync');

  -- 2. As datas. A última conversa numa segunda, 14/12/2026, às 15h: o 1º como sempre, o 2º no 6º dia (domingo, vai à segunda), o 3º no 14º.
  base := timestamptz '2026-12-14 15:00-03'; UPDATE ml.relacoes SET retorno_base_em = base WHERE id = r;
  ASSERT ml.agendar_retorno(r) = ml.somar_dias_uteis(base, 2), 'o 1º mudou de dia';
  UPDATE ml.relacoes SET retornos_feitos = 1, ultimo_retorno_em = '2026-12-16 15:00-03' WHERE id = r; v := ml.agendar_retorno(r); ASSERT v = timestamptz '2026-12-21 15:00-03', 'o 2º: ' || v;
  UPDATE ml.relacoes SET retornos_feitos = 2, ultimo_retorno_em = '2026-12-21 15:00-03' WHERE id = r; v := ml.agendar_retorno(r); ASSERT v = timestamptz '2026-12-28 15:00-03', 'o 3º: ' || v;
  -- O feriado, os dias parados e o fim de semana passam; a distância do anterior vale mesmo quando ele atrasou.
  ASSERT ml.dia_de_retorno('2026-12-24 10:00-03') = timestamptz '2026-12-28 10:00-03' AND ml.dia_de_retorno('2026-12-31 10:00-03') = timestamptz '2027-01-04 10:00-03', 'o Natal ou o Ano-Novo';
  UPDATE ml.relacoes SET retornos_feitos = 1, ultimo_retorno_em = '2026-12-23 15:00-03' WHERE id = r; ASSERT ml.agendar_retorno(r) = timestamptz '2026-12-28 15:00-03', 'colou no anterior';
  -- Daqui em diante, se o teste roda em 24, 25 ou 31/12 ou 1º/01, hoje não conta como dia parado.
  PERFORM set_config('teste.hoje_livre', 'sim', true);
  UPDATE ml.relacoes SET retornos_feitos = 3, ultimo_retorno_em = now() WHERE id = r; PERFORM ml.agendar_retorno(r); UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r;
  ASSERT (SELECT array_agg(f.acao) = '{fim}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = r), 'um 4º retorno';
  ASSERT (ml.fim_dos_retornos(r)->>'aviso') IS NULL, 'avisou o Jean'; ASSERT (SELECT etapa = 'perdido' AND fim = 'sem_resposta' FROM ml.relacoes WHERE id = r), 'ela não fechou depois do 3º';

  -- 3. O que vai à IA: qual é e quantos são.
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual inventado', repeat('a', 40));
  r := pg_temp.rel('bia', 'interessado'); FOR n IN 0..2 LOOP
    PERFORM pg_temp.vence(r, n); c := ml.contexto_do_retorno(r);
    ASSERT (c->'retorno'->>'numero')::int = n + 1 AND (c->'retorno'->>'de')::int = 3 AND (c->'retorno'->>'ultimo')::boolean = (n = 2), 'o contexto do ' || (n + 1) || 'º: ' || (c->'retorno')::text;
  END LOOP;

  -- 4. O que segura ou para. O controle, antes de cada um: sairia.
  SELECT count(*) INTO saidas FROM ml.mensagens WHERE direcao = 'saida';
  FOREACH caso IN ARRAY ARRAY['prospecao pausada', 'segurada', 'pausada', 'escalada', 'fim de semana ou feriado', 'teste', 'cliente', 'situacao', 'reuniao', 'texto aprovado', 'nao', 'parar tudo'] LOOP
    r := pg_temp.rel('para ' || caso, 'lead'); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; PERFORM pg_temp.vence(r, 1); saidas := saidas + 1;
    ASSERT ml.retorno_vale(r), 'o controle: ' || caso;
    CASE caso
      WHEN 'prospecao pausada' THEN UPDATE ml.missoes SET pausada_pela = 'cerca' WHERE id = ml.missao_permanente('rxsync');
      WHEN 'segurada' THEN UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
      WHEN 'pausada' THEN UPDATE ml.contatos SET pausado_em = now() WHERE id = k;
      WHEN 'escalada' THEN INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'perguntar', 'pergunta');
      WHEN 'fim de semana ou feriado' THEN PERFORM set_config('teste.parado', 'sim', true);
      WHEN 'situacao' THEN INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (k, now(), now(), 'em_teste') ON CONFLICT (contato_id) DO UPDATE SET situacao = 'em_teste';
      WHEN 'reuniao' THEN UPDATE ml.relacoes SET reuniao_em = now() + interval '2 days' WHERE id = r;
      WHEN 'teste' THEN PERFORM ml.crm_pessoa(k); UPDATE ml.crm_pessoas SET teste_fim = '2027-01-20' WHERE contato_id = k;
      WHEN 'cliente' THEN PERFORM ml.crm_pessoa(k); UPDATE ml.crm_pessoas SET relacao = 'cliente' WHERE contato_id = k;
      WHEN 'texto aprovado' THEN INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k, 'rxsync', 'texto.retorno', now(), now(), now() + interval '3 days');
      WHEN 'nao' THEN UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k;
      WHEN 'parar tudo' THEN UPDATE ml.estado_geral SET parado = true; END CASE;
    ASSERT NOT ml.retorno_vale(r), 'sairia com: ' || caso;
    -- O 2º e o 3º esperam calados: o Jean não ouve deles.
    ASSERT ml.retorno_preso(r) IS NULL, 'avisaria o Jean: ' || caso;
    IF caso IN ('teste', 'cliente', 'situacao') THEN PERFORM ml.parar_pela_situacao(); ASSERT (SELECT retornos_parados AND retorno_em IS NULL AND aberta AND etapa = 'lead' FROM ml.relacoes WHERE id = r), 'não parou: ' || caso; END IF;
    UPDATE ml.missoes SET pausada_pela = NULL WHERE id = ml.missao_permanente('rxsync'); UPDATE ml.estado_geral SET parado = false;
    PERFORM set_config('teste.parado', '', true);
  END LOOP;
  -- O que já está na fila: no fim de semana e no feriado, espera; o que o Jean soltou, a data escolhida e a parte que continua saem. Em dia útil, sai.
  r := pg_temp.rel('fila', 'lead'); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; PERFORM pg_temp.vence(r, 1); c := ml.gravar_retorno(r, 'Um retorno (inventado)'); x := (c->>'na_fila')::bigint;
  ASSERT x IS NOT NULL AND NOT ml.espera_o_dia(x), 'o controle da fila: ' || c::text; PERFORM set_config('teste.parado', 'sim', true); ASSERT ml.espera_o_dia(x) AND NOT ml.reservar_envio(x), 'o que ficou na fila saiu no feriado';
  UPDATE ml.mensagens SET liberada_pelo_jean = true WHERE id = x; ASSERT NOT ml.espera_o_dia(x), 'segurou o que o Jean soltou'; UPDATE ml.mensagens SET liberada_pelo_jean = false WHERE id = x;
  UPDATE ml.relacoes SET retorno_marcado_em = now() WHERE id = r; ASSERT NOT ml.espera_o_dia(x), 'segurou a data que o Jean marcou'; UPDATE ml.relacoes SET retorno_marcado_em = NULL WHERE id = r;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'saida', 'Resposta (inventada)', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x; ASSERT NOT ml.espera_o_dia(x), 'segurou a resposta';
  PERFORM set_config('teste.parado', '', true); DELETE FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila';

  -- O envio incerto, do começo ao fim: pode ter saído, então nenhum outro por 6 dias, e ele gasta uma das 3 vezes.
  r := pg_temp.rel('incerto', 'lead'); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; PERFORM pg_temp.vence(r, 1); UPDATE ml.mensagens SET criada_em = now() - interval '9 days' WHERE contato_id = k;
  UPDATE ml.relacoes SET ultima_resposta_em = now() - interval '9 days' WHERE id = r; x := (ml.gravar_retorno(r, 'Um retorno (inventado)')->>'na_fila')::bigint;
  ASSERT x IS NOT NULL, 'não foi à fila'; ASSERT ml.reservar_envio(x), 'não reservou'; ASSERT ml.falha_no_envio(x, 'envio_sem_resposta')->>'motivo' = 'envio_incerto', 'não ficou incerto';
  ASSERT (SELECT retornos_feitos = 1 AND retorno_em <= now() FROM ml.relacoes WHERE id = r), 'o cenário mudou'; ASSERT NOT ml.retorno_vale(r) AND (ml.gravar_retorno(r, 'Outro (inventado)')->>'ok')::boolean = false, 'dois seguidos';
  ASSERT NOT (ml.contexto_do_retorno(r)->>'ok')::boolean, 'chamou a IA à toa'; ASSERT (SELECT count(*) = 1 FROM ml.mensagens WHERE contato_id = k AND retorno), 'nasceu outro';
  UPDATE ml.mensagens SET enviando_em = now() - interval '5 days 23 hours', criada_em = now() - interval '5 days 23 hours' WHERE id = x; ASSERT NOT ml.retorno_vale(r), 'antes dos 6 dias';
  UPDATE ml.mensagens SET enviando_em = now() - interval '6 days 1 hour', criada_em = now() - interval '6 days 1 hour' WHERE id = x; ASSERT ml.retorno_vale(r) AND ml.retornos_maximos(r) = 2, 'depois dos 6 dias, o que falta';
  c := ml.contexto_do_retorno(r)->'retorno'; ASSERT (c->>'ultimo')::boolean AND (c->>'de')::int = 3, 'o que faltava é o último: ' || c::text;
  PERFORM pg_temp.vence(r, 2); ASSERT NOT ml.retorno_vale(r) AND (SELECT array_agg(f.acao) = '{fim}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = r), 'passou de 3';
  SELECT count(*) INTO saidas FROM ml.mensagens WHERE direcao = 'saida';
  -- A resposta zera a conta: o próximo volta a ser o 1º, 2 dias úteis depois.
  r := pg_temp.rel('caio', 'lead'); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; PERFORM pg_temp.vence(r, 2);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'oi, voltei', 'recebida' FROM ml.contatos WHERE id = k;
  ASSERT (SELECT retornos_feitos = 0 AND retorno_em > now() + interval '1 day' FROM ml.relacoes WHERE id = r) AND NOT ml.retorno_vale(r), 'a resposta não parou';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') = saidas + 1, 'nasceu mensagem';

  -- 5. Quem já estava aberto, para aplicar o arquivo de novo: com 1 feito e o fim marcado longe, com 1 feito e o fim marcado perto, com nenhum feito.
  r := pg_temp.rel('longe', 'lead'); UPDATE ml.relacoes SET retornos_feitos = 1, ultimo_retorno_em = now(), retorno_em = '2027-01-05 10:00-03' WHERE id = r; INSERT INTO g VALUES ('longe', r);
  r := pg_temp.rel('perto', 'lead'); UPDATE ml.relacoes SET retornos_feitos = 1, ultimo_retorno_em = now(), retorno_em = now() + interval '1 day' WHERE id = r; INSERT INTO g VALUES ('perto', r);
  r := pg_temp.rel('zero', 'lead'); INSERT INTO g VALUES ('zero', r); CREATE TEMP TABLE antes AS SELECT id, retorno_em FROM ml.relacoes; CREATE TEMP TABLE msgs AS SELECT id, estado, texto, sai_depois_de FROM ml.mensagens;
END
$t$;
\ir ../../sql/343_tres_retornos_da_rxsync.sql
DO $t$
BEGIN
  -- O arquivo aplicado de novo trouxe a função de verdade.
  PERFORM set_config('teste.hoje_livre', '', true);
  ASSERT ml.hoje_tem_retorno() = (extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo') < 6 AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)), 'o dia de hoje';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN antes a ON a.id = r.id WHERE r.retorno_em < a.retorno_em), 'antecipou um retorno';
  ASSERT (SELECT retorno_em >= timestamptz '2027-01-05 10:00-03' FROM ml.relacoes WHERE id = (SELECT v FROM g WHERE nome = 'longe')), 'o lead que voltou sai antes de 05/01';
  ASSERT (SELECT retorno_em >= now() + interval '6 days' FROM ml.relacoes WHERE id = (SELECT v FROM g WHERE nome = 'perto')), 'o 2º saiu no dia do fim antigo';
  ASSERT (SELECT r.retorno_em = a.retorno_em FROM ml.relacoes r JOIN antes a ON a.id = r.id WHERE r.id = (SELECT v FROM g WHERE nome = 'zero')), 'o 1º mudou de dia';
  ASSERT NOT EXISTS ((SELECT id, estado, texto, sai_depois_de FROM ml.mensagens EXCEPT SELECT * FROM msgs) UNION ALL (SELECT * FROM msgs EXCEPT SELECT id, estado, texto, sai_depois_de FROM ml.mensagens)), 'mexeu na fila';
END
$t$;
ROLLBACK;
