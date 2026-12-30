-- 345_numero_fora.sql — O número da Maria fora do ar: o lembrete por dia, o lead que não vence calado, a mensagem que chega atrasada e o "não precisa
-- apagar meu número" (DEC-606, travas 1, 12, 52, 91, 104, 150 e 167).
-- Quem usa: o 04 (ml.conferir_numero), o 31 (ml.resumos_a_mandar), o 61, o 93 e o 22 (o prazo da abertura), o 20 (ml.receber_com_hora) e o 01 (a fila).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: anota as quedas que os alarmes já guardam e avisa o Jean, uma vez, do lead que venceu na última.
-- O que é:
--   1. ml.numero_fora: cada queda, com a hora. Um lembrete por dia, às 7h, por e-mail, todo dia da semana, e a primeira linha do resumo do dia.
--   2. O tempo fora não conta no prazo da abertura do lead do site, e o lead que vence sem ela ter escrito vira aviso ao Jean.
--   3. A mensagem que chega com 1 hora ou mais entra com a hora verdadeira; a de mais de 24 vai ao Jean, no aviso da DEC-557, e a IA não responde.
--      O "não" atrasado vale na hora, e nenhum retorno sai enquanto a mensagem antiga espera o Jean.
--   4. A negação clara ("não precisa apagar meu número") não é pedido de saída; na dúvida, continua sendo.
-- Nada aqui toca a cerca, as frentes, os lotes nem a prospecção.
-- Funções recriadas a partir da última versão (scripts/versoes_das_funcoes.mjs).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As quedas do número ----------
CREATE TABLE IF NOT EXISTS ml.numero_fora (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  caiu_em timestamptz NOT NULL DEFAULT now(),
  voltou_em timestamptz CHECK (voltou_em >= caiu_em),
  lembrado_em date
);
COMMENT ON TABLE ml.numero_fora IS 'Cada queda do número dela, para o lembrete do dia e para o prazo dos leads (DEC-606). Sem dado de ninguém.';
COMMENT ON COLUMN ml.numero_fora.caiu_em IS 'Quando o 04 viu o número fora.';
COMMENT ON COLUMN ml.numero_fora.voltou_em IS 'Quando ele voltou; vazio, ainda está fora.';
COMMENT ON COLUMN ml.numero_fora.lembrado_em IS 'O dia do último lembrete ao Jean: um por dia, no máximo.';
CREATE UNIQUE INDEX IF NOT EXISTS numero_fora_uma_aberta ON ml.numero_fora ((true)) WHERE voltou_em IS NULL;

-- As quedas que os alarmes já guardam (a de agora, com a hora certa), só na primeira vez.
INSERT INTO ml.numero_fora (caiu_em, voltou_em)
SELECT a.aberto_em, CASE WHEN a.voltou_em IS NULL AND g.numero_no_ar THEN GREATEST(a.aberto_em, COALESCE(g.numero_no_ar_desde, now())) ELSE a.voltou_em END
FROM ml.alarmes a CROSS JOIN ml.estado_geral g WHERE g.id AND a.chave = 'numero' AND NOT EXISTS (SELECT 1 FROM ml.numero_fora) ORDER BY a.aberto_em;
INSERT INTO ml.numero_fora (caiu_em) SELECT now() FROM ml.estado_geral g
WHERE g.id AND NOT g.numero_no_ar AND g.numero_conferido_em IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.numero_fora n WHERE n.voltou_em IS NULL);

CREATE OR REPLACE FUNCTION ml.anotar_numero_fora()
RETURNS trigger LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.numero_no_ar THEN
    UPDATE ml.numero_fora SET voltou_em = GREATEST(now(), caiu_em) WHERE voltou_em IS NULL;
  ELSE
    INSERT INTO ml.numero_fora (caiu_em) SELECT now() WHERE NOT EXISTS (SELECT 1 FROM ml.numero_fora WHERE voltou_em IS NULL);
  END IF;
  RETURN NULL;
END
$fn$;
DROP TRIGGER IF EXISTS anotar_numero_fora ON ml.estado_geral;
CREATE TRIGGER anotar_numero_fora AFTER UPDATE OF numero_no_ar ON ml.estado_geral
  FOR EACH ROW WHEN (OLD.numero_no_ar IS DISTINCT FROM NEW.numero_no_ar) EXECUTE FUNCTION ml.anotar_numero_fora();

-- Desde quando o número está fora, para os textos ("em 24/12 às 14h45"); no ar, nada.
CREATE OR REPLACE FUNCTION ml.fora_desde(p_agora timestamptz DEFAULT now())
RETURNS text LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.quando_foi(n.caiu_em, p_agora) || ' às ' || to_char(n.caiu_em AT TIME ZONE 'America/Sao_Paulo', 'HH24"h"MI')
  FROM ml.numero_fora n WHERE n.voltou_em IS NULL;
$fn$;

-- O lembrete: um por dia, das 7h em diante, a partir do dia seguinte ao da queda (no dia dela, o aviso já saiu). Entra na fila com o envio
-- confirmado (DEC-559), na mesma chave do alarme: a volta do número o encerra se ele ainda não saiu.
CREATE OR REPLACE FUNCTION ml.lembrar_numero_fora(p_agora timestamptz DEFAULT now())
RETURNS boolean LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_hoje date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF (p_agora AT TIME ZONE 'America/Sao_Paulo')::time < time '07:00' OR (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN false; END IF;
  UPDATE ml.numero_fora SET lembrado_em = v_hoje
  WHERE voltou_em IS NULL AND (caiu_em AT TIME ZONE 'America/Sao_Paulo')::date < v_hoje AND lembrado_em IS DISTINCT FROM v_hoje;
  IF NOT FOUND THEN RETURN false; END IF;
  PERFORM ml.rota_com_fila('numero_fora', ml.fora_desde(p_agora));
  RETURN true;
END
$fn$;


CREATE OR REPLACE FUNCTION ml.conferir_numero(p_resultado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_faltas int; v_mudou boolean := false; v_no_ar boolean;
BEGIN
  IF p_resultado NOT IN ('open', 'fechado', 'sem_resposta') THEN RAISE EXCEPTION 'resultado inválido'; END IF;
  IF p_resultado = 'sem_resposta' THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (4, 'faltas_seguidas', '1')
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = (COALESCE(ml.estado_workflows.valor, '0')::int + 1)::text, atualizado_em = now()
    RETURNING valor::int INTO v_faltas;
    IF v_faltas >= 2 THEN v_mudou := ml.marcar_numero(false); END IF;
  ELSE
    INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (4, 'faltas_seguidas', '0')
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = '0', atualizado_em = now();
    v_mudou := ml.marcar_numero(p_resultado = 'open');
  END IF;
  PERFORM ml.marcar_rodada(4::smallint);
  SELECT numero_no_ar INTO v_no_ar FROM ml.estado_geral WHERE id;
  -- Ainda fora: o lembrete do dia (DEC-606).
  IF NOT v_no_ar THEN PERFORM ml.lembrar_numero_fora(); END IF;
  RETURN jsonb_build_object('mudou', v_mudou, 'no_ar', v_no_ar);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.alarme_do_aviso(p_evento text, p_detalhe text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento = 'numero_caiu'   THEN '{"chave": "numero", "fase": "abre"}'::jsonb
    WHEN p_evento = 'numero_voltou' THEN '{"chave": "numero", "fase": "fecha"}'
    -- O lembrete de cada dia com o número fora (DEC-606): a chave é a do número, e a volta encerra o que não saiu.
    WHEN p_evento = 'numero_fora'   THEN '{"chave": "numero", "fase": "uma_vez"}'
    WHEN p_evento = 'ia_parada'     THEN '{"chave": "ia_parada", "fase": "abre"}'
    WHEN p_evento = 'ia_destravou'  THEN '{"chave": "ia_parada", "fase": "fecha"}'
    WHEN p_evento = 'ia_reserva'    THEN '{"chave": "ia_reserva", "fase": "abre"}'
    WHEN p_evento = 'ia_voltou'     THEN '{"chave": "ia_reserva", "fase": "fecha"}'
    WHEN p_evento IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_evento, 'fase', 'abre')
    WHEN p_evento = 'teto_voltou' AND p_detalhe IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_detalhe, 'fase', 'fecha')
    WHEN p_evento = 'agenda_sem_ler' THEN '{"chave": "agenda", "fase": "abre"}'
    WHEN p_evento = 'agenda_voltou'  THEN '{"chave": "agenda", "fase": "fecha"}'
    WHEN p_evento = 'textos_faltando' THEN '{"chave": "textos", "fase": "abre"}'
    WHEN p_evento = 'textos_voltaram' THEN '{"chave": "textos", "fase": "fecha"}'
    WHEN p_evento IN ('acao_falhou', 'acao_voltou') AND split_part(COALESCE(p_detalhe, ''), ' ', 1) IN ('backup', 'publicar', 'vigiar', 'no-ar')
      THEN jsonb_build_object('chave', 'acao:' || split_part(p_detalhe, ' ', 1), 'fase', CASE p_evento WHEN 'acao_falhou' THEN 'abre' ELSE 'fecha' END)
    -- A falha que pode ter deixado alguém para trás (a ml.aviso_nos_dois diz qual), e a técnica que não se resolveu sozinha:
    -- a que continua, 6 horas ou mais depois.
    WHEN (p_evento = 'falha' AND ml.aviso_nos_dois(p_evento, p_detalhe)) OR p_evento = 'falha_continua'
      THEN jsonb_build_object('chave', left(ml.chave_da_falha(p_detalhe), 160), 'fase', 'abre')
    WHEN p_evento = 'falha_voltou' THEN jsonb_build_object('chave', left(ml.chave_da_falha(p_detalhe), 160), 'fase', 'fecha')
    -- Os de uma vez só: não têm volta para avisar, ou já são o aviso da volta (o fora_do_ar e o banco_voltou).
    WHEN p_evento IN ('fora_do_ar', 'banco_voltou', 'numero_trocado', 'troca_falhou', 'chat_site_teto', 'audio_sem_arquivo', 'mensagem_sem_numero',
                      'envio_incerto', 'falha_no_envio', 'parecer_nao_saiu', 'comandos_demais', 'protecao_sem_aviso')
      OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$')
      THEN '{"fase": "uma_vez"}' END;
$fn$;

-- O lembrete não entra na lista do que tocou enquanto o número estava fora: o "voltou" já diz quando ele caiu.
CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  v_lote uuid; v_so_email boolean; v_guardada boolean; v_dois boolean := true; v_simples boolean; v_volta jsonb;
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.avisos_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  -- Desde a DEC-559, também o de qualquer evento que já veio da fila, com o lote.
  IF ml.lote_do_aviso(p_detalhe) IS NOT NULL OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email), bool_or(x.guardada) INTO v_so_email, v_guardada FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- A notícia seguinte do mesmo problema já a encerrou: não sai (DEC-559).
    -- O que junta várias falhas só deixa de sair se todas foram encerradas (DEC-564).
    IF EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote HAVING bool_and(x.substituida_em IS NOT NULL)) THEN
      UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote;
      RETURN c_registro;
    END IF;
    -- O WhatsApp de uma tentativa anterior pode ter saído: agora, só o e-mail, que não repete (DEC-550).
    IF v_so_email THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
    -- As perguntas antigas não são alarme: vão pelo WhatsApp, com o e-mail só de reserva, como sempre.
    -- E os avisos com confirmação que não são alarme (o lembrete, o freio pelos pedidos para sair, a pergunta do CRM...), também (DEC-582).
    v_simples := p_evento = 'conferir_resposta' OR EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote
                   AND ml.aviso_com_confirmacao(x.evento) AND ml.alarme_do_aviso(x.evento, x.detalhe) IS NULL);
    IF v_simples THEN v_canal := ml.canal_do_aviso(p_evento, p_detalhe); v_dois := ml.aviso_nos_dois(p_evento, p_detalhe); END IF;
    IF v_canal = 'whatsapp' THEN
      -- A partir daqui o WhatsApp pode sair: se nada mais for dito, vale como envio incerto.
      UPDATE ml.falhas_a_avisar SET mandando_em = now() WHERE lote = v_lote;
    ELSIF v_guardada IS NOT TRUE AND p_evento <> 'numero_caiu' AND NOT v_simples THEN
      INSERT INTO ml.alarmes_guardados (evento) VALUES (p_evento);
      UPDATE ml.falhas_a_avisar SET guardada = true WHERE lote = v_lote;
    END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', v_dois, 'so_registro', false);
  END IF;
  IF a IS NULL THEN
    -- A coisa técnica que não é alarme: só o registro técnico; com ele desligado, o e-mail, como antes, para nada se perder.
    IF p_evento <> 'troca_modelo' AND (ml.aviso_e_tecnico(p_evento) OR ml.aviso_do_sistema(p_evento, p_detalhe)) THEN
      IF NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
      -- As da lista técnica a ml.desviar_tecnico já grava; as outras (o plano e a análise que falharam) entram aqui.
      IF NOT ml.aviso_e_tecnico(p_evento) THEN
        v_det := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300);
        INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (left(p_evento || ':' || v_det, 160), p_evento, v_det)
        ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
      END IF;
      RETURN c_registro;
    END IF;
    RETURN jsonb_build_object('canal', ml.canal_do_aviso(p_evento, p_detalhe), 'nos_dois', ml.aviso_nos_dois(p_evento, p_detalhe), 'so_registro', false);
  END IF;
  -- As mensagens que não saíram, ou podem não ter saído, em sequência: esperam 2 minutos sem outra (no máximo 10) e viram um
  -- aviso só, com a quantidade (ml.envios_para_avisar, pelo 22).
  IF p_evento IN ('envio_incerto', 'falha_no_envio') THEN
    IF COALESCE(p_detalhe, '') !~ '^juntos [0-9]{1,6} [0-9]{1,6}$' THEN
      INSERT INTO ml.envios_a_avisar (evento, missao_id) VALUES (p_evento, p_missao);
      RETURN c_registro;
    END IF;
    v_juntos := split_part(p_detalhe, ' ', 2)::integer + split_part(p_detalhe, ' ', 3)::integer;
  END IF;
  DELETE FROM ml.envios_a_avisar WHERE dito_em < now() - interval '30 days';
  DELETE FROM ml.alarmes WHERE voltou_em < now() - interval '90 days';
  DELETE FROM ml.alarmes_guardados WHERE dito_em < now() - interval '30 days';
  IF a->>'fase' = 'abre' THEN
    INSERT INTO ml.alarmes (chave, evento) VALUES (a->>'chave', p_evento)
    ON CONFLICT (chave) WHERE voltou_em IS NULL DO UPDATE SET vezes = ml.alarmes.vezes + 1, evento = EXCLUDED.evento,
      aberto_em = CASE WHEN EXCLUDED.evento = 'numero_caiu' THEN EXCLUDED.aberto_em ELSE ml.alarmes.aberto_em END RETURNING vezes INTO n;
    -- Já avisado, e ainda não voltou: não repete. Menos a falha nova que pode ter deixado alguém para trás (a
    -- ml.registrar_falha só a dá como nova uma vez, DEC-525) e o número que caiu (o 04 só avisa quando muda): sempre avisam.
    IF n > 1 AND p_evento NOT IN ('falha', 'numero_caiu') THEN RETURN c_registro; END IF;
  ELSIF a->>'fase' = 'fecha' THEN
    UPDATE ml.alarmes SET voltou_em = now() WHERE chave = a->>'chave' AND voltou_em IS NULL;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF p_evento = 'agenda_voltou' THEN UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave = 'agenda_sem_ler' AND resolvido_em IS NULL; END IF;
    -- A volta do que o Jean nunca soube não vira aviso; o número e a IA avisam sempre (só mudam de verdade).
    IF n = 0 AND p_evento NOT IN ('numero_voltou', 'ia_destravou', 'ia_voltou') THEN RETURN c_registro; END IF;
  END IF;
  -- A falha, a que continua e a volta esperam na fila e saem pelo 01 (ml.avisos_da_rodada, DEC-540 e DEC-550).
  IF p_evento IN ('falha', 'falha_continua', 'falha_voltou') THEN
    -- A última notícia é sempre a certa (DEC-564): a volta encerra a falha que ainda não foi confirmada, e leva desde quando e o que ela pode
    -- ter deixado para trás; a falha nova encerra a volta que não saiu.
    IF p_evento = 'falha_voltou' THEN
      -- Desde a primeira vez da falha, e não de quando o aviso entrou na fila, ou desde o começo que ela herdou de uma volta encerrada.
      SELECT jsonb_build_object('de', LEAST(min(x.criado_em), min((x.volta->>'de')::timestamptz), (SELECT f.primeira_em FROM ml.falhas f
          WHERE f.resolvida_em > now() - interval '1 hour'
            AND left(ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END), 160) = a->>'chave'
          ORDER BY f.resolvida_em DESC, f.id DESC LIMIT 1)), 'ate', now()) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento IN ('falha', 'falha_continua') AND x.criado_em >= v_aberto AND (x.dito_em IS NULL OR x.volta ? 'de') HAVING count(*) > 0;
    ELSE
      -- A volta que não chegou contava uma falha que ele não soube: o começo dela passa adiante, para a volta seguinte contar.
      SELECT jsonb_build_object('de', min((x.volta->>'de')::timestamptz)) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento = 'falha_voltou' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND x.volta ? 'de' HAVING count(*) > 0;
    END IF;
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = COALESCE(x.sem_aviso_em, now())
    WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND (x.evento = 'falha_voltou') <> (p_evento = 'falha_voltou');
    INSERT INTO ml.falhas_a_avisar (evento, detalhe, fechou, chave, volta)
    VALUES (p_evento, left(COALESCE(p_detalhe, ''), 300), ml.como_fechou(p_evento, p_detalhe), a->>'chave', v_volta);
    DELETE FROM ml.falhas_a_avisar WHERE COALESCE(dito_em, sem_aviso_em) < now() - interval '30 days';
    RETURN c_registro;
  END IF;
  IF v_canal = 'whatsapp' THEN
    IF p_evento = 'numero_voltou' THEN UPDATE ml.alarmes_guardados SET dito_em = now() WHERE dito_em IS NULL; END IF;
  ELSIF p_evento NOT IN ('numero_caiu', 'numero_fora') THEN
    -- O número dela fora do ar: o e-mail agora, e o WhatsApp junto do "o número voltou".
    INSERT INTO ml.alarmes_guardados (evento) SELECT p_evento FROM generate_series(1, LEAST(GREATEST(v_juntos, 1), 500));
  END IF;
  RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamp with time zone DEFAULT now())
