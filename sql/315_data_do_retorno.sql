-- 315_data_do_retorno.sql — O Jean escolhe a data do próximo retorno de uma pessoa, pelo "atualizar o CRM" (DEC-569, travas 52 e 53).
-- Quem usa: o 60 (a ml.comando_atualizar_crm) e tudo o que agenda retorno (a ml.agendar_retorno).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Nada muda nas datas que já existem, e nenhuma mensagem sai por aqui.
-- O que é:
--   1. ml.relacoes.retorno_marcado_em: a data do Jean, que a conta da regra não apaga quando a conversa anda.
--   2. ml.marcar_o_retorno: confere a data, leva ao primeiro horário em que ela escreve e diz o que ficou.
--   3. A data sai quando o retorno acontece, quando os retornos param, quando a etapa fecha ou quando a pessoa dá outra data.
--   4. ml.para_o_retorno_fixo: a data do Jean também acaba com os retornos aprovados de 1, 3 e 7 dias (DEC-533): eles não saem antes dela.
-- Funções recriadas a partir da última versão do banco: agendar_retorno, comando_atualizar_crm, juntar_campos_da_relacao e
--   para_o_retorno_fixo (sql/282).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A data do Jean ----------
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_marcado_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_marcado_no timestamptz;
COMMENT ON COLUMN ml.relacoes.retorno_marcado_em IS 'Para quando o Jean marcou o próximo retorno, pelo "atualizar o CRM" (DEC-569); vazia sem data dele ou depois que o retorno acontece.';
COMMENT ON COLUMN ml.relacoes.retorno_marcado_no IS 'Quando o Jean marcou a data do retorno: a conversa que vem depois disso ainda espera o intervalo da regra (DEC-569).';

CREATE OR REPLACE FUNCTION ml.data_do_jean_acaba()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O retorno aconteceu ou caiu, os retornos pararam, a relação fechou, ou a pessoa deu outra data depois da dele.
  IF NEW.retorno_marcado_em IS NOT DISTINCT FROM OLD.retorno_marcado_em
     AND (NEW.retornos_feitos > OLD.retornos_feitos OR NEW.retorno_quedas > OLD.retorno_quedas
          OR (NEW.retornos_parados AND NOT OLD.retornos_parados)
          OR (NEW.etapa IS DISTINCT FROM OLD.etapa AND NEW.etapa IN ('perdido', 'ganho', 'reuniao_marcada'))
          OR (NEW.volta_em IS NOT NULL AND NEW.volta_em IS DISTINCT FROM OLD.volta_em)) THEN
    NEW.retorno_marcado_em := NULL; NEW.retorno_marcado_no := NULL;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.data_do_jean_acaba() IS 'A data do retorno marcada pelo Jean sai quando o retorno acontece ou cai, quando os retornos param, quando a relação fecha ou quando a pessoa dá outra data (DEC-569).';
REVOKE ALL ON FUNCTION ml.data_do_jean_acaba() FROM PUBLIC;
DROP TRIGGER IF EXISTS data_do_jean_acaba ON ml.relacoes;
CREATE TRIGGER data_do_jean_acaba BEFORE UPDATE ON ml.relacoes FOR EACH ROW WHEN (OLD.retorno_marcado_em IS NOT NULL) EXECUTE FUNCTION ml.data_do_jean_acaba();

