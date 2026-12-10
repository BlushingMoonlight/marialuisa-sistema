-- 132_ritmo_de_conversa.sql — A Maria responde no ritmo de uma pessoa digitando, sem esperar minutos (DEC-344; muda a
-- DEC-173 no silêncio). Regra do Jean de 10/12/2026: resposta imediata; entre um balão e outro, só o tempo proporcional
-- de digitar a linha. Antes, ela esperava de 40 a 55 segundos de silêncio antes de responder, e o 22 mandava um balão
-- por minuto; agora, de 8 a 12 segundos de silêncio (de 15 a 20 com áudio no último minuto, para a transcrição), e o 22
-- roda de 20 em 20 segundos (no workflow, não aqui). O "digitando..." de cada balão (ml.tempo_digitando) fica igual.
-- Quem usa: o 21 ("Quanto esperar").
-- O que é: a ml.silencio_segundos com o silêncio novo.
-- Apaga dado: não.
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.silencio_segundos(p_mensagem bigint)
RETURNS integer
LANGUAGE sql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.mensagens a ON a.contato_id = m.contato_id
                            WHERE m.id = p_mensagem AND a.direcao = 'entrada' AND a.tipo = 'audio'
                              AND a.criada_em >= m.criada_em - interval '60 seconds')
              THEN 15 + floor(random() * 6)::int
              ELSE 8 + floor(random() * 5)::int END;
$fn$;
COMMENT ON FUNCTION ml.silencio_segundos(bigint) IS 'Workflow 21: os segundos de silêncio antes de responder, de 8 a 12, e de 15 a 20 com áudio no último minuto (DEC-344; eram 40 a 55, DEC-173).';

