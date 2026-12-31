-- 375_link_de_pagamento_pelo_fato.sql — O link de cobrança sai do que a RXSync publicou, a ordem dos planos vai sem o nome deles, e sai a correção
-- da frase velha da agenda (DEC-633, travado; trava 85; ADR 0026 do documento Padrões da operação).
-- Quem usa: a cobrança atrasada (a ml.texto_da_cobranca) e o 21.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: só a frase velha da agenda no "pode dizer" de uma missão aberta da RXSync, se ainda
-- houver. Nada sai, nada entra na fila, nada é solto e nada liga.
-- O que é:
--   1. ml.link_de_pagamento_oficial: o começo do link é o fato link_pagamento da versão que vale; o formato (só https, o endereço igual, com ou sem
--      o www, e um código no fim) continua conferido aqui. Sem o fato, nenhum link passa, e a cobrança não sai.
--   2. ml.contexto_da_resposta: a ordem dos planos é "do mais caro para o mais barato" ou o contrário.
--   3. Saem a ml.corrigir_agenda_do_google, a ml.pode_dizer_agenda_certa e o gatilho dela: ninguém escreve mais a frase que eles trocavam.
-- Função recriada a partir da última versão: link_de_pagamento_oficial (302), contexto_da_resposta (304).
-- Sai de propósito: link_de_pagamento_oficial — o endereço de quem cobra vem da publicação (a de antes é a do 302).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O link de cobrança ----------
CREATE OR REPLACE FUNCTION ml.link_de_pagamento_oficial(p_marca text, p_link text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O publicado tem de terminar numa barra: sem ela, o começo igual aceitaria um endereço parecido. A comparação é letra por letra.
  SELECT COALESCE((SELECT f.fato ~ '^https://' AND f.base ~ '^[a-z0-9-]+(\.[a-z0-9-]+)+/([A-Za-z0-9_-]+/)*$'
      AND length(p_link) <= 200 AND p_link ~ '^https://' AND left(f.link, length(f.base)) = f.base AND substr(f.link, length(f.base) + 1) ~ '^[A-Za-z0-9_-]{4,80}$'
    FROM (SELECT x.fato, regexp_replace(x.fato, '^https://(www\.)?', '') AS base, regexp_replace(p_link, '^https://(www\.)?', '') AS link
          FROM (SELECT ml.fato_publicado(p_marca, 'link_pagamento') AS fato) x) f), false);
$fn$;
COMMENT ON FUNCTION ml.link_de_pagamento_oficial(text, text) IS 'Se o link é o de uma cobrança de verdade da marca: começa pelo fato link_pagamento que ela publicou, com ou sem o www, e termina no código (DEC-555, DEC-633, trava 85).';

-- ---------- 2. A ordem dos planos, sem o nome deles ----------
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
  v_depois boolean := false;
  v_acomp  boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    -- O Jean escreveu um recado depois desta mensagem (DEC-544): ele já respondeu, está respondendo, ou não a tinha visto, e a fila
    -- chama o 21 quando o recado sair. Se ele não sair, a fila devolve a mensagem.
    IF ml.jean_ja_respondeu(m.id) IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'jean_respondeu'); END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    v_depois := m.depois_da_missao;
    -- O acompanhamento aberto (DEC-184): a conversa segue como na missão, com o manual dela.
    v_acomp := v_depois AND ml.acompanhamento_aberto(k.id) IS NOT NULL;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178) responde fora dela: a conversa é a da missão, e as regras do 21 são outras.
  IF k.estado = 'saiu' OR (NOT v_depois AND (NOT k.ativo OR mi.estado <> 'em_andamento')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- A pergunta (ou o "libera" dela) de mais de 24 horas: ela não responde sozinha, e o Jean decide (DEC-557). Vale por qualquer caminho.
  -- O aviso é guardado aqui mesmo, e não num nó do 21: quem para a resposta guarda o aviso.
  IF p_mensagem IS NOT NULL AND ml.pergunta_velha(m.id) THEN
    PERFORM ml.guardar_para_o_jean(m.id, 'velha');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pergunta_velha');
  END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  -- Na secretária, quem chegou por indicação para a AVX ou o RXSync (DEC-141): o manual de vendas e o do negócio.
  ELSIF mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || k.negocio_interesse), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- Depois da missão (DEC-178): se ela já respondeu uma vez a quem voltou, a próxima só passa ao Jean.
    'depois_da_missao', v_depois AND NOT v_acomp,
    'ja_respondeu_depois', v_depois AND NOT v_acomp AND ml.ja_respondeu_depois(k.id),
    -- O acompanhamento depois da missão (DEC-184): ela conversa como na missão, até um fim.
    'acompanhamento', v_acomp,
    'missao_encerrada', mi.estado = 'encerrada',
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    -- O negócio de quem chegou por indicação (avx ou rxsync, um valor fixo) vai no contato (DEC-141).
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    -- Quem volta (DEC-140): na secretária, as conversas anteriores deste número noutras missões, nos 6 meses de guarda
    -- (ml.historico_do_numero). Texto de terceiro, como a conversa.
    'antes', CASE WHEN mi.papel = 'secretaria' THEN ml.historico_do_numero(k.numero_hmac, k.id) END,
    -- A ordem dos planos da RXSync (DEC-132), pelo preço e sem o nome deles (DEC-633), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do mais caro para o mais barato' ELSE 'do mais barato para o mais caro' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

-- ---------- 3. A correção que ninguém usa mais ----------
-- Antes, a missão aberta que ainda tiver a frase sai com o fato certo, pela própria função que vai embora.
DO $do$
BEGIN
  IF to_regprocedure('ml.corrigir_agenda_do_google(text)') IS NOT NULL THEN
    UPDATE ml.missoes SET pode_dizer = ARRAY(SELECT ml.corrigir_agenda_do_google(u.p) FROM unnest(pode_dizer) WITH ORDINALITY u(p, i) ORDER BY u.i)
    WHERE estado <> 'encerrada' AND 'rxsync' IN (COALESCE(marca, ''), COALESCE(negocio, ''))
      AND EXISTS (SELECT 1 FROM unnest(pode_dizer) p WHERE ml.corrigir_agenda_do_google(p) <> p);
  END IF;
END
$do$;
DROP TRIGGER IF EXISTS pode_dizer_agenda_certa ON ml.missoes;
DROP FUNCTION IF EXISTS ml.pode_dizer_agenda_certa();
DROP FUNCTION IF EXISTS ml.corrigir_agenda_do_google(text);

-- ---------- 4. O começo publicado serve ----------
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM ml.conhecimento WHERE marca = 'rxsync' AND atual) AND NOT ml.link_de_pagamento_oficial('rxsync', ml.fato_publicado('rxsync', 'link_pagamento') || 'abcd') THEN
    RAISE EXCEPTION 'o começo do link de cobrança que a RXSync publicou (o fato link_pagamento) não serve: tem de ser https e terminar numa barra. Nada mudou.';
  END IF;
END
$do$;
