-- 199_pendencias_do_253_e_verba_do_painel.sql — As pendências do #253 (DEC-431, trava 131): o "liberar" pelo Projeto
-- numa escalada fechada e as duas esperas curtas da vez da frente; e o gasto da IA no painel de TV.
-- Quem usa: o 73 (a ml.liberar_contato), o 17 (a ml.pedir_liberar_contato), o 22 (a ml.vez_da_frente, pela
--   ml.cota_do_horario_cheia(mensagem) e pela ml.contar_abordagem; a ml.ritmo_segura, na ml.liberar_envio) e o painel
--   de TV (a ml.painel_numeros, pela ml.painel_leitura).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: em 3 partes.
--   1. A escalada fechada pelo Projeto: o "liberar contato" do 73 numa escalada que a missão encerrada fechou (DEC-427)
--      respondia "já liberada". Agora volta com o motivo "fechada", quando, por quê e se o contato continua pausado, a
--      mesma conta do 17 (a ml.escalada_fechada, nova, usada pelas duas), e o 73 diz o mesmo texto do WhatsApp.
--   2. As duas esperas curtas (DEC-431): a mensagem da outra frente que espera o ritmo da prospecção (o intervalo, que a
--      fila não marca) e a que a fila não leu numa rodada anterior deste horário não seguram mais a vez da frente dela;
--      a que está saindo e a que parou só na cota seguram, como antes. A conta do ritmo sem a trava sai da
--      ml.ritmo_segura para a ml.ritmo_agora, que a vez pode perguntar. O limite de 5 por horário e 15 por dia continua
--      na ml.contar_abordagem, depois da trava.
--   3. O painel de TV mostrava R$ 0 de gasto: a ml.painel_numeros contava só o gasto da empresa de agentes contra a
--      verba da cerca, e com a cerca desligada e sem missão da empresa no mês os dois ficavam em zero. Agora mostra o
--      gasto da IA inteira (a ml.verba_conta, pelo diário) contra o teto da IA (a ml.verba, DEC-343). As chaves são as
--      mesmas: o marialuisa-painel não muda.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A escalada fechada pelo Projeto ----------
-- O que a escalada fechada responde, igual nos dois caminhos.
CREATE OR REPLACE FUNCTION ml.escalada_fechada(p_escalada bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('escalada_id', e.id, 'fechada_por', e.fechada_por,
                            'quando', ml.quando_foi(e.fechada_em, now()),
                            -- A escalada fechada não tira a pausa do contato (só a liberação tira, DEC-241): a resposta
                            -- não promete resposta a quem continua pausado.
                            'pausado', EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = e.contato_id AND k.pausado_em IS NOT NULL),
                            'hora', to_char(e.fechada_em AT TIME ZONE 'America/Sao_Paulo', 'HH24"h"MI'))
  FROM ml.escaladas e WHERE e.id = p_escalada;
$fn$;
COMMENT ON FUNCTION ml.escalada_fechada(bigint) IS 'O que o Jean ouve da escalada fechada (DEC-430, DEC-431), igual pelo WhatsApp (o 17) e pelo Projeto (o 73): o número, o porquê gravado, quando (o dia e a hora) e se o contato continua pausado.';
REVOKE ALL ON FUNCTION ml.escalada_fechada(bigint) FROM PUBLIC;

-- A do sql/198, com a conta da escalada fechada na ml.escalada_fechada; o resto igual.
CREATE OR REPLACE FUNCTION ml.pedir_liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; r jsonb;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  -- A fechada (DEC-430): nunca "já foi liberada"; o 17 diz quando, por quê e o que o Jean pode fazer.
  IF e.estado = 'fechada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fechada') || ml.escalada_fechada(e.id); END IF;
  IF e.estado <> 'esperando' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_liberada', 'escalada_id', e.id); END IF;
  r := ml.criar_ordem_pendente('liberar_contato', jsonb_build_object('escalada_id', e.id, 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), '')));
  RETURN r || jsonb_build_object('escalada_id', e.id, 'tipo', e.tipo, 'apelido', ml.apelido_do_contato(e.contato_id),
                                 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), ''));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_liberar_contato(bigint, text) IS 'Workflow 17: a resposta do Jean a uma escalada espera o "pode" (DEC-227, trava 29); a escalada fechada volta com o motivo "fechada", a data, a hora, o porquê gravado e se o contato continua pausado (DEC-430), nunca como liberada.';
