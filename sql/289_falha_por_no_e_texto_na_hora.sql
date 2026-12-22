-- 289_falha_por_no_e_texto_na_hora.sql — A falha que pode ter deixado alguém para trás tem uma linha por nó, e o texto aprovado que
-- já está na fila é conferido de novo na hora de sair (DEC-540; travas 125, 158, 163 e 165).
-- Quem usa: o 01 (ml.registrar_falha, ml.regra_que_fecha), o 30 (ml.como_fechou, ml.chave_da_falha) e o 22 (ml.reservar_envio).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só a chave das falhas, dos alarmes e do registro técnico abertos, sem aviso nenhum.
-- O que é:
--   1. A falha com efeito (ml.efeito_da_falha) se separa pelo nó (ml.falhas.chave_no), também no alarme e no registro técnico: um
--      contato perdido no 98 com a falha da IA aberta avisa, e a volta de uma não fecha a outra. A técnica segue uma por workflow e tipo.
--   2. O texto aprovado (sql/280, 281, 282 e 288) na fila: se a pessoa, ou alguém daqui, escreveu depois de ele entrar, não sai, e a
--      vez volta à ml.textos_fixos_a_enfileirar, que espera ou encerra pela regra de cada texto. A resposta a quem escreve não muda.
-- Funções recriadas a partir da última versão: chave_da_falha (268), registrar_falha, regra_que_fecha e como_fechou (287),
--   reservar_envio (270).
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
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo, chave_no)
  VALUES (v_nome, v_no, v_tipo, v_chave)
  ON CONFLICT (workflow_nome, tipo, chave_no) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no <> '' THEN EXCLUDED.no ELSE ml.falhas.no END,
                sucessos_seguidos = 0, sucessos_execucoes = '', sucesso_workflow_em = NULL
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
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
  SELECT * INTO r FROM ml.retomadas x WHERE x.texto_fixo_mensagem = v_raiz FOR UPDATE;
  -- Só o texto aprovado que ainda não começou a sair; a resposta a quem escreve e o resto da fila passam.
  IF NOT FOUND OR ml.continua_parte(p_mensagem) THEN RETURN true; END IF;
  PERFORM 1 FROM ml.mensagens WHERE id = v_raiz AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz FOR UPDATE;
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
