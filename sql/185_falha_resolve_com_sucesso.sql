-- 185_falha_resolve_com_sucesso.sql — A falha só se resolve quando o mesmo workflow roda bem depois dela, nunca pelo silêncio.
--
-- O que é: a DEC-405 (trava 125), que substitui a parte do "resolvida" da DEC-162. Como nos monitores de rotina (Sentry
--   Crons, Healthchecks.io, Better Stack), a falha aberta só fecha com um sinal de sucesso do mesmo workflow posterior à
--   última falha; o silêncio não prova nada (um workflow diário que falha todo dia ficava "resolvido" toda manhã).
--   - ml.marcar_sucesso(workflow): o nó "Anotar que rodou bem", no fim do caminho de um workflow, anota a hora em
--     ml.estado_workflows (chave rodou_bem). Só a hora, nada de conversa.
--   - ml.vigiar_falhas_e_comandos(): de hora em hora, no 01. Fecha a falha aberta do workflow cujo "rodou bem" é
--     posterior à última falha, com o "voltou a funcionar" (uma vez, pelo UPDATE); a que continua se repetindo ganha o
--     aviso a cada 6 horas, como antes; a que não se repete e não tem sucesso fica aberta, sem aviso nenhum. A do próprio
--     30 continua sem aviso (DEC-038) e fecha em silêncio depois de 6 horas sem se repetir, como antes: a DEC-402 manda o
--     e-mail dela só na falha nova, e ela nunca dá o "voltou".
-- Quem usa: o 01 (de hora em hora) e os workflows com o nó "Anotar que rodou bem" (o 02 e o 23, neste PR).
-- Pode rodar de novo: sim. CREATE OR REPLACE e nada mais.
-- Apaga dado: não.
-- Os limites têm 5 minutos de folga (5 h 55 min), como no sql/038.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O sinal de sucesso: a hora em que a rodada do workflow chegou ao fim do caminho sem erro.
CREATE OR REPLACE FUNCTION ml.marcar_sucesso(p_workflow smallint)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
  VALUES (p_workflow, 'rodou_bem', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI'), now())
  ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em;
$fn$;
COMMENT ON FUNCTION ml.marcar_sucesso(smallint) IS 'O nó "Anotar que rodou bem" (DEC-405, trava 125): anota a hora da última rodada que chegou ao fim sem erro (ml.estado_workflows, chave rodou_bem). É o único sinal que fecha uma falha.';
REVOKE ALL ON FUNCTION ml.marcar_sucesso(smallint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Voltou a funcionar só quando o mesmo workflow rodou bem depois da última falha (DEC-405). O número do workflow vem
  -- do começo do nome ("NN - Área - Nome"). Uma vez só: a falha fecha no mesmo UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now()
           FROM ml.estado_workflows e
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - '
             AND e.workflow = substring(fa.workflow_nome FROM 1 FOR 2)::smallint AND e.chave = 'rodou_bem'
             AND e.atualizado_em > fa.ultima_em
           RETURNING fa.workflow_nome, fa.tipo, fa.no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A do próprio 30 nunca avisa (DEC-038; o e-mail da falha nova é do 01, DEC-402): fecha em silêncio, como antes, para
  -- a próxima falha dele voltar a mandar o e-mail.
  UPDATE ml.falhas SET resolvida_em = now()
  WHERE resolvida_em IS NULL AND workflow_nome LIKE '30 - %' AND ultima_em <= now() - interval '5 hours 55 minutes';
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234). A que
  -- não se repete fica aberta e calada até rodar bem (DEC-405).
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
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que voltou a funcionar só pelo "rodou bem" posterior à última falha (DEC-405, trava 125), a que continua (a cada 6 horas, só enquanto se repete; DEC-162, DEC-234) e os comandos demais numa hora (DEC-163).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;