RETURNS TABLE(tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
  v_chegou jsonb;
  v_chat jsonb;
  v_novas jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    -- Como chegaram, pela boca deles, na semana (DEC-455): por marca, a contagem, quantas batem com o link e a "outra".
    v_chegou := ml.como_chegou_da_semana(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- Os leads do site da RXSync, da semana e dos 30 dias (DEC-534).
    IF ml.touch_point_ligado('rxsync.funil') THEN v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia)); END IF;
    INSERT INTO ml.resumos AS r (tipo, dia, dados, criado_em) VALUES ('resumo_semana', v_dia, v_dados, p_agora)
      ON CONFLICT (tipo, dia) DO UPDATE SET dados = EXCLUDED.dados, criado_em = EXCLUDED.criado_em, tentativas = r.tentativas + 1
      WHERE ml.resumo_nao_saiu(r.tipo, r.criado_em, r.tentativas, p_agora);
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    -- O número fora do ar: a primeira linha (DEC-606).
    IF ml.fora_desde(p_agora) IS NOT NULL THEN v_dados := v_dados || jsonb_build_object('numero_fora', ml.fora_desde(p_agora)); END IF;
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    -- Como chegaram, pela boca deles, hoje (DEC-455): por marca, quantos disseram cada fonte.
    v_chegou := ml.como_chegou_do_dia(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- O chat do site da AVX (DEC-456, DEC-502): as conversas e quantas deixaram o contato, só com conversa no dia.
    v_chat := ml.chat_site_do_dia(v_dia);
    IF COALESCE((v_chat->>'conversas')::int, 0) > 0 THEN v_dados := v_dados || jsonb_build_object('chat_site', v_chat); END IF;
    -- Com o resumo da semana desligado, os leads do site vão no do dia da sexta (DEC-534).
    IF v_dow = 5 AND ml.touch_point_ligado('rxsync.funil') AND NOT ml.touch_point_ligado('geral.resumo_semana') THEN
      v_dados := v_dados || jsonb_build_object('funil', ml.funil_da_rxsync(v_dia));
    END IF;
    INSERT INTO ml.resumos AS r (tipo, dia, dados, criado_em) VALUES ('resumo_dia', v_dia, v_dados, p_agora)
      ON CONFLICT (tipo, dia) DO UPDATE SET dados = EXCLUDED.dados, criado_em = EXCLUDED.criado_em, tentativas = r.tentativas + 1
      WHERE ml.resumo_nao_saiu(r.tipo, r.criado_em, r.tentativas, p_agora);
    IF FOUND THEN
      -- O que saiu da hora (DEC-522, trava 155) vai junto, agrupado, e fica marcado; só conta como dito quando o 30 anota
      -- o aviso (a ml.registrar_aviso). Os nomes vão só ao 30, nunca à ml.resumos, que guarda números.
      UPDATE ml.avisos_do_resumo SET resumo_em = now() WHERE dito_em IS NULL;
      v_novas := ml.novidades_do_resumo();
      IF (v_novas->>'total')::int > 0 THEN v_dados := v_dados || jsonb_build_object('novidades', v_novas); END IF;
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;


-- ---------- 2. O prazo da abertura e o lead que vence ----------
-- Quanto tempo o número ficou fora entre duas horas; com p_sem_os_parados, sem contar os dias sem iniciativa (DEC-521), que já esticam o prazo.
CREATE OR REPLACE FUNCTION ml.tempo_fora(p_de timestamptz, p_ate timestamptz, p_sem_os_parados boolean DEFAULT false)
RETURNS interval LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(sum(x.ate - x.de), interval '0') FROM (
    SELECT GREATEST(n.caiu_em, p_de, d.dia AT TIME ZONE 'America/Sao_Paulo') AS de,
           LEAST(COALESCE(n.voltou_em, now()), p_ate, (d.dia + interval '1 day') AT TIME ZONE 'America/Sao_Paulo') AS ate, d.dia
    FROM ml.numero_fora n CROSS JOIN LATERAL generate_series(date_trunc('day', GREATEST(n.caiu_em, p_de) AT TIME ZONE 'America/Sao_Paulo'),
                                                             LEAST(COALESCE(n.voltou_em, now()), p_ate) AT TIME ZONE 'America/Sao_Paulo', interval '1 day') AS d(dia)
    WHERE n.caiu_em < p_ate AND COALESCE(n.voltou_em, now()) > p_de) x
  WHERE x.ate > x.de AND NOT (p_sem_os_parados AND ml.dia_sem_iniciativa(x.dia::date));
$fn$;

-- O fim de um prazo, sem contar o tempo com o número fora: cada hora fora empurra o fim, e o fim novo pode alcançar outra queda.
CREATE OR REPLACE FUNCTION ml.prazo_com_o_numero(p_de timestamptz, p_prazo interval, p_dias_parados boolean)
RETURNS timestamptz LANGUAGE plpgsql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_fim timestamptz; v_novo timestamptz;
BEGIN
  v_fim := CASE WHEN p_dias_parados THEN ml.prazo_sem_os_dias_parados(p_de, p_prazo) ELSE p_de + p_prazo END;
  IF v_fim IS NULL OR NOT EXISTS (SELECT 1 FROM ml.numero_fora n WHERE COALESCE(n.voltou_em, now()) > p_de) THEN RETURN v_fim; END IF;
  FOR i IN 1..30 LOOP
    v_novo := CASE WHEN p_dias_parados THEN ml.prazo_sem_os_dias_parados(p_de, p_prazo + ml.tempo_fora(p_de, v_fim, true)) ELSE p_de + p_prazo + ml.tempo_fora(p_de, v_fim) END;
    EXIT WHEN v_novo <= v_fim;
    v_fim := v_novo;
  END LOOP;
  RETURN v_fim;
END
$fn$;

-- As entradas do site: a abertura que ela deve a quem deixou o contato.
CREATE OR REPLACE FUNCTION ml.entrada_do_site(p_gatilho text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado'), false) $fn$;

-- Até quando a vez vale. O chat responde a um pedido e sai também nos dias sem iniciativa (DEC-284); os casos das clínicas ficam como estavam.
CREATE OR REPLACE FUNCTION ml.fim_do_prazo(p_gatilho text, p_em timestamptz)
RETURNS timestamptz LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.entrada_do_site(p_gatilho) THEN ml.prazo_com_o_numero(p_em, ml.prazo_do_caso(p_gatilho), p_gatilho <> 'chat.iniciado')
              ELSE ml.prazo_sem_os_dias_parados(p_em, ml.prazo_do_caso(p_gatilho)) END;
$fn$;

-- O lead que venceu sem ela ter escrito: um aviso só por rodada, com o nome e como achar cada um, nunca o telefone. Cada lead é avisado uma vez.
CREATE OR REPLACE FUNCTION ml.avisar_leads_vencidos(p_ids bigint[])
RETURNS integer LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_lista jsonb;
BEGIN
  WITH u AS (
    UPDATE ml.retomadas r SET detalhe = COALESCE(r.detalhe, '{}') || '{"vencido_avisado": true}'
    FROM ml.contatos k
    WHERE r.id = ANY (p_ids) AND k.id = r.contato_id AND ml.entrada_do_site(r.gatilho) AND NOT COALESCE(r.detalhe, '{}') ? 'vencido_avisado'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND NOT ml.pediu_silencio(k.numero_hmac)
      -- Quem já recebeu algo dela, ou já escreveu, depois da entrada não ficou para trás.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id
                        AND ((m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em >= r.evento_em) OR (m.direcao = 'entrada' AND m.criada_em >= r.evento_em)))
    RETURNING r.id)
  SELECT array_agg(u.id ORDER BY u.id) INTO v_ids FROM u;
  IF v_ids IS NULL THEN RETURN 0; END IF;
  SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('marca', r.marca, 'gatilho', r.gatilho, 'nome', NULLIF(ml.texto_do_aviso(regexp_replace(COALESCE(k.nome, ''), '[0-9]{4,}', '', 'g'), 60), ''),
           'quando', ml.quando_foi(r.evento_em), 'contato', k.id)) ORDER BY r.evento_em, r.id) INTO v_lista
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id WHERE r.id = ANY (v_ids[1:10]);
  PERFORM ml.rota_com_fila('lead_venceu', jsonb_build_object('n', cardinality(v_ids), 'leads', v_lista)::text);
  RETURN cardinality(v_ids);
