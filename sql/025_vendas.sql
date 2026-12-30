-- 025_vendas.sql — Os manuais de venda: a ficha de passagem, a conferência de venda e os manuais na conversa.
--
-- O que é: as decisões do Jean de 02/12/2026 sobre a venda (DEC-128 a DEC-137), a partir de docs/pesquisa/vendas/.
--   (1) Na prospecção, a IA lê também o manual de vendas (manuais/vendas.md) e o do negócio (manuais/negocio_avx.md,
--   manuais/negocio_rxsync.md). (2) Quando um lead aceita um horário, a IA preenche a ficha de passagem (a dor, o
--   orçamento, quem decide, as objeções, o próximo passo), e o Jean recebe o aviso com a ficha e o checklist da
--   reunião (ml.gravar_ficha). (3) A conferência de venda retém, na prospecção, o preço fora da tabela da RXSync, o
--   desconto, o valor da AVX, a comissão por escrito e os claims proibidos (ml.conferir_venda, trava 42).
-- Quem usa: o 21 (ml.contexto_da_resposta, ml.gravar_ficha), o 22 (ml.fila_para_enviar), o 10 (ml.comando_criar_missao,
--   o Jean no "pode dizer" da prospecção) e o 02 (ml.limpeza_diaria, a ficha em 6 meses).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A ficha de passagem (DEC-137)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.fichas_passagem (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  missao_id     bigint      NOT NULL REFERENCES ml.missoes (id) ON DELETE CASCADE,
  contato_id    bigint      NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  dor           text        CHECK (length(dor) <= 200),
  orcamento     text        CHECK (length(orcamento) <= 200),
  quem_decide   text        CHECK (length(quem_decide) <= 200),
  objecoes      text        CHECK (length(objecoes) <= 200),
  proximo_passo text        NOT NULL CHECK (length(proximo_passo) BETWEEN 1 AND 200),
  criada_em     timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.fichas_passagem IS 'Workflow 21: a ficha que vai ao Jean antes da reunião que ela combinou com um lead (DEC-137). Resumo escrito pela IA, texto de terceiro. Sai em 6 meses.';
COMMENT ON COLUMN ml.fichas_passagem.id IS 'O número da ficha.';
COMMENT ON COLUMN ml.fichas_passagem.missao_id IS 'A prospecção.';
COMMENT ON COLUMN ml.fichas_passagem.contato_id IS 'O lead.';
COMMENT ON COLUMN ml.fichas_passagem.dor IS 'A dor, nas palavras do lead, com o número que ele deu (até 200 letras).';
COMMENT ON COLUMN ml.fichas_passagem.orcamento IS 'A faixa de orçamento que ele disse, ou vazio (até 200 letras).';
COMMENT ON COLUMN ml.fichas_passagem.quem_decide IS 'Quem mais decide e se vai à reunião (até 200 letras).';
COMMENT ON COLUMN ml.fichas_passagem.objecoes IS 'As objeções e como ficaram (até 200 letras).';
COMMENT ON COLUMN ml.fichas_passagem.proximo_passo IS 'O próximo passo com dia e hora (até 200 letras).';
COMMENT ON COLUMN ml.fichas_passagem.criada_em IS 'Quando a ficha foi escrita.';
CREATE INDEX IF NOT EXISTS fichas_passagem_contato ON ml.fichas_passagem (contato_id, criada_em);

-- Grava a ficha do lead que aceitou um horário e diz o aviso. Só na prospecção, só com o estado lead e o próximo passo
-- escrito. Uma ficha por contato a cada 24 horas: a que vem depois atualiza a mesma, sem avisar de novo, a não ser que o
-- horário tenha mudado. O que a IA não soube fica "não sei", nunca estimado. A ficha vai sempre na hora (não está na
-- lista da preferência de avisos, ml.aviso_vai_agora): o Jean precisa dela antes da reunião.
CREATE OR REPLACE FUNCTION ml.gravar_ficha(p_contato bigint, p_estado text, p_dor text, p_orcamento text,
                                           p_quem_decide text, p_objecoes text, p_proximo_passo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k  ml.contatos;
  mi ml.missoes;
  t  text[];
  v_id bigint;
BEGIN
  t := ARRAY(SELECT NULLIF(left(btrim(regexp_replace(COALESCE(x, ''), '\s+', ' ', 'g')), 200), '')
             FROM unnest(ARRAY[p_dor, p_orcamento, p_quem_decide, p_objecoes, p_proximo_passo]) WITH ORDINALITY u(x, o) ORDER BY o);
  IF p_contato IS NULL OR p_estado IS DISTINCT FROM 'lead' OR t[5] IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR mi.papel <> 'prospeccao' OR NOT k.ativo OR k.estado = 'saiu' THEN RETURN NULL; END IF;
  DELETE FROM ml.fichas_passagem WHERE criada_em < now() - interval '6 months';
  SELECT id INTO v_id FROM ml.fichas_passagem WHERE contato_id = k.id AND criada_em > now() - interval '24 hours' ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    -- O mesmo próximo passo: atualiza em silêncio. Outro horário: o Jean precisa saber, e o aviso vai de novo.
    IF (SELECT lower(proximo_passo) FROM ml.fichas_passagem WHERE id = v_id) = lower(t[5]) THEN
      UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
        quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes) WHERE id = v_id;
      RETURN NULL;
    END IF;
    UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
      quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes), proximo_passo = t[5] WHERE id = v_id;
    SELECT ARRAY[f.dor, f.orcamento, f.quem_decide, f.objecoes, t[5]] INTO t FROM ml.fichas_passagem f WHERE f.id = v_id;
    RETURN jsonb_build_object('aviso', 'ficha_de_passagem', 'missao_id', mi.id, 'detalhe',
      'o horário mudou. A dor, ' || COALESCE(t[1], 'não sei') || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
      || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], 'nenhuma') || '. O próximo passo, ' || t[5]);
  END IF;
  INSERT INTO ml.fichas_passagem (missao_id, contato_id, dor, orcamento, quem_decide, objecoes, proximo_passo)
  VALUES (mi.id, k.id, t[1], t[2], t[3], t[4], t[5]);
  RETURN jsonb_build_object('aviso', 'ficha_de_passagem', 'missao_id', mi.id, 'detalhe',
    'a dor, ' || COALESCE(t[1], 'não sei') || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
    || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], 'nenhuma') || '. O próximo passo, ' || t[5]);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) IS 'Workflow 21: a ficha de passagem do lead que aceitou um horário (a dor, o orçamento, quem decide, as objeções, o próximo passo) e o aviso ao Jean, uma vez a cada 24 horas por contato, e de novo se o horário mudar (DEC-137).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A conferência de venda (DEC-131, DEC-133, trava 42)