REVOKE ALL ON FUNCTION ml.pedir_liberar_contato(bigint, text) FROM PUBLIC;

-- A do sql/195, com a escalada fechada separada da liberada (DEC-431); o resto igual.
CREATE OR REPLACE FUNCTION ml.liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; v_msg bigint; v_orient text := ml.frase_limpa(p_orientacao, 500); v_todos boolean := false;
        v_oficial text; v_motivo text; k ml.contatos; v_palavras boolean := false; v_fila bigint;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  -- A fechada (DEC-431): pelo Projeto, a mesma resposta do WhatsApp (DEC-430), nunca "já liberada".
  IF e.estado = 'fechada' THEN
    RETURN ml.recusar_comando('liberar_contato', NULL, 'fechada') || ml.escalada_fechada(e.id);
  END IF;
  IF e.estado <> 'esperando' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'ja_liberada') || jsonb_build_object('escalada_id', e.id); END IF;
  -- "pra todos" (DEC-259): a resposta vale também para as próximas pessoas, depois do PR no arquivo do negócio. O
  -- começo sai da orientação; a Maria recebe só a resposta.
  -- Só com a vírgula (ou dois-pontos, ponto e vírgula, traço) depois: "para todos os planos tem lembrete" é a resposta.
  IF e.tipo IN ('pergunta', 'retida') AND v_orient ~* '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]' THEN
    v_todos := true;
    v_orient := ml.frase_limpa(regexp_replace(v_orient, '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]+\s*', '', 'i'), 500);
  END IF;
  -- A resposta do Jean sai com as palavras dele (DEC-421): na pergunta e na resposta retida, fora das missões da empresa
  -- e fora do chat do suporte (DEC-400, em que ela responde como quem sabe), com a resposta escrita.
  v_palavras := v_orient IS NOT NULL AND ml.resposta_do_jean_literal(e.id);
  -- Liberada mesmo sem orientação: a próxima resposta da Maria a este contato não volta à Supervisora (senão a mesma
  -- mensagem escalaria de novo); a orientação, quando há, vai junto, uma vez.
  UPDATE ml.escaladas SET estado = 'liberada', orientacao = v_orient, liberada_em = now() WHERE id = e.id;
  -- Outras pausas do mesmo contato que ainda esperavam saem junto: o contato é um só.
  UPDATE ml.escaladas SET estado = 'usada', liberada_em = now(), usada_em = now() WHERE contato_id = e.contato_id AND estado = 'esperando';
  UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL WHERE id = e.contato_id;
  -- Na pergunta e na resposta retida (DEC-259), a resposta do Jean tira da fila a dela que ainda não saiu (trava 77): a
  -- espera curta ou a que ela escreveu sem saber.
  IF e.tipo IN ('pergunta', 'retida') THEN PERFORM ml.tirar_respostas_na_fila(e.contato_id); END IF;
  IF v_palavras THEN
    -- Na fila como o Jean escreveu, sem a IA (DEC-421, trava 127): o gatilho ml.usar_orientacao gasta a escalada, e o 73
    -- não chama o 21 (nada de mensagem da pessoa para responder).
    v_fila := ml.enfileirar_resposta(e.contato_id, v_orient, 'texto');
    UPDATE ml.mensagens SET palavras_do_jean = true WHERE id = v_fila OR parte_de = v_fila;
    UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e.id AND estado = 'liberada';
  ELSE
    SELECT m.id INTO v_msg FROM ml.mensagens m
    WHERE m.contato_id = e.contato_id AND m.direcao = 'entrada' AND m.id >= COALESCE(e.mensagem_id, 0)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id AND s.estado IN ('na_fila', 'enviada'))
    ORDER BY m.id DESC LIMIT 1;
    -- Na pergunta e na resposta retida, a conversa não parou: ela já respondeu depois, e a resposta do Jean vai à última
    -- mensagem da pessoa (a da escalada já tem uma mais nova, e o 21 não responderia a ela).
    IF v_msg IS NULL AND e.tipo IN ('pergunta', 'retida') AND v_orient IS NOT NULL THEN
      SELECT max(m.id) INTO v_msg FROM ml.mensagens m WHERE m.contato_id = e.contato_id AND m.direcao = 'entrada';
    END IF;
  END IF;
  -- O "precisa do Jean" sai com a resposta dele: a próxima pergunta que ela não sabe avisa de novo.
  IF e.tipo = 'pergunta' THEN
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = e.contato_id AND estado = 'precisa_do_jean';
  END IF;
  -- A resposta "pra todos": preço, desconto e exceção nunca viram resposta oficial (trava 74); o resto espera o PR.
  IF v_todos AND v_orient IS NOT NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = e.contato_id;
    -- Qualquer número, por algarismo ou por extenso, conta como preço: a resposta oficial com número vem do arquivo.
    v_motivo := CASE WHEN lower(v_orient) ~ '([0-9]|r\$|\mreais\M|\mreal\M|\mpre[cç]o|\mvalor|\mcust|\mpor m[eê]s|\mmensal|\manual\M|\mmil\M|\mcem\M|\mcento\M|\m(duzent|trezent|quatrocent|quinhent|seiscent|setecent|oitocent|novecent)|\m(vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa)\M|%|\mpor cento)' THEN 'preco'
                     WHEN lower(v_orient) ~ '(\mdesconto|\mabatimento|\mbrinde|\mgratis\M|\mgrátis\M)' THEN 'desconto'
                     WHEN lower(v_orient) ~ '(\mexce[cç][aã]o|\mexcepcional|\msó (pra|para) (você|voce|ele|ela)|\mdessa vez)' THEN 'excecao' END;
    v_oficial := CASE WHEN v_motivo IS NULL THEN 'esperando_pr' ELSE 'recusada' END;
    IF k.marca IN (SELECT marca FROM ml.marcas) THEN
      INSERT INTO ml.respostas_oficiais (marca, escalada_id, pergunta, texto, estado, motivo)
      VALUES (k.marca, e.id, e.frase_pessoa, v_orient, v_oficial, v_motivo);
    END IF;
  END IF;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  SELECT 'n8n', 'receber', 'jean', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'liberado', e.tipo FROM ml.contatos c WHERE c.id = e.contato_id;
  PERFORM ml.anotar_comando('liberar_contato', (SELECT missao_id FROM ml.contatos WHERE id = e.contato_id), true, NULL);
  RETURN jsonb_build_object('ok', true, 'escalada_id', e.id, 'contato_id', e.contato_id, 'mensagem_id', v_msg,
                            'com_orientacao', v_orient IS NOT NULL, 'apelido', ml.apelido_do_contato(e.contato_id),
                            'pra_todos', v_oficial, 'motivo_recusa', v_motivo, 'palavras_do_jean', v_palavras,
                            'na_fila', v_fila);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_contato(bigint, text) IS 'O 13º comando, "liberar contato" (o 73; DEC-227, DEC-241): tira da pausa só aquele contato e guarda a orientação do Jean para a Maria, uma vez; na pergunta e na resposta retida, tira da fila a resposta dela que não saiu e guarda o "pra todos" para o PR (DEC-259, travas 74 e 77); fora da empresa e do suporte, a resposta do Jean vai à fila como ele escreveu, sem a IA (DEC-421, trava 127); a escalada fechada volta com o motivo "fechada", como no WhatsApp (DEC-431).';
