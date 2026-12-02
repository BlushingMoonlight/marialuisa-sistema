-- 012_busca.sql — A busca de empresas pelo WhatsApp do Jean: a última busca guardada por 7 dias e a prospecção montada
-- a partir dela e do roteiro do nicho.
--
-- O que é: o segundo PR da construção da prospecção (DEC-091), com a busca pela SerpAPI (DEC-100, DEC-108, DEC-109).
-- Quem usa: o 17 (ml.guardar_busca, depois de o 07 buscar; ml.preparar_prospeccao, para "pega as 30 primeiras e
--   manda"). O Projeto não usa nada daqui: ele busca pela ferramenta "Buscar empresas" do 18, que não grava.
-- Pode rodar de novo: sim. Tudo é IF NOT EXISTS ou CREATE OR REPLACE.
-- O que muda:
--   (1) a tabela ml.buscas: a busca que o Jean pediu pelo WhatsApp (o termo, a cidade e a lista das empresas, com o
--       telefone público e a origem), por 7 dias, para a ordem seguinte ("pega as 30 primeiras") achar a lista;
--   (2) a ml.preparar_prospeccao: as primeiras N empresas da última busca, com WhatsApp, e o roteiro do nicho que o
--       Jean já aprovou (a última versão). Sem roteiro do nicho, não prepara: a primeira prospecção de um nicho nasce no
--       Projeto, com a pesquisa do nicho (DEC-105).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.buscas (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  termo     text        NOT NULL CHECK (length(termo) BETWEEN 1 AND 120),
  cidade    text        NOT NULL CHECK (length(cidade) BETWEEN 1 AND 120),
  itens     jsonb       NOT NULL CHECK (jsonb_typeof(itens) = 'array'),
  criada_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.buscas IS 'A busca de empresas que o Jean pediu pelo WhatsApp (DEC-109): só o que a empresa publicou no Google Maps (o nome, o bairro, a nota, o telefone público, o identificador do lugar). Sai em 7 dias.';
COMMENT ON COLUMN ml.buscas.id IS 'O número da busca.';
COMMENT ON COLUMN ml.buscas.termo IS 'O que o Jean pediu para buscar ("arquitetos").';
COMMENT ON COLUMN ml.buscas.cidade IS 'A cidade.';
COMMENT ON COLUMN ml.buscas.itens IS 'As empresas, na ordem do Google Maps: [{posicao, nome, bairro, nota, avaliacoes, telefone, tem_whatsapp, place_id, site}].';
COMMENT ON COLUMN ml.buscas.criada_em IS 'Quando a busca foi feita: conta os 7 dias.';

-- Guarda a busca que o 07 devolveu ao 17, só com os campos fixos de cada empresa, e apaga as de mais de 7 dias.
CREATE OR REPLACE FUNCTION ml.guardar_busca(p_termo text, p_cidade text, p_itens jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_itens jsonb;
  v_id    bigint;
BEGIN
  DELETE FROM ml.buscas WHERE criada_em < now() - interval '7 days';
  IF COALESCE(btrim(p_termo), '') = '' OR COALESCE(btrim(p_cidade), '') = '' OR jsonb_typeof(p_itens) IS DISTINCT FROM 'array' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'busca_invalida');
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'posicao', o.n,
           'nome', left(btrim(e->>'nome'), 200),
           'bairro', left(btrim(COALESCE(e->>'bairro', '')), 120),
           'nota', CASE WHEN (e->>'nota') ~ '^[0-9](\.[0-9]+)?$' THEN (e->>'nota')::numeric END,
           'avaliacoes', CASE WHEN (e->>'avaliacoes') ~ '^[0-9]{1,7}$' THEN (e->>'avaliacoes')::int END,
           'telefone', CASE WHEN (e->>'telefone') ~ '^[0-9]{10,13}$' THEN e->>'telefone' END,
           'tem_whatsapp', CASE WHEN jsonb_typeof(e->'tem_whatsapp') = 'boolean' THEN e->'tem_whatsapp' END,
           'place_id', left(COALESCE(e->>'place_id', ''), 200),
           'site', left(COALESCE(e->>'site', ''), 300)) ORDER BY o.n), '[]')
    INTO v_itens
  FROM jsonb_array_elements(p_itens) WITH ORDINALITY AS o(e, n)
  WHERE COALESCE(btrim(e->>'nome'), '') <> '' AND o.n <= 120;
  INSERT INTO ml.buscas (termo, cidade, itens) VALUES (left(btrim(p_termo), 120), left(btrim(p_cidade), 120), v_itens)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'busca_id', v_id, 'total', jsonb_array_length(v_itens),
    'com_whatsapp', (SELECT count(*) FROM jsonb_array_elements(v_itens) x WHERE (x->>'tem_whatsapp')::boolean IS TRUE),
    'itens', v_itens);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_busca(text, text, jsonb) IS 'Workflow 17: guarda a busca de empresas do Jean (só os campos fixos), por 7 dias (DEC-109).';

