-- 151_nao_incomodar.sql — Não incomodar, só no que a Maria faz por iniciativa própria (DEC-364; regra do Jean de
-- 08/12/2026; o alcance, decisão dele de 10/12, 18h09: a missão que o Jean cria fica fora, como diz a DEC-342).
-- Quem usa: o 21 (a indicação), o 61 (os retornos), o 78 (o lote da empresa) e o 93 (as vezes do site).
-- Apaga dado: não.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- O que é:
-- - ml.nao_incomodar (nova): no negócio, a pessoa já é lead (ou passou dele, menos o perdido), terminou o cadastro no
--   site (a origem ficha.concluida) ou conversou com ela nas últimas 2 semanas;
-- - ml.registrar_indicacao (sobre a do sql/056): o mesmo texto; a pessoa indicada que a regra protege não recebe a
--   abertura a frio (o motivo no_crm_recente de antes, com o mesmo aviso). A ml.no_crm_recente, que o criar missão do
--   Jean lê, continua sempre falsa (DEC-342);
-- - ml.retornos_maximos (sobre a do sql/140): no máximo 1 retorno sem resposta, e nenhum a quem já recebeu o pedido de
--   encaminhamento (o contato que indicou alguém, ml.indicacoes);
-- - ml.vezes_do_caso (sobre a do sql/140): a vez do site escreve no máximo 2 vezes, a resposta e uma retomada (o
--   pedido de demonstração e o mini teste, que iam a 3 com o rxsync.retomada);
-- - ml.lote_do_dia (sobre a do sql/091): a empresa de agentes confere a regra de novo no dia do lote, e o lead que
--   ficou de fora é marcado como usado (a pesquisa, sql/069, já deixa de fora quem estava no CRM no dia da busca);
-- a missão encerrada já só responde (DEC-178).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.nao_incomodar(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_hmac IS NOT NULL AND (
    -- A relação de venda do negócio que chegou a lead, ou passou dele (o perdido e o "agora não" ficam de fora).
    EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.relacoes r ON r.pessoa_id = p.id JOIN ml.tipos_crm t ON t.chave = r.tipo
            WHERE p.numero_hmac = p_hmac AND (p_negocio IS NULL OR t.negocio = p_negocio)
              AND r.etapa IN ('lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho'))
    -- O cadastro concluído no site do negócio.
    OR EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
               WHERE k.numero_hmac = p_hmac AND o.evento = 'ficha.concluida' AND (p_negocio IS NULL OR o.marca = p_negocio))
    -- Uma conversa com ela nas últimas 2 semanas, no negócio.
    OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE k.numero_hmac = p_hmac AND m.criada_em > now() - interval '14 days'
                 AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
                 AND (p_negocio IS NULL OR k.marca = p_negocio OR mi.negocio = p_negocio OR k.negocio_interesse = p_negocio)));
$fn$;
COMMENT ON FUNCTION ml.nao_incomodar(text, text) IS 'Não incomodar (DEC-364): no negócio, a pessoa já é lead (ou passou dele), terminou o cadastro no site ou conversou com ela nas últimas 2 semanas; vale só no que ela faz por iniciativa própria, nunca na missão do Jean.';
REVOKE ALL ON FUNCTION ml.nao_incomodar(text, text) FROM PUBLIC;

