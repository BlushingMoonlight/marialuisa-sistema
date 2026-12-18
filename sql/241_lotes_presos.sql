-- 241_lotes_presos.sql — Nenhum lote fica esperando para sempre: a missão encerrada fecha os lotes dela, e a correção
-- que esperava o "pode" vence em 2 dias úteis (DEC-485; travas 103 e 145; seção 3.17 do docs/fluxo/negocios.md).
-- O que é: a missão encerrada fecha os lotes que esperavam, a correção sem o "pode" do Jean vence em 2 dias úteis, e a
--   limpeza, pela mesma regra, do que já estava preso (o detalhe logo abaixo).
-- Quem usa: o 09 (a ml.vencer_reservas) e todo encerramento de missão (pelo gatilho).
-- Pode rodar de novo: sim. CREATE OR REPLACE, DROP TRIGGER IF EXISTS, e a limpeza só pega o que ainda espera.
-- Apaga dado: não apaga linha; altera dado em produção (fecha lotes que esperavam e descarta as mensagens deles que não
--   saíram), com o ok do Jean dado em 18/12/2026.
-- O detalhe: em 18/12/2026, a "Ler estado" mostrava três lotes esperando havia dias:
--   - dois lotes de abertura de missões encerradas em 04/12: o encerramento descartava as mensagens da fila, mas o lote
--     continuava "esperando" (nem liberado nem recusado), e aparecia em lotes_esperando para sempre;
--   - um lote do tipo "recado" na missão do atendimento da RXSync, desde 14/12. Não era um recado do Jean (o recado dele
--     nasce liberado e sai na hora, DEC-097): era uma resposta da Maria segurada pela trava 103 (a correção, que usa
--     um lote do tipo recado e espera o "pode" do Jean). A correção não tinha prazo, ao contrário da confirmação de
--     reunião, que vence em 2 dias úteis (trava 56).
--   Este arquivo:
--   1. a ml.fechar_lotes_da_missao fecha os lotes que esperam numa missão: o lote fica recusado e a mensagem que ainda
--      estava na fila é descartada ("missao_encerrada"). Ficam o agradecimento e a confirmação de reunião que espera o
--      ok (ela sai mesmo depois do fim da missão e já vence sozinha em 2 dias úteis, trava 56);
--   2. o gatilho ml.missao_encerrada_fecha_lotes chama a ml.fechar_lotes_da_missao em todo encerramento, venha de onde
--      vier (o 12, a API dos negócios, a ordem direta, o esquecer alguém, o fim do prazo);
--   3. a ml.vencer_correcoes: a correção sem o "pode" do Jean em 2 dias úteis cai, sem sair (a mensagem descartada com
--      "correcao_vencida"), como a reserva de reunião; a ml.vencer_reservas do 09 (de 15 em 15 minutos) a chama;
--   4. a limpeza do que já está preso, pela regra e nunca por número: os lotes que esperam em missões encerradas e as
--      correções com mais de 2 dias úteis.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A missão encerrada fecha os lotes dela ----------
CREATE OR REPLACE FUNCTION ml.fechar_lotes_da_missao(p_missao bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_ids bigint[];
BEGIN
  -- A confirmação de reunião que espera o ok fica: ela sai mesmo depois do fim da missão e já vence sozinha em 2 dias
  -- úteis (DEC-197, trava 56).
  SELECT array_agg(l.id) INTO v_ids FROM ml.lotes l
  WHERE l.missao_id = p_missao AND NOT l.liberado AND NOT l.recusado AND l.tipo <> 'agradecimento'
    AND NOT EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = l.id AND rs.estado = 'esperando');
  IF v_ids IS NULL THEN RETURN 0; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'missao_encerrada'
  WHERE lote_id = ANY (v_ids) AND estado IN ('na_fila', 'retida', 'sem_resposta_ia');
  UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = ANY (v_ids);
  RETURN array_length(v_ids, 1);