-- "Pega as 30 primeiras e manda": as primeiras p_quantos empresas da última busca (das últimas 24 horas) que têm
-- WhatsApp, já no formato dos contatos do "criar missão" (com a origem e a base legal, trava 18), e o roteiro do nicho
-- (a última versão aprovada pelo Jean). Recusa: sem_busca, sem_roteiro, sem_whatsapp.
CREATE OR REPLACE FUNCTION ml.preparar_prospeccao(p_quantos integer, p_negocio text, p_nicho text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  b   ml.buscas;
  ro  ml.roteiros;
  v_neg text := lower(btrim(COALESCE(p_negocio, '')));
  v_q   int := LEAST(GREATEST(COALESCE(p_quantos, 30), 1), 120);
  v_contatos jsonb;
BEGIN
  SELECT * INTO b FROM ml.buscas WHERE criada_em > now() - interval '24 hours' ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_busca'); END IF;
  -- O roteiro: o do nicho que o Jean disse; sem o nicho, o do negócio cujo nicho é o termo da busca.
  SELECT * INTO ro FROM ml.roteiros
  WHERE negocio = v_neg AND lower(nicho) = lower(btrim(COALESCE(NULLIF(p_nicho, ''), b.termo)))
  ORDER BY versao DESC LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_roteiro', 'termo', b.termo, 'cidade', b.cidade);
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'tipo', 'empresa', 'nome', x.e->>'nome', 'numero', x.e->>'telefone', 'origem', 'pesquisa',
           'origem_detalhe', left('Google Maps pela SerpAPI, place_id ' || COALESCE(NULLIF(x.e->>'place_id', ''), 'sem') || ', busca "'
                                  || b.termo || '" em ' || b.cidade || ', ' || to_char(b.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
           'base_legal', 'legítimo interesse (LGPD, art. 7º, IX): oferta ligada à atividade da empresa, com a saída na primeira mensagem')
         ORDER BY x.n), '[]')
    INTO v_contatos
  FROM (SELECT e, n FROM jsonb_array_elements(b.itens) WITH ORDINALITY AS t(e, n)
        WHERE (e->>'telefone') IS NOT NULL AND (e->>'tem_whatsapp')::boolean IS NOT FALSE
        ORDER BY n LIMIT v_q) x;
  IF jsonb_array_length(v_contatos) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_whatsapp', 'termo', b.termo, 'cidade', b.cidade);
  END IF;
  RETURN jsonb_build_object('ok', true, 'busca_id', b.id, 'termo', b.termo, 'cidade', b.cidade, 'contatos', v_contatos,
    'pedidos', v_q, 'achados', jsonb_array_length(v_contatos),
    'em_nome_de', COALESCE((SELECT mi.em_nome_de FROM ml.missoes mi WHERE mi.negocio = v_neg ORDER BY mi.id DESC LIMIT 1), upper(v_neg)),
    'mensagem', ro.abertura_a,
    'roteiro', jsonb_strip_nulls(jsonb_build_object('nicho', ro.nicho, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes,
                 'quando_chamar', ro.quando_chamar, 'pesquisa', ro.pesquisa, 'motivo', ro.motivo)),
    'roteiro_versao', ro.versao);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_prospeccao(integer, text, text) IS 'Workflow 17: as primeiras empresas com WhatsApp da última busca e o roteiro do nicho já aprovado, no formato do "criar missão"; sem roteiro, a prospecção nasce no Projeto (DEC-105, DEC-109).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
