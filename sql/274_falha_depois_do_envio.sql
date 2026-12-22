-- 274_falha_depois_do_envio.sql — A falha depois de a Evolution aceitar nunca manda de novo, e o aviso da falha vai pelo
-- que ela deixou para trás, não pelo workflow (DEC-525, trava 158).
--
-- O que é: (1) a ml.falha_no_envio (a do sql/019) trata o 25 que parou no meio ("envio_sem_resposta", do 22) como envio
--   incerto: não volta à fila. (2) A ml.efeito_da_falha diz, pelo workflow e pelo nó, o que a falha pode ter deixado para
--   trás: lead, mensagem, resposta, envio, aviso, ou nada (a falha técnica). (3) A ml.aviso_nos_dois (a do sql/268) passa a
--   usar o efeito: sem efeito, a falha fica no e-mail e no registro técnico. (4) A ml.registrar_falha (a do sql/186) avisa
--   de novo quando a falha técnica aberta passa a um nó com efeito, e guarda o nó com efeito. (5) A ml.o_que_eu_respondi
--   devolve ao aviso da pergunta só o que saiu ou está na fila para a pessoa.
-- Quem usa: o 22 (Anotar a falha), o 01 (Gravar a falha) e o 30 (Ler o nome da missão, Ver o canal).
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Apaga dado: não. Muda dado de produção: não.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O 25 que parou no meio ----------
CREATE OR REPLACE FUNCTION ml.falha_no_envio(p_mensagem bigint, p_erro text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('retida', false); END IF;
  -- O erro vem como o código, a mensagem e a situação HTTP (nunca o texto da mensagem). 502 e 504: o proxy na frente
  -- da Evolution desistiu de esperar, e a mensagem pode ter saído. "envio_sem_resposta": o 25 parou sem dizer se a
  -- Evolution aceitou (DEC-525).
  IF COALESCE(p_erro, '') ~* '(envio_sem_resposta|timeout|timed out|etimedout|esockettimedout|econnaborted|econnreset|socket hang up|aborted|(^|[^0-9])50[24]([^0-9]|$))' THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'envio_incerto');
  END IF;
  IF m.tentativas >= 3 THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'falha_no_envio');
  END IF;
  -- Volta à fila: a rodada de daqui a 5 minutos a pega de novo.
  UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id;
  RETURN jsonb_build_object('retida', false);
END
$fn$;

