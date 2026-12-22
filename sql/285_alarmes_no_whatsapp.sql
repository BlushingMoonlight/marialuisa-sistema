-- 285_alarmes_no_whatsapp.sql — O alarme do sistema chega ao Jean por e-mail e pelo WhatsApp, uma vez, e outra quando volta;
-- a falha técnica que se resolve sozinha fica só no registro técnico (DEC-536, trava 167; decisão do Jean em 22/12/2026).
--
-- Quem usa: o 30 ("Ler o nome da missão", ml.alarmes_da_volta, e "Ver o canal", ml.rota_do_aviso), o 01 (de hora em hora,
--   ml.alarmes_que_voltaram) e o 34 (ml.vigiar_acoes, as rotinas do GitHub).
-- Pode rodar de novo: sim (CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE; o acerto do fim só grava o que falta).
-- O que é:
--   - ml.alarmes: cada alarme aberto, para avisar uma vez e dizer quando voltou.
--   - ml.alarmes_guardados: o alarme que tocou com o número dela fora do ar: o e-mail vai na hora, e o WhatsApp quando voltar.
--   - ml.envios_a_avisar: as mensagens que não saíram, ou podem não ter saído, à espera de virar um aviso só (o 22).
--   - ml.alarme_do_aviso: a lista fechada dos alarmes, e se o aviso abre, fecha ou é de uma vez só.
--   - ml.rota_do_aviso: por onde cada aviso vai. O que não é alarme nem coisa técnica segue como antes.
-- Apaga dado: não no ar. Daqui em diante, o alarme que voltou há mais de 90 dias e o guardado já dito há 30 saem sozinhos.
-- Muda dado de produção: abre em ml.alarmes o que já está parado na hora do Merge, para a volta ser avisada.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.alarmes (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  chave     text        NOT NULL CHECK (length(chave) BETWEEN 1 AND 160),
  evento    text        NOT NULL CHECK (evento ~ '^[a-z_0-9]{1,40}$'),
  aberto_em timestamptz NOT NULL DEFAULT now(),
  vezes     integer     NOT NULL DEFAULT 1 CHECK (vezes >= 1),
  voltou_em timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS alarmes_um_aberto ON ml.alarmes (chave) WHERE voltou_em IS NULL;
COMMENT ON TABLE  ml.alarmes IS 'Os alarmes do sistema avisados ao Jean (DEC-536, trava 167): um aberto por chave, avisado uma vez, e outra quando volta. Só nomes fixos, nunca dado de contato. O que voltou sai em 90 dias.';
COMMENT ON COLUMN ml.alarmes.chave IS 'O problema: numero, ia_parada, ia_reserva, teto, agenda, falha:workflow (tipo) ou acao:nome.';
COMMENT ON COLUMN ml.alarmes.evento IS 'O evento do 30 que abriu.';
COMMENT ON COLUMN ml.alarmes.aberto_em IS 'Quando foi avisado.';
COMMENT ON COLUMN ml.alarmes.vezes IS 'Quantas vezes tocou enquanto estava aberto; só a primeira avisa.';
COMMENT ON COLUMN ml.alarmes.voltou_em IS 'Quando voltou; vazio, está aberto.';

CREATE TABLE IF NOT EXISTS ml.alarmes_guardados (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  evento    text        NOT NULL CHECK (evento ~ '^[a-z_0-9]{1,40}$'),
  criado_em timestamptz NOT NULL DEFAULT now(),
  dito_em   timestamptz
);
COMMENT ON TABLE  ml.alarmes_guardados IS 'O alarme que tocou com o número dela fora do ar (DEC-536): o e-mail foi na hora, e o WhatsApp vai junto do aviso de que o número voltou. Só o evento.';
COMMENT ON COLUMN ml.alarmes_guardados.evento IS 'O evento do 30.';
COMMENT ON COLUMN ml.alarmes_guardados.criado_em IS 'Quando tocou.';
COMMENT ON COLUMN ml.alarmes_guardados.dito_em IS 'Quando foi dito no WhatsApp.';

CREATE TABLE IF NOT EXISTS ml.envios_a_avisar (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  evento    text        NOT NULL CHECK (evento IN ('envio_incerto', 'falha_no_envio')),
  missao_id bigint,
  criado_em timestamptz NOT NULL DEFAULT now(),
  dito_em   timestamptz
);
COMMENT ON TABLE  ml.envios_a_avisar IS 'As mensagens que não saíram, ou podem não ter saído, à espera do aviso ao Jean, que junta as da sequência num só (DEC-536). Sem contato nem texto.';
COMMENT ON COLUMN ml.envios_a_avisar.evento IS 'envio_incerto (pode ter saído) ou falha_no_envio (o WhatsApp recusou 3 vezes).';
COMMENT ON COLUMN ml.envios_a_avisar.missao_id IS 'A missão da mensagem, só para o aviso dizer o nome dela.';
COMMENT ON COLUMN ml.envios_a_avisar.criado_em IS 'Quando aconteceu.';
COMMENT ON COLUMN ml.envios_a_avisar.dito_em IS 'Quando entrou num aviso; vazio, espera.';

-- ---------- 2. A lista dos alarmes ----------
CREATE OR REPLACE FUNCTION ml.alarme_do_aviso(p_evento text, p_detalhe text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento = 'numero_caiu'   THEN '{"chave": "numero", "fase": "abre"}'::jsonb
    WHEN p_evento = 'numero_voltou' THEN '{"chave": "numero", "fase": "fecha"}'
    WHEN p_evento = 'ia_parada'     THEN '{"chave": "ia_parada", "fase": "abre"}'
    WHEN p_evento = 'ia_destravou'  THEN '{"chave": "ia_parada", "fase": "fecha"}'
    WHEN p_evento = 'ia_reserva'    THEN '{"chave": "ia_reserva", "fase": "abre"}'
    WHEN p_evento = 'ia_voltou'     THEN '{"chave": "ia_reserva", "fase": "fecha"}'
    WHEN p_evento IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_evento, 'fase', 'abre')
    WHEN p_evento = 'teto_voltou' AND p_detalhe IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_detalhe, 'fase', 'fecha')
    WHEN p_evento = 'agenda_sem_ler' THEN '{"chave": "agenda", "fase": "abre"}'
    WHEN p_evento = 'agenda_voltou'  THEN '{"chave": "agenda", "fase": "fecha"}'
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
COMMENT ON FUNCTION ml.alarme_do_aviso(text, text) IS 'O aviso é um alarme (DEC-536, trava 167)? A chave do problema e se abre, fecha ou é de uma vez só; vazio, não é alarme.';