-- ---------------------------------------------------------------------------------------------------------------
-- Na prospecção. RXSync: o preço só o da tabela pública (a cópia da tabela precos, DEC-019) e nenhum desconto com
-- número, que é do Jean (DEC-131). AVX: nenhum valor nem desconto (ela leva à reunião), nenhuma comissão escrita com
-- número e nenhum claim que não entra ("2.500 dispositivos", "22% mais rápido") (DEC-133). Dizer que o desconto ou a
-- comissão é com o Jean passa. Devolve os motivos (vazio: passou).
CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  v_s  text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_m  text[] := '{}';
  v_n  text;
  v_v  numeric;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND OR mi.papel IS DISTINCT FROM 'prospeccao' THEN RETURN v_m; END IF;
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  IF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  IF mi.negocio = 'rxsync' THEN
    -- Os valores escritos como preço: depois de "R$" ou de "12x de", antes de "reais", "por mês" ou "/mês".
    FOR v_n IN SELECT (regexp_matches(v_s, '(?:r\$ ?|12 ?(?:x|vezes) (?:de )?(?:r\$ ?)?)([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g'))[1]
               UNION ALL SELECT (regexp_matches(v_s, '([0-9][0-9.]*(?:,[0-9]{1,2})?) (?:reais|por mes|ao mes|mensais|mes) ', 'g'))[1] LOOP
      BEGIN v_v := replace(replace(v_n, '.', ''), ',', '.')::numeric; EXCEPTION WHEN others THEN v_v := NULL; END;
      -- A tabela pública: os planos, o anual em 12x e à vista, os totais do anual parcelado e a implantação.
      IF v_v IS NULL OR v_v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
  ELSIF mi.negocio = 'avx' THEN
    IF v_s ~ ' r\$ ?[0-9]| [0-9][0-9.,]* ?(reais|mil|k) ' THEN v_m := v_m || 'valor_na_avx'::text; END IF;
    IF v_s ~ ' (comissao|reserva tecnica|rt)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%( [a-z]+){0,2} (de )?(comissao|reserva tecnica|rt) ' THEN
      v_m := v_m || 'comissao_por_escrito'::text;
    END IF;
    -- Os claims que não entram (o "2.500 dispositivos" saiu do site; o "22% mais rápido", só com a ressalva, fica fora
    -- da conversa pelo relatório de vendas).
    IF v_s ~ ' (2[.]?500|mais de 2 mil|2 mil e 500)( [a-z]+){0,2} (dispositivos|aparelhos|marcas)| 22 ?%( [a-z]+){0,2} mais rapid' THEN
      v_m := v_m || 'claim_proibido'::text;
    END IF;
  END IF;
  RETURN v_m;
