-- 066_revisora_saiu.sql — A Revisora saiu por inteiro (DEC-235, substitui a DEC-233): o caminho da resposta volta ao
-- de antes dela, e sai do banco o que o sql/064 criou só para ela. A resposta que ficou sem resposta desde a
-- publicação dela volta para a espera da IA, e o 05 a responde.
--
-- Quem usa: ninguém mais chama o que sai aqui (o workflow 24 saiu da pasta n8n/ e a publicação o arquiva; o 21 não o
--   chama mais). O 05 lê a mensagem que volta para a espera da IA (sem_resposta_ia) e manda o 21 responder.
-- Pode rodar de novo: sim. DROP ... IF EXISTS; os DELETE só acham o que ainda existe; a conferência da coluna operacao
--   do diário é trocada de novo; o UPDATE só pega a mensagem que ainda está "recebida".
-- O que é:
--   - Saem as funções ml.revisar_codigo, ml.regras_do_juiz, ml.registrar_revisao, ml.perguntas_parecidas e
--     ml.perguntas_do_texto, e as tabelas ml.revisora e ml.revisora_regras (com o ajuste e as regras do juiz).
--   - Os vereditos dela saem do diário de bordo (operação "revisar", também nos totais por dia e por mês), e a coluna
--     operacao volta a não aceitar "revisar". É a única vez que o diário perde linha com menos de 6 meses (trava 65), com
--     o ok do Jean (04/12/2026): o gatilho só-acréscimo fica desligado só durante o DELETE, dentro desta transação.
--     As linhas de custo do juiz (papel "revisora", operação "chat") ficam: o teto soma o que foi gasto.
--   - As retenções dela saem: os avisos "revisora_reteve".
--   - Sai o manual papel_revisora publicado, e a linha "revisora" da tabela de modelos (ml.modelos, trava 63). A
--     conferência da coluna papel das duas tabelas fica como está (o sql/062 e o sql/063 rodam de novo nos testes); a
--     Revisora só volta por decisão nova do Jean, num PR.
--   - A resposta que o 21 não gravou (ele falhava em toda resposta desde a publicação da Revisora, 03/12 às 22h48):
--     a última mensagem recebida de cada contato desde então, sem nenhuma resposta dela depois e que não seja só a
--     cortesia depois da missão, volta para a espera da IA (sem_resposta_ia, tentativas 0). O 05 a responde na próxima
--     rodada, se a missão estiver em andamento; a da missão pausada, quando o Jean a retomar.
-- Apaga dado: sim, só o da Revisora (as tabelas dela, os vereditos e as retenções), com o ok do Jean (04/12/2026).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O código e o ajuste da Revisora ----------
DROP FUNCTION IF EXISTS ml.revisar_codigo(text, bigint, text[], boolean);
DROP FUNCTION IF EXISTS ml.regras_do_juiz();
DROP FUNCTION IF EXISTS ml.registrar_revisao(bigint, text, text[], integer, boolean);
DROP FUNCTION IF EXISTS ml.perguntas_parecidas(text, text);
DROP FUNCTION IF EXISTS ml.perguntas_do_texto(text);
DROP TABLE IF EXISTS ml.revisora_regras;
DROP TABLE IF EXISTS ml.revisora;

-- ---------- Os vereditos saem do diário (uma vez, com o ok do Jean) ----------
ALTER TABLE ml.diario DISABLE TRIGGER so_acrescimo;
DELETE FROM ml.diario WHERE operacao = 'revisar';
ALTER TABLE ml.diario ENABLE TRIGGER so_acrescimo;
DELETE FROM ml.diario_dias WHERE operacao = 'revisar';
DELETE FROM ml.diario_meses WHERE operacao = 'revisar';

ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_operacao_check;
ALTER TABLE ml.diario ADD CONSTRAINT diario_operacao_check
  CHECK (operacao IN ('chat', 'batch', 'busca', 'receber', 'enviar', 'descartar', 'reter', 'teto'));
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito (gen_ai.operation.name): chat, batch, busca, receber, enviar, descartar, reter ou teto.';

-- ---------- As retenções, o manual e o modelo dela ----------
DELETE FROM ml.avisos WHERE evento = 'revisora_reteve';
DELETE FROM ml.manuais WHERE papel = 'papel_revisora';
DELETE FROM ml.modelos WHERE papel = 'revisora';

-- ---------- A resposta que ficou sem resposta volta para a espera da IA ----------
-- O 21 falhou no "Gravar a resposta" em toda resposta desde a publicação da Revisora (DEC-235): a mensagem ficou
-- "recebida", e o 05 só tenta de novo a que está na espera da IA. Só a última recebida de cada contato, sem nenhuma
-- resposta dela depois (na fila, enviada ou retida).
UPDATE ml.mensagens m SET estado = 'sem_resposta_ia', tentativas = 0
WHERE m.direcao = 'entrada' AND m.estado = 'recebida'
  AND m.criada_em >= timestamptz '2026-12-03 22:45:00-03'
  -- A cortesia depois da missão ("obrigado") fica sem resposta, como sempre (DEC-178).
  AND NOT (m.depois_da_missao AND m.texto IS NOT NULL AND ml.so_cortesia(m.texto))
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id)
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id
                    AND s.estado IN ('na_fila', 'enviada', 'retida'));