-- A ml.registrar_indicacao do sql/056, com a regra nova no lugar da ml.no_crm_recente.
CREATE OR REPLACE FUNCTION ml.registrar_indicacao(p_contato bigint, p_nome text, p_numero text, p_normalizado text,
                                                  p_hmac text, p_papel text, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k      ml.contatos;
  mi     ml.missoes;
  v_nome text := ml.texto_do_aviso(p_nome, 80);
  v_pap  text := ml.texto_do_aviso(p_papel, 80);
  v_msg  text := btrim(COALESCE(p_mensagem, ''));
  v_norm text := ml.normalizar_numero(p_numero);
  v_mot  text;
  v_neg  text;
  v_novo bigint;
  v_lote bigint;
  v_emp  bigint;
  v_de   bigint;
  v_pes  bigint;
  v_txt  text;
  v_ant  ml.indicacoes;
BEGIN
  IF v_nome = '' THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR NOT k.ativo THEN RETURN NULL; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Só na prospecção em andamento, e uma indicação por contato: a IA marca de novo nas respostas seguintes. A que
  -- falhou só por não ter número (ou por um número que não estava na conversa) ganha nova chance quando o número vem.
  IF mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN RETURN NULL; END IF;
  SELECT * INTO v_ant FROM ml.indicacoes WHERE de_contato = k.id;
  IF FOUND AND (v_ant.contato_id IS NOT NULL
                OR v_ant.motivo IS NULL OR v_ant.motivo NOT IN ('sem_numero', 'numero_fora_da_conversa')) THEN
    RETURN NULL;
  END IF;
  v_neg := mi.negocio;
  -- O número: o que o banco normaliza (o mesmo que o 21 embaralhou), e que apareceu na conversa (trava 55).
  IF v_norm IS NULL OR v_norm IS DISTINCT FROM p_normalizado OR COALESCE(p_hmac, '') !~ '^[0-9a-f]{64}$' THEN
    v_mot := 'sem_numero';
  ELSIF NOT ml.numero_na_conversa(k.id, v_norm) THEN
    v_mot := 'numero_fora_da_conversa';
  ELSIF p_hmac = k.numero_hmac THEN
    RETURN NULL;
  ELSIF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) THEN v_mot := 'bloqueado';
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_hmac) THEN v_mot := 'nao_responder';
  ELSIF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.ativo) THEN v_mot := 'ja_em_missao_ativa';
  ELSIF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = p_hmac AND s.negocio = v_neg AND s.ate > now()) THEN
    v_mot := 'sem_interesse_recente';
  -- Não incomodar (DEC-364): quem já é lead, terminou o cadastro ou conversou com ela nas últimas 2 semanas.
  ELSIF ml.nao_incomodar(p_hmac, v_neg) THEN v_mot := 'no_crm_recente';
  ELSIF v_msg = '' OR length(v_msg) > 600 THEN v_mot := 'sem_mensagem';
  END IF;
  -- A nova chance: se o número ainda não veio (ou não está na conversa), nada muda e nenhum aviso repete.
  IF v_ant.id IS NOT NULL THEN
    IF v_mot IN ('sem_numero', 'numero_fora_da_conversa') THEN RETURN NULL; END IF;
    DELETE FROM ml.indicacoes WHERE id = v_ant.id;
  END IF;

  v_de := k.pessoa_id;
  IF v_mot IS NULL THEN
    -- A pessoa indicada entra na mesma missão, com o horário da empresa; a origem e a base legal dizem de onde veio.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
    VALUES (k.missao_id, 'pessoa', v_nome, v_norm, p_hmac, 'indicacao_empresa',
            left('indicada por ' || k.nome || ' na conversa da missão ' || k.missao_id || ' como quem decide', 500),
            'legítimo interesse: indicada pela própria empresa como o contato para propostas comerciais',
            k.horario_atendimento)
    RETURNING id, pessoa_id INTO v_novo, v_pes;
    -- A primeira mensagem espera o ok do Jean (o lote não liberado): ele aprova ou recusa pelo número do lote.
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'retomada', false) RETURNING id INTO v_lote;
    PERFORM ml.enfileirar_lote(v_lote, v_msg, ARRAY[v_novo]);
    -- A mesma empresa (DEC-188): a indicação é a certeza. Sem empresa ainda, ela nasce com o nome do contato.
    IF v_de IS NOT NULL AND v_pes IS NOT NULL THEN
      SELECT empresa_id INTO v_emp FROM ml.pessoas WHERE id = v_de;
      IF v_emp IS NULL THEN
        INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(k.nome), ''), 'sem nome'), 200)) RETURNING id INTO v_emp;
        UPDATE ml.pessoas SET empresa_id = v_emp WHERE id = v_de;
      END IF;
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE id = v_pes AND empresa_id IS NULL;
    END IF;
    IF v_pes IS NOT NULL THEN
      INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
      VALUES (v_pes, k.missao_id, 'pessoa', 'indicacao', left('Indicada por ' || k.nome || ' como quem decide', 200));
    END IF;
  END IF;
  -- O nome de quem está bloqueado ou na lista dos que ela não responde não fica na linha do tempo (só no aviso).
  IF v_de IS NOT NULL AND v_ant.id IS NULL THEN
    INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
    VALUES (v_de, k.missao_id, 'pessoa', 'indicacao',
            CASE WHEN v_mot IN ('bloqueado', 'nao_responder') THEN 'Indicou alguém como quem decide'
                 ELSE left('Indicou ' || v_nome || ' como quem decide', 200) END);
  END IF;
  INSERT INTO ml.indicacoes (missao_id, de_contato, contato_id, lote_id, motivo)
  VALUES (k.missao_id, k.id, v_novo, v_lote, v_mot);

  -- O detalhe do aviso, que o 30 completa com o que o Jean faz.
  v_txt := ml.texto_do_aviso(k.nome, 80) || ' indicou ' || v_nome || CASE WHEN v_pap <> '' THEN ' (' || v_pap || ')' ELSE '' END
    || ' como quem decide' || CASE WHEN v_norm IS NOT NULL AND v_mot IS DISTINCT FROM 'sem_numero' THEN ', final ' || right(v_norm, 4) ELSE '' END;
  IF v_mot IS NULL THEN
    v_txt := v_txt || '. A primeira mensagem para ' || v_nome || ', que só sai com o seu ok, é esta, ' || ml.texto_do_aviso(v_msg, 600)
      || ' (o lote ' || v_lote || ')';
  ELSE
    v_txt := v_txt || '. Não posso chamar, porque ' || CASE v_mot
      WHEN 'sem_numero' THEN 'não veio um número que dê para usar'
      WHEN 'numero_fora_da_conversa' THEN 'o número não está na conversa'
      WHEN 'bloqueado' THEN 'esse número pediu para não receber mais mensagens'
      WHEN 'nao_responder' THEN 'esse número está na lista dos que eu não respondo'
      WHEN 'ja_em_missao_ativa' THEN 'esse número já está numa missão aberta'
      WHEN 'sem_interesse_recente' THEN 'esse número disse que não tinha interesse há menos de 6 meses'
      WHEN 'no_crm_recente' THEN 'esse número já é lead, terminou o cadastro ou conversou comigo nas últimas 2 semanas neste negócio'
      ELSE 'não consegui escrever a primeira mensagem' END;
  END IF;
  RETURN jsonb_build_object('aviso', 'indicacao', 'missao_id', k.missao_id, 'detalhe', v_txt, 'lote_id', v_lote);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) IS 'Workflow 21: a empresa indicou quem decide na prospecção; anota no CRM, põe a pessoa indicada na missão com a primeira mensagem num lote que espera o ok do Jean e devolve o aviso "indicacao" (DEC-196, trava 55). Desde a DEC-364, a pessoa indicada que já é lead, terminou o cadastro ou conversou nas últimas 2 semanas fica de fora.';
