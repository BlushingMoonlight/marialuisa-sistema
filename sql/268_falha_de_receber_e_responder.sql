-- 268_falha_de_receber_e_responder.sql — A falha do 20 (receber a mensagem) e a do 21 (responder) avisam o Jean pelo
-- WhatsApp na hora, além do e-mail, e a chave da falha no registro técnico reconhece qualquer tipo de erro (DEC-519; a
-- exceção da trava 83, decidida pelo Jean em 22/12/2026).
--
-- O que é: (1) a ml.aviso_nos_dois (a do sql/263) ganha o 20 e o 21; o resto dela não muda. Uma vez por falha aberta e o
--   lembrete de 6 em 6 horas continuam os de sempre (ml.registrar_falha e ml.vigiar_falhas_e_comandos), e por isso o eco
--   do próprio aviso, que passa pelo 20, não abre outro. (2) A ml.chave_da_falha, usada pela ml.desviar_tecnico (a do
--   sql/219, com o resto igual): o tipo só era reconhecido em minúsculas; com "NodeOperationError" ou "NodeApiError:500",
--   a chave levava as vezes e o nó, o lembrete abria outra linha e a volta não fechava. (3) As linhas de falha que
--   ficaram abertas por isso passam para a chave certa, ou se resolvem quando a falha já não está aberta na ml.falhas.
-- Quem usa: o 30 (o nó "Ver o canal").
-- Pode rodar de novo: sim (CREATE OR REPLACE; na segunda vez, o acerto das linhas não acha nada para mudar).
-- Apaga dado: não. Muda dado de produção: só a chave e o resolvido_em das falhas abertas no ml.registro_tecnico.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A lista fechada das falhas que vão ao WhatsApp e ao e-mail ----------
CREATE OR REPLACE FUNCTION ml.aviso_nos_dois(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (COALESCE(p_evento, '') = 'troca_modelo'
          AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ (passou|falhou)( |$)')
      -- A falha que pode perder um lead (DEC-514) e a de receber ou responder uma mensagem (DEC-519).
      OR (COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou')
          AND COALESCE(p_detalhe, '') ~ '^(20|21|22|90|92|93|94|95|98) - ');
$fn$;
COMMENT ON FUNCTION ml.aviso_nos_dois(text, text) IS 'O aviso que vai pelo WhatsApp do Jean e também por e-mail: o resultado da troca de modelo (DEC-341), a falha dos workflows por onde um lead entra ou sai, 22, 90, 92, 93, 94, 95 e 98 (DEC-514), e a de receber e a de responder uma mensagem, 20 e 21 (DEC-519, trava 83).';
REVOKE ALL ON FUNCTION ml.aviso_nos_dois(text, text) FROM PUBLIC;

-- ---------- 2. A chave da falha no registro técnico ----------
-- O detalhe é "workflow (tipo)", com as vezes e o nó depois, se houver. O nome do workflow e o do nó podem ter parênteses
-- ("17 - Comandos - Ordens do Jean (WhatsApp) (NodeApiError:500) 3 vezes, no nó Perguntar à IA (06)"): o tipo é o último
-- parêntese antes das vezes, do nó ou do fim.
CREATE OR REPLACE FUNCTION ml.chave_da_falha(p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT 'falha:' || left(COALESCE(substring(p_detalhe from '^(.*?\([^()]+\))(?=(?: [0-9]+ vezes)?(?:,? no nó .*)?$)'), p_detalhe, ''), 150);
$fn$;
COMMENT ON FUNCTION ml.chave_da_falha(text) IS 'A chave da falha no ml.registro_tecnico: "falha:" com o workflow e o tipo do erro, sem as vezes nem o nó, para o lembrete somar e a volta fechar a mesma linha (DEC-519, trava 83).';
REVOKE ALL ON FUNCTION ml.chave_da_falha(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.desviar_tecnico(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_det text := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300); v_chave text;
BEGIN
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

-- ---------- 3. As linhas que ficaram abertas pela chave antiga ----------
-- Só a linha com a chave errada: a falha que já não está aberta na ml.falhas, ou que tem outra linha aberta mais nova do
-- mesmo problema, se resolve; a que sobra passa para a chave certa.
UPDATE ml.registro_tecnico r SET resolvido_em = now()
WHERE r.resolvido_em IS NULL AND r.chave LIKE 'falha:%' AND r.chave <> ml.chave_da_falha(r.detalhe)
  AND (NOT EXISTS (SELECT 1 FROM ml.falhas f WHERE f.resolvida_em IS NULL
                     AND ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')') = ml.chave_da_falha(r.detalhe))
    OR EXISTS (SELECT 1 FROM ml.registro_tecnico o WHERE o.resolvido_em IS NULL AND o.id <> r.id AND o.chave LIKE 'falha:%'
                     AND ml.chave_da_falha(o.detalhe) = ml.chave_da_falha(r.detalhe)
                     AND (o.chave = ml.chave_da_falha(o.detalhe) OR (o.ultima_em, o.id) > (r.ultima_em, r.id))));
UPDATE ml.registro_tecnico r SET chave = ml.chave_da_falha(r.detalhe)
WHERE r.resolvido_em IS NULL AND r.chave LIKE 'falha:%' AND r.chave <> ml.chave_da_falha(r.detalhe);