-- ---------- 2. Quando o retorno sai ----------
CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz; v_pedido timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  v_pedido := (SELECT p.para_em FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(r.contato_id));
  IF NOT r.aberta OR r.retorno_base_em IS NULL THEN
    v := NULL;
  -- O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327): na hora pedida.
  ELSIF v_pedido IS NOT NULL THEN
    v := v_pedido;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  -- O lead que chegou pelo site e ainda não respondeu (DEC-350, trava 109): como o contatado, sem retorno do CRM; a
  -- vez da entrada é a mensagem dela, e o fim vem 5 dias úteis depois.
  ELSIF r.etapa = 'contatado' OR (r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada')) THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.etapa = 'lead' AND r.retornos_feitos = 0 AND v_prev > 0 AND (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo' > r.retorno_base_em THEN
    v := (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  -- A data que o Jean marcou (DEC-569): vale ela. Se ela e a pessoa se falaram depois de ele marcar, o retorno também espera o
  -- intervalo da regra, e nunca sai antes da data dele. O que a própria pessoa pediu fica na hora pedida.
  IF v IS NOT NULL AND v_pedido IS NULL AND r.retorno_marcado_em IS NOT NULL AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := CASE WHEN r.retorno_base_em > r.retorno_marcado_no THEN GREATEST(v, r.retorno_marcado_em) ELSE r.retorno_marcado_em END;
  END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.agendar_retorno(bigint) IS 'Calcula quando vence o próximo retorno, ou o fim deles; no contatado e no lead do site que ainda não respondeu, o fim 5 dias úteis depois da última mensagem dela, sem retorno (DEC-228, DEC-350); o retorno que a pessoa que só pediu a resposta pediu, na hora pedida (DEC-182, DEC-186, DEC-189, DEC-327). O lead que deu uma data depois do "não", nela (DEC-524). A data que o Jean marcou vale no lugar da conta (DEC-569).';
REVOKE ALL ON FUNCTION ml.agendar_retorno(bigint) FROM PUBLIC;

-- Os retornos aprovados do link e da conta (DEC-533): a data do Jean vale como a data combinada.
CREATE OR REPLACE FUNCTION ml.para_o_retorno_fixo(p_contato bigint, p_momento text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH rel AS (SELECT r.* FROM ml.contatos k JOIN ml.relacoes r ON r.pessoa_id = k.pessoa_id JOIN ml.tipos_crm t ON t.chave = r.tipo
               WHERE k.id = p_contato AND t.negocio = 'rxsync')
  SELECT CASE
    WHEN k.estado IN ('sem_interesse', 'nao_atende') OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'perdido' OR parados_pelo_nao_em IS NOT NULL) THEN 'sem_interesse'
    -- A pessoa combinou outra data: vale a dela. E a que o Jean marcou, enquanto o retorno dela não acontece, vale igual (DEC-569).
    WHEN ml.retorno_pedido_aberto(k.id) IS NOT NULL
      OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'agora_nao' OR volta_em >= (now() AT TIME ZONE 'America/Sao_Paulo')::date OR retorno_marcado_em IS NOT NULL) THEN 'resolvido'
    WHEN p_momento ~ '^link_' AND (ml.ja_criou_a_conta(k.id)
      OR EXISTS (SELECT 1 FROM rel WHERE etapa IN ('reuniao_marcada', 'reuniao_feita', 'ganho'))) THEN 'resolvido' END
  FROM ml.contatos k WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.para_o_retorno_fixo(bigint, text) IS 'O que acaba com um retorno aprovado, fora a resposta: o não, a data que a pessoa combinou, a que o Jean marcou (DEC-569) e, no link, a conta criada ou a reunião; vazio se nada (DEC-533, trava 165).';
REVOKE ALL ON FUNCTION ml.para_o_retorno_fixo(bigint, text) FROM PUBLIC;

-- ---------- 3. O Jean marca ----------
CREATE OR REPLACE FUNCTION ml.marcar_o_retorno(p_relacao bigint, p_data text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r ml.relacoes; k ml.contatos; mi ml.missoes; v_txt text := btrim(COALESCE(p_data, '')); v_pedida timestamptz := ml.data_do_jean(p_data); v timestamptz;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_pedido bigint; v_lotes bigint[]; v_fixos bigint[]; v_segura text;
  c_forma constant text := 'YYYY-MM-DD HH24:MI';
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_relacao'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_data'); END IF;
  -- Até 5 meses, como o "agora não". O dia de hoje sem a hora vale a partir de agora; com a hora que já passou, não.
  IF v_pedida IS NOT NULL AND length(v_txt) = 10 AND v_txt = to_char(v_hoje, 'YYYY-MM-DD') THEN v_pedida := GREATEST(v_pedida, date_trunc('minute', now()) + interval '10 minutes'); END IF;
  IF v_pedida IS NULL OR v_pedida <= now() OR (v_pedida AT TIME ZONE 'America/Sao_Paulo')::date > v_hoje + 150 THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF r.retornos_parados THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'retornos_parados'); END IF;
  -- Sem um retorno por vir (já saiu, a relação fechou, só a abertura saiu, a missão acabou), não há data para mudar.
  IF NOT r.aberta OR r.retorno_base_em IS NULL OR NOT COALESCE((SELECT t.retornos FROM ml.tipos_crm t WHERE t.chave = r.tipo), false) OR k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR r.retornos_feitos >= ml.retornos_maximos(r.id) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_retorno');
  END IF;
  -- Quem só pediu a resposta (trava 95): só o retorno que a própria pessoa pediu, que muda de dia.
  v_pedido := ml.retorno_pedido_aberto(k.id);
  IF ml.so_responder_na_marca(k.id) AND v_pedido IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'so_responder'); END IF;
  -- Os retornos aprovados do link e da conta (DEC-533) que já foram à fila também eram para antes.
  v_fixos := ARRAY(SELECT q.texto_fixo_mensagem FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
                   WHERE c.pessoa_id = r.pessoa_id AND q.marca = 'rxsync' AND r.tipo = 'venda_rxsync' AND q.texto_fixo ~ '^(link|conta)_' AND q.texto_fixo_mensagem IS NOT NULL);
  -- O que já está saindo agora não volta.
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE (m.contato_id = k.id AND m.retorno OR m.id = ANY (v_fixos) OR m.parte_de = ANY (v_fixos)) AND m.estado = 'na_fila' AND m.enviando_em > now() - interval '5 minutes') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'ja_saindo');
  END IF;
  -- O primeiro horário em que ela escreve a essa pessoa a partir da data: a janela da missão e a da empresa, fora do feriado nacional e
  -- dos dias sem iniciativa.
  v := ml.horario_util_do_checkin(k.id, v_pedida);
  IF v IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_horario'); END IF;

  -- O retorno já escrito e ainda na fila era para antes: sai dela, e o 61 escreve outro no dia. O retido na dúvida da clínica (DEC-574)
  -- também: a data nova é a palavra do Jean, e o texto nasce de novo, conferido outra vez.
  WITH u AS (UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
             WHERE (contato_id = k.id AND retorno AND (estado = 'na_fila' OR (estado = 'retida' AND motivo IN ('duvida_da_clinica', 'parte_retida'))))
                OR ((id = ANY (v_fixos) OR parte_de = ANY (v_fixos)) AND estado = 'na_fila') RETURNING lote_id)
  SELECT COALESCE(array_agg(DISTINCT u.lote_id) FILTER (WHERE u.lote_id IS NOT NULL), '{}') INTO v_lotes FROM u;
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  WHERE l.id = ANY (v_lotes) AND l.velho_em IS NOT NULL AND l.decidido_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.lote_id = l.id AND m.estado = 'na_fila');
  UPDATE ml.retornos_pedidos SET para_em = v, com_hora = true WHERE id = v_pedido;
  UPDATE ml.relacoes SET retorno_marcado_em = v, retorno_marcado_no = now(),
    -- A volta combinada anda junto, para o CRM mostrar um dia só.
    volta_em = CASE WHEN volta_em IS NOT NULL THEN (v AT TIME ZONE 'America/Sao_Paulo')::date END WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, 'jean', 'jean_contou', 'O Jean pediu: o próximo retorno em ' || to_char(v AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'));
  v := ml.agendar_retorno(r.id);
  v := (SELECT retorno_em FROM ml.relacoes WHERE id = r.id);
  -- O que hoje segura o retorno, se nada mudar até lá.
  v_segura := CASE WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada' WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    WHEN k.estado IN ('precisa_do_jean', 'quer_fechar') THEN 'espera_o_jean' WHEN mi.estado = 'pausada' OR mi.pausada_pela IS NOT NULL THEN 'missao_pausada'
    WHEN (SELECT g.parado FROM ml.estado_geral g WHERE g.id) THEN 'parar_tudo' WHEN (SELECT g.retornos_pausados FROM ml.estado_geral g WHERE g.id) THEN 'retornos_pausados' END;
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_strip_nulls(jsonb_build_object('ok', true, 'data', to_char(v AT TIME ZONE 'America/Sao_Paulo', c_forma),
    'antes', to_char(r.retorno_em AT TIME ZONE 'America/Sao_Paulo', c_forma),
    'pedida', CASE WHEN v <> v_pedida THEN to_char(v_pedida AT TIME ZONE 'America/Sao_Paulo', c_forma) END, 'segura', v_segura));
END
$fn$;
COMMENT ON FUNCTION ml.marcar_o_retorno(bigint, text) IS 'O "atualizar o CRM", ação mudar_retorno (DEC-569, travas 52 e 53): a data do próximo retorno (Brasília, até 5 meses), levada ao primeiro horário em que ela escreve; devolve a data que ficou, a de antes, a pedida (se mudou) e o que hoje seguraria o retorno. Não manda nada, não solta quem está parado e não cria retorno a mais.';
REVOKE ALL ON FUNCTION ml.marcar_o_retorno(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa', 'mudar_retorno') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    -- O negócio que o Jean disse vai junto (DEC-393); sem ele, o que a empresa já tinha, e senão vazio.
    UPDATE ml.pessoas SET empresa_id = v_emp,
      empresa_negocio = COALESCE(CASE WHEN p_pedido->>'negocio' IN ('avx', 'rxsync') THEN p_pedido->>'negocio' END,
                                 v_pes.empresa_negocio, v_outra.empresa_negocio)
    WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos', 'mudar_retorno') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    -- A marca do Jean (DEC-385): o "parar" grava a data em parados_pelo_jean_em, que o robô nunca tira; o "voltar" tira
    -- a marca dele e a do robô.
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos'),
           parados_pelo_jean_em = CASE WHEN v_acao = 'parar_retornos' THEN now() END,
           parados_por_robo_em = CASE WHEN v_acao = 'parar_retornos' THEN parados_por_robo_em END
    WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- A data do próximo retorno (DEC-569).
  IF v_acao = 'mudar_retorno' THEN
    RETURN ml.marcar_o_retorno(r.id, p_pedido->>'data') || jsonb_build_object('acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    -- A data que ele tinha marcado para o retorno sai junto (DEC-569): vale a etapa nova.
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_marcado_em = NULL, retorno_marcado_no = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;
COMMENT ON FUNCTION ml.comando_atualizar_crm(jsonb) IS 'Workflow 60 (DEC-185): o Jean conta e ela anota a etapa, o próximo passo, a reunião, a nota, os retornos parados ou voltando e a mesma empresa. Nunca manda mensagem e nunca cria pessoa; com nenhuma ou várias pessoas, devolve as achadas para ela perguntar qual (trava 53). A data do próximo retorno: DEC-569.';
REVOKE ALL ON FUNCTION ml.comando_atualizar_crm(jsonb) FROM PUBLIC;

-- ---------- 4. Duas fichas que viram uma ----------
CREATE OR REPLACE FUNCTION ml.juntar_campos_da_relacao(p_fica bigint, p_sai ml.relacoes)
 RETURNS void
 LANGUAGE sql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.relacoes r SET
    contato_id = COALESCE(r.contato_id, p_sai.contato_id),
    missao_origem_id = COALESCE(r.missao_origem_id, p_sai.missao_origem_id),
    retorno_em = CASE WHEN r.retorno_em IS NULL OR (r.retorno_marcado_em IS NULL AND p_sai.retorno_marcado_em > r.retorno_em) THEN p_sai.retorno_em ELSE r.retorno_em END,
    -- A data que o Jean marcou vem junto, se a que fica não tem outra (DEC-569).
    retorno_marcado_em = COALESCE(r.retorno_marcado_em, p_sai.retorno_marcado_em),
    retorno_marcado_no = CASE WHEN r.retorno_marcado_em IS NULL THEN p_sai.retorno_marcado_no ELSE r.retorno_marcado_no END,
    -- A base e a contagem vêm também da que sai parada pelo robô (que tirou a data do retorno), quando a que fica não tem
    -- base: sem ela, o retorno não voltaria quando uma pessoa responde (DEC-385).
    retorno_base_em = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retorno_base_em ELSE r.retorno_base_em END,
    retornos_feitos = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retornos_feitos ELSE r.retornos_feitos END,
    -- O "parar os retornos" do Jean (DEC-185) sempre vence, de qualquer uma das duas.
    retornos_parados = r.retornos_parados OR p_sai.retornos_parados,
    -- As duas marcas do parado vêm junto (DEC-385): a do Jean, de qualquer uma das duas, vence; a data do robô só fica
    -- quando o robô é o único motivo do parado (o parado sem marca nenhuma, de antes da data, segura a relação).
    parados_pelo_jean_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_jean_em END,
                                    CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_jean_em END),
    parados_por_robo_em = CASE WHEN (r.retornos_parados AND (r.parados_por_robo_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL))
                                 OR (p_sai.retornos_parados AND p_sai.parados_pelo_jean_em IS NOT NULL)
                                 OR (p_sai.retornos_parados AND p_sai.parados_por_robo_em IS NULL) THEN NULL
                               ELSE GREATEST(r.parados_por_robo_em, p_sai.parados_por_robo_em) END,
    parados_pelo_nao_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_nao_em END,
                                   CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_nao_em END),
    ultimo_retorno_em = GREATEST(r.ultimo_retorno_em, p_sai.ultimo_retorno_em),
    proximo_passo = CASE WHEN r.proximo_passo IS NULL THEN p_sai.proximo_passo ELSE r.proximo_passo END,
    proximo_passo_em = CASE WHEN r.proximo_passo IS NULL AND p_sai.proximo_passo IS NOT NULL THEN p_sai.proximo_passo_em ELSE r.proximo_passo_em END,
    volta_em = COALESCE(r.volta_em, p_sai.volta_em),
    reuniao_em = COALESCE(r.reuniao_em, p_sai.reuniao_em)
  WHERE r.id = p_fica;
$fn$;
COMMENT ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) IS 'Na junção das fichas: no que a relação que fica não tem, o contato da conversa, a missão de origem, os retornos, o próximo passo, a volta e a reunião da que sai (DEC-369); as marcas do parado, a do Jean e a do robô, vêm junto (DEC-385). A do "não" também (DEC-524). E a data do retorno marcada pelo Jean (DEC-569).';
REVOKE ALL ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) FROM PUBLIC;