-- ---------- 3. Por onde vai ----------
CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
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
  IF v_canal = 'whatsapp' THEN
    IF p_evento = 'numero_voltou' THEN UPDATE ml.alarmes_guardados SET dito_em = now() WHERE dito_em IS NULL; END IF;
  ELSIF p_evento <> 'numero_caiu' THEN
    -- O número dela fora do ar: o e-mail agora, e o WhatsApp junto do "o número voltou".
    INSERT INTO ml.alarmes_guardados (evento) SELECT p_evento FROM generate_series(1, LEAST(GREATEST(v_juntos, 1), 500));
  END IF;
  RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
END
$fn$;
COMMENT ON FUNCTION ml.rota_do_aviso(text, text, bigint) IS 'Workflow 30: por onde o aviso vai (DEC-536, trava 167): o alarme, por e-mail e WhatsApp, uma vez, e outra quando volta; a falha técnica isolada, só no registro; o resto, como antes. Com o número fora, o e-mail na hora e o WhatsApp na volta.';

CREATE OR REPLACE FUNCTION ml.envios_para_avisar(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, missao_id bigint, detalhe text)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A sequência acabou (2 minutos sem outra) ou já dura 10 minutos. O nome da missão só quando é uma só.
  WITH hora AS (SELECT 1 FROM ml.envios_a_avisar x WHERE x.dito_em IS NULL
                HAVING max(x.criado_em) <= p_agora - interval '2 minutes' OR min(x.criado_em) <= p_agora - interval '10 minutes'),
  ditas AS (UPDATE ml.envios_a_avisar x SET dito_em = now() WHERE x.dito_em IS NULL AND EXISTS (SELECT 1 FROM hora) RETURNING x.evento, x.missao_id)
  SELECT CASE WHEN count(*) FILTER (WHERE d.evento = 'envio_incerto') > 0 THEN 'envio_incerto' ELSE 'falha_no_envio' END,
    CASE WHEN count(DISTINCT COALESCE(d.missao_id, 0)) = 1 THEN min(d.missao_id) END,
    'juntos ' || count(*) FILTER (WHERE d.evento = 'envio_incerto') || ' ' || count(*) FILTER (WHERE d.evento = 'falha_no_envio')
  FROM ditas d HAVING count(*) > 0;
$fn$;
COMMENT ON FUNCTION ml.envios_para_avisar(timestamptz) IS 'Workflow 22, a cada rodada (DEC-536): as mensagens que não saíram, ou podem não ter saído, em sequência, num aviso só, com a quantidade de cada tipo.';

