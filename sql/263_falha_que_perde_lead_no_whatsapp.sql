-- 263_falha_que_perde_lead_no_whatsapp.sql — A falha que pode perder um lead avisa o Jean pelo WhatsApp na hora, além do
-- e-mail (DEC-514; a exceção da trava 83, pedida pelo Jean em 22/12/2026).
--
-- O que é: a ml.aviso_nos_dois (sobre a do sql/129) passa a dizer sim também para a falha nova, a que continua e a que
--   voltou dos workflows por onde um lead entra ou sai: 90, 92, 93, 95 e 98 (a API e as fichas), 94 (a saída ao negócio)
--   e 22 (o envio da fila). A ml.canal_do_aviso já lê esta função: com o número no ar, WhatsApp e e-mail; fora, e-mail.
--   Uma vez por falha aberta e o lembrete de 6 em 6 horas continuam os de sempre (ml.registrar_falha e
--   ml.vigiar_falhas_e_comandos). O detalhe só tem o workflow, o tipo do erro e o nó: nunca dado de contato.
-- Quem usa: o 30 (o nó "Ver o canal").
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Apaga dado: não. Muda dado de produção: não.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.aviso_nos_dois(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (COALESCE(p_evento, '') = 'troca_modelo'
          AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ (passou|falhou)( |$)')
      -- A falha que pode perder um lead (DEC-514).
      OR (COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou')
          AND COALESCE(p_detalhe, '') ~ '^(22|90|92|93|94|95|98) - ');
$fn$;
COMMENT ON FUNCTION ml.aviso_nos_dois(text, text) IS 'O aviso que vai pelo WhatsApp do Jean e também por e-mail: o resultado da troca de modelo (DEC-341) e a falha dos workflows por onde um lead entra ou sai, 22, 90, 92, 93, 94, 95 e 98 (DEC-514, trava 83).';
REVOKE ALL ON FUNCTION ml.aviso_nos_dois(text, text) FROM PUBLIC;
