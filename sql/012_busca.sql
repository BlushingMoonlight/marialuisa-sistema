-- 012_busca.sql — A busca de empresas pelo WhatsApp do Jean: a última busca guardada por 7 dias e a prospecção montada
-- a partir dela e do roteiro do nicho.
--
-- O que é: o segundo PR da construção da prospecção (DEC-091), com a busca pela SerpAPI (DEC-100, DEC-108, DEC-109).
-- Quem usa: o 17 (ml.guardar_busca, depois de o 07 buscar; ml.preparar_prospeccao, para "pega as 30 primeiras e
--   manda"), o 10 (ml.comando_criar_missao, com o pular_recusados) e o 02 (ml.limpeza_diaria, as buscas de 7 dias).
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
           'posicao', o.p,
           'nome', left(btrim(e->>'nome'), 200),
           'bairro', left(btrim(COALESCE(e->>'bairro', '')), 120),
           'nota', CASE WHEN (e->>'nota') ~ '^[0-9](\.[0-9]+)?$' THEN (e->>'nota')::numeric END,
           'avaliacoes', CASE WHEN (e->>'avaliacoes') ~ '^[0-9]{1,7}$' THEN (e->>'avaliacoes')::int END,
           'telefone', CASE WHEN (e->>'telefone') ~ '^[0-9]{10,13}$' THEN e->>'telefone' END,
           'tem_whatsapp', CASE WHEN jsonb_typeof(e->'tem_whatsapp') = 'boolean' THEN e->'tem_whatsapp' END,
           'place_id', left(COALESCE(e->>'place_id', ''), 200),
           'site', left(COALESCE(e->>'site', ''), 300)) ORDER BY o.n), '[]')
    INTO v_itens
  FROM (SELECT e, n, row_number() OVER (ORDER BY n) AS p
        FROM jsonb_array_elements(p_itens) WITH ORDINALITY AS t(e, n)
        WHERE COALESCE(btrim(e->>'nome'), '') <> '') o
  WHERE o.p <= 120;
  -- A busca vazia (nada achado, ou a busca falhou) não é guardada: não esconde a anterior.
  IF jsonb_array_length(v_itens) = 0 THEN
    RETURN jsonb_build_object('ok', true, 'busca_id', NULL, 'total', 0, 'com_whatsapp', 0, 'itens', '[]'::jsonb);
  END IF;
  INSERT INTO ml.buscas (termo, cidade, itens) VALUES (left(btrim(p_termo), 120), left(btrim(p_cidade), 120), v_itens)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'busca_id', v_id, 'total', jsonb_array_length(v_itens),
    'com_whatsapp', (SELECT count(*) FROM jsonb_array_elements(v_itens) x WHERE (x->>'tem_whatsapp')::boolean IS TRUE),
    'itens', v_itens);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_busca(text, text, jsonb) IS 'Workflow 17: guarda a busca de empresas do Jean (só os campos fixos), por 7 dias (DEC-109).';

-- "Pega as 30 primeiras e manda": das primeiras p_quantos posições da lista que o Jean viu (a última busca, das
-- últimas 24 horas), as que têm telefone que é telefone e WhatsApp (ou que a busca não conseguiu conferir), sem
-- repetir o número e sem quem já está numa missão aberta, já no formato dos contatos do "criar missão" (com a origem e
-- a base legal, trava 18), e o roteiro do nicho (a última versão aprovada pelo Jean). O resto (bloqueio, lista, sem
-- interesse) o "criar missão" deixa de fora, com o pular_recusados. Recusa: sem_busca, sem_roteiro, sem_whatsapp.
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
  FROM (SELECT DISTINCT ON (ml.normalizar_numero(e->>'telefone')) e, n
        FROM jsonb_array_elements(b.itens) WITH ORDINALITY AS t(e, n)
        WHERE n <= v_q AND (e->>'telefone') IS NOT NULL AND (e->>'tem_whatsapp')::boolean IS NOT FALSE
          AND ml.normalizar_numero(e->>'telefone') IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.ativo AND k.numero = ml.normalizar_numero(e->>'telefone'))
        ORDER BY ml.normalizar_numero(e->>'telefone'), n) x;
  IF jsonb_array_length(v_contatos) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_whatsapp', 'termo', b.termo, 'cidade', b.cidade);
  END IF;
  RETURN jsonb_build_object('ok', true, 'busca_id', b.id, 'termo', b.termo, 'cidade', b.cidade, 'contatos', v_contatos,
    'pedidos', LEAST(v_q, jsonb_array_length(b.itens)), 'achados', jsonb_array_length(v_contatos),
    'nao_conferidos', (SELECT count(*) FROM jsonb_array_elements(v_contatos) c
                       WHERE (SELECT (e->>'tem_whatsapp') FROM jsonb_array_elements(b.itens) e
                              WHERE ml.normalizar_numero(e->>'telefone') = ml.normalizar_numero(c->>'numero') LIMIT 1) IS NULL),
    'em_nome_de', (SELECT mi.em_nome_de FROM ml.missoes mi WHERE mi.negocio = v_neg ORDER BY mi.id DESC LIMIT 1),
    'mensagem', ro.abertura_a,
    'roteiro', jsonb_strip_nulls(jsonb_build_object('nicho', ro.nicho, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes,
                 'quando_chamar', ro.quando_chamar, 'pesquisa', ro.pesquisa, 'motivo', ro.motivo)),
    'roteiro_versao', ro.versao);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_prospeccao(integer, text, text) IS 'Workflow 17: as primeiras empresas com WhatsApp da última busca e o roteiro do nicho já aprovado, no formato do "criar missão"; sem roteiro, a prospecção nasce no Projeto (DEC-105, DEC-109).';

-- A mesma ml.comando_criar_missao do 011, com o pular_recusados na prospecção a partir de uma busca (DEC-109).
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
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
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
  IF v_papel NOT IN ('orcamento', 'prospeccao') THEN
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
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro do nicho, as duas aberturas, sem quem disse não ao negócio há menos de 6 meses, e, a partir de uma busca, quem não pode entrar fica de fora (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109).';

-- A mesma ml.limpeza_diaria do 002, com a busca de empresas que sai em 7 dias.
CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_limite  timestamptz := now() - interval '6 months';
  v_textos  integer; v_campos integer; v_contatos integer; v_pessoas integer; v_ordens integer; v_citados integer; v_fechados integer;
BEGIN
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
  GET DIAGNOSTICS v_ordens = ROW_COUNT;
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens), 'contatos_fechados', v_fechados);
END
$fn$;
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: apaga o que passou dos 6 meses (o texto, os campos, o parecer e o número; a pessoa física por inteiro, menos o bloqueio), as ordens pendentes de mais de um dia e as buscas de empresas de mais de 7 dias (DEC-109).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
