-- 359_registro_da_copia.sql
-- O que é: o registro da cópia do banco e o aviso quando ela atrasa ou a prova da volta falha (DEC-624; travas 83 e 167).
--   1. ml.copia_banco: uma linha só, com o último sinal do contêiner maria-copia, a última cópia boa e a última prova da volta.
--   2. ml.copia_registrar: o que o contêiner chama (instalacao/copia.sh).
--   3. ml.copia_problema e ml.vigiar_copia: o 01, de hora em hora, abre o alarme "copia_com_problema" uma vez, e a volta é "copia_em_dia".
-- Sem nenhuma cópia feita, nada avisa: é o caso enquanto o contêiner não estiver ligado.
-- Recriadas, a partir da versão que vale: a ml.alarme_do_aviso (354) e a ml.vigiar_e_por_na_fila (334), cada uma só com a cópia a mais.
-- Quem usa: o contêiner maria-copia e o 01. Pode rodar de novo: sim. Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.copia_banco (
  id             boolean     PRIMARY KEY DEFAULT true CHECK (id),
  sinal_em       timestamptz NOT NULL DEFAULT now(),
  copia_em       timestamptz,
  falha          text        NOT NULL DEFAULT '' CHECK (falha IN ('', 'lista', 'espaco', 'copia_n8n', 'copia_ml')),
  prova_em       timestamptz,
  prova_falha_em timestamptz
);
COMMENT ON TABLE  ml.copia_banco IS 'A cópia do banco a cada 2 dias, pelo contêiner maria-copia: uma linha só, sem dado de contato (DEC-624). Vazia: o contêiner nunca rodou.';
COMMENT ON COLUMN ml.copia_banco.id IS 'Sempre verdadeiro: a linha é uma só.';
COMMENT ON COLUMN ml.copia_banco.sinal_em IS 'A última rodada do contêiner, de hora em hora. Dentro de uma cópia, é a hora em que ela começou.';
COMMENT ON COLUMN ml.copia_banco.copia_em IS 'A última cópia boa. Nulo: nenhuma ainda, e nada avisa.';
COMMENT ON COLUMN ml.copia_banco.falha IS 'Por que a última tentativa falhou: a lista de quem saiu, o espaço, o banco do n8n ou o ml. Vazio: deu certo.';
COMMENT ON COLUMN ml.copia_banco.prova_em IS 'A última vez que a cópia voltou num banco à parte.';
COMMENT ON COLUMN ml.copia_banco.prova_falha_em IS 'Desde quando a prova da volta falha. Nulo: a última passou.';

CREATE OR REPLACE FUNCTION ml.copia_registrar(p_fase text, p_falha text DEFAULT '')
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_fase IS NULL OR p_fase NOT IN ('sinal', 'boa', 'falha', 'prova_boa', 'prova_falha') THEN RAISE EXCEPTION 'ml.copia_registrar: fase desconhecida'; END IF;
  INSERT INTO ml.copia_banco (id) VALUES (true) ON CONFLICT (id) DO NOTHING;
  UPDATE ml.copia_banco SET sinal_em = now(),
    copia_em = CASE WHEN p_fase = 'boa' THEN now() ELSE copia_em END,
    falha = CASE p_fase WHEN 'boa' THEN '' WHEN 'falha' THEN p_falha ELSE falha END,
    prova_em = CASE WHEN p_fase = 'prova_boa' THEN now() ELSE prova_em END,
    prova_falha_em = CASE p_fase WHEN 'prova_boa' THEN NULL WHEN 'prova_falha' THEN COALESCE(prova_falha_em, now()) ELSE prova_falha_em END
  WHERE id;
END
$fn$;
COMMENT ON FUNCTION ml.copia_registrar(text, text) IS 'O contêiner maria-copia conta como foi: sinal (rodou), boa, falha (com o motivo da lista), prova_boa ou prova_falha (DEC-624).';
REVOKE ALL ON FUNCTION ml.copia_registrar(text, text) FROM PUBLIC;

