-- 339_saem_as_colunas_da_releitura.sql — Saem as colunas reler e reler_desde das mensagens (DEC-599). APAGA DADO.
-- Quem usa: ninguém. A releitura do lead quente acabou na DEC-346, e o último uso saiu no sql/330 (DEC-587).
-- Pode rodar de novo: sim.
-- Apaga dado: SIM. As duas colunas e o que estava nelas (a marca da releitura e o número da mensagem comparada, das respostas de 07 a 10/12/2026). O Jean
--   autorizou em 23/12/2026. As mensagens ficam inteiras.
-- O que é: antes de apagar, confere que nenhuma função do banco cita as colunas; se alguma citar, para com erro e nada muda. O DROP sem CASCADE falha
--   se uma visão, um índice ou um gatilho depender delas.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $do$
DECLARE v text;
BEGIN
  SELECT string_agg(p.proname, ', ') INTO v FROM pg_proc p WHERE p.pronamespace IN ('ml'::regnamespace, 'consulta'::regnamespace) AND p.prosrc ~ '\mreler(_desde)?\M';
  IF v IS NOT NULL THEN RAISE EXCEPTION 'ainda citam as colunas da releitura: %', v; END IF;
END
$do$;
ALTER TABLE ml.mensagens DROP COLUMN IF EXISTS reler, DROP COLUMN IF EXISTS reler_desde;
