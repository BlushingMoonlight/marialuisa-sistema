-- 289_falha_por_no_e_texto_na_hora.sql — A falha que pode ter deixado alguém para trás tem uma linha por nó, e o texto aprovado que
-- já está na fila é conferido de novo na hora de sair (DEC-540; travas 125, 158, 163, 165 e 167).
-- Quem usa: o 01 (ml.registrar_falha, ml.regra_que_fecha, ml.falhas_para_avisar), o 30 (ml.rota_do_aviso, ml.desviar_tecnico, ml.como_fechou) e o 22 (ml.reservar_envio).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só a chave das falhas, dos alarmes e do registro técnico abertos, sem aviso nenhum.
-- O que é:
--   1. A falha com efeito (ml.efeito_da_falha) se separa pelo nó (ml.falhas.chave_no), também no alarme e no registro técnico: um
--      contato perdido no 98 com a falha da IA aberta avisa, e a volta de uma não fecha a outra. A técnica segue uma por workflow e tipo.
--      O aviso delas, e o da volta, junta as que vêm em sequência (ml.falhas_a_avisar), como o dos envios (sql/285).
--   2. O texto aprovado (sql/280, 281, 282 e 288) na fila: se a pessoa, ou alguém daqui, escreveu depois de ele entrar, não sai, e a
--      vez volta à ml.textos_fixos_a_enfileirar, que espera ou encerra pela regra de cada texto. A resposta a quem escreve não muda.
-- Funções recriadas a partir da última versão: chave_da_falha e desviar_tecnico (268), registrar_falha, regra_que_fecha e
--   como_fechou (287), rota_do_aviso (285) e reservar_envio (270).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A falha com efeito, uma por nó ----------
ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS chave_no text NOT NULL DEFAULT '';
COMMENT ON COLUMN ml.falhas.chave_no IS 'O que separa a falha com efeito das outras do mesmo workflow e tipo: o nó, ou "(sem nó)"; vazio na técnica (DEC-540).';