CREATE OR REPLACE FUNCTION ml.alarmes_da_volta(p_evento text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Quando o número caiu e o que tocou enquanto ele estava fora, só o evento e a hora. Antes da ml.rota_do_aviso, que marca.
  SELECT CASE WHEN p_evento = 'numero_voltou' THEN jsonb_strip_nulls(jsonb_build_object(
    'caiu', (SELECT ml.quando_foi(x.aberto_em) || ' às ' || to_char(x.aberto_em AT TIME ZONE 'America/Sao_Paulo', 'HH24"h"MI')
             FROM ml.alarmes x WHERE x.chave = 'numero' AND x.voltou_em IS NULL),
    'guardados', (SELECT jsonb_agg(jsonb_build_object('evento', g.evento, 'n', g.n) ORDER BY g.primeiro)
                  FROM (SELECT evento, count(*) AS n, min(id) AS primeiro FROM ml.alarmes_guardados WHERE dito_em IS NULL GROUP BY evento) g))) END;
$fn$;
COMMENT ON FUNCTION ml.alarmes_da_volta(text) IS 'Workflow 30, no "o número voltou" (DEC-536): quando ele caiu e os alarmes que só foram por e-mail nesse tempo.';

-- ---------- 4. O que voltou sem ninguém avisar ----------
CREATE OR REPLACE FUNCTION ml.alarmes_que_voltaram(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Só de dia: o teto do dia volta à meia-noite, e ninguém precisa do aviso a essa hora. O 30 fecha o alarme.
  IF extract(hour FROM p_agora AT TIME ZONE 'America/Sao_Paulo') NOT BETWEEN 7 AND 21 THEN RETURN; END IF;
  RETURN QUERY SELECT 'teto_voltou'::text, x.chave FROM ml.alarmes x
    WHERE x.chave IN ('teto_do_dia', 'teto_do_mes') AND x.voltou_em IS NULL AND ml.verba_conta()->>'corta' IS NULL;
  RETURN QUERY SELECT 'agenda_voltou'::text, ''::text FROM ml.alarmes x JOIN ml.agenda_leitura l ON l.id = 1
    WHERE x.chave = 'agenda' AND x.voltou_em IS NULL AND l.lido_em > x.aberto_em;
END
$fn$;
COMMENT ON FUNCTION ml.alarmes_que_voltaram(timestamptz) IS 'Workflow 01, de hora em hora (DEC-536): o teto de verba e a agenda que voltaram, para o aviso da volta.';

-- ---------- 5. As rotinas do GitHub ----------
CREATE OR REPLACE FUNCTION ml.vigiar_acoes(p_acoes jsonb)
RETURNS TABLE (evento text, detalhe text)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Cada rotina, com a última rodada e, se falhou, desde quando falha e quantas seguidas. Não voltou sozinha: 45 minutos ou
  -- mais de falha e, no vigia e na conferência do ar (que rodam várias vezes por dia), 2 falhas seguidas ou mais. A
  -- volta só da que já foi avisada (o 30 abre e fecha o alarme).
  SELECT CASE WHEN x.ok = 'true' THEN 'acao_voltou' ELSE 'acao_falhou' END, x.nome
  FROM (SELECT i->>'nome' AS nome, i->>'ok' AS ok, i->>'desde' AS desde, i->>'seguidas' AS seguidas
        FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_acoes) = 'array' THEN p_acoes ELSE '[]'::jsonb END) i) x
  WHERE x.nome IN ('backup', 'publicar', 'vigiar', 'no-ar')
    AND CASE WHEN x.ok = 'true' THEN EXISTS (SELECT 1 FROM ml.alarmes a WHERE a.chave = 'acao:' || x.nome AND a.voltou_em IS NULL)
             WHEN x.ok = 'false' AND x.desde ~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
               THEN x.desde::timestamptz <= now() - interval '45 minutes'
                    AND (x.nome NOT IN ('vigiar', 'no-ar') OR COALESCE(x.seguidas, '') ~ '^([2-9]|[1-9][0-9]{1,3})$')
                    AND NOT EXISTS (SELECT 1 FROM ml.alarmes a WHERE a.chave = 'acao:' || x.nome AND a.voltou_em IS NULL)
             ELSE false END;
$fn$;
COMMENT ON FUNCTION ml.vigiar_acoes(jsonb) IS 'Workflow 34 (DEC-536): a cópia, a publicação, o vigia e a conferência do ar que falharam e não voltaram sozinhas em 45 minutos, e as que voltaram depois de avisadas.';

-- ---------- 6. O que já estava parado no Merge ----------
INSERT INTO ml.alarmes (chave, evento) SELECT 'numero', 'numero_caiu' FROM ml.estado_geral WHERE id AND NOT numero_no_ar AND numero_conferido_em IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO ml.alarmes (chave, evento) SELECT 'ia_parada', 'ia_parada' FROM ml.estado_geral WHERE id AND ia_parada ON CONFLICT DO NOTHING;
INSERT INTO ml.alarmes (chave, evento) SELECT 'ia_reserva', 'ia_reserva' FROM ml.estado_geral WHERE id AND ia_reserva ON CONFLICT DO NOTHING;
INSERT INTO ml.alarmes (chave, evento)
SELECT DISTINCT left(ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')'), 160), 'falha' FROM ml.falhas f
WHERE f.resolvida_em IS NULL AND f.workflow_nome NOT LIKE '30 - %'
  AND ml.aviso_nos_dois('falha', f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END)
ON CONFLICT DO NOTHING;

REVOKE ALL ON FUNCTION ml.alarme_do_aviso(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.rota_do_aviso(text, text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.envios_para_avisar(timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.alarmes_da_volta(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.alarmes_que_voltaram(timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.vigiar_acoes(jsonb) FROM PUBLIC;