END
$fn$;

-- A abertura do site que ficou mais de 24 horas na fila sai dela (DEC-277). Se o número esteve fora nesse tempo, a vez volta, e ela escreve outra; se não
-- cabe mais no prazo, o Jean é avisado. Um erro aqui nunca segura a fila.
CREATE OR REPLACE FUNCTION ml.abertura_que_envelheceu()
RETURNS trigger LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_erro text;
BEGIN
  BEGIN
    SELECT x.* INTO r FROM ml.retomadas x WHERE x.contato_id = NEW.contato_id AND ml.entrada_do_site(x.gatilho) AND x.passo > 0
      AND (x.estado = 'ativa' OR (x.estado = 'fim' AND x.motivo = 'tres_contatos'))
      AND CASE WHEN NEW.chamada_em IS NOT NULL THEN x.evento_em = NEW.chamada_em ELSE x.ultima_vez_em <= NEW.criada_em END
    ORDER BY x.ultima_vez_em DESC NULLS LAST, x.id DESC LIMIT 1 FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF NEW.motivo = 'iniciativa_velha' AND ml.tempo_fora(NEW.criada_em, now()) > interval '0' AND now() <= ml.fim_do_prazo(r.gatilho, r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = NEW.contato_id AND e.direcao = 'entrada' AND e.criada_em >= r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.retomadas o WHERE o.contato_id = r.contato_id AND o.id <> r.id AND o.estado IN ('esperando', 'ativa') AND ml.entrada_do_site(o.gatilho)) THEN
      UPDATE ml.retomadas SET estado = 'ativa', passo = r.passo - 1, motivo = NULL, acabou_em = NULL, proximo_em = now() WHERE id = r.id;
    ELSIF r.estado = 'fim' OR now() > ml.fim_do_prazo(r.gatilho, r.evento_em) THEN
      PERFORM ml.avisar_leads_vencidos(ARRAY[r.id]);
    END IF;
  EXCEPTION WHEN OTHERS THEN v_erro := SQLSTATE; END;
  IF v_erro IS NOT NULL THEN
    BEGIN PERFORM ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', 'A abertura que envelheceu na fila: ' || v_erro);
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END IF;
  RETURN NULL;
END
$fn$;
DROP TRIGGER IF EXISTS abertura_que_envelheceu ON ml.mensagens;
CREATE TRIGGER abertura_que_envelheceu AFTER UPDATE OF estado ON ml.mensagens
  FOR EACH ROW WHEN (OLD.estado = 'na_fila' AND NEW.estado = 'descartada' AND NEW.motivo IN ('iniciativa_velha', 'chamada_velha') AND NEW.parte_de IS NULL)
  EXECUTE FUNCTION ml.abertura_que_envelheceu();