END
$fn$;

-- A ml.fila_para_enviar do 024, com a conferência de venda.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo = 'recado' AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           ORDER BY (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    CONTINUE WHEN m.contato_id IS NOT NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
      IF m.parte_de IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
          RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
        END IF;
        CONTINUE;
      END IF;
      RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
        (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    v_venda := ml.conferir_venda(m.texto, k.missao_id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: as mensagens que podem sair agora, da mais velha para a mais nova, uma a frio por prospecção em cada rodada, já liberadas (ml.liberar_envio), com o texto limpo e conferidas; as partes de uma resposta separada saem, são reescritas e são retidas juntas e a conferência de venda (DEC-083, DEC-097, DEC-098, DEC-101, DEC-127, DEC-131).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Os manuais de venda na conversa (DEC-128)
-- ---------------------------------------------------------------------------------------------------------------
-- A ml.contexto_da_resposta do 011, com o manual de vendas e o do negócio na prospecção.
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao'); END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao),
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN mi.papel = 'prospeccao' AND mi.negocio = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto)
        ORDER BY x.criada_em, x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_resposta(bigint, bigint) IS 'Workflow 21: o manual, o briefing (sem dado do Jean), o roteiro do nicho na prospecção e só esta conversa, as últimas 60 mensagens; na prospecção, também a base de vendas e o manual do negócio (travas 8 e 23; DEC-105, DEC-128).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O Jean no "pode dizer" da prospecção (DEC-130) e a limpeza da ficha (DEC-137)
-- ---------------------------------------------------------------------------------------------------------------
-- A ml.comando_criar_missao do 023, com o Jean no "pode dizer" da prospecção nova.
CREATE OR REPLACE FUNCTION ml.comando_criar_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      jsonb;
  v_ids  bigint[];
  n      integer;
  v_papel text := COALESCE(NULLIF(btrim(p_briefing->>'papel'), ''), 'orcamento');
  v_rec  jsonb := '[]';
  v_rot  bigint;
  v_mis  bigint;
  i      int := 0;
  c      jsonb;
  v_pul  jsonb := '[]';
  v_ok   jsonb := '[]';
  v_vis  text[] := '{}';
  v_mot  text;
BEGIN
  -- A secretária (DEC-110): uma missão sempre aberta, sem contatos nem mensagem; só uma de cada vez.
  IF p_briefing->>'papel' = 'secretaria' AND NOT (p_briefing ? 'origem') THEN
    -- Contatos ou mensagem não entram: ela não procura ninguém (trava 39).
    IF jsonb_array_length(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) > 0
       OR COALESCE(btrim(p_mensagem), '') <> '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'secretaria_sem_contatos');
    END IF;
    RETURN ml.criar_secretaria(p_briefing);
  END IF;
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  -- O recado avulso do Jean a um número novo (DEC-125): o contato entra na secretária, com a origem "indicação do
  -- Jean", e o recado segue como o recado a quem escreveu (o lote liberado, a resposta atendida pela secretária).
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.preparar_recado_avulso(p_contatos);
    IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
    p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
    p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
  END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
  END IF;
  -- A mesma mensagem, para os mesmos contatos, nos últimos 30 minutos: é a ordem repetida, e não sai de novo
  -- (DEC-099, trava 35). O motivo diz se ela saiu (mensagem_repetida) ou se ainda está para sair (mensagem_ja_na_fila).
  IF p_briefing ? 'origem' THEN
    CASE ml.mensagem_repetida(p_contatos, p_mensagem)
      WHEN 'enviada' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_repetida');
      WHEN 'ja_na_fila' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_ja_na_fila');
      ELSE NULL;
    END CASE;
  END IF;
  -- O papel e o briefing da prospecção (DEC-104): o negócio, o nicho, o roteiro e o ritmo. Na rodada nova, o papel vem
  -- da missão de origem.
  IF p_briefing ? 'origem' AND (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN
    SELECT papel INTO v_papel FROM ml.missoes WHERE id = (p_briefing->>'origem')::bigint;
    v_papel := COALESCE(v_papel, 'orcamento');
  END IF;
  IF v_papel NOT IN ('orcamento', 'prospeccao', 'secretaria') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  -- Na secretária, só o recado do Jean a quem escreveu (DEC-114: a resposta depois que ele marcou o horário no
  -- Projeto, por exemplo); a rodada nova não existe, porque ela não procura ninguém.
  IF v_papel = 'secretaria' AND (NOT (p_briefing ? 'origem') OR COALESCE(p_briefing->>'tipo_lote', '') <> 'recado') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  IF NOT ml.ritmo_valido(p_briefing->'ritmo_prospeccao') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'ritmo_invalido');
  END IF;
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_contatos');
  END IF;
  -- A prospecção a partir de uma busca (DEC-109): quem não pode entrar (o número que não é telefone, o repetido, o
  -- bloqueado, o da lista dos que ela não responde, o que já está numa missão aberta, o que disse não ao negócio há
  -- menos de 6 meses, o que só apareceu numa conversa) fica de fora, em vez de derrubar a prospecção inteira. Quem
  -- ficou de fora vai nas recusas do comando feito, para o Jean saber.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND (p_briefing->>'pular_recusados')::boolean IS TRUE THEN
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_mot := CASE
        WHEN ml.normalizar_numero(c->>'numero') IS NULL OR COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
        WHEN (c->>'numero_hmac') = ANY (v_vis) THEN 'numero_repetido'
        WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN 'bloqueado'
        WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN 'nao_responder'
        WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN 'ja_em_missao_ativa'
        WHEN EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                       AND s.negocio = lower(btrim(COALESCE(p_briefing->>'negocio', ''))) AND s.ate > now()) THEN 'sem_interesse_recente'
        WHEN COALESCE(c->>'origem', '') <> 'indicacao_jean'
             AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN 'numero_de_conversa'
      END;
      IF v_mot IS NULL THEN
        v_ok := v_ok || jsonb_build_array(c);
        v_vis := v_vis || (c->>'numero_hmac');
      ELSE
        v_pul := v_pul || jsonb_build_object('posicao', i, 'motivo', v_mot);
      END IF;
      i := i + 1;
    END LOOP;
    i := 0;
    IF jsonb_array_length(v_ok) = 0 THEN
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_pul);
    END IF;
    p_contatos := v_ok;
  END IF;
  -- A rodada nova de uma prospecção (iniciativa dela): a saída na mensagem, e nunca para quem disse não (DEC-103).
  IF v_papel = 'prospeccao' AND p_briefing ? 'origem' AND p_briefing->>'tipo_lote' = 'retomada' THEN
    IF NOT ml.tem_saida(p_mensagem) THEN RETURN ml.recusar_comando('criar_missao', NULL, 'sem_saida'); END IF;
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.id = CASE WHEN (c->>'contato_id') ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
                   AND (k.estado = 'sem_interesse'
                        OR EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = k.numero_hmac
                                     AND s.negocio = mi.negocio AND s.ate > now()))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', (p_briefing->>'origem')::bigint, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    IF COALESCE(btrim(p_briefing->>'negocio'), '') = '' OR COALESCE(btrim(p_briefing->'roteiro'->>'nicho'), '') = '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
    END IF;
    IF lower(btrim(p_briefing->>'negocio')) !~ '^[a-z0-9 _-]{1,60}$' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'negocio_invalido');
    END IF;
    -- A abertura diz como sair (trava 31): a A (a mensagem) e, se houver, a B.
    IF NOT ml.tem_saida(p_mensagem) OR (COALESCE(btrim(p_briefing->'roteiro'->>'abertura_b'), '') <> ''
                                        AND NOT ml.tem_saida(p_briefing->'roteiro'->>'abertura_b')) THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'sem_saida');
    END IF;
    -- Quem disse "não tenho interesse" a este negócio nos últimos 6 meses não entra (DEC-103).
    DELETE FROM ml.sem_interesse WHERE ate < now();
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                   AND s.negocio = lower(btrim(p_briefing->>'negocio'))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  -- Quem só está ativo na secretária, sem nada para sair, pode entrar num orçamento ou numa prospecção: o contato da
  -- secretária fica inativo antes (DEC-110), e reabre se a pessoa voltar a escrever depois.
  IF jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = false
    FROM ml.missoes mi
    WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
      AND k.numero_hmac IN (SELECT e->>'numero_hmac' FROM jsonb_array_elements(p_contatos) e WHERE e ? 'numero_hmac')
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.estado = 'na_fila');
  END IF;
  -- O recado do Jean a quem escreveu à secretária reabre o contato que ficou inativo pelos 7 dias (DEC-114), como quando
  -- a pessoa volta a escrever: só o contato daquela secretária, que não pediu para sair e não está noutra missão aberta.
  IF v_papel = 'secretaria' AND jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = true
    WHERE k.missao_id = (p_briefing->>'origem')::bigint AND NOT k.ativo AND k.estado <> 'saiu' AND k.apagado_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado <> 'encerrada')
      AND k.id IN (SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo);
  END IF;
  r := ml.criar_missao(p_briefing, p_contatos);
  IF NOT (r->>'ok')::boolean THEN
    IF r ? 'recusas' THEN
      -- O comando que a ml.criar_missao acabou de anotar, nesta mesma sessão (o currval não vê o de outra).
      UPDATE ml.comandos SET recusas = r->'recusas'
      WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    END IF;
    RETURN r;
  END IF;
  IF p_briefing ? 'origem' THEN
    v_ids := ARRAY(SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e);
  ELSE
    v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.missao_id = (r->>'missao_id')::bigint);
  END IF;
  -- O recado é ordem do Jean, que ele já viu e confirmou: sai sem esperar o "aprovar lote" (DEC-097).
  IF p_briefing->>'tipo_lote' = 'recado' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = COALESCE(decidido_em, now()) WHERE id = (r->>'lote_id')::bigint;
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  -- O apelido (o nome da missão nos avisos, DEC-106) e, na prospecção, o negócio, o ritmo e o roteiro (DEC-104, DEC-105).
  IF NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET papel = v_papel, apelido = NULLIF(left(btrim(p_briefing->>'apelido'), 120), ''),
      negocio = CASE WHEN v_papel = 'prospeccao' THEN lower(btrim(p_briefing->>'negocio')) END,
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END
    WHERE id = v_mis;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), 'o Jean, que cuida pessoalmente da implantação')
    WHERE id = v_mis AND NOT ('o Jean, que cuida pessoalmente da implantação' = ANY (COALESCE(pode_dizer, '{}')));
  END IF;
  -- O roteiro entra só com a prospecção nova: a versão nova vale para as próximas empresas (DEC-105).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND jsonb_typeof(p_briefing->'roteiro') = 'object' THEN
    v_rot := ml.guardar_roteiro(v_mis, p_briefing->'roteiro', p_mensagem);
    UPDATE ml.missoes SET roteiro_id = v_rot WHERE id = v_mis;
  END IF;
  n := ml.enfileirar_lote((r->>'lote_id')::bigint, p_mensagem, v_ids);
  -- As duas aberturas (DEC-105): com a versão B no roteiro, metade dos contatos do lote, alternando, recebe a B.
  IF v_papel = 'prospeccao' THEN PERFORM ml.dividir_aberturas((r->>'lote_id')::bigint); END IF;
  -- Os que ficaram de fora vão nas recusas do comando feito (o último anotado nesta sessão, o da ml.criar_missao).
  IF jsonb_array_length(v_pul) > 0 THEN
    UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    r := r || jsonb_build_object('pulados', v_pul);
  END IF;
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130).';