-- ---------- 2. O que a falha pode ter deixado para trás ----------
-- O detalhe é "workflow (tipo)", com as vezes e o nó depois. O nó vem limpo pelo 01 (sem "?" e outros sinais). Sem o nó, vale
-- o efeito do workflow (na dúvida, avisa).
CREATE OR REPLACE FUNCTION ml.efeito_da_falha(p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    -- Depois do trabalho feito, em qualquer workflow: o sinal e a devolução do resultado.
    WHEN no IN ('Anotar que rodou bem', 'Devolver o resultado') THEN NULL
    -- Um aviso ao Jean que não saiu.
    WHEN w IN ('20', '21', '22') AND no ~ '^Avisar' THEN 'aviso'
    WHEN w = '20' THEN CASE
      WHEN no IN ('Anotar a mensagem do aparelho', 'Mandar a confirmação (25)', 'Anotar o aviso do dia') THEN NULL
      WHEN no IN ('Responder (21)', 'Ordem do Jean (17)', 'Chamar a IA') THEN 'resposta'
      ELSE 'mensagem' END
    WHEN w = '21' THEN CASE WHEN no = 'Guardar a foto' THEN NULL ELSE 'resposta' END
    -- O envio: até a Evolution responder. Depois disso, a mensagem já saiu ou fica como envio incerto, com o aviso dela.
    WHEN w = '22' THEN CASE
      WHEN no IN ('Escrever de novo', 'Responder de novo (21)') THEN 'resposta'
      WHEN no IN ('Saiu pelo WhatsApp', 'Ler a resposta do envio', 'Marcar enviada', 'Retida na terceira', 'Retida', 'Ficou sem receber',
                  'Ver os envios presos', 'Ver se fiquei fora', 'Fiquei fora', 'Refazer os totais') THEN NULL
      ELSE 'envio' END
    -- A entrada de lead: até o evento ou a ficha ficar gravada.
    WHEN w = '90' THEN CASE WHEN no = 'Responder' THEN NULL ELSE 'lead' END
    WHEN w = '93' THEN CASE
      WHEN no IN ('Quais chats', 'Tem chat', 'Responder o chat (21)') THEN 'resposta'
      WHEN no IN ('Separar os avisos', 'Avisar o Jean', 'Ler as respostas', 'Separar as respostas', 'Avisar o Jean da resposta') THEN 'aviso'
      -- O "Ler as escaladas esperando" já marcou o lembrete no banco (lembrada_em, espera_em): se ele se perde daqui em diante, o das
      -- retidas não volta, e o do dia só amanhã.
      WHEN no IN ('Separar os lembretes', 'Avisar o Jean do lembrete') THEN 'aviso'
      -- Depois de o Jean ser avisado do lead; e a leitura das escaladas, que ao falhar desfaz a marca e volta no minuto seguinte.
      WHEN no IN ('Confirmar os leads avisados', 'Ler as escaladas esperando') THEN NULL
      ELSE 'lead' END
    WHEN w = '95' THEN CASE WHEN no ~ '^(Responder|Recusar)' OR no = 'Parar com alerta (e-mail)' THEN NULL ELSE 'lead' END
    WHEN w = '98' THEN CASE
      WHEN no ~ '^Recusar' OR no IN ('Responder (desligado)', 'Responder (limite)', 'Avisar o teto', 'Avisar o teto do dia (30)',
                                     'O contato falhou', 'Foi falha') THEN NULL
      WHEN no IN ('', 'Webhook (chat do site)', 'Conferir o pedido', 'Qual caminho', 'Registrar a mensagem', 'Como foi a mensagem',
                  'Montar o contato', 'Gravar o contato', 'Parar com alerta (banco)', 'Parar com alerta (contato)') THEN 'lead'
      ELSE 'resposta' END
    -- O 92 (o negócio lê o andamento) e o 94 (a saída, que tenta de novo por 7 dias) não recebem lead nem respondem a ninguém.
  END
  FROM (SELECT substring(COALESCE(p_detalhe, '') FROM '^([0-9]{2}) - ') AS w,
               btrim(replace(COALESCE(substring(p_detalhe FROM '\)(?: [0-9]+ vezes)?,? no nó (.*)$'), ''), '?', '')) AS no) d;
$fn$;
COMMENT ON FUNCTION ml.efeito_da_falha(text) IS 'O que a falha de um workflow pode ter deixado para trás, pelo workflow e pelo nó (DEC-525, trava 158): lead (não chegou), mensagem (não foi recebida), resposta (alguém sem resposta), envio (não saiu), aviso (não chegou ao Jean); vazio: a falha técnica, só no e-mail e no registro técnico.';
REVOKE ALL ON FUNCTION ml.efeito_da_falha(text) FROM PUBLIC;

-- ---------- 3. O canal da falha, pelo efeito ----------
CREATE OR REPLACE FUNCTION ml.aviso_nos_dois(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (COALESCE(p_evento, '') = 'troca_modelo'
          AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ (passou|falhou)( |$)')
      -- A falha que deixa alguém para trás (DEC-514, DEC-519, DEC-525).
      OR (COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou') AND ml.efeito_da_falha(p_detalhe) IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.aviso_nos_dois(text, text) IS 'O aviso que vai pelo WhatsApp do Jean e também por e-mail: o resultado da troca de modelo (DEC-341) e a falha que pode ter deixado um lead, uma mensagem, uma resposta, um envio ou um aviso para trás, pelo nó (ml.efeito_da_falha, DEC-525; antes pelo workflow, DEC-514 e DEC-519; trava 83).';
REVOKE ALL ON FUNCTION ml.aviso_nos_dois(text, text) FROM PUBLIC;

-- ---------- 4. A falha técnica aberta que passa a ter efeito ----------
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
  v_antes text;
  -- O efeito de cada nó (DEC-525): a falha é uma linha por workflow e tipo, e o nó com efeito vale mais que o técnico.
  v_efeito boolean := ml.efeito_da_falha(v_nome || ' (x) no nó ' || v_no) IS NOT NULL;
BEGIN
  SELECT f.no INTO v_antes FROM ml.falhas f WHERE f.workflow_nome = v_nome AND f.tipo = v_tipo AND f.resolvida_em IS NULL FOR UPDATE;
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no = '' THEN ml.falhas.no
                          WHEN NOT v_efeito AND ml.efeito_da_falha(ml.falhas.workflow_nome || ' (x) no nó ' || ml.falhas.no) IS NOT NULL THEN ml.falhas.no
                          ELSE EXCLUDED.no END,
                sucessos_seguidos = 0, sucessos_execucoes = ''
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  -- Só o e-mail tinha saído, e agora alguém pode ter ficado para trás: avisa como nova.
  IF NOT v_nova AND v_efeito AND v_no <> '' AND v_antes IS NOT NULL
     AND ml.efeito_da_falha(v_nome || ' (x) no nó ' || v_antes) IS NULL THEN
    UPDATE ml.falhas SET avisada_em = now() WHERE id = v_id;
    v_nova := true;
  END IF;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;

-- ---------- 5. O que ela respondeu de verdade, no aviso da pergunta ----------
CREATE OR REPLACE FUNCTION ml.o_que_eu_respondi(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb; e ml.escaladas;
BEGIN
  IF p_evento IS DISTINCT FROM 'pergunta_ao_jean' THEN RETURN NULL; END IF;
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN NULL; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' OR COALESCE(d->>'escalada', '') !~ '^[0-9]{1,18}$' THEN RETURN NULL; END IF;
  SELECT * INTO e FROM ml.escaladas WHERE id = (d->>'escalada')::bigint;
  IF NOT FOUND OR e.mensagem_id IS NULL THEN RETURN NULL; END IF;
  -- Só a resposta dela à mensagem da escalada: o que foi descartado ou ficou retido (a conversa segurada) não conta.
  RETURN COALESCE((SELECT left(string_agg(btrim(m.texto), ' ' ORDER BY m.id), 600) FROM ml.mensagens m
                   WHERE m.contato_id = e.contato_id AND m.direcao = 'saida' AND m.id > e.mensagem_id AND m.lote_id IS NULL
                     AND NOT m.retorno AND m.estado IN ('na_fila', 'enviada') AND m.texto IS NOT NULL), '');
END
$fn$;
COMMENT ON FUNCTION ml.o_que_eu_respondi(text, text) IS 'O aviso da pergunta (30): o texto da resposta dela que saiu ou está na fila para a pessoa; vazio quando nada saiu (a conversa segurada); nulo quando não se aplica (DEC-525, trava 158).';
REVOKE ALL ON FUNCTION ml.o_que_eu_respondi(text, text) FROM PUBLIC;