CREATE OR REPLACE FUNCTION ml.aviso_com_confirmacao(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE(p_evento, '') IN ('lembrete', 'freio', 'frente_voltou', 'frente_nao_voltou', 'pergunta_crm', 'reuniao_vencida', 'correcao_vencida', 'arquivos_recebidos', 'carga_do_crm', 'lead_venceu') $fn$;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint; v_porque text;
BEGIN
  -- A situação da clínica antes de cada vez (DEC-530, trava 162): pergunta, e para o caso que ela desmente.
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  PERFORM ml.preparar_os_checkins();
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR ml.pediu_silencio(k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          -- O check-in do 30º dia espera o primeiro horário útil (DEC-545); os outros, o prazo de sempre.
          WHEN now() > ml.fim_do_prazo(r2.gatilho, r2.evento_em)
            AND NOT (r2.gatilho = 'cliente.golive' AND r2.passo = 1 AND now() <= COALESCE(ml.prazo_do_checkin(r2.id), '-infinity')) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE (u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou'))
       -- A cobrança que não saiu, porque a clínica escreveu antes ou a RXSync não confirmou o atraso (DEC-555).
       OR (u.motivo IN ('respondeu', 'prazo') AND u.gatilho = 'cobranca.atrasada') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, CASE WHEN x.gatilho = 'cobranca.atrasada' THEN false END)
                || CASE WHEN x.motivo = 'respondeu' THEN '{"respondeu": true, "porque": "respondeu"}' ELSE '{"porque": "sem_confirmar"}' END::jsonb)::text;
    RETURN NEXT;
  END LOOP;
  -- O lead do site que venceu agora, sem nada dela ter chegado à pessoa: o Jean sabe (DEC-606).
  PERFORM ml.avisar_leads_vencidos(ARRAY(SELECT r.id FROM ml.retomadas r WHERE r.estado = 'fim' AND r.motivo = 'prazo' AND r.acabou_em = now()));
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    -- O cancelamento e a parada a quem ela não vai escrever (DEC-555): o aviso diz por quê, e o caso acaba logo abaixo.
    v_porque := ml.pos_venda_decide(x.id);
    IF v_porque IN ('com_o_jean', 'ja_perguntou') THEN detalhe := (detalhe::jsonb || jsonb_build_object('porque', v_porque))::text; END IF;
    RETURN NEXT;
  END LOOP;
  -- O pós-venda que não deve sair (DEC-555, trava 85): a conversa está com o Jean, já houve a pergunta, a clínica pagou ou a
  -- situação mudou. O caso acaba; na cobrança, o Jean sabe que ela não saiu.
  FOR x IN
    WITH d AS MATERIALIZED (
      SELECT r.id, ml.pos_venda_decide(r.id) AS v FROM ml.retomadas r
      WHERE r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now() AND r.gatilho IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada')
      ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'parada', acabou_em = now(),
        motivo = CASE WHEN d.v IN ('respondeu', 'saiu', 'com_o_jean') THEN d.v ELSE 'resolvido' END
      FROM d WHERE r.id = d.id AND d.v NOT IN ('vai', 'espera')
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, d.v
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.gatilho = 'cobranca.atrasada' AND u.v IN ('com_o_jean', 'respondeu', 'nao_cabe') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, false) || jsonb_build_object('porque', x.v))::text;
    RETURN NEXT;
  END LOOP;
  -- Nos dias sem iniciativa (DEC-521), só a mensagem à clínica espera: o Jean sabe no dia, uma vez por caso, do WhatsApp
  -- que caiu e não voltou em 1 hora e da mensalidade em aberto. O 97 já tem de ter dito que o caso continua (DEC-439).
  IF ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    FOR x IN
      WITH u AS (
        UPDATE ml.retomadas r SET detalhe = r.detalhe || '{"avisado_no_dia_parado": true}'
        FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE k.id = r.contato_id AND r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho)
          AND (r.gatilho = 'cobranca.atrasada' OR (r.gatilho = 'whatsapp.caiu' AND r.evento_em <= now() - interval '1 hour'))
          AND NOT r.detalhe ? 'avisado_no_dia_parado' AND r.estado_rxsync IS DISTINCT FROM 'esperando'
          AND ml.retomada_ligada(r.marca, r.gatilho) AND mi.estado = 'em_andamento'
          AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe
      )
      SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
    LOOP
      retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
      detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL) || '{"dia_parado": true}')::text;
      RETURN NEXT;
    END LOOP;
  END IF;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        -- Os dias sem iniciativa (DEC-521, trava 154): só a primeira vez de quem pediu o contato pelo formulário.
        AND (NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR (r.gatilho = 'formulario.enviado' AND r.passo = 0))
        -- O check-in não sai em feriado nacional nem com o WhatsApp da clínica fora do ar (DEC-545); os outros casos, como antes.
        AND NOT (r.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k.id)))
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
        -- O pós-venda (DEC-555): só com tudo conferido; a cobrança espera o dia útil e a RXSync confirmar o atraso.
        AND ml.pos_venda_decide(r.id) = 'vai'
        -- A que supõe que falta algo não escreve outra vez enquanto a anterior está retida na dúvida da clínica (DEC-574).
        AND NOT (r.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k.id))
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado'
                          -- O check-in que espera o feriado passar ou o WhatsApp voltar não segura a vez de outro caso (DEC-545).
                          AND NOT (r3.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k3.id)))
                          -- Nem a cobrança que espera a confirmação (DEC-555).
                          AND ml.pos_venda_decide(r3.id) = 'vai'
                          -- Nem a que espera a dúvida da clínica (DEC-574).
                          AND NOT (r3.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k3.id)))
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe, x.k_nome);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      -- O Jean já soube no dia parado: de novo, só se a cobrança não saiu (DEC-521).
      CONTINUE WHEN v_txt IS NOT NULL AND x.detalhe ? 'avisado_no_dia_parado';
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado' THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.chats_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v record;
BEGIN
  -- A dúvida que já não serve sai: a vez parada; a acabada de outro jeito; a de mais de 7 dias; a que passou do prazo
  -- sem nada ter saído (a apresentação descartada conta como nada); a de quem saiu, foi esquecido, apagado, bloqueado
  -- ou está na lista do não.
  UPDATE ml.retomadas r SET detalhe = r.detalhe - 'duvida'
  WHERE r.gatilho = 'chat.iniciado' AND r.detalhe ? 'duvida'
    AND (r.estado = 'parada'
      OR (r.estado = 'fim' AND (r.motivo IS DISTINCT FROM 'tres_contatos' OR r.acabou_em < now() - interval '7 days'))
      OR (r.estado = 'fim' AND now() > ml.fim_do_prazo(r.gatilho, r.evento_em)
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em
                            AND m.estado IN ('na_fila', 'enviada')))
      OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato_id
                   AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
                        OR ml.pediu_silencio(k.numero_hmac))));
  -- Com o "parar tudo" ou o número fora, nada (travas 12 e 13).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A vez cujo 21 falhou volta (DEC-287), com as mesmas conferências da saída (o contato e a missão, o bloqueio, a lista
  -- do não), só a mais nova da pessoa na marca e com nenhuma outra vez do site dela aberta, olhando o número, como a
  -- ml.abrir_retomada, e com a mesma trava dela.
  FOR v IN
    SELECT q.id, q.marca, k.numero_hmac, k.id AS contato FROM ml.retomadas q
      JOIN ml.contatos k ON k.id = q.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE q.gatilho = 'chat.iniciado' AND q.estado = 'fim' AND q.motivo = 'tres_contatos' AND q.detalhe ? 'duvida'
      AND q.chat_tentativas < 2 AND q.acabou_em < now() - interval '10 minutes'
      AND now() <= ml.fim_do_prazo(q.gatilho, q.evento_em)
      AND ml.retomada_ligada(q.marca, q.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = q.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= q.evento_em)
    ORDER BY q.evento_em, q.id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('retomada:' || v.marca || ':' || COALESCE(v.numero_hmac, v.contato::text)));
    UPDATE ml.retomadas r SET estado = 'ativa', passo = 0, motivo = NULL, acabou_em = NULL, proximo_em = now(),
                              chat_tentativas = r.chat_tentativas + 1
    WHERE r.id = v.id AND r.estado = 'fim'
      -- Nenhuma outra vez do site da pessoa aberta, nem um chat mais novo, em nenhum contato do número na marca.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas o JOIN ml.contatos ko ON ko.id = o.contato_id
                      WHERE o.id <> v.id AND o.marca = v.marca
                        AND (ko.id = v.contato OR ko.numero_hmac = v.numero_hmac)
                        AND ((o.estado IN ('esperando', 'ativa')
                              AND o.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado'))
                          OR (o.gatilho = 'chat.iniciado' AND (o.evento_em, o.id) > (r.evento_em, r.id))));
  END LOOP;
  RETURN QUERY
  WITH c AS (
    SELECT r.id FROM ml.retomadas r
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.gatilho = 'chat.iniciado' AND r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now()
      AND now() <= ml.fim_do_prazo(r.gatilho, r.evento_em)
      AND ml.retomada_ligada(r.marca, r.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
  ), u AS (
    UPDATE ml.retomadas r SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now()
    FROM c WHERE r.id = c.id
    RETURNING r.id, r.contato_id
  )
  SELECT u.id, k.missao_id FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.abrir_retomada(p_contato bigint, p_gatilho text, p_evento_em timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz := LEAST(COALESCE(p_evento_em, now()), now()); v_comeca timestamptz; v_id bigint;
BEGIN
  IF ml.caso_de_cliente(p_gatilho) THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.numero IS NULL THEN RETURN NULL; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('retomada:' || k.marca || ':' || COALESCE(k.numero_hmac, k.id::text)));
  -- O evento atrasado (mais de 72 horas) não abre nada (DEC-315, trava 97): nada sai por iniciativa dela.
  IF v_em < now() - interval '72 hours' THEN RETURN NULL; END IF;
  -- Quem já conversa com ela na marca (a missão do Jean aberta, ou uma mensagem nos últimos 7 dias) não ganha vez nova
  -- (DEC-315); o chat, a resposta a um pedido, segue.
  IF p_gatilho <> 'chat.iniciado' AND ml.em_conversa_na_marca(k.marca, k.numero_hmac) THEN RETURN NULL; END IF;
  -- As boas-vindas só do RXSync e uma vez por pessoa na marca, em qualquer estado (DEC-276, DEC-285).
  IF p_gatilho = 'ficha.concluida' AND (k.marca <> 'rxsync'
     OR EXISTS (SELECT 1 FROM ml.retomadas b JOIN ml.contatos x ON x.id = b.contato_id
                WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND b.gatilho = 'ficha.concluida')) THEN RETURN NULL; END IF;
  -- O chat do site do RXSync (DEC-284): a pessoa perguntou agora. Só no RXSync e dentro do prazo (1 dia); a outra vez
  -- aberta do site da mesma pessoa na marca (a retomada, as boas-vindas, outro chat) para, como quando a pessoa
  -- responde, e a do chat abre já, ativa, sem aviso ao Jean (o lead novo já avisou, com a dúvida, DEC-272) e sem
  -- esperar a janela.
  IF p_gatilho = 'chat.iniciado' THEN
    IF k.marca <> 'rxsync' OR now() > ml.fim_do_prazo(p_gatilho, v_em) THEN RETURN NULL; END IF;
    -- O 'respondeu' aqui quer dizer "o chat parou a outra vez": sem motivo novo (o painel de TV não ganha chave).
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = k.marca AND x.numero_hmac = k.numero_hmac
      AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_em, v_em, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  -- A vez já aberta da mesma pessoa na marca vale, em qualquer contato dela que segue de pé (DEC-285): o contato
  -- esquecido, apagado ou numa missão que não está em andamento não segura a vez do contato novo.
  SELECT r.id INTO v_id FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho)
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
  ORDER BY r.id LIMIT 1;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  -- As entradas do site (DEC-350): a vez começa na hora (o pedido de demonstração, o mini teste, a ficha da AVX), e o
  -- 1º contato sai junto, na janela, sem a hora de espera de antes; o cadastro que parou no meio (a ficha.iniciada), meia
  -- hora depois, e a 2ª 24 horas depois da 1ª, se a pessoa não responder (DEC-433, que substitui as 2 horas da DEC-351). Um aviso só ao Jean: a vez vai no aviso do lead novo (a ml.vez_do_lead), e o
  -- aviso do começo dela não sai (a ml.vez_no_aviso_do_lead, DEC-285); ele só sai quando o aviso do lead não a levou
  -- (o lead que desistiu, o resumo do teto). As boas-vindas: 10 minutos depois da ficha concluída, como antes.
  v_comeca := v_em + CASE WHEN p_gatilho = 'ficha.iniciada' THEN interval '30 minutes' ELSE interval '0' END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '0' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.vez_do_suporte_respondida(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.gatilho = 'chat.iniciado' AND r.estado = 'fim' AND r.passo > 0 AND ml.chat_de_suporte(k.id)
       AND now() <= ml.fim_do_prazo(r.gatilho, r.evento_em)
       AND ml.retomada_ligada(r.marca, r.gatilho)
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento'
       AND NOT ml.pediu_silencio(k.numero_hmac)
       AND EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'liberada' AND e.tipo = 'pergunta'
                     AND e.saida = 'perguntar' AND e.mensagem_id IS NULL AND e.criada_em >= r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
       AND NOT ml.numero_tem_fila(k.id)
       AND NOT EXISTS (SELECT 1 FROM ml.retomadas o WHERE o.contato_id = k.id AND o.gatilho = 'chat.iniciado'
                         AND (o.evento_em, o.id) > (r.evento_em, r.id))
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;

CREATE OR REPLACE FUNCTION ml.texto_fixo_da_vez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_dias integer;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- A vez marcada nunca volta ao caminho da IA, venha a mudança de onde vier (o 97, por exemplo, solta a espera).
    IF NEW.texto_fixo IS NOT NULL THEN NEW.proximo_em := 'infinity'; END IF;
    -- O fim do teste vale até o último dia do teste, e não pelas 48 horas do caso, que o 61 fecha como 'fim' e 'prazo'.
    IF NEW.texto_fixo = 'teste_acabando' AND NEW.estado = 'fim' AND NEW.motivo = 'prazo' AND OLD.estado IN ('esperando', 'ativa')
       AND left(NEW.detalhe->>'termina_em', 10)::date >= (now() AT TIME ZONE 'America/Sao_Paulo')::date THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    -- O 1º texto da conta sem o WhatsApp vale 5 dias, e não os 2 das boas-vindas, para as 24 horas de silêncio caberem no fim de
    -- semana (DEC-539).
    IF NEW.texto_fixo = 'conta_sem_whatsapp' AND NEW.estado = 'fim' AND NEW.motivo = 'prazo' AND OLD.estado IN ('esperando', 'ativa')
       AND now() <= ml.prazo_com_o_numero(NEW.evento_em, interval '5 days', true) THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    -- O "ok, obrigado" ao link e a resposta automática não param os retornos aprovados (DEC-533), que o 61 pararia.
    IF NEW.gatilho = 'texto.retorno' AND NEW.motivo = 'respondeu' AND OLD.estado IN ('esperando', 'ativa')
       AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = NEW.contato_id AND m.direcao = 'entrada' AND m.criada_em >= NEW.evento_em)
       AND NOT ml.respondeu_ao_texto(NEW.contato_id, NEW.texto_fixo, NEW.evento_em) THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.marca <> 'rxsync' THEN RETURN NEW; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  -- O número da assistente da clínica: quem responde é ela. Só a resposta ao chat do site segue.
  IF NEW.gatilho <> 'chat.iniciado' AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = NEW.marca AND x.numero_hmac = k.numero_hmac AND x.numero_da_assistente_em IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  -- O teste de abertura já nasce marcado, com a hora dele (DEC-532).
  IF NEW.gatilho IN ('teste.abertura', 'texto.retorno') THEN RETURN NEW; END IF;
  -- Depois do último retorno da conta sem o WhatsApp, o aviso de que ela continua parada não abre mais nada (DEC-533); o do
  -- contrato já pago, sim.
  IF NEW.gatilho = 'onboarding.parado' AND COALESCE(NEW.detalhe->>'etapa', '') NOT IN ('em_implantacao', 'pago')
     AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.texto_fixo = 'conta_7_dia' AND r.passo > 0 AND r.marca = NEW.marca
                   AND (x.numero_hmac = k.numero_hmac OR r.texto_fixo_ref = k.ref_clinica)) THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN NEW; END IF;
  IF NEW.gatilho = 'ficha.concluida' THEN
    -- No lugar das boas-vindas, 1 hora depois do cadastro concluído.
    NEW.texto_fixo := 'conta_sem_whatsapp';
    NEW.comeca_em := NEW.evento_em + interval '1 hour';
  ELSIF NEW.gatilho = 'mini_teste.concluido' THEN
    -- Quem já criou a conta não recebe a pergunta do mini teste.
    IF EXISTS (SELECT 1 FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
               WHERE o.marca = NEW.marca AND o.evento = 'ficha.concluida' AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
    NEW.texto_fixo := 'mini_teste';
  ELSIF NEW.gatilho = 'ficha.iniciada' THEN
    NEW.texto_fixo := 'cadastro_parado';
  ELSIF NEW.gatilho = 'onboarding.parado' THEN
    IF NEW.detalhe->>'etapa' = 'conectar_whatsapp' THEN
      -- Quem concluiu pouco antes de o touch point ligar já recebeu, ou vai receber, as boas-vindas: um dos dois só.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.gatilho = 'ficha.concluida' AND r.texto_fixo IS NULL AND r.marca = NEW.marca AND r.criada_em > now() - interval '7 days'
                   AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa')) AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
      -- O aviso da RXSync de que ela não conectou: vale no lugar da vez que ainda espera; se o texto já foi, nada.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.passo > 0 AND r.criada_em > now() - interval '30 days'
                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
      FROM ml.contatos x
      WHERE x.id = r.contato_id AND r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.estado IN ('esperando', 'ativa')
        AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica);
      NEW.texto_fixo := 'conta_sem_whatsapp';
    ELSE
      -- O aviso do 3º dia de quem já recebeu (ou vai receber) o texto da conta sem o WhatsApp não sai em dobro. O do
      -- contrato parado (15 dias ou mais) e o de quem parou antes de conectar seguem como antes.
      v_dias := CASE WHEN NEW.detalhe->>'dias_parado' ~ '^[0-9]{1,3}$' THEN (NEW.detalhe->>'dias_parado')::integer ELSE 0 END;
      IF v_dias < 15 AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.criada_em > now() - interval '30 days'
                                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      RETURN NEW;
    END IF;
  ELSIF NEW.gatilho = 'teste.acabando' AND NEW.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN
    NEW.texto_fixo := 'teste_acabando';
  ELSE
    RETURN NEW;
  END IF;
  NEW.texto_fixo_em := COALESCE(NEW.comeca_em, now());
  NEW.proximo_em := 'infinity';
  NEW.texto_fixo_ref := NULLIF(current_setting('ml.ref_da_clinica', true), '');
  -- A pergunta à RXSync sai na hora de mandar, e não agora.
  NEW.estado_rxsync := NULL;
  RETURN NEW;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.conta_volta_a_esperar()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN; END IF;
  FOR x IN
    SELECT r.id FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
    WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.passo = 0 AND r.estado = 'parada' AND r.motivo = 'respondeu'
      AND now() <= ml.prazo_com_o_numero(r.evento_em, interval '5 days', true)
      AND ml.para_o_retorno_fixo(k.id, r.texto_fixo) IS NULL
      -- Outra vez da pessoa já aberta (a do chat, ou o aviso mais novo da conta) vale no lugar dela.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
                      WHERE c.numero_hmac = k.numero_hmac AND c.marca = k.marca AND q.id <> r.id
                        AND (q.estado IN ('esperando', 'ativa') OR (q.texto_fixo = 'conta_sem_whatsapp' AND (q.passo > 0 OR q.id > r.id))))
    ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
  LOOP
    BEGIN
      UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = x.id;
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
  END LOOP;
END
$fn$;

