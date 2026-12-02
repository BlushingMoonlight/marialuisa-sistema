-- 006_ordens_e_reserva.sql — As ordens do Jean pelo WhatsApp (o 17), as mensagens sem resposta de volta à IA (o 05) e a
-- reserva ligada até a chave do Claude.
--
-- O que é: (1) a reserva da OpenAI começa ligada, porque a chave do Claude ainda não está na credencial (DEC-084); o 05,
--   de hora em hora, tenta o Claude e desliga a reserva sozinho quando ele responder; (2) a função que devolve ao 05 as
--   mensagens que ficaram sem resposta da IA, uma por contato (a mais nova); (3) a que diz ao 17 o resultado do último
--   comando, para ele responder ao Jean (DEC-085).
-- Quem usa: o 05 (ml.retomar_sem_resposta_ia) e o 17 (ml.resultado_do_ultimo_comando, ml.criar_ordem_pendente,
--   ml.confirmar_ordem).
-- Pode rodar de novo: sim. A reserva só muda se estiver desligada; o resto é CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. A reserva até a chave do Claude (DEC-084). A IA das conversas e das ordens usa a OpenAI até o 05 ver o Claude
-- responder. Sem aviso: o Jean sabe que a chave ainda não entrou.
DO $do$ BEGIN PERFORM ml.marcar_reserva(true); END $do$;

-- 2. O 05: as mensagens que ficaram "sem resposta da IA" (as duas IAs fora, DEC-069). Uma por contato, a mais nova, que
-- a IA responde lendo a conversa toda; as mais velhas do mesmo contato voltam a "recebida", para não ficarem esperando
-- para sempre.
CREATE OR REPLACE FUNCTION ml.retomar_sem_resposta_ia()
RETURNS TABLE (mensagem_id bigint, contato_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  UPDATE ml.mensagens m SET estado = 'recebida'
  WHERE m.estado = 'sem_resposta_ia'
    AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id);
  RETURN QUERY SELECT m.id, m.contato_id FROM ml.mensagens m WHERE m.estado = 'sem_resposta_ia' ORDER BY m.criada_em, m.id;
END
$fn$;
COMMENT ON FUNCTION ml.retomar_sem_resposta_ia() IS 'Workflow 05: as mensagens sem resposta da IA, a mais nova de cada contato, para mandar de novo ao 21 (DEC-069, DEC-085).';

-- 3. O 17: o resultado do último comando (feito ou recusado, o motivo e as recusas), para responder ao Jean no chat
-- dele. Só códigos fixos, sem o pedido.
CREATE OR REPLACE FUNCTION ml.resultado_do_ultimo_comando()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT jsonb_build_object('comando', c.comando, 'missao_id', c.missao_id, 'feito', c.feito,
                     'motivo', c.motivo, 'recusas', c.recusas)
                   FROM ml.comandos c WHERE c.quando > now() - interval '2 minutes' ORDER BY c.id DESC LIMIT 1),
                  jsonb_build_object('feito', NULL));
$fn$;
COMMENT ON FUNCTION ml.resultado_do_ultimo_comando() IS 'Workflow 17: o resultado do comando que acabou de rodar, para a resposta ao Jean (DEC-085).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
