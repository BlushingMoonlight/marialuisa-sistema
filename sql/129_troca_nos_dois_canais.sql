-- 129_troca_nos_dois_canais.sql — O resultado da troca de modelo vai ao WhatsApp do Jean e ao e-mail (DEC-341; travas
-- 63 e 83). A troca e o "só testar" que passaram ou falharam saem pelo WhatsApp dela ao número do Jean (com o número
-- dela no ar) e também por e-mail; com o número fora do ar, ou se o WhatsApp falhar, só pelo e-mail, como sempre. O
-- resto da DEC-300 fica igual: os outros alarmes do sistema continuam só por e-mail.
-- Travado (trava 67): cita a troca de modelo (trava 63); muda só por PR, com "Travado" no título.
-- Quem usa: o 30 (o "Ver o canal" lê o canal e o "nos_dois"; depois de anotar o WhatsApp, o "Também por e-mail?" manda
--   o e-mail).
-- O que é:
--   - ml.aviso_nos_dois(evento, detalhe): o aviso que sai pelo WhatsApp e pelo e-mail; hoje, só o resultado da troca
--     de modelo (o evento troca_modelo, passou ou falhou, troca ou teste);
--   - ml.canal_do_aviso(evento, detalhe), a do 105: o aviso nos dois canais vai como o aviso do negócio (o WhatsApp com
--     o número dela no ar; senão, o e-mail); o alarme do sistema, sempre por e-mail; o resto, como antes.
-- A ml.aviso_do_sistema não muda: a troca que falhou continua sendo alarme (o e-mail sai sempre).
-- Apaga dado: não.
-- Pode rodar de novo: sim. CREATE OR REPLACE e REVOKE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.aviso_nos_dois(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') = 'troca_modelo'
     AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ (passou|falhou)( |$)';
$fn$;
COMMENT ON FUNCTION ml.aviso_nos_dois(text, text) IS 'O aviso que sai pelo WhatsApp do Jean e também por e-mail: o resultado da troca de modelo e do "só testar", passou ou falhou (DEC-341).';
REVOKE ALL ON FUNCTION ml.aviso_nos_dois(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.canal_do_aviso(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.aviso_nos_dois(p_evento, p_detalhe) THEN ml.canal_do_aviso()
              WHEN ml.aviso_do_sistema(p_evento, p_detalhe) THEN 'email'
              ELSE ml.canal_do_aviso() END;
$fn$;
COMMENT ON FUNCTION ml.canal_do_aviso(text, text) IS 'Workflow 30: o resultado da troca de modelo pelo WhatsApp com o número dela no ar, e o 30 manda também o e-mail (DEC-341); o alarme do sistema sempre por e-mail; o resto, WhatsApp com o número dela no ar, senão e-mail (DEC-300).';
REVOKE ALL ON FUNCTION ml.canal_do_aviso(text, text) FROM PUBLIC;
