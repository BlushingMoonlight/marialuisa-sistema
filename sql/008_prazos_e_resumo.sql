-- 008_prazos_e_resumo.sql — Os prazos (o 41), o resumo (o 31) e a preferência de aviso de cada missão (o 30).
--
-- O que é: (1) a ml.vigiar_prazos: quem não respondeu até o prazo de decisão fica "sem resposta", e a missão em
--   andamento cujo prazo venceu, ou em que todos já têm resposta final, ganha o parecer (nunca a que já está com ele
--   pronto, nem com lote na fila; depois de uma retomada, só com o lote novo respondido; no máximo duas tentativas por
--   lote); (2) a ml.missoes_para_resumo: as missões em que o
--   Jean pediu resumo, na hora que ele escolheu, com a contagem por estado, sem texto de conversa; (3) a
--   ml.aviso_vai_agora: o que a preferência da missão diz para os avisos que não são de trava (DEC-023, DEC-088).
-- Quem usa: o 41 (ml.vigiar_prazos), o 31 (ml.missoes_para_resumo) e o 30 (ml.aviso_vai_agora).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 41: os prazos. Devolve as missões que ganham o parecer agora, e por quê (prazo ou todos_responderam).
CREATE OR REPLACE FUNCTION ml.vigiar_prazos()
RETURNS TABLE (missao_id bigint, motivo text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  r record;
BEGIN
  -- Quem recebeu a mensagem e não respondeu até o prazo de decisão fica "sem resposta" (DEC-029, DEC-031). Quem nunca
  -- recebeu (a mensagem na fila, retida ou fora da janela) fica "a contatar".
  UPDATE ml.contatos k SET estado = 'sem_resposta'
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.estado = 'em_andamento' AND mi.prazo_decisao < v_hoje
    AND k.ativo AND k.estado = 'contatado';
  FOR r IN
    WITH base AS (
      SELECT mi.id, mi.prazo_decisao,
             (SELECT max(l.criado_em) FROM ml.lotes l WHERE l.missao_id = mi.id) AS ponto,
             (SELECT max(p.criado_em) FROM ml.pareceres p WHERE p.missao_id = mi.id) AS ultimo_parecer
      FROM ml.missoes mi
      WHERE mi.estado = 'em_andamento'                                            -- nunca a que já está com o parecer pronto
        AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = mi.id)
        -- nada esperando para sair: o que foi pedido ainda não chegou a ninguém
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                        WHERE k.missao_id = mi.id AND m.estado = 'na_fila' AND m.lote_id IS NOT NULL)
        -- nem a que teve o parecer pedido nas últimas 6 horas
        AND NOT EXISTS (SELECT 1 FROM ml.comandos c WHERE c.missao_id = mi.id
                        AND c.comando IN ('pedir_parecer', 'parecer_automatico') AND c.feito
                        AND c.quando > now() - interval '6 hours'))
    SELECT b.id, CASE WHEN b.prazo_decisao < v_hoje THEN 'prazo' ELSE 'todos_responderam' END AS por
    FROM base b
    WHERE
      -- no máximo duas tentativas automáticas desde o último lote (com a IA fora, o Jean é avisado duas vezes, não sempre)
      (SELECT count(*) FROM ml.comandos c WHERE c.missao_id = b.id AND c.comando = 'parecer_automatico'
         AND c.quando >= b.ponto) < 2
      AND (
        -- o primeiro parecer: o prazo venceu, ou todos têm resposta final
        (b.ultimo_parecer IS NULL
         AND (b.prazo_decisao < v_hoje
              OR NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = b.id
                             AND k.estado NOT IN ('proposta_recebida', 'sem_resposta', 'saiu'))))
        OR
        -- depois de uma retomada (um lote depois do último parecer): só quando os contatos do lote novo responderam
        -- depois dele, ou, com o prazo vencido, 2 dias depois do lote
        (b.ultimo_parecer < b.ponto
         AND ((b.prazo_decisao < v_hoje AND b.ponto < now() - interval '2 days')
              OR NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                             JOIN ml.contatos k ON k.id = m.contato_id
                             WHERE l.missao_id = b.id AND l.criado_em = b.ponto AND k.estado <> 'saiu'
                               AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id
                                               AND e.direcao = 'entrada' AND e.criada_em > b.ponto)))))
    ORDER BY b.id
  LOOP
    PERFORM ml.anotar_comando('parecer_automatico', r.id, true, r.por);
    missao_id := r.id; motivo := r.por;
    RETURN NEXT;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_prazos() IS 'Workflow 41: "sem resposta" para quem recebeu e não respondeu até o prazo; as missões que ganham o parecer agora, sem repetir (sem lote na fila, a retomada respondida, duas tentativas por lote; DEC-088).';

