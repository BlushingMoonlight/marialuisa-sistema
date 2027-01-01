-- 402_limite_do_audio.sql — O áudio só vai à transcrição dentro do limite (DEC-663, trava 62).
-- Quem usa: o 20 (o nó "Conferir o limite do áudio"), antes de mandar o áudio à OpenAI.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: até 5 minutos por áudio, até 10 por hora de cada contato, e só com a verba do dia e do mês livre. Fora disso, o áudio entra como o que não deu
-- para ouvir, e ela pede por escrito.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS audios_desde timestamptz;
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS audios_na_hora smallint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.contatos.audios_desde IS 'O começo da hora em que os áudios deste contato estão sendo contados (DEC-663).';
COMMENT ON COLUMN ml.contatos.audios_na_hora IS 'Quantos áudios deste contato foram à transcrição desde o audios_desde, até 10 por hora (DEC-663).';

CREATE OR REPLACE FUNCTION ml.pode_transcrever(p_contato bigint, p_segundos integer, p_bytes bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O tempo que o WhatsApp diz e, por garantia, o tamanho: 5 minutos de voz cabem em 2 MB.
  IF COALESCE(p_segundos, 0) > 300 OR COALESCE(p_bytes, 0) > 2000000 THEN RETURN false; END IF;
  IF ml.verba_conta()->>'corta' IS NOT NULL THEN RETURN false; END IF;
  -- Conta antes de mandar, numa gravação só: vários ao mesmo tempo não passam juntos do limite.
  UPDATE ml.contatos SET
    audios_na_hora = CASE WHEN audios_desde > now() - interval '1 hour' THEN audios_na_hora + 1 ELSE 1 END,
    audios_desde = CASE WHEN audios_desde > now() - interval '1 hour' THEN audios_desde ELSE now() END
  WHERE id = p_contato AND NOT (audios_na_hora >= 10 AND COALESCE(audios_desde > now() - interval '1 hour', false));
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.pode_transcrever(bigint, integer, bigint) IS 'Workflow 20, antes de transcrever (DEC-663, trava 62): até 5 minutos e 2 MB por áudio, até 10 por hora de cada contato, e só com a verba livre; verdadeiro conta o áudio.';
REVOKE ALL ON FUNCTION ml.pode_transcrever(bigint, integer, bigint) FROM PUBLIC;