REVOKE ALL ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retornos_maximos(p_relacao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN r.etapa = 'contatado' THEN 0
              WHEN r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada') THEN 0
              -- Depois do "não é comigo", o pedido de encaminhamento foi o único (DEC-364): quem indicou alguém não recebe retorno.
              WHEN EXISTS (SELECT 1 FROM ml.indicacoes i WHERE i.de_contato = r.contato_id) THEN 0
              -- Sem resposta, um retorno só (DEC-364), mesmo com o briefing pedindo 2.
              ELSE LEAST(COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1), 1) END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.retornos_maximos(bigint) IS 'Quantos retornos a relação pode receber: nenhum no contatado (DEC-183, DEC-228), no lead do site que ainda não respondeu (DEC-350) e em quem já recebeu o pedido de encaminhamento; o do briefing, no máximo 1 (DEC-182, DEC-364).';
REVOKE ALL ON FUNCTION ml.retornos_maximos(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A ficha do site da AVX: uma vez só, a resposta a quem pediu (DEC-331, trava 108); a retomada da AVX saiu.
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 1::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- O chat do site: uma vez só, a resposta à dúvida (DEC-284); a conversa segue pelo 21, como as outras.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 1::smallint
              -- O cadastro que parou no meio: uma vez só, 2 horas depois, e nada mais sem resposta (DEC-351).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.iniciada' THEN 1::smallint
              -- O pedido de demonstração e o mini teste: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('formulario.enviado', 'mini_teste.concluido')
              -- A resposta e uma retomada só (DEC-364; eram 3).
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 2 ELSE 1 END)::smallint
              -- O caso de quem ainda não é cliente: a resposta e uma retomada só (DEC-364); o caso de cliente fica igual.
              WHEN NOT ml.caso_de_cliente(p_gatilho) THEN LEAST(ml.vezes_do_caso(p_gatilho), 2)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (DEC-267, DEC-331); no cadastro parado do RXSync, 1 (DEC-351); no pedido de demonstração e no mini teste, 1, ou 2 com o rxsync.retomada (a resposta e uma retomada, DEC-364); 1 nas boas-vindas (DEC-276) e no chat (DEC-284); o resto, pelo gatilho (no máximo 2 para quem ainda não é cliente).';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

