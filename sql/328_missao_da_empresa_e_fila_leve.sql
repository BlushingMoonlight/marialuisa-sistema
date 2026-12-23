-- 328_missao_da_empresa_e_fila_leve.sql — Ela não pergunta "encerro?" da missão da empresa, e duas consultas da fila ficam leves (DEC-584).
-- Quem usa: o 41 (ml.missoes_paradas) e o 22 (ml.conferir_recados_do_jean e ml.abrir_retornos_fixos, pela fila).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não.
-- O que é: (1) a missão da empresa de agentes não entra na pergunta de encerrar: o comando 12 recusa encerrá-la, e a pergunta voltaria a cada 5
--   dias; (2) a conferência dos recados relia todas as mensagens enviadas a cada 20 segundos, e a dos retornos aprovados, todos os contatos a cada
--   minuto: agora separam primeiro os poucos candidatos, com o mesmo resultado; (3) o erro da segunda, que ela engole, fica no registro técnico.
-- Funções recriadas a partir da última versão: missoes_paradas (077), conferir_recados_do_jean (304), abrir_retornos_fixos (288).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.missoes_paradas()
RETURNS TABLE (missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  RETURN QUERY
  WITH paradas AS (
    SELECT mi.id, ml.ultimo_movimento(mi.id) AS ultimo
    FROM ml.missoes mi
    WHERE mi.estado <> 'encerrada' AND mi.papel <> 'secretaria' AND NOT mi.permanente
      -- A da empresa de agentes o comando 12 não encerra: perguntar não levaria a nada (DEC-584).
      AND NOT mi.da_empresa
      AND (mi.perguntou_encerrar_em IS NULL OR mi.perguntou_encerrar_em <= now() - interval '4 days 23 hours 55 minutes')
  ), marcadas AS (
    UPDATE ml.missoes mi SET perguntou_encerrar_em = now()
    FROM paradas p
    WHERE mi.id = p.id AND p.ultimo <= now() - interval '4 days 23 hours 55 minutes'
    RETURNING mi.id, p.ultimo
  )
  SELECT x.id, GREATEST(5, floor(extract(epoch FROM now() - x.ultimo) / 86400))::int::text FROM marcadas x ORDER BY x.id;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.conferir_recados_do_jean()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE h ml.mensagens; e ml.mensagens; k ml.contatos; v_preso boolean; v_troca boolean; v_auto boolean; v_fila bigint[]; v_pode text; v_feitas bigint[] := '{}';
BEGIN
  -- 1 minuto depois de escrito, para a resposta que a IA já estava escrevendo chegar à fila.
  FOR h IN SELECT x.* FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
           -- O lote primeiro (DEC-584): sem ele, a conferência de baixo rodava para cada mensagem que já saiu, a cada 20 segundos.
           WHERE x.lote_id IS NOT NULL AND l.tipo = 'recado' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno AND x.baloes_conferidos_em IS NULL
             AND x.criada_em < now() - interval '1 minute' AND ml.situacao_do_recado(x.id) IS NOT NULL
             AND ((x.estado <> 'na_fila' AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila'))
                  -- O preso: a fila tentou de novo depois de 2 horas, e ele não saiu nem está saindo. Com tudo parado, ele só espera.
                  OR (x.estado = 'na_fila' AND x.tentou_em > x.criada_em + interval '2 hours' AND x.tentou_em <> 'infinity'::timestamptz
                      AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes')))
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    v_preso := h.estado = 'na_fila';
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A última mensagem da pessoa, fora a que a resposta fixa atendeu e a automática.
    SELECT x.* INTO e FROM ml.mensagens x WHERE x.direcao = 'entrada' AND ml.mesma_conversa(x.contato_id, h.contato_id)
      AND NOT ml.tratada_pela_fixa(x.id) AND x.automatica IS NULL ORDER BY x.id DESC LIMIT 1;
    CONTINUE WHEN NOT FOUND OR e.id = ANY (v_feitas);
    -- A que chegou depois do recado de um balão só é do 21, que não esperou por ele.
    CONTINUE WHEN e.id > h.id AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id);
    -- Um recado que o Jean escreveu depois de ver a mensagem a respondeu; e, com outro recado ainda por conferir, é ele que decide.
    CONTINUE WHEN ml.jean_ja_respondeu(e.id, CASE WHEN v_preso THEN h.id END) IS NOT NULL;
    -- As respostas que a IA escreveu e que ainda não começaram a sair.
    v_fila := ARRAY(SELECT x.id FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.id > e.id AND x.estado = 'na_fila' AND ml.resposta_da_ia(x.id)
                      AND x.tentou_em IS DISTINCT FROM 'infinity'::timestamptz AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes'));
    -- Já respondida: a resposta dela que saiu, está saindo, ou é do Jean (a que ele soltou, as palavras dele), e a correção.
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'saida' AND x.id > e.id
                            AND (x.estado IN ('na_fila', 'enviada') OR (x.estado = 'retida' AND x.motivo = 'envio_incerto')) AND x.tipo <> 'fixa' AND NOT x.retorno AND x.iniciativa IS NULL
                            AND CASE WHEN x.lote_id IS NULL THEN NOT COALESCE(x.parte_de, x.id) = ANY (v_fila)
                                     ELSE EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = x.lote_id) END);
    v_pode := ml.ia_pode_escrever(e.id);
    CONTINUE WHEN v_pode = 'nao';
    IF v_pode = 'espera' THEN
      UPDATE ml.mensagens SET baloes_conferidos_em = NULL WHERE id = h.id;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = e.contato_id;
    -- Com uma automática depois da pergunta, o 21 não escreve outra resposta (ele só responde à mais nova).
    v_auto := EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'entrada' AND x.id > e.id AND x.automatica IS NOT NULL);
    -- Nesse caso, ou com mais de 24 horas, e sem resposta escrita, ninguém fica calado: o Jean é avisado e decide.
    IF cardinality(v_fila) = 0 AND (v_auto OR e.criada_em < now() - interval '24 hours') THEN
      -- Junto com as outras, num aviso só (DEC-557).
      PERFORM ml.guardar_para_o_jean(e.id, CASE WHEN v_auto THEN 'automatica' ELSE 'velha' END);
      CONTINUE;
    END IF;
    -- O recado preso não sai mais por cima da resposta: fica retido, e o Jean é avisado, com o "pode".
    IF v_preso THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = CASE WHEN id = h.id THEN 'recado_preso' ELSE 'parte_retida' END
      WHERE (id = h.id OR parte_de = h.id) AND estado = 'na_fila';
      RETURN QUERY SELECT h.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(h.id, 'recado_preso'),
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, NULL::bigint;
    END IF;
    -- A resposta que ela já tinha na fila foi escrita sem ler o recado: se algo dele saiu, ela dá lugar a outra; se nada
    -- saiu, ou se o 21 não escreveria outra, ela vale.
    v_troca := EXISTS (SELECT 1 FROM ml.mensagens o JOIN ml.mensagens p ON p.id = o.id OR p.parte_de = o.id
                       WHERE o.id > e.id AND o.parte_de IS NULL AND ml.mesma_conversa(o.contato_id, e.contato_id)
                         AND (p.estado = 'enviada' OR (p.estado = 'retida' AND p.motivo = 'envio_incerto')) AND ml.situacao_do_recado(o.id) IS NOT NULL);
    IF cardinality(v_fila) > 0 AND (v_auto OR NOT v_troca) THEN
      UPDATE ml.mensagens SET reler = false WHERE id = ANY (v_fila) OR parte_de = ANY (v_fila);
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
    -- A que a IA não conseguiu responder antes é respondida por aqui, e o 05 não a chama também.
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = e.id AND estado = 'sem_resposta_ia';
    v_feitas := v_feitas || e.id;
    RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_do_recado'::text, k.missao_id, k.id, e.id;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.abrir_retornos_fixos()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ligado_em timestamptz; x record;
BEGIN
  SELECT mudado_em INTO v_ligado_em FROM ml.touch_points WHERE nome = 'rxsync.retornos_fixos' AND ligado AND construido;
  IF NOT FOUND THEN RETURN; END IF;
  -- O link do teste que saiu depois de ligar, a quem já tinha escrito a ela. Uma sequência por pessoa: a que já mandou um
  -- texto não abre outra.
  FOR x IN
    -- Primeiro as poucas mensagens com o link no dia; só nelas as conferências, que são caras (DEC-584).
    WITH links AS MATERIALIZED (
      SELECT k.id, k.numero_hmac, k.pessoa_id, k.marca, m.enviada_em
      FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > GREATEST(v_ligado_em, now() - interval '1 day')
        AND m.texto ~* '\mrxsync\.com\.br/contratar' AND k.marca = 'rxsync' AND k.numero IS NOT NULL AND k.ativo AND k.estado <> 'saiu'
        AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento')
    SELECT DISTINCT ON (k.numero_hmac) k.id, k.enviada_em
    FROM links k
    WHERE EXISTS (SELECT 1 FROM ml.mensagens e JOIN ml.contatos c ON c.id = e.contato_id
                  WHERE c.numero_hmac = k.numero_hmac AND c.marca = k.marca AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.criada_em <= k.enviada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos c ON c.id = r.contato_id
                      WHERE (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id) AND c.marca = k.marca AND r.gatilho = 'texto.retorno'
                        AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa') OR r.evento_em >= k.enviada_em))
      AND NOT ml.so_responder_na_marca(k.id) AND NOT ml.respondeu_ao_texto(k.id, 'link_1_dia', k.enviada_em)
      AND ml.para_o_retorno_fixo(k.id, 'link_1_dia') IS NULL
    ORDER BY k.numero_hmac, k.enviada_em DESC
  LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, detalhe)
    VALUES (x.id, 'rxsync', 'texto.retorno', x.enviada_em, x.enviada_em + interval '1 day', 'infinity', 'ativa', 'link_1_dia', x.enviada_em + interval '1 day',
            jsonb_build_object('de', 'link', 'base', x.enviada_em))
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- O texto que saiu sem resposta abre o seguinte: o 3º e o 7º dia contam do link ou, na conta, do 1º texto que saiu (DEC-539), com
  -- pelo menos 2 e 4 dias desde o de antes.
  FOR x IN
    SELECT r.contato_id, r.texto_fixo_ref, m.enviada_em, b.base, n.proximo, n.de,
           CASE WHEN n.proximo LIKE '%\_7\_dia' THEN GREATEST(b.base + interval '7 days', m.enviada_em + interval '4 days')
                ELSE GREATEST(b.base + interval '3 days', m.enviada_em + interval '2 days') END AS em
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem JOIN ml.contatos k ON k.id = r.contato_id
      JOIN (VALUES ('link_1_dia', 'link_3_dia', 'link'), ('link_3_dia', 'link_7_dia', 'link'),
                   ('conta_sem_whatsapp', 'conta_3_dia', 'conta'), ('conta_3_dia', 'conta_7_dia', 'conta')) n(antes, proximo, de) ON n.antes = r.texto_fixo
      CROSS JOIN LATERAL (SELECT CASE WHEN r.texto_fixo = 'conta_sem_whatsapp' THEN m.enviada_em ELSE COALESCE((r.detalhe->>'base')::timestamptz, r.evento_em) END AS base) b
    WHERE r.marca = 'rxsync' AND r.passo > 0 AND r.estado = 'fim' AND r.motivo = 'tres_contatos' AND m.estado = 'enviada'
      AND m.enviada_em > GREATEST(v_ligado_em, now() - interval '10 days')
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
                      WHERE (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id) AND c.marca = k.marca AND q.gatilho = 'texto.retorno'
                        AND (q.estado IN ('esperando', 'ativa') OR q.evento_em >= m.enviada_em
                             -- O texto que a pessoa já recebeu, ou um depois dele, não sai de novo.
                             OR (q.passo > 0 AND q.texto_fixo IN (n.proximo, n.de || '_7_dia'))))
      AND NOT ml.respondeu_ao_texto(k.id, n.proximo, m.enviada_em) AND ml.para_o_retorno_fixo(k.id, n.proximo) IS NULL
    ORDER BY r.id
  LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, texto_fixo_ref, detalhe)
    VALUES (x.contato_id, 'rxsync', 'texto.retorno', x.enviada_em, x.em, 'infinity', 'ativa', x.proximo, x.em, x.texto_fixo_ref,
            jsonb_build_object('de', x.de, 'base', x.base))
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- Enquanto um retorno aprovado espera, o do CRM fica para depois dele: nunca os dois. Quem respondeu volta à conta de sempre.
  UPDATE ml.relacoes c SET retorno_em = r.texto_fixo_em + interval '10 days'
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id, ml.tipos_crm t
  WHERE r.gatilho = 'texto.retorno' AND r.estado IN ('esperando', 'ativa') AND c.pessoa_id = k.pessoa_id AND t.chave = c.tipo AND t.negocio = 'rxsync'
    AND c.aberta AND NOT c.retornos_parados AND c.retorno_em < r.texto_fixo_em + interval '2 days'
    AND NOT ml.respondeu_ao_texto(k.id, r.texto_fixo, r.evento_em) AND ml.para_o_retorno_fixo(k.id, r.texto_fixo) IS NULL;
  -- O 7º dia é o último: os retornos do CRM contam como feitos, e a data de sempre fecha a conversa, sem mais mensagem.
  FOR x IN
    SELECT DISTINCT c.id FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem JOIN ml.contatos k ON k.id = r.contato_id
      JOIN ml.relacoes c ON c.pessoa_id = k.pessoa_id JOIN ml.tipos_crm t ON t.chave = c.tipo AND t.negocio = 'rxsync'
    WHERE r.texto_fixo IN ('link_7_dia', 'conta_7_dia') AND m.estado = 'enviada' AND m.enviada_em > now() - interval '30 days'
      AND c.aberta AND NOT c.retornos_parados AND c.retornos_feitos < ml.retornos_maximos(c.id)
      AND NOT ml.respondeu_ao_texto(k.id, r.texto_fixo, m.enviada_em)
      -- A data combinada e a ordem do Jean depois do 7º texto valem mais: ele fica com a relação.
      -- A data de antes do 7º texto já passou, e não segura nada.
      AND (c.volta_em IS NULL OR c.volta_em < (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date) AND ml.retorno_pedido_aberto(k.id) IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = c.id AND a.tipo = 'jean_contou' AND a.quando >= m.enviada_em
                        AND a.texto NOT LIKE 'Próximo passo do Jean%')
  LOOP
    UPDATE ml.relacoes SET retornos_feitos = ml.retornos_maximos(id) WHERE id = x.id;
    PERFORM ml.agendar_retorno(x.id);
  END LOOP;
  UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave = 'retornos_aprovados' AND resolvido_em IS NULL;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os outros textos aprovados. Fica no registro técnico, que o Projeto lê (DEC-584), e se resolve na rodada que der certo.
  INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES ('retornos_aprovados', 'falha', 'Os retornos aprovados não abriram (' || SQLSTATE || ')')
  ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  RAISE WARNING 'retornos aprovados não abertos: %', SQLSTATE;
END
$fn$;

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
