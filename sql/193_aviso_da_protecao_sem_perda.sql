-- 193_aviso_da_protecao_sem_perda.sql — O aviso da "Proteger" sem perda, sem enxurrada e com o limite contado (DEC-417;
-- travas 76 e 116). As 3 melhorias do revisor do PR #245, antes de o Jean ligar o geral.ordens_diretas.
-- O que é: (1) o 32 pega uma rodada (ml.protecoes_da_rodada, com o lote, no lugar da ml.protecoes_a_avisar) e só a marca como avisada depois de o 30
--   voltar bem (ml.protecoes_avisadas); o 30 que falhou devolve a rodada para o minuto seguinte (ml.protecoes_devolver),
--   até 5 vezes; a rodada que ficou presa 15 minutos (o n8n caiu no meio) nunca é mandada de novo, porque pode ter saído,
--   e o 01 diz quantos ficaram sem chegar (ml.vigiar_falhas_e_comandos, o alarme protecao_sem_aviso, por e-mail);
--   (2) a recusa "desligado" e o "já estava assim" repetidos avisam uma vez por hora por item e motivo, com quantas vezes
--   o Projeto pediu, e tudo o que o 32 pega na mesma rodada vira um aviso só; (3) passados os 20 avisos de recusa e de
--   "já assim" da hora, uma linha "limite" por hora conta quantas vezes o Projeto continuou insistindo.
-- Quem usa: o 18 (a "Proteger", pela ml.proteger_pelo_projeto do sql/192, que não muda), o 32 e o 01.
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, a troca do CHECK pelo nome e CREATE OR REPLACE FUNCTION.
-- Apaga dado: só o aviso da "Proteger" com mais de 30 dias, como antes.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS vezes integer NOT NULL DEFAULT 1;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS ultima_em timestamptz;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS avisar_de timestamptz NOT NULL DEFAULT now();
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS lote uuid;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS pego_em timestamptz;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS tentativas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS perdido_em timestamptz;
ALTER TABLE ml.avisos_da_protecao ADD COLUMN IF NOT EXISTS perdido_contado_em timestamptz;
ALTER TABLE ml.avisos_da_protecao DROP CONSTRAINT IF EXISTS avisos_da_protecao_resultado_check;
ALTER TABLE ml.avisos_da_protecao ADD CONSTRAINT avisos_da_protecao_resultado_check CHECK (resultado IN ('feito', 'ja_esta', 'recusado', 'limite'));
CREATE INDEX IF NOT EXISTS avisos_da_protecao_a_avisar ON ml.avisos_da_protecao (id) WHERE avisado_em IS NULL AND perdido_em IS NULL;
COMMENT ON COLUMN ml.avisos_da_protecao.resultado IS 'feito (mudou na hora), ja_esta (já estava assim, nada mudou), recusado, ou limite (passou de 20 avisos de recusa e de já assim na hora: a linha conta as vezes, DEC-417).';
COMMENT ON COLUMN ml.avisos_da_protecao.vezes IS 'Quantas vezes o Projeto pediu o mesmo desde a criada_em (a recusa desligado, o já assim e o limite se juntam numa linha por hora, DEC-417).';
COMMENT ON COLUMN ml.avisos_da_protecao.ultima_em IS 'A última vez que o Projeto pediu o mesmo; vazio, só uma vez.';
COMMENT ON COLUMN ml.avisos_da_protecao.avisar_de IS 'O 32 só pega a partir daqui: o repetido espera passar 1 hora do último aviso igual (DEC-417).';
COMMENT ON COLUMN ml.avisos_da_protecao.lote IS 'A rodada do 32 que pegou o aviso; vazio, ninguém pegou (ou o 30 falhou e devolveu).';
COMMENT ON COLUMN ml.avisos_da_protecao.pego_em IS 'Quando o 32 pegou o aviso nesta rodada.';
COMMENT ON COLUMN ml.avisos_da_protecao.tentativas IS 'Quantas rodadas do 32 já pegaram o aviso; na 5ª falha do 30, fica sem aviso.';
COMMENT ON COLUMN ml.avisos_da_protecao.perdido_em IS 'Ficou sem aviso (a rodada presa 15 minutos ou o 30 falhou 5 vezes): nunca é mandado de novo, o 01 conta (DEC-417).';
COMMENT ON COLUMN ml.avisos_da_protecao.perdido_contado_em IS 'Quando o 01 contou este aviso no alarme protecao_sem_aviso.';
COMMENT ON COLUMN ml.avisos_da_protecao.avisado_em IS 'Quando o 30 voltou bem com o aviso (DEC-417); vazio, ainda não avisado.';