-- O problema de agora, em texto fixo para o 30, ou nulo. A cópia é a cada 2 dias: 60 horas é atraso. O contêiner roda de hora em hora: 6 horas
-- sem sinal, parou. O banco que sobrou de uma volta tem dado de contato: passou de 7 dias, avisa. O nome
-- com uma data que não existe é ignorado: um erro aqui pararia a vigilância inteira do 01.
CREATE OR REPLACE FUNCTION ml.copia_problema(p_agora timestamptz DEFAULT now())
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN c.sinal_em < p_agora - interval '6 hours' THEN 'parou'
    WHEN c.copia_em < p_agora - interval '60 hours' THEN 'atrasada'
    WHEN c.prova_falha_em IS NOT NULL THEN 'prova'
    WHEN EXISTS (SELECT 1 FROM pg_database d,
                   LATERAL (SELECT regexp_replace(right(d.datname, 14), '^(....)(..)(..)(..)(..)(..)$', '\1-\2-\3 \4:\5:\6') AS quando) v WHERE CASE WHEN d.datname ~ '^ml_(antes|volta)_[0-9]{14}$' AND pg_input_is_valid(v.quando, 'timestamp')
                   THEN v.quando::timestamp AT TIME ZONE 'UTC' < p_agora - interval '7 days' END) THEN 'sobrou'
  END || to_char(c.copia_em AT TIME ZONE 'America/Sao_Paulo', ' DDMM HH24MI') || CASE WHEN c.falha <> '' THEN ' ' || c.falha ELSE '' END
  FROM ml.copia_banco c WHERE c.id AND c.copia_em IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.copia_problema(timestamptz) IS 'O problema da cópia do banco (parou, atrasada, prova ou sobrou), com o dia da última boa e o motivo; nulo em dia ou antes da primeira cópia (DEC-624).';
REVOKE ALL ON FUNCTION ml.copia_problema(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_copia(p_agora timestamptz DEFAULT now())
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := ml.copia_problema(p_agora); v_aberto boolean := EXISTS (SELECT 1 FROM ml.alarmes x WHERE x.chave = 'copia' AND x.voltou_em IS NULL);
BEGIN
  -- Pode esperar a manhã: de 21h às 8h, fica para depois.
  IF extract(hour FROM p_agora AT TIME ZONE 'America/Sao_Paulo') NOT BETWEEN 8 AND 20 THEN RETURN v; END IF;
  IF v IS NOT NULL AND NOT v_aberto THEN PERFORM ml.por_na_fila('copia_com_problema', v); END IF;
  -- A volta só com a cópia em dia de verdade; a linha apagada, com o contêiner tirado de propósito, também encerra.
  IF v IS NULL AND v_aberto THEN PERFORM ml.por_na_fila('copia_em_dia', ''); END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_copia(timestamptz) IS 'Workflow 01, de hora em hora, pela ml.vigiar_e_por_na_fila: avisa o Jean, uma vez, do problema na cópia do banco, e outra quando ela fica em dia (DEC-624, travas 83 e 167).';
REVOKE ALL ON FUNCTION ml.vigiar_copia(timestamptz) FROM PUBLIC;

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
    -- A cópia do banco (DEC-624): atrasou, o contêiner parou, a prova da volta falhou ou sobrou um banco de uma volta.
    WHEN p_evento = 'copia_com_problema' THEN '{"chave": "copia", "fase": "abre"}'
    WHEN p_evento = 'copia_em_dia'       THEN '{"chave": "copia", "fase": "fecha"}'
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
      THEN '{"fase": "uma_vez"}' END;
$fn$;

CREATE OR REPLACE FUNCTION ml.vigiar_e_por_na_fila()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  PERFORM ml.vigiar_textos_publicados();
  PERFORM ml.vigiar_copia();
  -- Tudo o que ela marca como avisado entra na fila na mesma gravação: se o 30 falhar, não se perde.
  FOR x IN SELECT v.evento AS ev, v.detalhe AS det FROM ml.vigiar_falhas_e_comandos() v LOOP
    IF (ml.rota_com_fila(x.ev, x.det)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    evento := x.ev; detalhe := x.det; RETURN NEXT;
  END LOOP;
END
$fn$;