CREATE OR REPLACE FUNCTION ml.chave_do_no(p_workflow text, p_no text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.efeito_da_falha(p_workflow || ' (x) no nó ' || COALESCE(p_no, '')) IS NULL THEN '' ELSE COALESCE(NULLIF(p_no, ''), '(sem nó)') END;
$fn$;
COMMENT ON FUNCTION ml.chave_do_no(text, text) IS 'A ml.falhas.chave_no de uma falha: o nó na que pode ter deixado alguém para trás, vazio na técnica (DEC-540, trava 125).';
REVOKE ALL ON FUNCTION ml.chave_do_no(text, text) FROM PUBLIC;

UPDATE ml.falhas SET chave_no = ml.chave_do_no(workflow_nome, no)
WHERE chave_no = '' AND (resolvida_em IS NULL OR resolvida_em > now() - interval '24 hours') AND ml.chave_do_no(workflow_nome, no) <> '';
DROP INDEX IF EXISTS ml.falhas_aberta_unica;
CREATE UNIQUE INDEX falhas_aberta_unica ON ml.falhas (workflow_nome, tipo, chave_no) WHERE resolvida_em IS NULL;

CREATE OR REPLACE FUNCTION ml.chave_da_falha(p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.efeito_da_falha(p_detalhe) IS NULL THEN 'falha:' || left(base, 150)
              ELSE 'falha:' || left(base, 95) || ' no nó ' || left(COALESCE(NULLIF(btrim(no), ''), '(sem nó)'), 50) END
  FROM (SELECT COALESCE(substring(p_detalhe from '^(.*?\([^()]+\))(?=(?: [0-9]+ vezes)?(?:,? no nó .*)?$)'), p_detalhe, '') AS base,
               substring(p_detalhe from '\)(?: [0-9]+ vezes)?,? no nó (.*)$') AS no) d;
$fn$;
COMMENT ON FUNCTION ml.chave_da_falha(text) IS 'A chave da falha no ml.registro_tecnico e no ml.alarmes: "falha:" com o workflow e o tipo do erro, sem as vezes, para o lembrete somar e a volta fechar a mesma linha (DEC-519); na que pode ter deixado alguém para trás, também o nó (DEC-540).';
REVOKE ALL ON FUNCTION ml.chave_da_falha(text) FROM PUBLIC;

-- O alarme e a linha técnica já abertos seguem com a falha deles, para a volta os achar.
UPDATE ml.alarmes a SET chave = f.nova
FROM (SELECT 'falha:' || left(workflow_nome || ' (' || tipo || ')', 150) AS velha, ml.chave_da_falha(workflow_nome || ' (' || tipo || ')' || CASE WHEN no <> '' THEN ' no nó ' || no ELSE '' END) AS nova
      FROM ml.falhas WHERE resolvida_em IS NULL AND chave_no <> '') f
WHERE a.voltou_em IS NULL AND a.chave = f.velha AND NOT EXISTS (SELECT 1 FROM ml.alarmes b WHERE b.chave = f.nova AND b.voltou_em IS NULL);
UPDATE ml.registro_tecnico a SET chave = f.nova
FROM (SELECT 'falha:' || left(workflow_nome || ' (' || tipo || ')', 150) AS velha, ml.chave_da_falha(workflow_nome || ' (' || tipo || ')' || CASE WHEN no <> '' THEN ' no nó ' || no ELSE '' END) AS nova
      FROM ml.falhas WHERE resolvida_em IS NULL AND chave_no <> '') f
WHERE a.resolvido_em IS NULL AND a.chave = f.velha AND NOT EXISTS (SELECT 1 FROM ml.registro_tecnico b WHERE b.chave = f.nova AND b.resolvido_em IS NULL);

CREATE OR REPLACE FUNCTION ml.regra_que_fecha(f ml.falhas)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN f.sucessos_seguidos >= 1 AND f.ultima_em <= now() - interval '24 hours' THEN 'caminho'
    -- A que pode ter deixado alguém para trás: só pelo caminho dela, e sem abrir e fechar várias vezes no mesmo dia.
    WHEN x.efeito THEN
      CASE WHEN f.sucessos_seguidos >= 3 AND f.ultima_em <= now() - CASE
             WHEN EXISTS (SELECT 1 FROM ml.falhas a WHERE a.workflow_nome = f.workflow_nome AND a.tipo = f.tipo AND a.chave_no = f.chave_no AND a.id <> f.id
                            AND a.resolvida_em > now() - interval '24 hours') THEN interval '24 hours' ELSE interval '1 hour' END THEN 'caminho' END
    WHEN f.sucessos_seguidos >= 3 THEN 'caminho'
    WHEN f.sucesso_workflow_em > f.ultima_em THEN CASE WHEN f.ultima_em <= now() - GREATEST(interval '8 days', x.dobro) THEN 'outro_caminho' END
    WHEN f.workflow_nome ~ '^(07|08|18|84) - ' THEN CASE WHEN f.ultima_em <= now() - GREATEST(interval '48 hours', x.dobro) THEN 'sem_sinal' END
  END
  -- O dobro do intervalo médio entre as repetições: a que falha toda semana não fecha entre uma falha e outra.
  FROM (SELECT CASE WHEN f.vezes > 1 THEN (f.ultima_em - f.primeira_em) * 2 / (f.vezes - 1) ELSE interval '0' END AS dobro,
               ml.efeito_da_falha(f.workflow_nome || ' (x) no nó ' || f.no) IS NOT NULL AS efeito) x;
$fn$;
COMMENT ON FUNCTION ml.regra_que_fecha(ml.falhas) IS 'Por qual regra a falha aberta fecha agora (DEC-538, trava 125), ou vazio: caminho, outro_caminho (só a técnica) ou sem_sinal (07, 08, 18 e 84).';
REVOKE ALL ON FUNCTION ml.regra_que_fecha(ml.falhas) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_fechou(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_evento = 'falha_voltou' THEN (
    SELECT f.fechada_por FROM ml.falhas f
    WHERE f.resolvida_em > now() - interval '1 hour' AND ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END) = ml.chave_da_falha(p_detalhe)
    ORDER BY f.resolvida_em DESC, f.id DESC LIMIT 1) END;
$fn$;
COMMENT ON FUNCTION ml.como_fechou(text, text) IS 'Workflow 30, no "voltou": por qual regra a ml.vigiar_falhas_e_comandos fechou a falha, para o texto dizer só o que aconteceu (DEC-538).';
REVOKE ALL ON FUNCTION ml.como_fechou(text, text) FROM PUBLIC;

-- ---------- 1b. As falhas em sequência, num aviso só ----------
CREATE TABLE IF NOT EXISTS ml.falhas_a_avisar (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  evento    text        NOT NULL CHECK (evento IN ('falha', 'falha_voltou')),
  detalhe   text        NOT NULL CHECK (length(detalhe) <= 300),
  fechou    text,
  criado_em timestamptz NOT NULL DEFAULT now(),
  dito_em   timestamptz
);
COMMENT ON TABLE  ml.falhas_a_avisar IS 'As falhas que podem ter deixado alguém para trás, e as que voltaram, à espera do aviso ao Jean, que junta as da sequência num só (DEC-540, trava 167). Sem dado de terceiro.';
COMMENT ON COLUMN ml.falhas_a_avisar.id IS 'O número da linha.';
COMMENT ON COLUMN ml.falhas_a_avisar.evento IS 'falha (a nova) ou falha_voltou (a que se resolveu).';
COMMENT ON COLUMN ml.falhas_a_avisar.detalhe IS 'O workflow, o tipo do erro e o nó, como no aviso; nunca a mensagem do erro.';
COMMENT ON COLUMN ml.falhas_a_avisar.fechou IS 'Na que voltou, por qual regra fechou (ml.falhas.fechada_por).';
COMMENT ON COLUMN ml.falhas_a_avisar.criado_em IS 'Quando aconteceu.';
COMMENT ON COLUMN ml.falhas_a_avisar.dito_em IS 'Quando entrou num aviso; vazio, espera.';

CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.falhas_para_avisar) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  IF (p_evento IN ('falha', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    IF v_canal <> 'whatsapp' THEN INSERT INTO ml.alarmes_guardados (evento) VALUES (p_evento); END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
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
  -- A falha e a volta esperam as outras da sequência e saem num aviso só, pelo 01 (ml.falhas_para_avisar, DEC-540).
  IF p_evento IN ('falha', 'falha_voltou') THEN
    INSERT INTO ml.falhas_a_avisar (evento, detalhe, fechou) VALUES (p_evento, left(COALESCE(p_detalhe, ''), 300), ml.como_fechou(p_evento, p_detalhe));
    DELETE FROM ml.falhas_a_avisar WHERE dito_em < now() - interval '30 days';
    RETURN c_registro;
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
COMMENT ON FUNCTION ml.rota_do_aviso(text, text, bigint) IS 'Workflow 30 e ml.registrar_falha: por onde o aviso vai (DEC-536, trava 167): o alarme, por e-mail e WhatsApp, uma vez, e outra quando volta; a falha técnica isolada, só no registro; a que pode ter deixado alguém para trás, e a volta, esperam as outras da sequência (DEC-540); o resto, como antes. Com o número fora, o e-mail na hora e o WhatsApp na volta.';
REVOKE ALL ON FUNCTION ml.rota_do_aviso(text, text, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.desviar_tecnico(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_det text := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300); v_chave text;
BEGIN
  -- O aviso que junta várias falhas: cada uma já entrou no registro (DEC-540).
  IF p_detalhe LIKE 'juntas [%' THEN RETURN false; END IF;
  IF NOT ml.aviso_e_tecnico(p_evento) OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN RETURN false; END IF;
  v_chave := CASE WHEN p_evento IN ('falha', 'falha_continua', 'falha_voltou') THEN ml.chave_da_falha(v_det)
                  WHEN p_evento IN ('ia_claude_falhou', 'ia_reserva', 'ia_voltou') THEN 'ia'
                  ELSE p_evento END;
  -- O que não tem aviso de volta (o erro do Claude, a agenda sem ler, o vigia dos comandos, o áudio sem o arquivo, o
  -- teto do dia do chat do site) se dá por resolvido depois de 7 dias sem repetir.
  UPDATE ml.registro_tecnico SET resolvido_em = now()
  WHERE resolvido_em IS NULL AND ultima_em < now() - interval '7 days'
    AND evento IN ('ia_claude_falhou', 'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo', 'chat_site_teto');
  IF p_evento IN ('falha_voltou', 'ia_voltou') THEN
    UPDATE ml.registro_tecnico SET resolvido_em = now(), ultima_em = now() WHERE chave = v_chave AND resolvido_em IS NULL;
  ELSE
    INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (v_chave, p_evento, v_det)
    ON CONFLICT (chave) WHERE resolvido_em IS NULL
    DO UPDATE SET evento = EXCLUDED.evento, detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  END IF;
  DELETE FROM ml.registro_tecnico WHERE resolvido_em < now() - interval '90 days';
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.desviar_tecnico(text, text) IS 'Workflow 30 e ml.registrar_falha: grava o aviso técnico no ml.registro_tecnico (soma o problema aberto, e a volta resolve), com o geral.avisos_de_negocio ligado (DEC-259, DEC-519, trava 83); o que junta várias falhas não grava de novo (DEC-540).';
REVOKE ALL ON FUNCTION ml.desviar_tecnico(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.falhas_para_avisar(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, detalhe text)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A sequência acabou (2 minutos sem outra) ou já dura 10 minutos. São 100 segundos, e não 120, porque o 01 olha de 20 em 20: a falha
  -- sozinha chega em até 2 minutos. As novas e as que voltaram vão em avisos separados. O aviso leva tudo no detalhe, para o 30 não
  -- precisar do banco para escrever: o workflow, quantas falhas, o que pode ter ficado para trás e por qual regra fecharam.
  WITH hora AS (SELECT x.evento FROM ml.falhas_a_avisar x WHERE x.dito_em IS NULL GROUP BY x.evento
                HAVING max(x.criado_em) <= p_agora - interval '100 seconds' OR min(x.criado_em) <= p_agora - interval '10 minutes'),
  ditas AS (UPDATE ml.falhas_a_avisar x SET dito_em = now() WHERE x.dito_em IS NULL AND x.evento IN (SELECT h.evento FROM hora h)
            RETURNING x.id, x.evento, x.detalhe, x.fechou),
  uma AS (SELECT d.evento, d.detalhe, min(d.id) AS id, max(d.fechou) AS fechou FROM ditas d GROUP BY d.evento, d.detalhe),
  por AS (SELECT u.evento, w.nome, min(u.id) AS id, count(*) AS n, min(u.detalhe) AS um,
                 array_agg(DISTINCT ml.efeito_da_falha(u.detalhe)) FILTER (WHERE ml.efeito_da_falha(u.detalhe) IS NOT NULL) AS efeitos,
                 array_agg(DISTINCT COALESCE(u.fechou, '')) AS regras
          FROM uma u CROSS JOIN LATERAL (SELECT COALESCE(substring(u.detalhe FROM '^([0-9]{2} - [^()]+?(?: \([^()]+\))?) \([^()]+\)(?: [0-9]+ vezes)?(?:,? no nó .*)?$'), left(u.detalhe, 60)) AS nome) w
          GROUP BY u.evento, w.nome)
  SELECT p.evento, 'juntas ' || jsonb_agg(jsonb_strip_nulls(jsonb_build_object('w', p.nome, 'n', p.n, 'e', p.efeitos, 'f', p.regras,
           'd', CASE WHEN (SELECT count(*) FROM uma u WHERE u.evento = p.evento) = 1 THEN p.um END)) ORDER BY p.id)::text
  FROM por p GROUP BY p.evento ORDER BY p.evento;
$fn$;
COMMENT ON FUNCTION ml.falhas_para_avisar(timestamptz) IS 'Workflow 01, de 20 em 20 segundos (DEC-540, trava 167): as falhas que podem ter deixado alguém para trás, e as que voltaram, em sequência, num aviso só, com os workflows e o que ficou para trás.';
REVOKE ALL ON FUNCTION ml.falhas_para_avisar(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_falha(p_workflow_nome text, p_no text, p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := left(COALESCE(NULLIF(trim(p_workflow_nome), ''), '(sem nome)'), 120);
  v_no   text := left(COALESCE(trim(p_no), ''), 120);
  v_tipo text := left(COALESCE(NULLIF(trim(p_tipo), ''), 'Erro'), 200);
  v_id   bigint;
  v_nova boolean;
  -- O nó separa a falha que pode ter deixado alguém para trás (DEC-540); a técnica é uma linha por workflow e tipo.
  v_chave text := ml.chave_do_no(v_nome, v_no);
  v_det  text;
  v_tratada boolean := false;
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo, chave_no)
  VALUES (v_nome, v_no, v_tipo, v_chave)
  ON CONFLICT (workflow_nome, tipo, chave_no) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no <> '' THEN EXCLUDED.no ELSE ml.falhas.no END,
                sucessos_seguidos = 0, sucessos_execucoes = '', sucesso_workflow_em = NULL
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  -- O aviso já se resolve aqui, na mesma gravação (DEC-540): a que pode ter deixado alguém para trás entra na fila que junta as da
  -- sequência, e a técnica, no registro. Com o banco instável, o 01 não depende de outra leitura. A do 30 segue direta pelo 01.
  IF v_nova AND v_nome NOT LIKE '30 - %' THEN
    BEGIN
      v_det := left(v_nome || ' (' || v_tipo || ')' || CASE WHEN v_no <> '' THEN ' no nó ' || v_no ELSE '' END, 300);
      v_tratada := COALESCE((ml.rota_do_aviso('falha', v_det)->>'so_registro')::boolean, false);
      IF v_tratada THEN PERFORM ml.desviar_tecnico('falha', v_det); END IF;
    EXCEPTION WHEN others THEN
      RAISE WARNING 'o aviso da falha segue pelo 30: %', SQLSTATE;
      v_tratada := false;
    END;
  END IF;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova, 'tratada', v_tratada);
END
$fn$;

-- ---------- 2. O texto aprovado, conferido na hora de sair ----------
CREATE OR REPLACE FUNCTION ml.texto_fixo_ainda_vale(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; v_raiz bigint;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  v_raiz := COALESCE(m.parte_de, m.id);
  -- Só o texto aprovado que ainda não começou a sair; a resposta a quem escreve e o resto da fila passam.
  IF NOT EXISTS (SELECT 1 FROM ml.retomadas x WHERE x.texto_fixo_mensagem = v_raiz) OR ml.continua_parte(p_mensagem) THEN RETURN true; END IF;
  -- Primeiro a mensagem, e só depois a vez: a mesma ordem da ml.anotar_a_clinica e da ml.liberar_envio, para uma não esperar a outra.
  PERFORM 1 FROM ml.mensagens WHERE id = v_raiz OR parte_de = v_raiz ORDER BY id FOR UPDATE;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = v_raiz AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN RETURN true; END IF;
  SELECT * INTO r FROM ml.retomadas x WHERE x.texto_fixo_mensagem = v_raiz FOR UPDATE;
  IF NOT FOUND THEN RETURN true; END IF;
  -- Alguém escreveu depois de ele entrar na fila: a pessoa, por qualquer número dela na marca ou no chat do site, ou alguém daqui.
  IF NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos c ON c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id
                   JOIN ml.missoes mi ON mi.id = c.missao_id JOIN ml.mensagens x ON x.contato_id = c.id
                 WHERE k.id = m.contato_id AND (c.marca = r.marca OR mi.negocio = r.marca OR c.negocio_interesse = r.marca)
                   AND x.id <> v_raiz AND x.parte_de IS DISTINCT FROM v_raiz AND (x.direcao = 'entrada' OR x.estado IN ('na_fila', 'enviada'))
                   AND (x.id > v_raiz OR GREATEST(x.criada_em, x.enviada_em) > m.criada_em))
     AND NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos c ON c.marca = k.marca AND c.numero_hmac = k.numero_hmac JOIN ml.retomadas q ON q.contato_id = c.id
                     WHERE k.id = m.contato_id AND q.gatilho = 'chat.iniciado' AND q.criada_em > m.criada_em) THEN
    RETURN true;
  END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'escreveram_antes' WHERE (id = v_raiz OR parte_de = v_raiz) AND estado = 'na_fila';
  -- A vez volta a quem a pôs na fila, que relê tudo: a resposta encerra, a conversa espera (24 horas na conta sem o WhatsApp), e a
  -- RXSync é perguntada de novo. O prazo de cada texto não muda.
  BEGIN
    UPDATE ml.retomadas SET passo = 0, estado = 'ativa', motivo = NULL, acabou_em = NULL, texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL,
      texto_fixo_em = GREATEST(texto_fixo_em, now() + CASE WHEN texto_fixo = 'abertura' THEN interval '15 minutes' ELSE interval '1 hour' END)
    WHERE id = r.id;
  EXCEPTION WHEN unique_violation THEN
    -- Outra vez da pessoa já abriu (o chat do site): ela vem primeiro. A da conta volta depois dela (a ml.conta_volta_a_esperar); as
    -- outras acabam como respondidas, e nunca como enviadas.
    UPDATE ml.retomadas SET passo = 0, estado = 'parada', motivo = 'respondeu', acabou_em = now(), texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL WHERE id = r.id;
  END;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_ainda_vale(bigint) IS 'Chamada pela ml.reservar_envio (DEC-540, travas 163 e 165): o texto aprovado na fila não sai se a pessoa, ou alguém daqui, escreveu depois de ele entrar; a vez volta a esperar ou encerra, pela regra de cada texto. Verdadeiro para qualquer outra mensagem.';
REVOKE ALL ON FUNCTION ml.texto_fixo_ainda_vale(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- O texto aprovado só sai se ninguém escreveu desde que ele entrou na fila (DEC-540).
  IF NOT ml.texto_fixo_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  -- O contato pausado (DEC-241, trava 69): nada sai, nem a mensagem que tinha começado a sair antes da pausa e vai
  -- tentar de novo; só o recado do Jean.
  IF k.pausado_em IS NOT NULL AND COALESCE(l.tipo, '') <> 'recado' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- A missão da empresa (DEC-242): só com a frente trabalhando (a cerca ligada, a frente ativa, sem o "parar tudo"),
  -- em qualquer estado da missão; o recado do Jean passa. Com a cerca pausada pelo Jean, passa também a resposta a quem
  -- escreveu, e só ela (DEC-518, trava 153).
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT (ml.cerca_so_responde(mi.frente_id) AND ml.responde_a_quem_escreveu(m.id)) THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): a fila já segura, e aqui de novo.
  IF ml.espera_o_dia(m.id) THEN RETURN false; END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa a um contato novo, por último,
  -- para contar só a que vai sair agora; fora da cota, espera na fila.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila'
                   AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN
      RETURN false;
    END IF;
    IF NOT ml.contar_abordagem(m.id) THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: reserva a mensagem para o envio, conferindo de novo o parar tudo, o número, o bloqueio, a lista, a missão e a parte 1 (DEC-145); a resposta depois da missão não espera a missão (DEC-178). O contato pausado não recebe nada, menos o recado do Jean (DEC-241). A missão da empresa só manda com a frente trabalhando, em qualquer estado, menos o recado do Jean (DEC-242), e a primeira mensagem dela só dentro da cota de abordagens novas, 5 por horário e 15 por dia, nos dias úteis (DEC-418, trava 126). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.reservar_envio(bigint) FROM PUBLIC;