-- As prospecções abertas ganham a mesma frase (as novas a recebem na criação).
UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), 'o Jean, que cuida pessoalmente da implantação')
WHERE papel = 'prospeccao' AND estado <> 'encerrada'
  AND NOT ('o Jean, que cuida pessoalmente da implantação' = ANY (COALESCE(pode_dizer, '{}')));

-- A ml.limpeza_diaria do 013, com a ficha de passagem (6 meses) e os pedaços de ordem do Jean (um dia).
CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_limite  timestamptz := now() - interval '6 months';
  v_textos  integer; v_campos integer; v_contatos integer; v_pessoas integer; v_ordens integer; v_citados integer; v_fechados integer;
BEGIN
  -- Na secretária, o contato fica ativo 7 dias depois da última mensagem; depois, o número fica livre para outra missão
  -- (DEC-110). Os recados saem em 6 meses, como as conversas.
  UPDATE ml.contatos k SET ativo = false
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id
                    AND (m.criada_em > now() - interval '7 days' OR m.estado = 'na_fila'));
  DELETE FROM ml.recados WHERE criado_em < now() - interval '6 months';
  -- A secretária não encerra: as conversas dela saem pela idade de cada mensagem (6 meses, trava 19), e quem não
  -- escreve há 6 meses sai por inteiro (é sempre pessoa física).
  UPDATE ml.mensagens m SET texto = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND m.criada_em < v_limite AND m.texto IS NOT NULL;
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  -- A busca de empresas pelo WhatsApp sai em 7 dias (trava 38, DEC-109).
  DELETE FROM ml.buscas WHERE criada_em < now() - interval '7 days';
  v_fechados := ml.fechar_encerradas();
  UPDATE ml.mensagens m SET texto = NULL
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.encerrada_em < v_limite AND m.texto IS NOT NULL;
  GET DIAGNOSTICS v_textos = ROW_COUNT;
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi
  WHERE c.contato_id = k.id AND k.missao_id = mi.id AND mi.encerrada_em < v_limite;
  GET DIAGNOSTICS v_campos = ROW_COUNT;
  -- O parecer inteiro sai do texto (pode ter o nome de uma pessoa física): fica só que houve um parecer.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado pelos 6 meses (DEC-025).' FROM ml.missoes mi
  WHERE p.missao_id = mi.id AND mi.encerrada_em < v_limite AND p.texto <> 'Parecer apagado pelos 6 meses (DEC-025).';
  -- Pessoa física sai por inteiro (menos o bloqueio, que é outra tabela); empresa e grupo ficam só com o nome.
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite;
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite;
  GET DIAGNOSTICS v_pessoas = ROW_COUNT;
  UPDATE ml.contatos k SET numero = NULL, horario_atendimento = NULL, apagado_em = now() FROM ml.missoes mi
  WHERE k.missao_id = mi.id AND mi.encerrada_em < v_limite AND k.apagado_em IS NULL;
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  DELETE FROM ml.numeros_citados WHERE visto_em < v_limite;
  GET DIAGNOSTICS v_citados = ROW_COUNT;
  DELETE FROM ml.ordens_pendentes WHERE criada_em < now() - interval '1 day';
  -- A ficha de passagem sai em 6 meses (DEC-137), e os pedaços de ordem do Jean, em um dia (DEC-122).
  DELETE FROM ml.fichas_passagem WHERE criada_em < v_limite;
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  GET DIAGNOSTICS v_ordens = ROW_COUNT;
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens), 'contatos_fechados', v_fechados);
END
$fn$;
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: os 6 meses (o texto, os campos, o parecer, o número, a pessoa física, os recados), as ordens pendentes de um dia, as buscas de 7 dias e o contato da secretária inativo depois de 7 dias, as fichas de passagem de 6 meses e os pedaços de ordem de um dia (DEC-109, DEC-110, DEC-122, DEC-137).';

REVOKE ALL ON ml.fichas_passagem FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.conferir_venda(text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.contexto_da_resposta(bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpeza_diaria() FROM PUBLIC;