END
$fn$;
COMMENT ON FUNCTION ml.fechar_lotes_da_missao(bigint) IS 'A missão encerrada fecha os lotes que ainda esperavam (menos o agradecimento): o lote recusado e a mensagem que não saiu descartada, sem mandar nada; ficam o agradecimento e a confirmação de reunião que espera o ok (DEC-485, trava 145).';
REVOKE ALL ON FUNCTION ml.fechar_lotes_da_missao(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.missao_encerrada_fecha_lotes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.fechar_lotes_da_missao(NEW.id);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.missao_encerrada_fecha_lotes() IS 'Gatilho da ml.missoes: no encerramento, de qualquer caminho, os lotes que esperavam fecham (DEC-485, trava 145).';
REVOKE ALL ON FUNCTION ml.missao_encerrada_fecha_lotes() FROM PUBLIC;
DROP TRIGGER IF EXISTS missao_encerrada_fecha_lotes ON ml.missoes;
CREATE TRIGGER missao_encerrada_fecha_lotes AFTER UPDATE OF estado ON ml.missoes
  FOR EACH ROW WHEN (NEW.estado = 'encerrada' AND OLD.estado IS DISTINCT FROM 'encerrada')
  EXECUTE FUNCTION ml.missao_encerrada_fecha_lotes();

-- ---------- 2. A correção sem o "pode" vence em 2 dias úteis ----------
CREATE OR REPLACE FUNCTION ml.vencer_correcoes()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_ids bigint[];
BEGIN
  -- O lote que o Jean está decidindo agora fica para a próxima rodada (SKIP LOCKED), como na reserva.
  SELECT array_agg(l.id) INTO v_ids FROM (
    SELECT l.id FROM ml.lotes l JOIN ml.correcoes c ON c.lote_id = l.id
    WHERE NOT l.liberado AND NOT l.recusado AND ml.somar_dias_uteis(l.criado_em, 2) <= now()
    FOR UPDATE OF l SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN 0; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'correcao_vencida'
  WHERE lote_id = ANY (v_ids) AND estado IN ('na_fila', 'retida');
  UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = ANY (v_ids);
  RETURN array_length(v_ids, 1);
END
$fn$;
COMMENT ON FUNCTION ml.vencer_correcoes() IS 'Workflow 09 (pela ml.vencer_reservas): a correção que esperava o "pode" do Jean (trava 103) há 2 dias úteis cai sem sair, com a mensagem descartada como "correcao_vencida" (DEC-485, trava 145).';
REVOKE ALL ON FUNCTION ml.vencer_correcoes() FROM PUBLIC;

-- A ml.vencer_reservas do 060, que agora vence também as correções (DEC-485). O resto fica igual.
-- 2 dias úteis sem resposta do Jean: a reserva cai, a confirmação não sai, e o Jean é avisado.
CREATE OR REPLACE FUNCTION ml.vencer_reservas()
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r ml.reservas;
BEGIN
  -- A correção sem o "pode" em 2 dias úteis cai também, sem aviso novo (DEC-485).
  PERFORM ml.vencer_correcoes();
  -- O lote que o Jean está decidindo agora fica para a próxima rodada (SKIP LOCKED): o ok e o vencimento nunca se
  -- travam um ao outro.
  FOR r IN SELECT rs.* FROM ml.reservas rs JOIN ml.lotes l ON l.id = rs.lote_id
           WHERE rs.estado = 'esperando' AND rs.vence_em <= now() AND NOT l.liberado AND NOT l.recusado
           FOR UPDATE OF rs, l SKIP LOCKED LOOP
    UPDATE ml.reservas SET estado = 'vencida', decidida_em = now() WHERE id = r.id;
    IF r.lote_id IS NOT NULL THEN
      UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = r.lote_id AND NOT liberado AND NOT recusado;
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'reserva_vencida' WHERE lote_id = r.lote_id AND estado = 'na_fila';
    END IF;
    aviso := 'reuniao_vencida';
    missao_id := r.missao_id;
    detalhe := COALESCE((SELECT ml.texto_do_aviso(k.nome, 80) FROM ml.contatos k WHERE k.id = r.contato_id), 'Um contato')
      || ' pediu uma reunião ' || ml.horario_falado(r.inicio);
    RETURN NEXT;
  END LOOP;
  -- As reservas decididas há mais de 6 meses saem, como as conversas (trava 14).
  DELETE FROM ml.reservas WHERE estado <> 'esperando' AND criada_em < now() - interval '6 months';
  -- A exceção do dia que já passou sai (DEC-202).
  DELETE FROM ml.reuniao_excecoes e WHERE e.dia < (now() AT TIME ZONE 'America/Sao_Paulo')::date;
END
$fn$;
COMMENT ON FUNCTION ml.vencer_reservas() IS 'Workflow 09: a reserva sem resposta do Jean em 2 dias úteis cai, sem mandar a confirmação, e devolve o aviso "reuniao_vencida" (DEC-197); a correção sem o "pode" em 2 dias úteis cai também, sem aviso (DEC-485).';

-- ---------- 3. A limpeza do que já está preso (pela regra, nunca por número) ----------
SELECT ml.fechar_lotes_da_missao(mi.id) FROM ml.missoes mi
WHERE mi.estado = 'encerrada'
  AND EXISTS (SELECT 1 FROM ml.lotes l WHERE l.missao_id = mi.id AND NOT l.liberado AND NOT l.recusado AND l.tipo <> 'agradecimento'
                AND NOT EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = l.id AND rs.estado = 'esperando'));
SELECT ml.vencer_correcoes();