REVOKE ALL ON FUNCTION ml.liberar_contato(bigint, text) FROM PUBLIC;

-- ---------- 2. As duas esperas curtas ----------
-- A conta do ritmo do sql/145, sem a trava, para a vez da frente perguntar sem pegar a trava da rodada.
CREATE OR REPLACE FUNCTION ml.ritmo_agora(p_missao bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi     ml.missoes;
  rt     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_int  integer;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  rt := mi.ritmo_prospeccao;
  IF rt IS NULL OR jsonb_typeof(rt) <> 'object' THEN RETURN NULL; END IF;
  IF rt ? 'parar_em' AND (rt->>'parar_em')::date < v_hoje THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'parar_com_leads' AND (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = p_missao AND k.estado = 'lead')
       >= (rt->>'parar_com_leads')::int THEN RETURN 'ritmo_parou'; END IF;
  -- A mensagem que está saindo conta por 5 minutos (DEC-355; eram 2).
  IF rt ? 'por_dia' AND (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                         WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
                           AND ((m.estado = 'enviada' AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)
                                OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '5 minutes')))
       >= (rt->>'por_dia')::int THEN RETURN 'limite_do_dia'; END IF;
  -- No mínimo 1 minuto entre duas a frio, também na missão sem o intervalo ou com o 0 (DEC-355).
  v_int := GREATEST(COALESCE((rt->>'intervalo_min')::int, 1), 1);
  IF EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
             WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
               AND ((m.estado = 'enviada' AND m.enviada_em > now() - make_interval(mins => v_int))
                    OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '5 minutes'))) THEN
    RETURN 'intervalo';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_agora(bigint) IS 'A conta do ritmo da prospecção, só de leitura e sem a trava (DEC-431): o que o ritmo segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL; a ml.ritmo_segura é esta conta depois da trava, e a ml.vez_da_frente pergunta aqui sem pegar a trava.';