-- A resposta ao chat que esperou só o número voltar não é velha.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
  v_jean boolean;
  v_saiu text;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  -- Os recados do Jean têm a conferência deles (DEC-544).
  RETURN QUERY SELECT * FROM ml.conferir_recados_do_jean();
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             -- A abertura em que só chegou resposta automática também o segurou (DEC-515).
             AND (EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
                  OR ml.abertura_com_automatica(x.contato_id) = x.id)
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
             AND ml.situacao_do_recado(x.id) IS NULL                               -- os do Jean, a conferência de cima
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL);
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             -- Nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    -- A resposta da IA que ainda não começou a sair, quando o Jean escreveu um recado depois da mensagem que ela responde (DEC-544):
    -- espera o recado; se ele saiu, ela sai da fila, com as partes dela; se ele não saiu, ela segue. A que responde ao que o Jean não
    -- tinha visto também espera: a ml.conferir_recados_do_jean a troca pela que lê o recado.
    IF ml.resposta_da_ia(m.id) THEN
      v_saiu := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                        AND e.id < m.id AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
      IF v_saiu = 'saiu' THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      END IF;
      CONTINUE WHEN v_saiu IS NOT NULL;
    END IF;
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND now() > ml.prazo_com_o_numero(m.chamada_em, interval '24 hours', false)) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- A saudação do começo segue a hora do envio (DEC-515): a abertura escrita de manhã que sai à tarde diz "boa tarde".
    -- O recado do Jean, o que ele soltou e a resposta com as palavras dele (trava 127) saem como ele escreveu.
    -- A abertura que ele soltou é texto do roteiro, não dele: também segue a hora (DEC-521).
    IF (NOT v_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'primeiro'))
       AND NOT m.palavras_do_jean AND m.parte_de IS NULL AND m.tipo = 'texto' THEN
      v_texto := ml.saudacao_da_hora(m.texto, now());
      IF v_texto IS DISTINCT FROM m.texto THEN
        UPDATE ml.mensagens SET texto = v_texto, texto_aprovado = CASE WHEN m.lote_id IS NULL THEN texto_aprovado ELSE COALESCE(texto_aprovado, m.texto) END
        WHERE id = m.id;
        m.texto := v_texto;
      END IF;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    -- Pode ser a mesma clínica de outro número, que já está mais adiante (DEC-574): na dúvida, não sai, e o Jean decide.
    IF ml.duvida_da_clinica(m.id) THEN v_venda := v_venda || 'duvida_da_clinica'::text; END IF;
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.leads_para_avisar()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads_novos; g record; v jsonb := '[]'; v_vez jsonb;
BEGIN
  -- Uma rodada por vez: duas rodadas do 93 juntas mandariam o mesmo resumo duas vezes.
  PERFORM pg_advisory_xact_lock(hashtext('leads_para_avisar'));
  DELETE FROM ml.leads_novos WHERE recebido_em < now() - interval '30 days';
  -- O evento que chegou depois de o 93 trabalhar os eventos desta rodada: a mesma conferência, pelo número (DEC-513). O chat
  -- de agora segue com a resposta. Um erro aqui nunca segura o aviso.
  BEGIN
    UPDATE ml.leads_novos n SET ja_em_conversa = true
    FROM ml.api_eventos e
    WHERE n.avisado_em IS NULL AND n.ela_chama AND NOT n.ja_em_conversa AND e.estado = 'a_trabalhar' AND e.marca = n.marca
      AND e.telefone_hmac IS NOT NULL AND ml.entrada_do_lead(e.marca, e.tipo) IS NOT NULL
      AND ml.chave_do_lead(e.marca, e.telefone_hmac) = n.chave AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac)
      AND (e.tipo <> 'chat.iniciado' OR LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em) < now() - interval '1 hour');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'lead em conversa sem conferir: %', SQLSTATE;
  END;
  FOR l IN SELECT * FROM ml.leads_novos WHERE avisado_em IS NULL AND (reservado_em IS NULL OR reservado_em < now() - interval '10 minutes')
           ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
    -- O lead do resumo vai com o grupo (parte 3).
    CONTINUE WHEN l.resumo_de IS NOT NULL;
    IF l.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE id = l.id;
      CONTINUE;
    END IF;
    -- Passou do teto: vai no resumo (parte 2).
    CONTINUE WHEN ml.lead_passou_do_teto(l.id);
    -- A vez da entrada aberta da mesma pessoa e marca fica presa ao lead que avisa sozinho: o aviso do começo dela não
    -- sai de novo (DEC-285). O lead do resumo não leva vez (o resumo não diz quem é), e o começo dela avisa como antes.
    IF l.retomada_id IS NULL THEN
      l.retomada_id := ml.vez_do_lead(l.marca, l.chave);
      IF l.retomada_id IS NOT NULL THEN UPDATE ml.leads_novos SET retomada_id = l.retomada_id WHERE id = l.id; END IF;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE id = l.id;
    v_vez := CASE WHEN l.retomada_id IS NOT NULL THEN ml.vez_no_lead(l.retomada_id) END;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', l.id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'marca', CASE l.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'entrada', l.entrada, 'nome', l.nome, 'final', l.final, 'email', l.email,
      'empresa', l.empresa, 'origem', l.origem, 'frase', l.frase, 'ela_chama', l.ela_chama OR v_vez IS NOT NULL, 'vez', v_vez,
      -- Ela não manda outra abertura a quem já está em conversa (DEC-513): o 30 diz isso, no lugar do "já vou falar".
      'ja_em_conversa', CASE WHEN l.ela_chama AND l.ja_em_conversa AND v_vez IS NULL THEN true END,
      -- Com o número fora, ela só fala quando ele voltar, e o aviso diz isso (DEC-606).
      'numero_fora', CASE WHEN ml.fora_desde() IS NOT NULL THEN true END))::text));
  END LOOP;
  -- O resumo novo: os que passaram do teto e ainda não estão num resumo, um grupo por marca, se a marca não teve resumo
  -- na última hora. O primeiro lead do grupo é o número do resumo.
  FOR g IN
    SELECT x.marca, array_agg(x.id ORDER BY x.id) AS ids FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NULL AND x.tentativas < 5 AND ml.lead_passou_do_teto(x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.marca = x.marca AND y.resumido_em > now() - interval '1 hour')
    GROUP BY x.marca
  LOOP
    UPDATE ml.leads_novos SET resumo_de = g.ids[1], resumido_em = now() WHERE id = ANY (g.ids);
  END LOOP;
  -- Os resumos a mandar: o grupo sem reserva (ou com a reserva vencida, o 30 falhou), até 5 tentativas.
  FOR g IN
    SELECT x.resumo_de AS id, min(x.marca) AS marca, count(*)::int AS n, count(*) FILTER (WHERE x.ela_chama AND NOT x.ja_em_conversa)::int AS chama,
           count(*) FILTER (WHERE x.ela_chama AND x.ja_em_conversa)::int AS em_conversa,
           max(x.tentativas) AS tentativas
    FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NOT NULL
    GROUP BY x.resumo_de
    HAVING bool_and(x.reservado_em IS NULL OR x.reservado_em < now() - interval '10 minutes')
    ORDER BY x.resumo_de
  LOOP
    IF g.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE resumo_de = g.id;
      CONTINUE;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE resumo_de = g.id AND avisado_em IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object(
      'resumo', true, 'marca', CASE g.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'n', g.n, 'numero_fora', ml.fora_desde() IS NOT NULL, 'chama', g.chama, 'em_conversa', g.em_conversa,
      'entradas', (SELECT jsonb_object_agg(e.entrada, e.n) FROM (SELECT x.entrada, count(*)::int AS n FROM ml.leads_novos x
                   WHERE x.resumo_de = g.id AND x.avisado_em IS NULL GROUP BY x.entrada) e))::text));
  END LOOP;
  RETURN v;
END
$fn$;


-- Os leads do site que venceram calados na última queda, antes deste arquivo: o Jean é avisado, uma vez.
SELECT ml.avisar_leads_vencidos(ARRAY(SELECT r.id FROM ml.retomadas r
  WHERE r.estado = 'fim' AND r.motivo = 'prazo'
    AND r.acabou_em >= (SELECT max(n.caiu_em) FROM ml.numero_fora n WHERE COALESCE(n.voltou_em, now()) > now() - interval '7 days')));

-- ---------- 3. A mensagem que chega atrasada ----------
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS chegou_em timestamptz;
COMMENT ON COLUMN ml.mensagens.chegou_em IS 'Só na mensagem de um contato que chegou com 1 hora ou mais de atraso: quando ela chegou. A criada_em é a hora em que a pessoa escreveu (DEC-606).';

-- A ml.receber_com_hora diz a hora; aqui ela entra na linha antes de tudo o que lê a mensagem.
CREATE OR REPLACE FUNCTION ml.hora_da_entrada()
RETURNS trigger LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  NEW.criada_em := current_setting('ml.escrita_em')::timestamptz;
  NEW.chegou_em := now();
  RETURN NEW;
END
$fn$;
DROP TRIGGER IF EXISTS aa_hora_da_entrada ON ml.mensagens;
CREATE TRIGGER aa_hora_da_entrada BEFORE INSERT ON ml.mensagens
  FOR EACH ROW WHEN (NEW.direcao = 'entrada' AND NEW.contato_id IS NOT NULL AND COALESCE(current_setting('ml.escrita_em', true), '') <> '')
  EXECUTE FUNCTION ml.hora_da_entrada();

-- O 20 recebe por aqui, com a hora que o WhatsApp diz (segundos). Até 1 hora, e sem a hora, é a mensagem de agora. De 1 a 24 horas, a IA responde,
-- sabendo a hora verdadeira. Com mais de 24, nem a IA nem a resposta fixa: o Jean decide, no aviso que junta as pessoas (DEC-557). O pedido de
-- saída é conferido antes de tudo, na ml.receber_mensagem, e vale com qualquer idade.
CREATE OR REPLACE FUNCTION ml.receber_com_hora(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text, p_tipo text, p_citados text[], p_numero text, p_nome text, p_segundos bigint)
RETURNS jsonb LANGUAGE plpgsql SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; m ml.mensagens; v_antes bigint; v_guardou boolean := false; v_robo boolean := false; v_resto text;
  v_em timestamptz := CASE WHEN p_segundos BETWEEN 1 AND 4102444800 THEN to_timestamp(p_segundos) END;