-- Um retorno só também no que lê a missão (quando ele vence e se é o último, a ml.agendar_retorno e a
-- ml.contexto_do_retorno): a missão guarda no máximo 1, e a sem o número, 1 (DEC-364; o briefing pedia até 2).
CREATE OR REPLACE FUNCTION ml.missao_um_retorno()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  NEW.retornos := LEAST(COALESCE(NEW.retornos, 1), 1);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.missao_um_retorno() IS 'Gatilho da ml.missoes: no máximo 1 retorno sem resposta, e 1 quando o briefing não diz (DEC-364).';
REVOKE ALL ON FUNCTION ml.missao_um_retorno() FROM PUBLIC;
DROP TRIGGER IF EXISTS missao_um_retorno ON ml.missoes;
CREATE TRIGGER missao_um_retorno BEFORE INSERT OR UPDATE OF retornos ON ml.missoes FOR EACH ROW EXECUTE FUNCTION ml.missao_um_retorno();
UPDATE ml.missoes SET retornos = 1 WHERE retornos IS DISTINCT FROM 0 AND retornos IS DISTINCT FROM 1;

-- A ml.lote_do_dia do sql/091, com a regra de não incomodar conferida de novo no dia do lote.
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_abre_lote(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar');
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  v_ab := c.aberturas -> f.negocio;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: a que a Analista escolheu, se ainda está entre as aprovadas (DEC-280); senão, uma por dia,
  -- alternando entre as aprovadas.
  IF f.abertura_escolhida IS NOT NULL AND v_ab ? f.abertura_escolhida THEN
    v_txt := f.abertura_escolhida;
  ELSE
    v_txt := v_ab ->> ((extract(doy FROM v_hoje)::integer + p_frente::integer) % jsonb_array_length(v_ab));
  END IF;
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  -- Não incomodar (DEC-364): quem, desde a pesquisa, virou lead, terminou o cadastro ou conversou com ela nas últimas
  -- 2 semanas no negócio fica de fora, marcado como usado para não voltar no lote de amanhã.
  UPDATE ml.leads l SET usado_em = now()
  WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade AND l.estado IN ('com_ficha', 'sem_ficha')
    AND l.usado_em IS NULL AND ml.nao_incomodar(l.numero_hmac, f.negocio);
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || ', teste de legítimo interesse ' || l.teste_versao,
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio, 'roteiro', jsonb_build_object('nicho', f.nicho),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 2,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
COMMENT ON FUNCTION ml.lote_do_dia(bigint) IS 'Workflow 78: o lote do dia de uma frente, conferido de novo com a cerca, pela ml.comando_criar_missao (as mesmas conferências do 10), com a abertura que a Analista escolheu (se ainda aprovada) ou a aprovada da vez, e a missão marcada da empresa (DEC-210, DEC-243, DEC-280, trava 60), sem quem a regra de não incomodar deixa de fora (DEC-364).';
REVOKE ALL ON FUNCTION ml.lote_do_dia(bigint) FROM PUBLIC;