REVOKE ALL ON FUNCTION ml.ritmo_agora(bigint) FROM PUBLIC;

-- A do sql/145: a trava e a mesma conta.
CREATE OR REPLACE FUNCTION ml.ritmo_segura(p_missao bigint)
RETURNS text
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Duas rodadas do 22 ao mesmo tempo não furam o ritmo: a segunda não pega a vez da missão que a primeira está olhando.
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.ritmo'), hashtext(p_missao::text)) THEN RETURN 'intervalo'; END IF;
  RETURN ml.ritmo_agora(p_missao);
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_segura(bigint) IS 'Workflow 22: o que o ritmo da prospecção segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL; a parte 2 de uma mensagem não conta; no mínimo 1 minuto entre duas a frio, e a que está saindo conta por 5 minutos (trava 30, DEC-101, DEC-195, DEC-355).';
REVOKE ALL ON FUNCTION ml.ritmo_segura(bigint) FROM PUBLIC;

-- A do sql/198, com as duas esperas curtas fora da vez (DEC-431); o resto igual.
CREATE OR REPLACE FUNCTION ml.vez_da_frente(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH agora AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia, ml.horario_de_abordagem(now()) AS hor),
  usadas AS (SELECT mi.frente_id, count(*) AS n
             FROM ml.abordagens a JOIN agora ON a.dia = agora.dia AND a.horario = agora.hor
             JOIN ml.mensagens m ON m.id = a.mensagem_id JOIN ml.lotes l ON l.id = m.lote_id
             JOIN ml.missoes mi ON mi.id = l.missao_id
             WHERE mi.frente_id IS NOT NULL GROUP BY mi.frente_id),
  minha AS (SELECT ml.frente_da_mensagem(p_mensagem) AS f)
  SELECT minha.f IS NULL OR NOT EXISTS (
    SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id AND l.tipo = 'primeiro' AND l.liberado
    JOIN ml.missoes mi ON mi.id = l.missao_id AND mi.da_empresa AND mi.estado = 'em_andamento'
    CROSS JOIN agora
    WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.parte_de IS NULL
      AND mi.frente_id IS NOT NULL AND mi.frente_id <> minha.f AND ml.frente_trabalha(mi.frente_id)
      AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id)
      -- Presa por outro motivo neste horário (DEC-429): tentada neste horário de hoje e parada fora da cota.
      AND NOT (m.tentou_em IS NOT NULL
               AND (m.tentou_em AT TIME ZONE 'America/Sao_Paulo')::date = agora.dia
               AND ml.horario_de_abordagem(m.tentou_em) IS NOT DISTINCT FROM agora.hor
               AND (m.cota_esperou_em IS NULL OR m.cota_esperou_em < m.tentou_em)
               -- A que a fila já mandou sair (o enviando_em gravado com a tentou_em) não está presa: está saindo.
               AND m.enviando_em IS DISTINCT FROM m.tentou_em)
      -- As duas esperas curtas (DEC-431), só para a mensagem que não está saindo (a que a fila escolheu grava o
      -- enviando_em, e o ritmo conta a missão dela como no intervalo por 5 minutos):
      AND (m.enviando_em > now() - interval '5 minutes'
           OR (-- a que espera o ritmo da prospecção (o intervalo, que a fila não marca, ou o limite do dia) não segura a
               -- vez, como a presa;
               (mi.papel IS DISTINCT FROM 'prospeccao' OR ml.ritmo_agora(mi.id) IS NULL)
               -- e a que a fila ainda não tentou neste horário também não, se uma rodada anterior deste horário já
               -- marcou a espera da cota de outra mensagem depois de esta entrar na fila (a rodada acabou antes dela).
               -- Na mesma rodada (o mesmo instante), a que ainda não foi lida segura a vez, como antes; a tentada neste
               -- horário segue a regra da DEC-429, acima.
               AND NOT ((m.tentou_em IS NULL
                         OR (m.tentou_em AT TIME ZONE 'America/Sao_Paulo')::date <> agora.dia
                         OR ml.horario_de_abordagem(m.tentou_em) IS DISTINCT FROM agora.hor)
                        AND EXISTS (SELECT 1 FROM ml.mensagens r
                                    WHERE r.id <> m.id AND r.cota_esperou_em < now() AND r.cota_esperou_em > m.criada_em
                                      AND (r.cota_esperou_em AT TIME ZONE 'America/Sao_Paulo')::date = agora.dia
                                      AND ml.horario_de_abordagem(r.cota_esperou_em) IS NOT DISTINCT FROM agora.hor))))
      AND COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = mi.frente_id), 0)
          < COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = minha.f), 0))
  FROM minha;