BEGIN
  IF v_em IS NULL OR v_em > now() - interval '1 hour' THEN
    RETURN ml.receber_e_atender(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados, p_numero, p_nome);
  END IF;
  -- A que já tinha entrado, entregue de novo na reconexão: nada a fazer, menos se for o pedido de saída.
  IF COALESCE(btrim(p_texto), '') <> '' AND NOT COALESCE((ml.conferir_entrada(p_texto)->>'sair')::boolean, false)
     AND EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                 WHERE k.numero_hmac = p_hmac_conversa AND x.direcao = 'entrada' AND x.texto = left(btrim(p_texto), 20000)
                   AND x.criada_em BETWEEN v_em - interval '2 minutes' AND v_em + interval '2 minutes') THEN
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_antes := COALESCE((SELECT max(x.id) FROM ml.mensagens x), 0);
  PERFORM set_config('ml.escrita_em', v_em::text, true);
  r := ml.receber_e_atender(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados, p_numero, p_nome);
  PERFORM set_config('ml.escrita_em', '', true);
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id > v_antes AND x.direcao = 'entrada' AND x.chegou_em IS NOT NULL AND k.numero_hmac = p_hmac_conversa ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND OR r->>'acao' IN ('confirmar_saida', 'ignorar', 'transcrever') THEN RETURN r; END IF;
  -- A missão pausada: a ml.receber_e_atender só acha a do último minuto, e esta é antiga.
  IF r->>'acao' = 'nada' AND COALESCE(r->>'aviso', '') = '' THEN
    UPDATE ml.mensagens x SET estado = 'sem_resposta_ia' FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE x.id = m.id AND x.estado = 'recebida' AND k.id = x.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'pausada'
    RETURNING x.* INTO m;
    IF NOT FOUND THEN SELECT * INTO m FROM ml.mensagens x WHERE x.id = (SELECT max(y.id) FROM ml.mensagens y JOIN ml.contatos k ON k.id = y.contato_id
                                                                       WHERE y.id > v_antes AND y.direcao = 'entrada' AND k.numero_hmac = p_hmac_conversa); END IF;
  END IF;
  IF v_em >= now() - interval '24 hours' THEN RETURN r; END IF;
  -- Mais de 24 horas: a resposta fixa que entrou na fila não sai.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'pergunta_velha' WHERE contato_id = m.contato_id AND id > m.id AND direcao = 'saida' AND tipo = 'fixa' AND estado = 'na_fila';
  UPDATE ml.mensagens SET pendente_desde = NULL WHERE id = m.id;
  -- O que o 21 faria com a mensagem, sem a IA. Quem só um robô tinha atendido e agora escreveu deixa de ser "só robô"; a automática de novo, não.
  IF ml.so_robo_na_pessoa(m.contato_id) THEN v_robo := NOT ml.desmarcar_so_robo(m.contato_id); END IF;
  -- O "não" claro vale já, como na ml.gravar_resposta (DEC-515, DEC-524, trava 150), se o que a pessoa escreveu depois dele não o desfaz.
  IF NOT v_robo AND ml.e_contato_de_venda(m.contato_id) THEN
    v_resto := (SELECT string_agg(e.texto, '. ' ORDER BY e.criada_em, e.id) FROM ml.mensagens e
                WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.automatica IS NULL AND (e.criada_em, e.id) >= (m.criada_em, m.id));
    IF ml.disse_sem_interesse(v_resto) THEN
      PERFORM ml.aplicar_estado_de_venda(m.contato_id, 'sem_interesse', NULL);
      PERFORM ml.parar_pelo_nao(m.contato_id, 'sem_interesse');
      PERFORM ml.fechar_volta(m.contato_id, 'sem_interesse');
    END IF;
  END IF;
  -- Se a pessoa escreveu de novo há menos de 24 horas e essa já chegou, a IA responde a ela, com a conversa inteira.
  IF NOT v_robo AND (r->>'acao' IN ('ia', 'fixa') OR m.estado = 'sem_resposta_ia' OR r->>'aviso' = 'mensagem_depois_do_parecer'
      OR EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.contato_id = m.contato_id AND p.dito_em IS NULL))
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.direcao = 'entrada' AND y.id < m.id AND y.criada_em > m.criada_em
                       AND y.criada_em >= now() - interval '24 hours') THEN
    v_guardou := ml.guardar_para_o_jean(m.id, 'velha');
  END IF;
  -- Um aviso só: o de cada mensagem não sai, menos o pedido sobre os dados pessoais.
  RETURN CASE WHEN v_guardou AND r->>'aviso' IN ('quer_fechar', 'mensagem_depois_do_parecer') THEN r - 'aviso' ELSE r END || '{"acao": "nada"}';
END
$fn$;


-- A mensagem que já chegou com mais de 24 horas e espera o Jean: enquanto nada sair à pessoa depois do aviso guardado, nem o Jean marcar uma data, nenhum retorno sai,
-- porque ele passaria por cima do que ela escreveu. As que a DEC-557 guarda ao retomar uma missão seguem como estavam.
CREATE OR REPLACE FUNCTION ml.velha_espera_o_jean(p_contato bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.perguntas_ao_jean p JOIN ml.mensagens e ON e.id = p.mensagem_id AND e.chegou_em IS NOT NULL WHERE p.contato_id = p_contato AND p.motivo = 'velha'
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.tipo <> 'fixa' AND s.estado = 'enviada' AND s.enviada_em >= p.guardada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = p_contato AND r.retorno_marcado_em IS NOT NULL AND r.retorno_marcado_no >= p.guardada_em));
$fn$;

CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz; v_pedido timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  v_pedido := (SELECT p.para_em FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(r.contato_id));
  -- A mensagem antiga dela espera o Jean (DEC-606): sem data, até ele responder.
  IF NOT r.aberta OR r.retorno_base_em IS NULL OR ml.velha_espera_o_jean(r.contato_id) THEN
    v := NULL;
  -- O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327): na hora pedida.
  ELSIF v_pedido IS NOT NULL THEN
    v := v_pedido;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  -- O lead que chegou pelo site e ainda não respondeu (DEC-350, trava 109): como o contatado, sem retorno do CRM; a
  -- vez da entrada é a mensagem dela, e o fim vem 5 dias úteis depois.
  ELSIF r.etapa = 'contatado' OR (r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada')) THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.etapa = 'lead' AND r.retornos_feitos = 0 AND v_prev > 0 AND (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo' > r.retorno_base_em THEN
    v := (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  -- O 2º e o 3º da venda da RXSync (DEC-603): 6 e 14 dias depois da última conversa, com 3 e 6 dias, no mínimo, depois do anterior.
  ELSIF r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := GREATEST(r.retorno_base_em + CASE r.retornos_feitos WHEN 1 THEN interval '6 days' ELSE interval '14 days' END,
                  COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + CASE r.retornos_feitos WHEN 1 THEN interval '3 days' ELSE interval '6 days' END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  -- A data que o Jean marcou (DEC-569): vale ela. Se ela e a pessoa se falaram depois de ele marcar, o retorno também espera o
  -- intervalo da regra, e nunca sai antes da data dele. O que a própria pessoa pediu fica na hora pedida.
  IF v IS NOT NULL AND v_pedido IS NULL AND r.retorno_marcado_em IS NOT NULL AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := CASE WHEN r.retorno_base_em > r.retorno_marcado_no THEN GREATEST(v, r.retorno_marcado_em) ELSE r.retorno_marcado_em END;
  END IF;
  -- O 2º e o 3º, em dia útil, sem feriado. O 1º fica na data de sempre, e no feriado a ml.retorno_vale o segura.
  IF v_pedido IS NULL AND r.retorno_marcado_em IS NULL AND r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN v := ml.dia_de_retorno(v); END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      -- Na venda da RXSync (DEC-603): só em dia útil, sem feriado, e só enquanto é venda, menos na data que a pessoa ou o Jean escolheu.
      AND (r.tipo <> 'venda_rxsync' OR ((ml.data_do_retorno_escolhida(r.id) OR (ml.hoje_tem_retorno() AND NOT ml.ja_passou_da_venda(r.id)))
        -- Nunca com a conversa segurada, uma escalada aberta ou uma reunião por vir.
        AND k.segurada_em IS NULL AND k.pausado_em IS NULL AND (r.reuniao_em IS NULL OR r.reuniao_em <= now())
        AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando')
        -- Nunca junto de um texto aprovado que ainda vai sair (DEC-533).
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas q WHERE q.contato_id = k.id AND q.gatilho = 'texto.retorno' AND q.estado IN ('esperando', 'ativa'))
        -- O retorno que pode ter saído (o envio incerto) vale como saído por 6 dias: nunca dois seguidos.
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.retorno AND f.estado = 'retida' AND f.motivo = 'envio_incerto'
                          AND COALESCE(f.enviando_em, f.criada_em) > now() - interval '6 days')))
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- A mensagem antiga dela espera o Jean (DEC-606).
      AND NOT ml.velha_espera_o_jean(k.id)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;

CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  -- O que nunca pode sair, com o motivo (a ml.motivo_de_descarte, a mesma do comando do Jean; DEC-512).
  v_descartar := ml.motivo_de_descarte(m.id);
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- A cerca pausada pelo Jean (DEC-518, trava 153): a abertura, o retorno e o resto que é iniciativa dela esperam na
  -- fila; a resposta a quem escreveu e o recado do Jean seguem.
  IF mi.da_empresa AND ml.cerca_so_responde(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT ml.responde_a_quem_escreveu(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cerca_pausada');
  END IF;
  -- Quem escreveu antes de a abertura sair e já teve resposta dela (na pausa, isso leva dias): a abertura não sai mais.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.id > m.id AND s.estado IN ('na_fila', 'enviada')
                   AND ml.responde_a_quem_escreveu(s.id)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'ja_em_conversa' WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'ja_em_conversa');
  END IF;
  -- Só o agradecimento e a resposta a quem voltou depois da missão (DEC-178) chegam aqui com a missão encerrada; a
  -- resposta depois da missão não espera a missão (ela já acabou, ou o contato saiu dela), menos a pausa.
  -- A missão pausada segura também a resposta a quem saiu dela como "não atende".
  IF mi.estado = 'encerrada' OR (m.depois_da_missao AND mi.estado <> 'pausada') THEN NULL;
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  -- O agradecimento também (o do "esquecer", DEC-145).
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- O jean.tudo desligado segura tudo do papel 1 (a parte pessoal), menos a ordem do Jean (o recado e o agradecimento),
  -- como a pausa (DEC-308). Os papéis 2, 3 e 4 não passam por aqui.
  IF COALESCE(mi.marca, 'jean') = 'jean' AND COALESCE(mi.papel_negocio, CASE WHEN mi.papel = 'prospeccao' THEN 4 ELSE 1 END) = 1
     AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento') AND NOT ml.touch_point_ligado('jean.tudo') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'jean_parado');
  END IF;
  -- A prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140): desligado (ou o avx.tudo), a iniciativa
  -- dela (a abertura, o lote, o retorno) fica na fila; a resposta a quem escreveu, a ordem do Jean e a parte que
  -- continua uma mensagem seguem.
  IF mi.papel = 'prospeccao' AND mi.negocio = 'avx' AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
     AND NOT ml.continua_parte(m.id) AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'avx_prospeccao_desligada');
  END IF;
  -- O retorno que já estava na fila espera, enquanto a mensagem antiga da pessoa espera o Jean (DEC-606).
  IF (m.retorno OR m.iniciativa = 'retomada') AND ml.velha_espera_o_jean(k.id) THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'espera_o_jean'); END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): fica na fila até o próximo dia.
  IF ml.espera_o_dia(m.id) THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'dia_sem_iniciativa'); END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  -- A parte 2 ou 3 de uma mensagem cuja primeira já saiu (a abertura em duas, a resposta separada) continua o que
  -- começou: não espera de novo a janela nem o ritmo (DEC-195).
  -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) espera a janela, mesmo a quem já escreveu
  -- (DEC-277): ela entrou na fila na janela, mas a pausa ou o número fora podem tê-la segurado até a noite.
  IF (m.iniciativa IS NOT NULL OR NOT ml.sai_na_hora(m.id)) AND NOT ml.continua_parte(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) AND NOT ml.continua_parte(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    -- O retorno (DEC-182) segue o ritmo (o por dia e o intervalo), mas o "parar em" do ritmo só para as aberturas: o
    -- acompanhamento de quem se interessou precisa chegar a um fim (DEC-184).
    IF v_descartar = 'ritmo_parou' AND m.retorno THEN v_descartar := NULL; END IF;
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126), repartida entre as frentes (DEC-423): a primeira mensagem da
  -- empresa, sem cota no horário ou fora da vez da frente dela, volta ao fim da fila (o 22 marca a tentativa) e não prende
  -- as outras; a ml.reservar_envio conta de verdade, na hora de sair.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) AND ml.cota_do_horario_cheia(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cota_do_horario');
  END IF;
  -- A situação da clínica agora (DEC-530, trava 162), por último, para perguntar só do que vai sair. A que a IA escreveu e a
  -- situação desmente só sai da fila; a do lote, que o Jean aprovou, fica retida com o aviso (a ml.separar_abertura).
  v_descartar := ml.conferir_situacao(m.id);
  IF v_descartar = 'esperar' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'conferindo_situacao'); END IF;
  IF v_descartar IN ('desmente', 'texto') AND m.lote_id IS NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'situacao_desmente'
    WHERE (id = COALESCE(m.parte_de, m.id) OR parte_de = COALESCE(m.parte_de, m.id)) AND estado = 'na_fila';
    -- A que caiu pelo texto não gasta a vez.
    IF v_descartar = 'texto' THEN PERFORM ml.devolver_a_vez(m.id); END IF;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'situacao_desmente');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.guardar_para_o_jean(p_entrada bigint, p_motivo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c JOIN ml.mensagens m ON m.contato_id = c.id WHERE m.id = p_entrada AND m.direcao = 'entrada';
  -- Quem saiu, quem pediu para sair e a lista de quem ela não responde não viram aviso; a segurada e a pausada esperam a vez delas.
  IF NOT FOUND OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR (k.pausado_em IS NOT NULL AND p_motivo <> 'espera_jean')
     OR ml.pediu_silencio(k.numero_hmac) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE contato_id = k.id AND direcao = 'entrada' AND estado = 'sem_resposta_ia' AND id <= p_entrada;
  -- A mesma pergunta só volta ao aviso se o Jean a liberou depois dele.
  INSERT INTO ml.perguntas_ao_jean AS p (mensagem_id, contato_id, motivo) VALUES (p_entrada, k.id, p_motivo)
  ON CONFLICT (mensagem_id) DO UPDATE SET motivo = EXCLUDED.motivo, guardada_em = now(), dito_em = NULL
    WHERE p.dito_em < (SELECT max(x.liberada_em) FROM ml.escaladas x WHERE x.contato_id = p.contato_id);
  -- O retorno marcado sai do relógio até o Jean responder (DEC-606).
  IF ml.velha_espera_o_jean(k.id) THEN PERFORM ml.agendar_retorno(rl.id) FROM ml.relacoes rl WHERE rl.contato_id = k.id AND rl.aberta AND NOT rl.retornos_parados AND rl.retorno_em IS NOT NULL; END IF;
  RETURN true;
END
$fn$;

-- A mais antiga que chegou depois da mais nova (o WhatsApp entrega fora de ordem) não tira a vez dela, se ninguém respondeu entre as duas.
CREATE OR REPLACE FUNCTION ml.tratada_pela_fixa(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT s.direcao = 'saida' AND s.tipo = 'fixa'
                   FROM ml.mensagens e JOIN ml.mensagens s ON s.contato_id = e.contato_id AND s.id > e.id
                   WHERE e.id = p_mensagem AND s.parte_de IS NULL ORDER BY s.id LIMIT 1), false)
      OR EXISTS (SELECT 1 FROM ml.mensagens e JOIN ml.mensagens n ON n.contato_id = e.contato_id AND n.direcao = 'entrada' AND n.id < e.id AND n.criada_em > e.criada_em
                 WHERE e.id = p_mensagem AND e.chegou_em IS NOT NULL
                   AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.id > n.id AND s.id < e.id));
