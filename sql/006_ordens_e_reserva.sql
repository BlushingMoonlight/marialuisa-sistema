-- 006_ordens_e_reserva.sql — As ordens do Jean pelo WhatsApp (o 17), as mensagens sem resposta de volta à IA (o 05) e a
-- reserva ligada até a chave do Claude.
--
-- O que é: (1) a reserva da OpenAI começa ligada, porque a chave do Claude ainda não está na credencial (DEC-084); o 05,
--   de hora em hora, tenta o Claude e desliga a reserva sozinho quando ele responder; (2) a função que devolve ao 05 as
--   mensagens que ficaram sem resposta da IA, uma por contato (a mais nova); (3) as que dizem ao 17 o resultado do comando
--   que ele rodou, para responder ao Jean (DEC-085).
-- Quem usa: o 05 (ml.retomar_sem_resposta_ia) e o 17 (ml.ponto_dos_comandos, ml.resultado_do_comando, ml.criar_ordem_pendente,
--   ml.confirmar_ordem).
-- Pode rodar de novo: sim. Rodado de novo (num banco restaurado ou novo), religa a reserva, e o 05 a desliga na hora
--   seguinte se o Claude responder, avisando o Jean; o resto é CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. A reserva até a chave do Claude (DEC-084). A IA das conversas e das ordens usa a OpenAI até o 05 ver o Claude
-- responder. Sem aviso: o Jean sabe que a chave ainda não entrou.
DO $do$ BEGIN PERFORM ml.marcar_reserva(true); END $do$;

-- 2. O 05: as mensagens que ficaram "sem resposta da IA" (as duas IAs fora, DEC-069). Uma por contato, a mais nova, que
-- a IA responde lendo a conversa toda; as mais velhas do mesmo contato, e as de contato que saiu ou de missão parada,
-- voltam a "recebida", para não ficarem esperando para sempre.
CREATE OR REPLACE FUNCTION ml.retomar_sem_resposta_ia()
RETURNS TABLE (mensagem_id bigint, contato_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  UPDATE ml.mensagens m SET estado = 'recebida'
  WHERE m.estado = 'sem_resposta_ia'
    AND (EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id)
         -- o contato saiu ou a missão parou: não há o que responder, e a mensagem sai da espera
         OR NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                        WHERE k.id = m.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'em_andamento'));
  RETURN QUERY SELECT m.id, m.contato_id FROM ml.mensagens m WHERE m.estado = 'sem_resposta_ia' ORDER BY m.criada_em, m.id;
END
$fn$;
COMMENT ON FUNCTION ml.retomar_sem_resposta_ia() IS 'Workflow 05: as mensagens sem resposta da IA, a mais nova de cada contato, para mandar de novo ao 21 (DEC-069, DEC-085).';

-- 3. O 17: onde estava o registro dos comandos antes de rodar a ordem, e o resultado do comando que ela rodou depois
-- disso (só o do tipo esperado), para responder ao Jean no chat dele (DEC-081). Só códigos fixos, sem o pedido.
CREATE OR REPLACE FUNCTION ml.ponto_dos_comandos()
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(max(id), 0) FROM ml.comandos;
$fn$;
COMMENT ON FUNCTION ml.ponto_dos_comandos() IS 'Workflow 17: o último registro de comando antes de rodar a ordem (DEC-085).';

CREATE OR REPLACE FUNCTION ml.resultado_do_comando(p_depois bigint, p_comando text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT jsonb_build_object('comando', c.comando, 'missao_id', c.missao_id, 'feito', c.feito,
                     'motivo', c.motivo, 'recusas', c.recusas)
                   FROM ml.comandos c WHERE c.id > COALESCE(p_depois, 0) AND c.comando = p_comando ORDER BY c.id DESC LIMIT 1),
                  jsonb_build_object('feito', NULL));
$fn$;
COMMENT ON FUNCTION ml.resultado_do_comando(bigint, text) IS 'Workflow 17: o resultado do comando que a ordem rodou (do tipo esperado, depois do ponto); sem ele, feito vazio (DEC-081, DEC-085).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