-- Anota o aviso de um uso (DEC-416, DEC-417): o feito, o "já está assim" e a recusa, só com o item, o código, a missão
-- que existe e a função que existe; nunca a frase. O feito sempre anota (ele já tem o limite de 20 por hora da trava
-- 119). A recusa "desligado" e o "já está assim" repetidos juntam-se na linha ainda não avisada do mesmo item e motivo;
-- avisada essa, a seguinte espera 1 hora. Passados os 20 avisos de recusa e de "já assim" da hora, a linha "limite" da
-- hora conta as vezes. Uma falha aqui nunca desfaz a proteção: o aviso fica sem anotar.
CREATE OR REPLACE FUNCTION ml.anotar_aviso_da_protecao(p_item text, p_campos jsonb, p_r jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  i text := lower(btrim(COALESCE(p_item, '')));
  k jsonb := CASE WHEN jsonb_typeof(p_campos) = 'object' THEN p_campos ELSE '{}'::jsonb END;
  v_res text; v_motivo text; v_missao bigint; v_nome text; v_id bigint; v_ultimo timestamptz; v_de timestamptz := now();
BEGIN
  BEGIN
    v_res := CASE WHEN COALESCE((p_r->>'ok')::boolean, false) THEN 'feito' WHEN p_r->>'motivo' = 'ja_esta' THEN 'ja_esta' ELSE 'recusado' END;
    v_motivo := CASE WHEN v_res = 'recusado' THEN CASE WHEN COALESCE(p_r->>'motivo', '') ~ '^[a-z_]{1,40}$' THEN p_r->>'motivo' ELSE 'nao_deu' END END;
    IF i NOT IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point') THEN i := 'outro'; END IF;
    IF i = 'pausar_missao' AND COALESCE(btrim(k->>'missao_id'), '') ~ '^[0-9]{1,18}$' THEN
      SELECT m.id INTO v_missao FROM ml.missoes m WHERE m.id = btrim(k->>'missao_id')::bigint;
    END IF;
    IF i = 'desligar_touch_point' THEN
      SELECT t.nome INTO v_nome FROM ml.touch_points t WHERE t.nome = lower(btrim(COALESCE(k->>'nome', '')));
    END IF;
    IF v_res = 'feito' THEN
      INSERT INTO ml.avisos_da_protecao (item, resultado, motivo, missao_id, nome) VALUES (i, v_res, v_motivo, v_missao, v_nome);
      RETURN true;
    END IF;
    -- Um uso de cada vez: duas chamadas juntas não abrem duas linhas iguais (o 32 só segura a tabela por um instante).
    LOCK TABLE ml.avisos_da_protecao IN SHARE ROW EXCLUSIVE MODE;
    -- O limite (DEC-417): passados os 20 avisos de recusa e de "já assim" da última hora, a linha "limite" conta.
    IF (SELECT count(*) FROM ml.avisos_da_protecao a
        WHERE a.resultado IN ('ja_esta', 'recusado') AND a.criada_em > now() - interval '1 hour') >= 20 THEN
      v_res := 'limite'; i := 'outro'; v_motivo := NULL; v_missao := NULL; v_nome := NULL;
    END IF;
    IF v_res IN ('ja_esta', 'limite') OR v_motivo = 'desligado' THEN
      -- O repetido entra na linha ainda não pega do mesmo item e motivo; a missão e a função só ficam se forem as mesmas.
      SELECT a.id INTO v_id FROM ml.avisos_da_protecao a
      WHERE a.item = i AND a.resultado = v_res AND a.motivo IS NOT DISTINCT FROM v_motivo
        AND a.avisado_em IS NULL AND a.lote IS NULL AND a.perdido_em IS NULL
      ORDER BY a.id DESC LIMIT 1;
      IF v_id IS NOT NULL THEN
        UPDATE ml.avisos_da_protecao a SET vezes = a.vezes + 1, ultima_em = now(),
          missao_id = CASE WHEN a.missao_id IS NOT DISTINCT FROM v_missao THEN a.missao_id END,
          nome = CASE WHEN a.nome IS NOT DISTINCT FROM v_nome THEN a.nome END
        WHERE a.id = v_id;
        RETURN true;
      END IF;
      -- Já avisado (ou pego) há menos de 1 hora: o novo espera completar a hora.
      SELECT max(COALESCE(a.avisado_em, a.pego_em, a.criada_em)) INTO v_ultimo FROM ml.avisos_da_protecao a
      WHERE a.item = i AND a.resultado = v_res AND a.motivo IS NOT DISTINCT FROM v_motivo
        AND (a.avisado_em IS NOT NULL OR a.lote IS NOT NULL OR a.perdido_em IS NOT NULL);
      IF v_ultimo > now() - interval '1 hour' THEN v_de := v_ultimo + interval '1 hour'; END IF;
    END IF;
    INSERT INTO ml.avisos_da_protecao (item, resultado, motivo, missao_id, nome, avisar_de) VALUES (i, v_res, v_motivo, v_missao, v_nome, v_de);
    RETURN true;
  EXCEPTION WHEN OTHERS THEN
    RETURN false;
  END;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_aviso_da_protecao(text, jsonb, jsonb) IS 'A "Proteger": anota o aviso ao Jean de cada uso (feito, já assim ou recusado), só com códigos e números do banco; a recusa desligado e o já assim repetidos uma vez por hora, com as vezes; passados 20 avisos de recusa e de já assim na hora, a linha limite conta as vezes; uma falha aqui não desfaz a proteção (DEC-416, DEC-417).';

-- O 32, a cada minuto (DEC-417): pega uma rodada (até 20 avisos já na hora de sair), marca com o lote e devolve um aviso
-- só, sem marcar como avisado: o 32 chama a ml.protecoes_avisadas depois de o 30 voltar bem, ou a ml.protecoes_devolver
-- se ele falhou. A rodada presa 15 minutos (o n8n caiu no meio) fica sem aviso, nunca em dobro, e o 01 conta. O detalhe,
-- no formato que o "Montar o aviso" do 30 lê: "protecao " e as partes separadas por " - ", cada uma
-- "<resultado> <item> <HH:MM> [<função>] [(<motivo>)] [x<vezes>]", a hora de Brasília do primeiro pedido. A missão só vai
-- quando a rodada é de um aviso. Tira o aviso com mais de 30 dias.
-- A ml.protecoes_a_avisar do sql/192, que marcava antes do 30, sai (o sql/192 de novo a recria, e este a tira).
DROP FUNCTION IF EXISTS ml.protecoes_a_avisar();
CREATE OR REPLACE FUNCTION ml.protecoes_da_rodada()
RETURNS TABLE (lote text, missao text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lote uuid := gen_random_uuid();
BEGIN
  DELETE FROM ml.avisos_da_protecao a WHERE a.criada_em < now() - interval '30 days';
  UPDATE ml.avisos_da_protecao a SET perdido_em = now()
  WHERE a.lote IS NOT NULL AND a.avisado_em IS NULL AND a.perdido_em IS NULL AND a.pego_em < now() - interval '15 minutes';
  UPDATE ml.avisos_da_protecao a SET lote = v_lote, pego_em = now(), tentativas = a.tentativas + 1
  FROM (SELECT a0.id FROM ml.avisos_da_protecao a0
        WHERE a0.avisado_em IS NULL AND a0.perdido_em IS NULL AND a0.lote IS NULL AND a0.avisar_de <= now()
        ORDER BY a0.id LIMIT 20 FOR UPDATE SKIP LOCKED) s
  WHERE a.id = s.id;
  RETURN QUERY
  SELECT v_lote::text,
         CASE WHEN count(*) = 1 THEN COALESCE(max(a.missao_id)::text, '') ELSE '' END,
         'protecao ' || string_agg(concat_ws(' ', a.resultado, a.item, to_char(a.criada_em AT TIME ZONE 'America/Sao_Paulo', 'HH24:MI'),
                                             a.nome, '(' || a.motivo || ')', CASE WHEN a.vezes > 1 THEN 'x' || a.vezes END), ' - ' ORDER BY a.id)
  FROM ml.avisos_da_protecao a WHERE a.lote = v_lote
  HAVING count(*) > 0;
END
$fn$;
COMMENT ON FUNCTION ml.protecoes_da_rodada() IS 'Workflow 32: pega os usos da "Proteger" que o Jean ainda não sabe (até 20, num lote) e devolve um aviso só, com o detalhe só de códigos, a função, a hora e as vezes, sem texto de conversa; não marca como avisado (ml.protecoes_avisadas, ml.protecoes_devolver); a rodada presa 15 minutos fica sem aviso, para o 01 contar; tira o aviso com mais de 30 dias (DEC-416, DEC-417).';

-- O 30 voltou bem: a rodada fica avisada (DEC-417). Devolve quantos.
CREATE OR REPLACE FUNCTION ml.protecoes_avisadas(p_lote text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF COALESCE(p_lote, '') !~ '^[0-9a-f-]{36}$' THEN RETURN 0; END IF;
  UPDATE ml.avisos_da_protecao a SET avisado_em = now(), perdido_em = NULL
  WHERE a.lote = p_lote::uuid AND a.avisado_em IS NULL AND a.perdido_contado_em IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.protecoes_avisadas(text) IS 'Workflow 32: o 30 voltou bem, a rodada fica avisada (DEC-417).';

-- O 30 falhou (o erro sai antes de mandar, então nada saiu): a rodada volta para o minuto seguinte, até 5 tentativas; na
-- 5ª, fica sem aviso, para o 01 contar (DEC-417). Devolve quantos voltaram.
CREATE OR REPLACE FUNCTION ml.protecoes_devolver(p_lote text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF COALESCE(p_lote, '') !~ '^[0-9a-f-]{36}$' THEN RETURN 0; END IF;
  UPDATE ml.avisos_da_protecao a SET perdido_em = now()
  WHERE a.lote = p_lote::uuid AND a.avisado_em IS NULL AND a.perdido_em IS NULL AND a.tentativas >= 5;
  UPDATE ml.avisos_da_protecao a SET lote = NULL, pego_em = NULL
  WHERE a.lote = p_lote::uuid AND a.avisado_em IS NULL AND a.perdido_em IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.protecoes_devolver(text) IS 'Workflow 32: o 30 falhou, a rodada volta para o minuto seguinte, até 5 tentativas; depois, fica sem aviso e o 01 conta (DEC-417).';

-- O alarme do sistema (DEC-300): a lista do sql/110, com o protecao_sem_aviso (DEC-417), que vai por e-mail.
CREATE OR REPLACE FUNCTION ml.aviso_do_sistema(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN (
    -- falhas dos workflows e o vigia dos comandos
    'falha', 'falha_continua', 'falha_voltou', 'comandos_demais',
    -- a IA: a reserva, o erro do Claude, a parada e a volta
    'ia_claude_falhou', 'ia_reserva', 'ia_voltou', 'ia_parada', 'ia_destravou',
    -- o teto de verba
    'teto_do_dia', 'teto_do_mes',
    -- o número dela e a troca
    'numero_caiu', 'numero_voltou', 'numero_trocado', 'troca_falhou', 'fora_do_ar',
    -- o que o sistema não conseguiu fazer
    'agenda_sem_ler', 'audio_sem_arquivo', 'envio_incerto', 'falha_no_envio', 'parecer_nao_saiu', 'mensagem_sem_numero',
    -- os avisos da "Proteger" que ficaram sem chegar ao Jean (DEC-417)
    'protecao_sem_aviso')
  -- os de nome composto, pelo estado no detalhe (o mesmo formato que o "Montar o aviso" do 30 lê)
  OR (p_evento = 'plano' AND COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} (recusado|falhou)( |$)')
  OR (p_evento = 'troca_modelo' AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ falhou( |$)')
  OR (p_evento = 'analise' AND COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} [a-z]+ [a-z_]+ (recusada|falhou)( |$)')
  OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$');
$fn$;
COMMENT ON FUNCTION ml.aviso_do_sistema(text, text) IS 'A lista fixa dos alarmes do sistema, que nunca vão ao WhatsApp do Jean; nos compostos, pelo estado no detalhe (DEC-300, DEC-310, DEC-417).';
REVOKE ALL ON FUNCTION ml.aviso_do_sistema(text, text) FROM PUBLIC;

-- O 01, de hora em hora: a ml.vigiar_falhas_e_comandos do sql/186, igual, com os avisos da "Proteger" que ficaram sem
-- chegar ao Jean (DEC-417).
CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Voltou a funcionar só quando o caminho da falha rodou bem 3 vezes seguidas depois dela, sem ela no meio (DEC-405,
  -- DEC-412): a conta é da própria falha, e só o sucesso em que o nó dela rodou soma. Uma vez só: fecha no UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now()
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - ' AND fa.sucessos_seguidos >= 3
           RETURNING fa.workflow_nome, fa.tipo, fa.no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A do próprio 30 nunca avisa (DEC-038; o e-mail da falha nova é do 01, DEC-402): fecha em silêncio, como antes.
  UPDATE ml.falhas SET resolvida_em = now()
  WHERE resolvida_em IS NULL AND workflow_nome LIKE '30 - %' AND ultima_em <= now() - interval '5 hours 55 minutes';
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234). A que
  -- não se repete fica aberta e calada até o caminho dela rodar bem (DEC-405, DEC-412).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes'
                      || CASE WHEN f.no <> '' THEN ', no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
  -- Os avisos da "Proteger" que ficaram sem chegar ao Jean (DEC-417): o 32 parou no meio da rodada, ou o 30 falhou 5
  -- vezes seguidas. Nunca são mandados de novo (podem ter saído): o 01 diz quantos, uma vez por aviso, por e-mail.
  WITH c AS (UPDATE ml.avisos_da_protecao a SET perdido_contado_em = now()
             WHERE a.perdido_em IS NOT NULL AND a.perdido_contado_em IS NULL RETURNING a.vezes)
  SELECT COALESCE(sum(c.vezes), 0) INTO v_qtos FROM c;
  IF v_qtos > 0 THEN evento := 'protecao_sem_aviso'; detalhe := v_qtos::text; RETURN NEXT; END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que voltou a funcionar só com 3 sucessos seguidos do caminho dela (DEC-405, DEC-412, trava 125), a que continua (a cada 6 horas, só enquanto se repete; DEC-162, DEC-234) os comandos demais numa hora (DEC-163) e os avisos da Proteger que ficaram sem chegar ao Jean (DEC-417).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;

REVOKE ALL ON FUNCTION ml.anotar_aviso_da_protecao(text, jsonb, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.protecoes_da_rodada() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.protecoes_avisadas(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.protecoes_devolver(text) FROM PUBLIC;