$fn$;

CREATE OR REPLACE FUNCTION ml.perguntas_para_avisar()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_todas bigint[]; v_vale bigint[]; v_velhas text; v_auto text; v_jean text; v_n integer; v_missao bigint; v_sep text;
BEGIN
  -- As aberturas e os retornos que ficaram velhos numa pausa (DEC-560): o aviso deles, e o próximo a sair, se o Jean disse pode.
  RETURN QUERY SELECT * FROM ml.textos_velhos_para_avisar();
  PERFORM ml.soltar_texto_velho();
  -- A que ainda espera o Jean fica, para o retorno não sair por cima dela (DEC-606).
  DELETE FROM ml.perguntas_ao_jean p WHERE p.dito_em < now() - interval '90 days' AND NOT ml.velha_espera_o_jean(p.contato_id);
  -- Espera 2 minutos sem outra, no máximo 10, para as retomadas seguidas virarem um aviso só.
  IF NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL HAVING max(p.guardada_em) <= now() - interval '2 minutes'
                    OR min(p.guardada_em) <= now() - interval '10 minutes') THEN RETURN; END IF;
  v_todas := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p WHERE p.dito_em IS NULL ORDER BY p.mensagem_id FOR UPDATE SKIP LOCKED);
  UPDATE ml.perguntas_ao_jean SET dito_em = now() WHERE mensagem_id = ANY (v_todas);
  -- Fora a que já se resolveu: a pessoa escreveu de novo (vale a mensagem nova), o Jean respondeu, algo saiu depois do aviso guardado, ou saiu da missão.
  v_vale := ARRAY(SELECT p.mensagem_id FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE p.mensagem_id = ANY (v_todas) AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- quem escreveu depois de a missão acabar também espera resposta
      AND (mi.estado <> 'encerrada' OR (SELECT d.depois_da_missao FROM ml.mensagens d WHERE d.id = p.mensagem_id))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.id > p.mensagem_id AND COALESCE(y.chegou_em, y.criada_em) >= p.guardada_em
                        AND ((y.direcao = 'entrada' AND y.automatica IS NULL) OR (y.direcao = 'saida' AND y.tipo <> 'fixa' AND y.estado IN ('na_fila', 'enviada'))))
      -- o "libera" dado depois de entrar na lista
      AND (p.motivo <> 'velha' OR ml.pergunta_velha(p.mensagem_id))
      AND (p.motivo <> 'espera_jean' OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando'))
      AND COALESCE(ml.jean_ja_respondeu(p.mensagem_id), '') NOT IN ('saiu', 'saindo'));
  v_n := cardinality(v_vale);
  IF v_n = 0 THEN RETURN; END IF;
  -- O nome e há quanto tempo, por missão quando são várias (com uma só, o 30 já diz qual); o 30 limpa o texto e corta o que passar.
  v_missao := (SELECT CASE WHEN count(DISTINCT k.missao_id) = 1 THEN max(k.missao_id) END FROM ml.perguntas_ao_jean p JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale));
  SELECT string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'velha'), string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'automatica'),
         string_agg(g.linha, '. ' ORDER BY g.nova DESC) FILTER (WHERE g.motivo = 'espera_jean')
    INTO v_velhas, v_auto, v_jean
  FROM (SELECT x.motivo, max(x.criada_em) AS nova, CASE WHEN v_missao IS NULL THEN COALESCE((SELECT upper(left(n.t, 1)) || substr(n.t, 2) FROM (SELECT ml.texto_do_aviso(replace(ml.nome_da_missao(x.missao_id), '.', ' '), 60) AS t) n), 'Uma missão') || ', ' ELSE '' END
          || string_agg(x.quem, ', ' ORDER BY x.criada_em DESC) AS linha
  FROM (SELECT p.motivo, k.missao_id, m.criada_em, COALESCE(NULLIF(ml.texto_do_aviso(replace(k.nome, ',', ' '), 40), ''), 'um contato') || ' ('
               || CASE WHEN m.criada_em < now() - interval '48 hours' THEN floor(extract(epoch FROM now() - m.criada_em) / 86400)::text || ' dias'
                       WHEN m.criada_em < now() - interval '24 hours' THEN '1 dia' ELSE 'hoje' END || ')' AS quem
        FROM ml.perguntas_ao_jean p JOIN ml.mensagens m ON m.id = p.mensagem_id JOIN ml.contatos k ON k.id = p.contato_id WHERE p.mensagem_id = ANY (v_vale)) x
        GROUP BY x.motivo, x.missao_id) g;
  v_sep := CASE WHEN v_missao IS NULL THEN '. ' ELSE ', ' END;
  RETURN QUERY SELECT v_vale[1], 'conferir_resposta'::text, NULL::text, NULL::text, 'perguntas_ao_jean ' || v_n || '. '
      || concat_ws('. ', 'Pergunta de mais de 24 horas' || v_sep || v_velhas, 'Só chegou uma resposta automática depois da pergunta' || v_sep || v_auto,
         'Já esperava a sua resposta' || v_sep || v_jean),
    v_missao, NULL::bigint, NULL::bigint;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.receber_depois_da_missao(p_contato bigint, p_pessoa text, p_texto text, p_tipo text,
                                                       p_citados text[], p_c jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k      ml.contatos;
  mi     ml.missoes;
  v_msg  bigint;
  v_fila bigint;
  v_fixa text;
  v_ja   boolean;
  v_pend boolean;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- O teto de respostas (DEC-115) vale aqui também.
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
    VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true);
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;
  -- O áudio é transcrito antes (o 20 chama de novo, com o texto).
  IF p_tipo = 'audio' AND p_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
  VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true) RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  v_ja := ml.ja_respondeu_depois(k.id);
  -- Uma mensagem anterior com algo novo (ou foto) que ainda espera a resposta, dos últimos 30 minutos: a execução dela
  -- para pela mais nova (mais_nova), então esta responde pelas duas, mesmo que seja só cortesia.
  v_pend := EXISTS (SELECT 1 FROM ml.mensagens x
                    WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.depois_da_missao AND x.id < v_msg
                      AND COALESCE(x.chegou_em, x.criada_em) > now() - interval '30 minutes'
                      AND NOT (x.texto IS NOT NULL AND ml.so_cortesia(x.texto)) AND NOT ml.tratada_pela_fixa(x.id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                                        AND s.depois_da_missao AND s.id > x.id));

  -- As palavras fixas de sempre (travas 4 e 5): é IA, para quem e o fechar, que vai ao Jean.
  IF (p_c->>'robo')::boolean THEN v_fixa := 'robo';
  ELSIF (p_c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (p_c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    v_fila := ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fila OR parte_de = v_fila;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN v_fixa = 'fechar' THEN 'quer_fechar' END);
  END IF;
  -- Depois da resposta dela (ou do agradecimento), a cortesia fica sem resposta e sem aviso. A foto vai à IA: pode ser
  -- um orçamento novo, que vai ao Jean.
  IF v_ja AND NOT v_pend AND p_texto IS NOT NULL AND ml.so_cortesia(p_texto) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'depois_da_missao', true);
END
$fn$;

