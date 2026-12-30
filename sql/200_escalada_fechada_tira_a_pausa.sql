-- 200_escalada_fechada_tira_a_pausa.sql — A missão encerrada que fecha a escalada tira a pausa do contato junto
-- (DEC-432, trava 130), e a limpeza das escaladas antigas que ficaram abertas com a missão já encerrada (#252).
-- Quem usa: o gatilho ml.fechar_escaladas_da_missao, em todo encerramento de missão (o comando do 12, o esquecer, o fim
--   do lote, o encerramento pela API); o 17 e o 73 leem a pausa e a conversa segurada pela ml.escalada_fechada.
-- Pode rodar de novo: sim. CREATE OR REPLACE; a limpeza só muda o que ainda está aberto ou pausado, e na segunda vez
--   não acha nada.
-- Apaga dado: não. Muda dado de produção (com o ok do Jean de 15/12/2026, 13h58): a escalada aberta de uma missão já
--   encerrada passa a "fechada", com o motivo e a hora, e o contato dela sai da pausa. Nenhuma linha é apagada.
--
-- O que é: em 2 partes.
--   1. O gatilho (DEC-432, a Q-158 respondida): a missão encerrada só responde (não puxa conversa, mas responde quem
--      escreve). Então, quando ela fecha a escalada (DEC-427), a pausa do contato sai junto, para que quem voltar a
--      escrever tenha a resposta de uma vez da DEC-178. Só a pausa da escalada e da Supervisora (contatos.pausa), nunca
--      a conversa segurada pelo Projeto (contatos.segurada_em), nem a saída, o bloqueio ou a lista do não.
--   2. A limpeza (o ok do Jean ao SQL descrito no #252): as escaladas que esperam o Jean ou foram liberadas e não
--      usadas, abertas antes do fim de uma missão (não permanente) já encerrada, fecham como o gatilho fecharia (a que
--      nasceu depois do fim, como um pedido de LGPD de quem voltou a escrever, fica esperando o Jean); e os contatos
--      dessas missões que ainda têm a pausa de uma escalada fechada saem dela, como na parte 1. Conta as linhas no
--      registro da aplicação (NOTICE), sem dado de contato.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O gatilho: a escalada fechada tira a pausa ----------
-- A do sql/197, com a pausa saindo junto (DEC-432); o resto igual.
CREATE OR REPLACE FUNCTION ml.fechar_escaladas_da_missao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  WITH fechadas AS (
    UPDATE ml.escaladas e SET estado = 'fechada', fechada_em = now(), fechada_por = 'missao_encerrada'
    FROM ml.contatos c
    WHERE c.id = e.contato_id AND c.missao_id = NEW.id AND e.estado IN ('esperando', 'liberada')
    RETURNING e.contato_id)
  -- A missão encerrada só responde (DEC-432): o contato sai da pausa que a escalada pôs. A conversa segurada pelo
  -- Projeto (segurada_em) é outra marca e fica.
  UPDATE ml.contatos k SET pausado_em = NULL, pausa = NULL
  WHERE k.id IN (SELECT contato_id FROM fechadas) AND k.pausado_em IS NOT NULL;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.fechar_escaladas_da_missao() IS 'Gatilho: a missão encerrada (fora a permanente, que reabre com o lead novo e guarda a escalada para o Jean liberar), por qualquer caminho, fecha as escaladas dos contatos dela que esperam o Jean ou que ainda não foram usadas, com a marca missao_encerrada (DEC-427, trava 130), e tira a pausa desses contatos, porque a missão encerrada só responde (DEC-432).';
REVOKE ALL ON FUNCTION ml.fechar_escaladas_da_missao() FROM PUBLIC;

-- A do sql/199, com a conversa segurada pelo Projeto à parte: o contato que saiu da pausa mas tem a conversa segurada
-- também não recebe resposta, e o Jean ouve isso, nunca "eu respondo uma vez".
CREATE OR REPLACE FUNCTION ml.escalada_fechada(p_escalada bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('escalada_id', e.id, 'fechada_por', e.fechada_por,
                            'quando', ml.quando_foi(e.fechada_em, now()),
                            -- Desde a DEC-432 a missão encerrada tira a pausa ao fechar; o pausado só aparece se outra
                            -- escalada pausou o contato depois.
                            'pausado', EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = e.contato_id AND k.pausado_em IS NOT NULL),
                            'segurada', EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = e.contato_id AND k.segurada_em IS NOT NULL),
                            'hora', to_char(e.fechada_em AT TIME ZONE 'America/Sao_Paulo', 'HH24"h"MI'))
  FROM ml.escaladas e WHERE e.id = p_escalada;
$fn$;
COMMENT ON FUNCTION ml.escalada_fechada(bigint) IS 'O que o Jean ouve da escalada fechada (DEC-430, DEC-431), igual pelo WhatsApp (o 17) e pelo Projeto (o 73): o número, o porquê gravado, quando (o dia e a hora), se o contato continua pausado (desde a DEC-432, a missão encerrada tira a pausa ao fechar; o pausado só aparece se outra escalada pausou o contato depois) e se a conversa está segurada pelo Projeto.';
REVOKE ALL ON FUNCTION ml.escalada_fechada(bigint) FROM PUBLIC;

-- ---------- 2. A limpeza das escaladas antigas (#252) ----------
DO $do$
DECLARE n_esc integer; n_pausa integer;
BEGIN
  -- As escaladas abertas de missão já encerrada (fora a permanente), como o gatilho fecharia.
  UPDATE ml.escaladas e SET estado = 'fechada', fechada_em = now(), fechada_por = 'missao_encerrada'
  FROM ml.contatos c JOIN ml.missoes mi ON mi.id = c.missao_id
  WHERE c.id = e.contato_id AND mi.estado = 'encerrada' AND NOT mi.permanente AND e.estado IN ('esperando', 'liberada')
    -- Só a que nasceu antes do fim: a que nasceu depois (a pessoa voltou a escrever, o pedido de LGPD) o gatilho nunca
    -- fecharia, e fica esperando o Jean.
    AND e.criada_em <= COALESCE(mi.encerrada_em, now());
  GET DIAGNOSTICS n_esc = ROW_COUNT;
  -- Os contatos dessas missões que ainda estão pausados, com uma escalada fechada pela missão encerrada e nenhuma
  -- esperando o Jean, saem da pausa (DEC-432): também os que o gatilho do sql/197 fechou antes desta regra.
  UPDATE ml.contatos k SET pausado_em = NULL, pausa = NULL
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.estado = 'encerrada' AND NOT mi.permanente AND k.pausado_em IS NOT NULL
    AND EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'fechada' AND e.fechada_por = 'missao_encerrada')
    AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando');
  GET DIAGNOSTICS n_pausa = ROW_COUNT;
  RAISE NOTICE 'sql/200: % escalada(s) fechada(s) e % contato(s) fora da pausa', n_esc, n_pausa;
END
$do$;