-- 30: os avisos que seguem a preferência da missão (DEC-023): quer fechar, precisa do Jean, mensagem depois do
-- parecer e parecer pronto. Os de trava e os do sistema vão sempre (DEC-031). "Não me avise" segura; "só no resumo"
-- deixa para o resumo (que já conta quem quer fechar e quem precisa do Jean).
CREATE OR REPLACE FUNCTION ml.aviso_vai_agora(p_evento text, p_missao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento NOT IN ('quer_fechar', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'parecer_pronto') OR p_missao IS NULL THEN true
    ELSE NOT COALESCE((SELECT ml.simplificar(p.preferencia) ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis|so (no |pelo |por )?resumo|apenas (no |pelo |por )?resumo)'
                       FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao), false)
  END;
$fn$;
COMMENT ON FUNCTION ml.aviso_vai_agora(text, bigint) IS 'Workflow 30: o aviso que segue a preferência da missão vai agora? Os de trava vão sempre (DEC-023, DEC-031, DEC-088).';

-- 31: as missões com resumo pedido ("resumo", e a hora depois de "às": "resumo às 18h"; sem hora, às 18h), na hora de
-- Brasília, uma vez por dia. "Não me avise, só no resumo" pede o resumo; "sem resumo" e "não quero resumo", não. O
-- detalhe é só a contagem por estado e as mensagens retidas em 24 horas; nunca texto de conversa.
CREATE OR REPLACE FUNCTION ml.missoes_para_resumo()
RETURNS TABLE (missao_id bigint, detalhe text)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH agora AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo') AS t),
  pedidas AS (
    SELECT p.missao_id,
           COALESCE((regexp_match(ml.simplificar(p.preferencia), '(^|[^a-z])as ([01]?[0-9]|2[0-3]) ?(h|:[0-5][0-9]|horas)'))[2]::int, 18) AS hora
    FROM ml.avisos_preferencias p JOIN ml.missoes mi ON mi.id = p.missao_id
    WHERE mi.estado <> 'encerrada' AND ml.simplificar(p.preferencia) ~ 'resumo'
      AND ml.simplificar(p.preferencia) !~ '(nao quero|sem|nada de|nao precisa( de)?) (o |um )?resumo')
  SELECT q.missao_id,
         'a contatar ' || count(*) FILTER (WHERE k.estado = 'a_contatar')
      || '. contatados ' || count(*) FILTER (WHERE k.estado = 'contatado')
      || '. responderam ' || count(*) FILTER (WHERE k.estado = 'respondeu')
      || '. com proposta ' || count(*) FILTER (WHERE k.estado = 'proposta_recebida')
      || '. querem fechar ' || count(*) FILTER (WHERE k.estado = 'quer_fechar')
      || '. precisam de você ' || count(*) FILTER (WHERE k.estado = 'precisa_do_jean')
      || '. sem resposta ' || count(*) FILTER (WHERE k.estado = 'sem_resposta')
      || '. saíram ' || count(*) FILTER (WHERE k.estado = 'saiu')
      || '. mensagens retidas em 24 horas ' || (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos kk ON kk.id = m.contato_id
                                           WHERE kk.missao_id = q.missao_id AND m.estado = 'retida'
                                             AND m.criada_em > now() - interval '24 hours')
  FROM pedidas q CROSS JOIN agora a LEFT JOIN ml.contatos k ON k.missao_id = q.missao_id
  WHERE q.hora = extract(hour FROM a.t)::int
    AND NOT EXISTS (SELECT 1 FROM ml.avisos v WHERE v.missao_id = q.missao_id AND v.evento = 'resumo'
                    AND (v.enviado_em AT TIME ZONE 'America/Sao_Paulo')::date = a.t::date)
  GROUP BY q.missao_id
  ORDER BY q.missao_id;
$fn$;
COMMENT ON FUNCTION ml.missoes_para_resumo() IS 'Workflow 31: as missões com resumo pedido, na hora escolhida, uma vez por dia; só a contagem, sem conversa (DEC-088).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