-- A que chegou atrasada conta de quando chegou; a que já vai no aviso das perguntas antigas não vira outro.
CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]'; v_por jsonb; v_motivo text; g ml.estado_geral; v_teto boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  -- 1. Quem respondeu depois de pelo menos 1 hora sem escrever (DEC-353), agora com o porquê, quando ela não responde.
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND COALESCE(m.chegou_em, m.criada_em) > now() - interval '30 minutes'
      AND NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean pj WHERE pj.mensagem_id = m.id)
      -- A resposta automática da empresa não é resposta (DEC-500, trava 129): a marcada pelo 21 nunca conta; a que tem o
      -- texto pronto espera 3 minutos, o tempo de o 21 conferir (o silêncio e a conferência antes da IA).
      AND m.automatica IS NULL
      AND (ml.resposta_automatica(m.texto) IS NULL OR m.criada_em < now() - interval '3 minutes')
      -- A que chegou rápido demais na abertura espera 5 (DEC-515): o 21 só a confere depois do último balão.
      AND (m.criada_em < now() - interval '5 minutes' OR NOT ml.automatica_da_abertura(m.id))
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < COALESCE(m.chegou_em, m.criada_em))
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.automatica IS NULL
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT ml.pediu_silencio(k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    -- O porquê já foi dito: a mesma mensagem não vira um segundo aviso pela parte 2.
    UPDATE ml.contatos SET resposta_avisada_em = now(),
      sem_resposta_avisada_em = CASE WHEN v_por IS NOT NULL THEN now() ELSE sem_resposta_avisada_em END
    WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  -- 2. A mensagem que ficou sem resposta (DEC-419): a "sem resposta da IA" (a IA que falhou ou a missão pausada) e a do
  -- contato pausado ou da conversa segurada, que ninguém responde, depois de 1 minuto. Uma vez por contato a cada hora.
  -- Fica de fora: a IA parada e o teto de verba (já avisam o Jean, uma vez, e o 05 responde quando voltarem), o áudio
  -- ainda na transcrição (a resposta vem com ele), a mensagem que a resposta fixa atendeu, a que já tem resposta, a que
  -- abriu a escalada que espera ou veio antes dela (o aviso da escalada já saiu), quem saiu, o grupo, a lista do não, os
  -- bloqueados. Na empresa de agentes (DEC-518), só quando há um porquê (a conversa segurada, o contato ou a missão
  -- pausados, o freio), e nunca pela mensagem automática; o erro da IA continua com os alarmes dela.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_teto := COALESCE((SELECT vb.cortada IS NOT NULL FROM ml.verba vb WHERE vb.id), false);
  FOR x IN
    SELECT DISTINCT ON (k.id) k.id, k.missao_id, k.marca, k.nome, k.numero, m.estado AS estado_msg
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND COALESCE(m.chegou_em, m.criada_em) > now() - interval '30 minutes'
      AND NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean pj WHERE pj.mensagem_id = m.id)
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.tipo <> 'grupo'
      AND (k.sem_resposta_avisada_em IS NULL OR (k.sem_resposta_avisada_em < COALESCE(m.chegou_em, m.criada_em) AND k.sem_resposta_avisada_em < now() - interval '1 hour'))
      AND NOT ml.tratada_pela_fixa(m.id)
      AND m.id > COALESCE((SELECT max(e.mensagem_id) FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando'), 0)
      AND (NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
           OR (ml.por_que_nao_responde(k.id) IS NOT NULL AND m.automatica IS NULL AND NOT COALESCE(ml.so_texto_pronto(m.texto), false)))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id
                      AND s.estado IN ('na_fila', 'enviada', 'enviando'))
      AND NOT ml.pediu_silencio(k.numero_hmac)
      AND ((m.estado = 'sem_resposta_ia' AND NOT COALESCE(g.ia_parada, false) AND NOT v_teto
            AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes'))
           OR (m.estado = 'recebida' AND m.criada_em < now() - interval '1 minute'
               AND (k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL)))
    ORDER BY k.id, m.id DESC
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    v_motivo := COALESCE(v_por->>'parada', CASE WHEN x.estado_msg = 'sem_resposta_ia' THEN 'erro_da_ia' END);
    CONTINUE WHEN v_motivo IS NULL;
    UPDATE ml.contatos SET sem_resposta_avisada_em = now(), resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id, 'sem_resposta', true, 'parada', v_motivo)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  RETURN v;
END
$fn$;


-- ---------- 4. A negação do pedido de saída ----------
-- Só a negação clara, e só se o resto da mensagem não tem cheiro de saída: na dúvida, falso, e o pedido vale. A pontuação corta a frase ("Não, apague
-- meu número" é pedido). O "não" que pode ser a resposta "não," sem a vírgula ("nao apague meu numero", "nao quero sair") só é negação com algo antes
-- que o prenda à frase ("por favor", "mas") ou com interesse depois ("quero", "pode me chamar").
CREATE OR REPLACE FUNCTION ml.nega_a_saida(p_texto text)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s text; v_resto text; v_clara boolean;
  c_obj CONSTANT text := '((o |os )?(meu|meus) (numero|contato|telefone|cadastro|zap|whats|whatsapp|dados)|da lista|(da|dessa|desta|na|nessa|nesta|sua) lista)( (da|dessa|desta) (sua )?lista| (dai|daqui|do cadastro))?';
  c_inf CONSTANT text := '(apagar|tirar|remover|excluir|deletar|retirar|bloquear|descadastrar)';
  c_imp CONSTANT text := '(apague|apaguem|apaga|apagam|tire|tirem|tira|remova|removam|remove|exclua|excluam|exclui|delete|deletem|deleta|retire|retirem|bloqueie|bloqueiem|descadastre|descadastrem)';
BEGIN
  s := regexp_replace(ml.simplificar(p_texto), '[^a-z0-9 ]+', ' | ', 'g');
  s := ' ' || btrim(regexp_replace(s, ' +', ' ', 'g')) || ' ';
  -- Sem dúvida nenhuma: "não precisa (mais) apagar", "não é para tirar", "não precisa me tirar da lista".
  v_resto := regexp_replace(s, ' nao (precisa|precisam|precisava|e preciso|eh preciso|e necessario|eh necessario|ha necessidade|e para|e pra|eh para|eh pra)( mais| nem| voce| voces| vc| vcs)?( de)?( me)? '
                               || c_inf || ' ' || c_obj || ' ', ' ', 'g');
  v_clara := v_resto <> s;
  IF NOT v_clara THEN
    v_resto := regexp_replace(s, ' nao ((me )?' || c_imp || ' ' || c_obj || '|quero( que)?( me)? (' || c_inf || '|' || c_imp || ') ' || c_obj
                                 || '|quero (sair|ser removid[oa]|me descadastrar|parar de receber)( (dessa|desta|da|sua) lista| (as |suas |essas )?mensagens)?) ', ' ', 'g');
    IF v_resto = s THEN RETURN false; END IF;
    v_clara := s ~ ' ((por favor|pf|pfv|favor)( \|)?|mas|so|peco|peco que|entao) nao ' OR v_resto ~ ' ((quero|queria|gostaria de) (saber|ver|conhecer|continuar|receber|testar|conversar|entender|falar)|tenho interesse|gostei|pode(m)? (me )?(chamar|mandar|continuar|falar|enviar|ligar)|(me )?(chama|chame|manda|mande|liga|ligue) (amanha|depois|mais tarde|segunda|semana que vem)|guarda(e)?|guarde(m)?|salva|salve|mantenha(m)?|deixa (salvo|guardado|ai)) ';
    IF NOT v_clara THEN RETURN false; END IF;
  END IF;
  -- O "não" de resposta no começo e os "não" que não mudam nada saem; qualquer outro "não" é dúvida.
  v_resto := regexp_replace(v_resto, '^( \|)* nao \|', ' ');
  v_resto := regexp_replace(v_resto, ' (nao (tem|ha|vejo) problemas?|nao se preocupe|sem problemas?) ', ' ', 'g');
  RETURN v_resto !~ (' (nao|nem|nunca|pare|parem|parar|parou|sai|saia|saiam|saio|sair|chega|stop|unsubscribe|paz|sossego|spam|procon|processo|justica|lgpd|denuncia\w*|tir[aeo]\w*|remov\w*|retir\w*|exclu\w*|apag\w*|delet\w*'
                     || '|descadastr\w*|cancel\w*|bloque\w*|esquec\w*|encerr\w*|suspend\w*|interromp\w*|evit\w*|dispens\w*|incomod\w*|perturb\w*|desinteress\w*|sem interesse|sum(a|am|ir|iu)|deleta\w*) ')
     AND v_resto !~ ' para (com|de|por favor|\|) | para $';
END
$fn$;


-- A pontuação no fim ("apague meu número.") deixava um espaço a mais, e o pedido de saída escapava. As outras leituras ficam iguais.
CREATE OR REPLACE FUNCTION ml.conferir_entrada(p_texto text)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ' AS s, ' ' || btrim(regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g')) || ' ' AS sem_ponto)
  SELECT jsonb_build_object(
    -- A negação clara não é pedido de saída (DEC-606); na dúvida, é.
    'sair', (btrim(s) ~ '^(pare|para|parar|parem|sair|cancelar|cancela|remover|remove|stop|unsubscribe|chega|descadastr[a-z]*|nao quero mais|me deixa em paz|me deixe em paz|para com isso|me tira disso|me (tira|tire|remove|remova|exclua|exclui))( (por favor|pf|pfv|pfvr|obrigad[oa]|obg))*$'
      OR sem_ponto ~ ' (remova|remove|remover|tira|tire|tirar|exclua|excluir|exclui|apague|apaga|apagar|delete|deleta) (o )?meu (numero|contato|telefone|cadastro|zap|whats|whatsapp)( (dai|ai|daqui|dessa lista|desta lista|da lista|da sua lista|do cadastro|de voces|do seu cadastro|por favor|pf|pfv|obrigad[oa]))*( (nao tenho interesse|nao quero|chega|nao me (mande|mandem|chame) mais))? $'
      OR sem_ponto ~ ' (nao (quero|desejo) (mais )?(receber|mensagens?|mensagem|contato|ser (contatad[oa]|procurad[oa])|que (me )?(mande|mandem|chame|chamem|escreva|escrevam|procure|procurem|entre em contato|ligue))|parem? de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|para de (me )?(mandar|enviar|escrever|chamar|ligar|procurar)|parar de (me )?(mandar|enviar|escrever)|pare (de )?(me )?(incomodar|perturbar)|nao me (mande|mandem|envie|envia|manda|chame|chama|escreva|escreve|ligue|liga) mais|nao me (mande|mandem|envie|envia|manda|escreva|escreve) (mensagens?|mensagem|nada)|nao me (procure|procurem|perturbe|incomode|perturba|incomoda|escreva|escreve)|nunca mais (me )?(mande|mandem|envie|escreva|escrevam|chame)|nao (entre|entrem|entra) mais em contato|nao (me )?(contate|contatem|contacte)|nao autorizei (esse |este )?(contato|mensagens?)|(me )?tirar da lista|bloquei[ae] (o )?meu (numero|contato)|me (tira|tire|remove|remova|exclua|exclui|retire|retirem) (da|dessa|desta|daqui|dai|do)|me descadastr[a-z]*|descadastr[a-z]* (o )?meu (numero|contato)|(quero|queria) (me )?descadastrar|retire (o )?meu (contato|numero)|pode tirar (o )?meu (numero|contato)|nao quero ser incomodad[oa]|nao (entre|entrar) mais em contato|apaguem (os )?meus dados|esquece (o )?meu numero|exclu(a|am|ir|ao|sao|i)( d)?(os)? meus dados|exclusao dos meus dados|sair da lista|quero sair|quero ser removid[oa]|me deixa em paz|me deixe em paz|parar de receber (mensagens?|mensagem|essas mensagens|isso)|unsubscribe) '
      -- "Não mande mais" só no fim da frase ou com "nada", "mensagem", "isso" ("não mande mais que 3 fotos" não é saída).
      OR sem_ponto ~ ' nao (mande|manda|mandar|envie|envia|enviar|mandem|enviem|escreva|escrever) mais( (nada|mensagens?|mensagem|isso|aqui|pra mim|por favor|pf|obrigad[oa]))* $')
      AND NOT ml.nega_a_saida(p_texto),
    -- "É IA?": a pergunta dirigida a ela, e não a palavra solta ("a clínica já tem um chatbot", "como funciona a
    -- assistente virtual de vocês?"). O resto, a IA percebe (o sinal perguntou_se_e_ia, DEC-118).
    'robo', btrim(s) ~ '^(e |eh |isso e |isso eh |vc e |voce e |tu e )?(uma |um )?(robo|bot|chatbot|ia|humano|humana|chatgpt|gpt)( mesmo)?$'
      OR btrim(s) ~ '^(e |eh |isso e |isso eh |vc e |voce e |tu e )(uma |um )?(real|de verdade|gente|automatic[oa]|automatizad[oa]|maquina|pessoa|atendente|virtual|sistema|programa)( mesmo)?$'
      OR s ~ ' ((e|eh|isso e|isso eh) (uma |um )?(ia|robo|bot|gravacao|resposta automatica|mensagem automatica|atendimento automatico|assistente virtual)|(pessoa|gente|humano|humana) ou (robo|bot|ia|maquina)|(robo|bot|ia|maquina) ou (pessoa|gente|humano|humana)|falo com (um |uma )?(robo|bot|ia|maquina)|(isso e|isso eh|voce e|vc e|tu e) (um |uma )?(automatic[oa]|automatizad[oa]|maquina)|(e|eh) automatico isso|isso (e|eh) automatico|(e|eh) (uma |um )?atendente (mesmo|de verdade|real|humana?o?)|(voce e|vc e|vc eh|voce eh|tu e|tu eh) (o |a |uma |um )?(ia|robo|bot|chatbot|chatgpt|gpt|inteligencia artificial|assistente virtual|virtual|pessoa|humano|humana|gente|de verdade|maquina|gravacao|atendente|real|programa|sistema|automatic[oa])|(voce|vc|tu) (e|eh) (real|de verdade|gente|humano|humana)|(e|eh) (uma |um )?(humano|humana|gente de verdade)|(e|eh) (uma )?pessoa (que|quem) (responde|escreve|ta respondendo|esta respondendo)|tem (um |uma )?atendente (humano|humana|de verdade|real)|tem alguem ai|(e|eh) a maquina respondendo|pessoa de verdade|pessoa real|ser humano|gente de verdade|falando com (uma |um |a |o )?(pessoa|humano|gente|alguem de verdade|maquina|robo|bot|ia|atendente)|resposta automatica|mensagem automatica|atendimento automatico) ',
    -- "Pra quem é": a pergunta sobre ela e o pedido, e não "pra quem eu mando o projeto?".
    'para_quem', s ~ ' ((pra|para) quem (e|eh|seria|voce trabalha|vc trabalha)( o| a| esse| este| essa| esta)?( pedido| orcamento| servico| compra)? |(e|eh) (pra|para) quem |de qual empresa |qual (a )?empresa (voce|vc|de voces|voces) (e|eh|representa|trabalha)|que empresa (e|eh) (essa|voces)|de onde (voce|vc) (e|eh|fala)|cnpj|em nome de quem|quem (e|ta|esta) (falando|pedindo)|quem (e|eh) (voce|vc)|qual (seu|o seu) nome completo) ',
    -- Fechar e pagar: o pedido dirigido a ela, e não a proposta do fornecedor que fala de boleto, nota fiscal ou forma de
    -- pagamento (essa vai à IA, que lê o preço e as condições).
    'fechar', btrim(s) ~ '^(pode fechar|fechamos entao|fechamos)( (entao|sim|ja|pode|ok))*$'
      OR s ~ ' (pode fechar (o pedido|o negocio|o orcamento|com voces|com voce|entao|sim|ja)|vamos fechar|quero fechar|fechar (o )?(negocio|pedido|contrato)|fechado entao|manda (o )?(seu )?pix|me (passa|manda) (o )?(seu )?pix|chave pix|qual (o )?(seu )?pix|dados bancarios|conta bancaria|pagar agora|ja posso pagar|pra onde (eu )?(mando|faco) o pagamento) ')
  FROM t;
$fn$;
