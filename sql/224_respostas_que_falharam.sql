-- 224_respostas_que_falharam.sql — As mensagens que ficaram sem resposta porque o "Gravar a resposta" do 21 falhava
-- (DEC-466): voltam à IA pelo caminho de sempre, o 05.
-- Quem usa: este arquivo, uma vez, no Merge (a ml.retomar_respostas_que_falharam); depois, só o Jean, por um SQL novo,
--   se a mesma coisa acontecer de novo.
-- Pode rodar de novo: sim. CREATE OR REPLACE; a chamada só marca a mensagem que ainda está "recebida", sem resposta
--   depois dela.
-- Apaga dado: não. Só muda o estado da mensagem de "recebida" para "sem resposta da IA".
--
-- O que é: o defeito de 16 e 17/12/2026. Desde a DEC-450 (a mesma pessoa, $38) e a DEC-454 (como chegou, $39), o nó
-- "Gravar a resposta" do 21 tinha "$38::jsonb" e "$39::jsonb". O n8n escreve os valores no texto da consulta: com os
-- dois vazios (o caso de quase toda resposta), o Postgres recusava o "''::jsonb" antes de o CASE escolher, a consulta
-- inteira voltava atrás e nenhuma resposta entrava na fila (o mesmo defeito do $33 da DEC-235). O 21 corrigido passa os
-- dois pelo NULLIF. A mensagem que falhou ficou "recebida", e o 05 só manda de novo ao 21 a que está "sem resposta da
-- IA" (ml.retomar_sem_resposta_ia, DEC-145): sem este arquivo, só a pessoa que escrevesse de novo teria resposta.
-- A função marca, de cada contato, só a mensagem mais nova (como o 05), que não foi tratada pela resposta fixa e que
-- não tem nenhuma mensagem dela depois; só de contato ativo, que não saiu, de missão em andamento. O 05 responde de hora
-- em hora, até 3 tentativas, com a janela, a cota, o teto de verba e as conferências de sempre (nada sai sem passar por
-- elas). Fora das missões da empresa, o 93 avisa o Jean de cada uma (DEC-419), como sempre.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.retomar_respostas_que_falharam(p_desde timestamptz, p_ate timestamptz)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF p_desde IS NULL OR p_ate IS NULL OR p_ate <= p_desde THEN RETURN 0; END IF;
  UPDATE ml.mensagens m SET estado = 'sem_resposta_ia'
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = m.contato_id
    AND m.direcao = 'entrada' AND m.estado = 'recebida'
    AND m.criada_em >= p_desde AND m.criada_em < p_ate
    AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'em_andamento'
    AND NOT ml.tratada_pela_fixa(m.id)
    -- a mais nova do contato (a de antes é respondida junto, como no 05)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
                      AND NOT ml.tratada_pela_fixa(x.id))
    -- nada dela depois: nem resposta, nem recado, nem retorno
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id);
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.retomar_respostas_que_falharam(timestamptz, timestamptz) IS 'DEC-466: marca como "sem resposta da IA" a mensagem mais nova de cada contato ativo, de missão em andamento, que ficou sem nenhuma mensagem dela depois, entre as duas datas; o 05 manda de novo ao 21.';
REVOKE ALL ON FUNCTION ml.retomar_respostas_que_falharam(timestamptz, timestamptz) FROM PUBLIC;

-- Desde a publicação da DEC-450 no 21 (16/12/2026, 15:30 de Brasília) até agora.
SELECT ml.retomar_respostas_que_falharam('2026-12-16 15:30:00-03', now());
