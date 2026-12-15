-- 202_missao_encerrada_so_responde.sql — Na prospecção, a missão encerrada só responde, para tudo (DEC-437, sobre a
-- DEC-434): o retorno da proposta também para, e a relação aberta de uma prospecção encerrada fecha depois da janela de
-- silêncio de sempre, sem esperar a data de um retorno que não vem mais; o aviso do fim diz que a missão acabou.
-- Quem usa: o 61 (a ml.retornos_a_fazer e a ml.fim_dos_retornos) e o 30 (o aviso do fim dos retornos, pelo detalhe).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Apaga dado: não. Muda dado de produção: só funções, mas, na primeira rodada do 61 depois dele, a relação aberta de uma
--   prospecção já encerrada e em silêncio fecha de uma vez, mesmo com a data do retorno ainda por vir (a ml.fim_dos_retornos): antes do
--   lead, vira perdido sem aviso; do lead em diante, um aviso de fim dos retornos ao Jean por relação, dizendo que a
--   missão acabou. Precisa do ok do Jean antes do Merge (DEC-222). Para contar antes, no terminal do Postgres do ml:
--   SELECT r.etapa, count(*) FROM ml.relacoes r JOIN ml.missoes mi ON mi.id = ml.missao_dos_retornos(r.id)
--   WHERE r.aberta AND mi.papel = 'prospeccao' AND mi.estado = 'encerrada' GROUP BY 1;
--
-- O que é: em 3 partes.
--   1. A ml.prospeccao_encerrada (a missão dos retornos é de prospecção e está encerrada) e a
--      ml.fim_da_prospeccao_encerrada (e já passou a janela de silêncio de sempre desde a última mensagem).
--   2. A ml.retornos_a_fazer (sobre a do sql/155): na prospecção encerrada, o fim não espera a data marcada, só o
--      silêncio; a conversa que está acontecendo segue (DEC-184).
--   3. A ml.fim_dos_retornos (sobre a do sql/061): a mesma exceção, a linha do tempo diz que a missão acabou, e a volta
--      leva "missao_encerrada", para o 30 contar isso ao Jean (DEC-435).
-- O retorno da proposta (DEC-186) já não saía desde o sql/201 (a ml.retornos_maximos dá 0 na prospecção encerrada); a
-- DEC-437 confirma isso, e o teste confere.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A relação de uma prospecção encerrada (DEC-434, DEC-437) ----------
CREATE OR REPLACE FUNCTION ml.prospeccao_encerrada(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(p_relacao)
                 AND mi.papel = 'prospeccao' AND mi.estado = 'encerrada');
$fn$;
COMMENT ON FUNCTION ml.prospeccao_encerrada(bigint) IS 'A missão dos retornos da relação é de prospecção e está encerrada: ela só responde, nenhum retorno, e a relação fecha (DEC-434, DEC-437).';
REVOKE ALL ON FUNCTION ml.prospeccao_encerrada(bigint) FROM PUBLIC;

-- O fim da relação na prospecção encerrada: a janela de silêncio de sempre, contada da última mensagem (o
-- retorno_base_em), com os prazos da ml.agendar_retorno (sql/061): 5 dias úteis no contatado, 3 na proposta enviada e 2
-- nas outras etapas. Não espera a data de um retorno que não vem mais (o "agora não" com data, o retorno da proposta), e
-- não corta a conversa que está acontecendo (DEC-184, DEC-437).
CREATE OR REPLACE FUNCTION ml.fim_da_prospeccao_encerrada(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.prospeccao_encerrada(r.id) AND r.retorno_base_em IS NOT NULL
         AND ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'contatado' THEN 5
                                                         WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END) <= now()
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.fim_da_prospeccao_encerrada(bigint) IS 'Na prospecção encerrada, a relação já pode fechar: passou a janela de silêncio de sempre desde a última mensagem (5 dias úteis no contatado, 3 na proposta, 2 nas outras), sem esperar a data de um retorno que não vem mais (DEC-437).';
REVOKE ALL ON FUNCTION ml.fim_da_prospeccao_encerrada(bigint) FROM PUBLIC;

-- ---------- 2. O fim sem esperar a data marcada (sobre a do sql/155, DEC-437) ----------
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE (relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela,
           -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
           (NOT ml.so_responder_na_marca(k.id)
            OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())) AS pode
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    -- Na prospecção encerrada (DEC-434, DEC-437), o fim não espera a data de um retorno que não vem mais: vem depois da
    -- janela de silêncio de sempre, contada da última mensagem (trava 52).
    WHERE r.aberta AND (r.retorno_em <= now() OR ml.fim_da_prospeccao_encerrada(r.id)) AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos"; a quem só pediu a resposta, só o retorno que a pessoa pediu, vencido (DEC-182, DEC-185, DEC-192, DEC-228, DEC-327, DEC-370, travas 52 e 107); na prospecção encerrada, o fim depois da janela de silêncio, sem esperar a data de um retorno que não vem mais (DEC-437).';
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;

-- ---------- 3. O fim dos retornos da prospecção encerrada (sobre a do sql/061, DEC-437) ----------
CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_encerrada boolean;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false); END IF;
  v_encerrada := ml.prospeccao_encerrada(r.id);
  -- Na prospecção encerrada, não espera a data de um retorno que não vem mais, só a janela de silêncio (DEC-437).
  IF NOT r.aberta OR (r.retorno_em > now() AND NOT ml.fim_da_prospeccao_encerrada(r.id))
     OR r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  IF r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
            CASE WHEN r.etapa = 'contatado' THEN 'Fim: perdido, sem resposta à abertura' ELSE 'Fim dos retornos: perdido, sem resposta' END
            || CASE WHEN v_encerrada THEN ' (a missão acabou)' ELSE '' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
          'Fim dos retornos (' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END
          || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id),
                            'missao_encerrada', v_encerrada);
END
$fn$;
COMMENT ON FUNCTION ml.fim_dos_retornos(bigint) IS 'Workflow 61: o fim dos retornos; antes do lead (o contatado e o conversando também), perdido sem resposta; do lead em diante, o aviso ao Jean (DEC-182, DEC-187, DEC-228); na prospecção encerrada, depois da janela de silêncio, sem esperar a data de um retorno que não vem mais, e o aviso diz que a missão acabou (DEC-437).';
REVOKE ALL ON FUNCTION ml.fim_dos_retornos(bigint) FROM PUBLIC;