$fn$;
COMMENT ON FUNCTION ml.vez_da_frente(bigint) IS 'A cota repartida (DEC-423, DEC-429, DEC-431, travas 126 e 131): a frente da mensagem pega mais uma abordagem no horário só quando nenhuma outra frente que trabalha e espera tem menos do que ela; não esperam a frente presa por outro motivo neste horário (tentada e parada fora da cota), a que espera o ritmo da prospecção e a que a fila não leu numa rodada anterior deste horário; sem frente, sempre.';
REVOKE ALL ON FUNCTION ml.vez_da_frente(bigint) FROM PUBLIC;

-- ---------- 3. O gasto da IA no painel de TV ----------
-- A do sql/097, com a verba da IA inteira (DEC-431); o resto igual.
CREATE OR REPLACE FUNCTION ml.painel_numeros()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ml.totais_do_painel() AS j),
  hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia),
  -- Os passos da última hora (sem as passagens, a busca uma vez), por papel e em 12 pedaços de 5 minutos.
  ultima AS (SELECT g.papel, least(11, floor(extract(epoch FROM g.em - (now() - interval '1 hour')) / 300))::int AS k
             FROM ml.diario g
             WHERE g.em > now() - interval '1 hour' AND g.em <= now() AND ml.painel_conta_passo(g.operacao, g.de_quem)),
  papeis AS (SELECT unnest(ARRAY['diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista']) AS papel),
  -- O teto cortado (a ml.verba): todos parados até voltar. Só enquanto a conta ainda corta: depois da meia-noite ou do
  -- teto mudado, o 06 já deixa chamar, e a TV não espera a volta de hora em hora do 05 (DEC-289).
  teto AS (SELECT v.cortada IS NOT NULL AND (ml.verba_conta()->>'corta') IS NOT NULL AS cortado FROM ml.verba v WHERE v.id),
  -- O tipo de agora: o último passo de cada papel, nos últimos 2 minutos, que está na lista fixa.
  agora AS (SELECT p.papel, (SELECT x.tipo FROM (
              SELECT g.id, ml.painel_tipo(g.papel, g.operacao) AS tipo
              FROM ml.diario g
              WHERE g.em >= now() - interval '2 minutes' AND g.papel = p.papel AND g.operacao <> 'teto') x
              WHERE x.tipo IS NOT NULL ORDER BY x.id DESC LIMIT 1) AS tipo
            FROM papeis p),
  -- Os passos de cada papel em cada hora de hoje (horário de Brasília).
  porhora AS (SELECT g.papel, extract(hour FROM g.em AT TIME ZONE 'America/Sao_Paulo')::int AS h, count(*) AS n
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND ml.painel_conta_passo(g.operacao, g.de_quem)
              GROUP BY 1, 2),
  -- As passagens de hoje entre os nós da cena (a chamada à IA não é passagem).
  ligadas AS (SELECT g.id, g.em, ml.painel_no(g.de_quem) AS de, ml.painel_no(g.para_quem) AS para, g.operacao
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND g.em <= now()
                AND ml.painel_no(g.de_quem) IS NOT NULL AND ml.painel_no(g.para_quem) IS NOT NULL),
  -- As dos últimos 15 segundos: de quem, para quem, o tipo e há quantos segundos; as iguais no mesmo segundo viram uma,
  -- com a conta (os contatos todos juntos).
  pass AS (SELECT l.de, l.para, l.operacao, floor(extract(epoch FROM now() - l.em))::int AS segundos, min(l.id) AS primeiro,
                  count(*) AS quantas
           FROM ligadas l WHERE l.em >= now() - interval '15 seconds'
           GROUP BY 1, 2, 3, 4),
  -- O gasto da IA de cada dia do mês, como a ml.verba_conta() conta (DEC-431): todas as chamadas à IA, da Maria e da
  -- empresa, que é o que o teto da IA corta.
  dias AS (SELECT (x.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, sum(x.custo_reais) AS reais FROM ml.diario x
           WHERE x.em >= date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo'
           GROUP BY 1),
  -- Os abordados de cada um dos 30 dias, como o resumo do dia conta: a primeira mensagem ao contato saiu naquele dia, e
  -- uma do lote saiu no mesmo dia.
  desde AS (SELECT ((SELECT dia FROM hoje) - 29)::timestamp AT TIME ZONE 'America/Sao_Paulo' AS em),
  primeira AS (SELECT m.contato_id, min(m.enviada_em) AS em FROM ml.mensagens m
               WHERE m.direcao = 'saida' AND m.estado = 'enviada'
                 AND m.contato_id IN (SELECT x.contato_id FROM ml.mensagens x, desde
                                      WHERE x.direcao = 'saida' AND x.estado = 'enviada' AND x.enviada_em >= desde.em)
               GROUP BY 1),
  abord AS (SELECT ml.marca_do_contato(p.contato_id) AS marca, p.contato_id, p.em, (p.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia
            FROM primeira p, desde
            WHERE p.em >= desde.em
              AND EXISTS (SELECT 1 FROM ml.mensagens l WHERE l.contato_id = p.contato_id AND l.direcao = 'saida'
                            AND l.estado = 'enviada' AND l.lote_id IS NOT NULL
                            AND (l.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = (p.em AT TIME ZONE 'America/Sao_Paulo')::date)),
  -- Os leads dos 30 dias anteriores aos últimos 30, contados como os dos últimos (cada entrada, cada pessoa uma vez).
  anteriores AS (SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
                 WHERE o.em >= now() - interval '60 days' AND o.em < now() - interval '30 days' GROUP BY 1, 2)
  SELECT jsonb_build_object(
    'em', (SELECT j->>'em' FROM t),
    -- O que espera o Jean (seção 3 do fluxo): as conversas escaladas, os lotes a aprovar, o plano da Diretora a decidir
    -- e as frentes freadas, que só ele retoma. As propostas da Analista viram PR e não entram.
    'esperam', jsonb_build_object(
      'conversas', COALESCE((SELECT sum((m->>'esperam_o_jean')::int) FROM t, jsonb_array_elements(t.j->'marcas') m), 0),
      'lotes', (SELECT count(*) FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
                WHERE NOT l.liberado AND NOT l.recusado AND l.decidido_em IS NULL AND mi.estado <> 'encerrada'),
      'plano', (SELECT count(*) FROM ml.planos p WHERE p.estado = 'proposta' AND p.decidido_em IS NULL),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    'empresa', jsonb_build_object(
      'cerca', (SELECT c.estado FROM ml.cerca c WHERE c.id),
      'frentes_ativas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'ativa'),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada'),
      'passos_ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis)),
      'passos_5_minutos', (SELECT jsonb_agg((SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis) AND u.k = kk) ORDER BY kk)
                           FROM generate_series(0, 11) kk),
      'papeis', (SELECT jsonb_object_agg(p.papel, jsonb_build_object(
          'passos', COALESCE((SELECT (j->'funcoes'->p.papel->>'passos')::int FROM t), 0),
          'contatos', COALESCE((SELECT (j->'funcoes'->p.papel->>'contatos')::int FROM t), 0),
          'ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel = p.papel),
          'agora', CASE WHEN COALESCE((SELECT cortado FROM teto), false) THEN 'parado_no_teto'
                        ELSE COALESCE((SELECT a.tipo FROM agora a WHERE a.papel = p.papel), 'esperando') END,
          'por_hora', (SELECT jsonb_agg(COALESCE((SELECT ph.n FROM porhora ph WHERE ph.papel = p.papel AND ph.h = hh), 0) ORDER BY hh)
                       FROM generate_series(0, 23) hh)))
        FROM papeis p),
      'passagens', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', x.de, 'para', x.para, 'operacao', x.operacao,
                                'segundos', x.segundos, 'quantas', x.quantas) ORDER BY x.primeiro)
                              FROM pass x), '[]'::jsonb),
      -- O total de hoje de cada ligação (de quem, para quem).
      'ligacoes_hoje', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', l.de, 'para', l.para, 'quantas', l.n) ORDER BY l.de, l.para)
                                 FROM (SELECT de, para, count(*) AS n FROM ligadas GROUP BY 1, 2) l), '[]'::jsonb)),
    -- Cada negócio: os abordados hoje e ontem, os leads dos 30 dias e dos 30 anteriores, as reuniões dos próximos 7 dias
    -- e, na RXSync, as clínicas em acompanhamento (na AVX, os pedidos de orçamento dos 30 dias); os abordados de cada um
    -- dos 30 dias e o funil dos 30 dias (abordados, os que responderam, os leads e os resultados do negócio, DEC-207).
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', m->>'marca',
        'abordados_hoje', COALESCE((m->'hoje'->>'abordados')::int, 0),
        'abordados_ontem', (SELECT count(*) FROM abord b, hoje WHERE b.marca = m->>'marca' AND b.dia = hoje.dia - 1),
        'leads_30_dias', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
        'leads_30_anteriores', COALESCE((SELECT sum(a.n) FROM anteriores a WHERE a.marca = m->>'marca'), 0),
        'reunioes_proximos_7_dias', COALESCE((m->>'reunioes_proximos_7_dias')::int, 0),
        'quarto', CASE m->>'marca'
          WHEN 'rxsync' THEN COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'clinicas') AS e(k, v)), 0)
          ELSE COALESCE((m->>'pedidos_de_orcamento_30_dias')::int, 0) END,
        'abordados_30_dias', (SELECT jsonb_agg((SELECT count(*) FROM abord b WHERE b.marca = m->>'marca' AND b.dia = d) ORDER BY d)
                              FROM hoje, generate_series(hoje.dia - 29, hoje.dia, interval '1 day') g(x), LATERAL (SELECT g.x::date AS d) dd),
        'funil_30_dias', jsonb_build_object(
          'abordados', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'),
          'responderam', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'
                            AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = b.contato_id AND e.direcao = 'entrada' AND e.criada_em >= b.em)),
          'leads', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
          'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                         WHERE ml.ordem_da_etapa(r.etapa) >= 3
                           AND r.contato_id IN (SELECT b.contato_id FROM abord b WHERE b.marca = m->>'marca')))) ORDER BY o)
      FROM t, jsonb_array_elements(t.j->'marcas') WITH ORDINALITY AS a(m, o)), '[]'::jsonb),
    -- As frentes (DEC-288): o número, o negócio, o estado, a meta, quem pôs e quando, os contatos medidos desde a meta e
    -- os resultados do negócio desses contatos (DEC-207). Sem o nicho e sem a cidade.
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'frente', f.id, 'negocio', f.negocio, 'estado', f.estado,
        'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
        'meta_por', COALESCE(f.meta_por, 'partida'),
        'meta_em', to_char(f.meta_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'),
        'contatos', (SELECT count(*) FROM ml.contatos_medidos(f.id, f.meta_em)),
        'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                       WHERE ml.ordem_da_etapa(r.etapa) >= 3
                         AND r.contato_id IN (SELECT cm.contato_id FROM ml.contatos_medidos(f.id, f.meta_em) cm))) ORDER BY f.id)
      FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'::jsonb),
    -- A verba é a da IA inteira (DEC-431): o gasto de hoje e do mês da ml.verba_conta() contra o teto da ml.verba (o
    -- do mês e o do dia, DEC-343). A da empresa sozinha (a ml.gasto_da_empresa() contra a verba da cerca) ficava em zero
    -- com a cerca desligada, mesmo com a Maria gastando.
    'verba', jsonb_build_object(
      'gasto_hoje', floor(COALESCE((ml.verba_conta()->>'gasto_dia')::numeric, 0))::int,
      'gasto_mes', floor(COALESCE((ml.verba_conta()->>'gasto_mes')::numeric, 0))::int,
      'verba_mes', floor(COALESCE((SELECT v.teto_mes_reais FROM ml.verba v WHERE v.id), 0))::int,
      'teto_dia', floor(COALESCE((SELECT v.teto_dia_reais FROM ml.verba v WHERE v.id), 0))::int,
      'por_dia', (SELECT jsonb_agg(floor(COALESCE((SELECT d.reais FROM dias d WHERE extract(day FROM d.dia) = dd), 0))::int ORDER BY dd)
                  FROM hoje, generate_series(1, extract(day FROM hoje.dia)::int) dd)));
$fn$;
COMMENT ON FUNCTION ml.painel_numeros() IS 'Os números da TV (DEC-282, DEC-288, DEC-289, trava 70): o que espera o Jean; a empresa (os passos da última hora e de cada 5 minutos, o que cada papel faz agora pela lista fixa, os passos de cada hora, as passagens dos últimos 15 segundos e o total de hoje de cada ligação); cada negócio (hoje e ontem, os leads dos 30 dias e dos 30 anteriores, os abordados de cada dia e o funil dos 30 dias); as frentes com a meta; e o gasto da IA de cada dia contra o teto da IA (DEC-431), em reais inteiros. Nunca texto, nome, apelido, nicho, cidade nem número de telefone.';
REVOKE ALL ON FUNCTION ml.painel_numeros() FROM PUBLIC;
