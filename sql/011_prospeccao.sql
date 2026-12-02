-- 011_prospeccao.sql — A missão de prospecção no banco: o negócio, o nicho, o roteiro com versões, as duas aberturas,
-- o ritmo do Jean, os estados do contato e o nome da missão nos avisos.
--
-- O que é: o primeiro PR da construção da prospecção (DEC-091), com as respostas do Jean (DEC-100 a DEC-106).
-- Quem usa: o 10 (ml.comando_criar_missao), o 20 (ml.receber_mensagem), o 21 (ml.contexto_da_resposta,
--   ml.gravar_resposta), o 22 (ml.fila_para_enviar, ml.liberar_envio), o 30 (ml.nome_da_missao, ml.aviso_vai_agora),
--   o 41 (ml.vigiar_prazos), o 23 (ml.contatos_para_lembrar) e o 18 e o 17 (ml.ler_estado, com o roteiro e os números da prospecção).
-- Pode rodar de novo: sim. Tudo é IF NOT EXISTS ou CREATE OR REPLACE, e as restrições são refeitas com o mesmo texto.
-- O que muda:
--   (1) a missão ganha o negócio, o apelido (o nome dela nos avisos), o ritmo da prospecção e o roteiro do nicho;
--   (2) o roteiro de cada nicho fica guardado com versões: a abertura A e, se houver, a B, as objeções, quando chamar
--       o Jean, o resumo da pesquisa com as fontes e o motivo da versão; só muda por um comando que o Jean aprovou;
--   (3) os estados do contato na prospecção: frio (a_contatar e contatado), respondeu, interessado, lead e
--       sem_interesse; o sem interesse não volta ao mesmo negócio por 6 meses;
--   (4) o ritmo que o Jean mandou (quantos por dia, o intervalo, quando parar) segura as mensagens a frio;
--   (5) a resposta fixa de "pessoa ou robô" e de "para quem é" fala do negócio, na prospecção.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. As tabelas e as colunas
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.roteiros (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  negocio       text        NOT NULL CHECK (negocio ~ '^[a-z0-9 _-]{1,60}$'),
  nicho         text        NOT NULL CHECK (length(nicho) BETWEEN 1 AND 120),
  versao        integer     NOT NULL CHECK (versao >= 1),
  abertura_a    text        NOT NULL CHECK (length(abertura_a) BETWEEN 1 AND 4000),
  abertura_b    text        CHECK (length(abertura_b) BETWEEN 1 AND 4000),
  objecoes      text        CHECK (length(objecoes) <= 8000),
  quando_chamar text        CHECK (length(quando_chamar) <= 2000),
  pesquisa      text        CHECK (length(pesquisa) <= 20000),
  motivo        text        CHECK (length(motivo) <= 2000),
  criado_em     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (negocio, nicho, versao)
);
COMMENT ON TABLE  ml.roteiros IS 'O roteiro de cada nicho, com versões (DEC-105): nasce da pesquisa do nicho, aprovada pelo Jean, e só muda por um comando que ele aprovou; nunca pelo que um contato escreveu (trava 37).';
COMMENT ON COLUMN ml.roteiros.id IS 'O número do roteiro (uma versão).';
COMMENT ON COLUMN ml.roteiros.negocio IS 'O negócio, em minúsculas (avx, rxsync, toada ou outro).';
COMMENT ON COLUMN ml.roteiros.nicho IS 'O nicho, como o Jean disse (por exemplo, arquitetos de interiores).';
COMMENT ON COLUMN ml.roteiros.versao IS 'A versão: 1 na primeira; sobe a cada mudança aprovada.';
COMMENT ON COLUMN ml.roteiros.abertura_a IS 'A primeira mensagem a frio, versão A.';
COMMENT ON COLUMN ml.roteiros.abertura_b IS 'A versão B, para comparar (metade dos contatos recebe cada uma).';
COMMENT ON COLUMN ml.roteiros.objecoes IS 'As objeções do nicho e como responder a cada uma.';
COMMENT ON COLUMN ml.roteiros.quando_chamar IS 'Quando ela chama o Jean (o que conta como lead neste nicho).';
COMMENT ON COLUMN ml.roteiros.pesquisa IS 'O resumo da pesquisa do nicho, com as fontes e as datas.';
COMMENT ON COLUMN ml.roteiros.motivo IS 'Por que esta versão: na primeira, a pesquisa; nas outras, o motivo e os números da proposta.';
COMMENT ON COLUMN ml.roteiros.criado_em IS 'Quando a versão entrou.';

CREATE TABLE IF NOT EXISTS ml.sem_interesse (
  numero_hmac text        NOT NULL CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  negocio     text        NOT NULL,
  ate         timestamptz NOT NULL,
  PRIMARY KEY (numero_hmac, negocio)
);
COMMENT ON TABLE  ml.sem_interesse IS 'Quem disse que não tem interesse num negócio: não volta numa prospecção dele por 6 meses (DEC-103). Só o número embaralhado.';
COMMENT ON COLUMN ml.sem_interesse.numero_hmac IS 'O número embaralhado (HMAC).';
COMMENT ON COLUMN ml.sem_interesse.negocio IS 'O negócio a que disse não.';
COMMENT ON COLUMN ml.sem_interesse.ate IS 'Até quando não volta (6 meses); depois, a linha sai.';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS negocio text CHECK (negocio ~ '^[a-z0-9 _-]{1,60}$');
ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS apelido text CHECK (length(apelido) <= 120);
ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS ritmo_prospeccao jsonb;
ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS roteiro_id bigint REFERENCES ml.roteiros;
COMMENT ON COLUMN ml.missoes.papel IS 'O papel (o manual): orcamento ou prospeccao.';
COMMENT ON COLUMN ml.missoes.negocio IS 'Na prospecção, o negócio para quem ela prospecta, em minúsculas (DEC-104).';
COMMENT ON COLUMN ml.missoes.apelido IS 'O nome da missão como uma pessoa diria ("o orçamento das moedas"), para os avisos (DEC-106).';
COMMENT ON COLUMN ml.missoes.ritmo_prospeccao IS 'O ritmo que o Jean mandou: {"por_dia", "intervalo_min", "parar_em" (AAAA-MM-DD), "parar_com_leads"} (DEC-101).';
COMMENT ON COLUMN ml.missoes.roteiro_id IS 'A versão do roteiro do nicho que esta missão usa (DEC-105).';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS versao text CHECK (versao IN ('a', 'b'));
COMMENT ON COLUMN ml.contatos.versao IS 'Na prospecção, a abertura que o contato recebeu (a ou b), para comparar (DEC-105).';
ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_estado_check;
ALTER TABLE ml.contatos ADD CONSTRAINT contatos_estado_check CHECK (estado IN ('a_contatar','contatado','respondeu',
  'proposta_recebida','quer_fechar','precisa_do_jean','sem_resposta','saiu','interessado','lead','sem_interesse'));
COMMENT ON COLUMN ml.contatos.estado IS 'Onde a conversa está (orcamento.md, seção 4; na prospecção, prospeccao.md, seção 6: frio, respondeu, interessado, lead, sem_interesse).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O nome da missão e as respostas fixas pelo papel
-- ---------------------------------------------------------------------------------------------------------------
-- O nome como uma pessoa diria (DEC-106): o apelido do briefing ou, sem ele, "a missão de" e o começo do objetivo, com
-- o nome do contato quando é um só ("a missão de orçamento de moedas com Fulano").
CREATE OR REPLACE FUNCTION ml.nome_da_missao(p_missao bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(mi.apelido,
    'a missão de ' || (SELECT CASE WHEN substr(o, 2, 1) ~ '[a-zà-ú]' THEN lower(left(o, 1)) || substr(o, 2) ELSE o END
                         FROM (SELECT left(btrim(split_part(split_part(mi.objetivo, ';', 1), '.', 1)), 70) AS o) x)
      || COALESCE(' com ' || (SELECT min(k.nome) FROM ml.contatos k WHERE k.missao_id = mi.id
                               HAVING count(*) = 1), ''))
  FROM ml.missoes mi WHERE mi.id = p_missao;
$fn$;
COMMENT ON FUNCTION ml.nome_da_missao(bigint) IS 'Workflows 30 e 17: o nome da missão como uma pessoa diria, pelo apelido ou pelo começo do objetivo (DEC-106).';

-- As respostas fixas pela missão: na prospecção, ela fala do negócio, não de um orçamento (DEC-104).
CREATE OR REPLACE FUNCTION ml.texto_fixo_da_missao(p_tipo text, p_missao bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN mi.papel = 'prospeccao' THEN
    CASE p_tipo
      WHEN 'robo' THEN 'Sou uma assistente virtual, uma IA, e falo em nome de ' || regexp_replace(mi.em_nome_de, '^(a|o|as|os) ', '')
                       || '. Quer seguir comigo ou prefere que eu passe para uma pessoa?'
      WHEN 'para_quem' THEN 'Falo em nome de ' || regexp_replace(mi.em_nome_de, '^(a|o|as|os) ', '') || '.'
      -- Na prospecção, quem quer fechar é um lead: ela passa ao responsável, sem prometer quando (trava 32).
      WHEN 'fechar' THEN 'Que bom! Vou passar para o responsável, que fala com você.'
      ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
    ELSE ml.texto_fixo(p_tipo, mi.em_nome_de) END
  FROM ml.missoes mi WHERE mi.id = p_missao;
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_da_missao(text, bigint) IS 'Workflow 20: a resposta fixa pela missão; na prospecção, pessoa ou robô diz que é uma IA que fala pelo negócio (DEC-033, DEC-104).';

-- A mesma ml.receber_mensagem do 005, com a resposta fixa pela missão.
CREATE OR REPLACE FUNCTION ml.receber_mensagem(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                               p_tipo text, p_citados text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_pessoa text := CASE WHEN p_hmac_pessoa ~ '^[0-9a-f]{64}$' THEN p_hmac_pessoa END;
  v_tipo   text := CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END;
  v_texto  text := NULLIF(left(btrim(COALESCE(p_texto, '')), 20000), '');
  c        jsonb;
  k        ml.contatos;
  mi       ml.missoes;
  v_msg    bigint;
  v_fixa   text;
  v_novo   boolean;
BEGIN
  IF COALESCE(p_hmac_conversa, '') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'conversa sem número'; END IF;
  -- Num grupo, sem o telefone de quem escreveu, não dá para conferir a lista nem o opt-out da pessoa: não vai à IA, não
  -- guarda o texto, e o Jean fica sabendo uma vez por dia por grupo (DEC-083).
  IF p_grupo AND v_pessoa IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, p_hmac_conversa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_sem_numero');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_pessoa := COALESCE(v_pessoa, p_hmac_conversa);
  c := CASE WHEN v_texto IS NULL THEN '{}'::jsonb ELSE ml.conferir_entrada(v_texto) END;

  -- A lista dos que ela não responde (trava 28): nada vai à IA, nada é guardado; o pedido de saída vale em silêncio.
  IF ml.registrar_ignorado(v_pessoa) THEN
    IF (c->>'sair')::boolean THEN PERFORM ml.registrar_saida(v_pessoa); END IF;
    RETURN jsonb_build_object('acao', 'ignorar');
  END IF;

  SELECT * INTO k FROM ml.contatos WHERE numero_hmac = p_hmac_conversa AND ativo;

  -- O opt-out, de qualquer número (trava 1). No grupo, bloqueia a pessoa e para de escrever no grupo (trava 21).
  IF (c->>'sair')::boolean THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa, CASE WHEN p_grupo THEN k.id END);
    -- Confirma uma vez só: depois, silêncio (o fluxo, seção 4).
    IF v_novo AND NOT p_grupo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- De fora de missão: não responde, não guarda o texto; o Jean fica sabendo uma vez por dia por número.
  IF k.id IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = v_pessoa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, v_pessoa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O áudio de um contato de missão é transcrito antes das conferências (o 20 chama de novo, com o texto).
  IF v_tipo = 'audio' AND v_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;

  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida') RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k.id AND estado IN ('a_contatar', 'contatado', 'sem_resposta');

  -- As palavras fixas, antes da IA (travas 3, 4 e 5), na ordem do fluxo.
  IF (c->>'robo')::boolean THEN v_fixa := 'robo';
  ELSIF (c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    PERFORM ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    IF v_fixa = 'fechar' THEN
      UPDATE ml.contatos SET estado = 'quer_fechar' WHERE id = k.id;
      RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'aviso', 'quer_fechar');
    END IF;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN mi.estado = 'parecer_pronto' THEN 'mensagem_depois_do_parecer' END);
  END IF;

  IF mi.estado = 'em_andamento' THEN
    RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id);
  ELSIF mi.estado = 'parecer_pronto' THEN
    RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id, 'aviso', 'mensagem_depois_do_parecer');
  END IF;
  RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id);                       -- pausada ou aguardando: guardada
END
$fn$;
COMMENT ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) IS 'Workflow 20: a lista dos que ela não responde, o opt-out, o contato de missão e as palavras fixas, nessa ordem; diz o que o 20 faz (DEC-083, DEC-104).';

-- A abertura a frio traz a saída (trava 31): uma frase com a negação, como "se não quiser receber mais, é só me dizer",
-- "se não tiver interesse", "parar de receber". "É só me dizer" sozinho não é saída.
CREATE OR REPLACE FUNCTION ml.tem_saida(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(lower(p_texto) ~ '(se n[aã]o (quiser|tiver interesse|for do seu interesse)|parar de receber|n[aã]o (quer|quiser) (mais )?receber|(me )?(diga|avise|fale) que eu paro|(eu )?paro de (te )?(escrever|mandar))', false);
$fn$;
COMMENT ON FUNCTION ml.tem_saida(text) IS 'Workflow 10: a abertura a frio diz como sair? (trava 31, DEC-103)';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O roteiro do nicho, com versões, e as duas aberturas (DEC-105)
-- ---------------------------------------------------------------------------------------------------------------
-- Guarda o roteiro que veio no comando, aprovado pelo Jean: se é igual à última versão do nicho, usa ela; se mudou,
-- vira a versão seguinte. A abertura A é a mensagem do comando.
CREATE OR REPLACE FUNCTION ml.guardar_roteiro(p_missao bigint, p_roteiro jsonb, p_abertura_a text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_neg  text;
  v_nic  text := left(btrim(p_roteiro->>'nicho'), 120);
  v_ult  ml.roteiros;
  v_b    text := NULLIF(left(btrim(COALESCE(p_roteiro->>'abertura_b', '')), 4000), '');
  v_obj  text := NULLIF(left(btrim(COALESCE(p_roteiro->>'objecoes', '')), 8000), '');
  v_qc   text := NULLIF(left(btrim(COALESCE(p_roteiro->>'quando_chamar', '')), 2000), '');
  v_id   bigint;
BEGIN
  SELECT negocio INTO v_neg FROM ml.missoes WHERE id = p_missao;
  SELECT * INTO v_ult FROM ml.roteiros WHERE negocio = v_neg AND nicho = v_nic ORDER BY versao DESC LIMIT 1;
  IF FOUND AND v_ult.abertura_a = p_abertura_a AND v_ult.abertura_b IS NOT DISTINCT FROM v_b
     AND v_ult.objecoes IS NOT DISTINCT FROM v_obj AND v_ult.quando_chamar IS NOT DISTINCT FROM v_qc THEN
    RETURN v_ult.id;
  END IF;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo)
  VALUES (v_neg, v_nic, COALESCE(v_ult.versao, 0) + 1, left(p_abertura_a, 4000), v_b, v_obj, v_qc,
          NULLIF(left(btrim(COALESCE(p_roteiro->>'pesquisa', '')), 20000), ''),
          NULLIF(left(btrim(COALESCE(p_roteiro->>'motivo', '')), 2000), ''))
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_roteiro(bigint, jsonb, text) IS 'Workflow 10: guarda o roteiro do nicho que o Jean aprovou; mudou, vira a versão seguinte (DEC-105, trava 37).';

-- Com a abertura B no roteiro da missão, metade dos contatos do lote, alternando pela ordem, recebe a B; cada contato
-- fica com a versão que recebeu, para comparar a resposta e o lead.
CREATE OR REPLACE FUNCTION ml.dividir_aberturas(p_lote bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_b text;
  n   integer;
BEGIN
  -- Só a abertura (o primeiro lote); a rodada nova e o recado levam o texto que o Jean aprovou, para todos, e não
  -- mudam a versão de ninguém.
  IF NOT EXISTS (SELECT 1 FROM ml.lotes WHERE id = p_lote AND tipo = 'primeiro') THEN RETURN 0; END IF;
  SELECT ro.abertura_b INTO v_b FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
    JOIN ml.roteiros ro ON ro.id = mi.roteiro_id WHERE l.id = p_lote;
  WITH lista AS (SELECT m.id, m.contato_id, row_number() OVER (ORDER BY m.contato_id) AS o
                 FROM ml.mensagens m WHERE m.lote_id = p_lote)
  UPDATE ml.contatos k SET versao = CASE WHEN v_b IS NOT NULL AND lista.o % 2 = 0 THEN 'b' ELSE 'a' END
  FROM lista WHERE k.id = lista.contato_id;
  IF v_b IS NULL THEN RETURN 0; END IF;
  WITH lista AS (SELECT m.id, row_number() OVER (ORDER BY m.contato_id) AS o FROM ml.mensagens m WHERE m.lote_id = p_lote)
  UPDATE ml.mensagens m SET texto = v_b FROM lista WHERE m.id = lista.id AND lista.o % 2 = 0;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.dividir_aberturas(bigint) IS 'Workflow 10: metade do lote recebe a abertura B, alternando; cada contato guarda a versão (DEC-105).';

-- O ritmo parou a missão (a data de parar passou, ou já tem os leads de parar)? Para a "Ler estado" mostrar.
CREATE OR REPLACE FUNCTION ml.ritmo_parou(p_missao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((mi.ritmo_prospeccao ? 'parar_em' AND (mi.ritmo_prospeccao->>'parar_em')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date)
      OR (mi.ritmo_prospeccao ? 'parar_com_leads' AND (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = mi.id AND k.estado = 'lead')
          >= (mi.ritmo_prospeccao->>'parar_com_leads')::int), false)
  FROM ml.missoes mi WHERE mi.id = p_missao;
$fn$;
COMMENT ON FUNCTION ml.ritmo_parou(bigint) IS 'Workflows 17 e 18: o ritmo do Jean parou a prospecção (a data ou os leads de parar)? (DEC-101)';

-- Os números da prospecção, por versão da abertura, para o Jean ver a rodada e para ela propor a melhora (DEC-105).
CREATE OR REPLACE FUNCTION ml.numeros_da_prospeccao(p_missao bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_object_agg(v.versao, v.n), '{}') FROM (
    SELECT COALESCE(k.versao, 'a') AS versao, jsonb_build_object(
      'contatos', count(*),
      'receberam', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                                                WHERE m.contato_id = k.id AND l.tipo = 'primeiro' AND m.estado = 'enviada')),
      'responderam', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')),
      'interessados', count(*) FILTER (WHERE k.estado = 'interessado'),
      'leads', count(*) FILTER (WHERE k.estado = 'lead'),
      'sem_interesse', count(*) FILTER (WHERE k.estado = 'sem_interesse'),
      'sairam', count(*) FILTER (WHERE k.estado = 'saiu')) AS n
    FROM ml.contatos k WHERE k.missao_id = p_missao GROUP BY COALESCE(k.versao, 'a')) v;
$fn$;
COMMENT ON FUNCTION ml.numeros_da_prospeccao(bigint) IS 'Workflows 17 e 18: os números da prospecção por versão da abertura (quantos receberam a abertura, escreveram de volta, se interessaram, viraram lead, disseram não e saíram) (DEC-105).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O ritmo que o Jean mandou (trava 30, DEC-101)
-- ---------------------------------------------------------------------------------------------------------------
-- O ritmo vale: um objeto com, se vierem, por_dia (1 a 200), intervalo_min (0 a 1440), parar_em (uma data) e
-- parar_com_leads (1 a 1000). Sem ritmo (vazio), vale.
CREATE OR REPLACE FUNCTION ml.ritmo_valido(p_ritmo jsonb)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_ritmo IS NULL OR jsonb_typeof(p_ritmo) = 'null' THEN RETURN true; END IF;
  IF jsonb_typeof(p_ritmo) <> 'object' THEN RETURN false; END IF;
  IF p_ritmo ? 'por_dia' AND NOT (COALESCE(p_ritmo->>'por_dia', '') ~ '^[0-9]{1,3}$' AND (p_ritmo->>'por_dia')::int BETWEEN 1 AND 200) THEN RETURN false; END IF;
  IF p_ritmo ? 'intervalo_min' AND NOT (COALESCE(p_ritmo->>'intervalo_min', '') ~ '^[0-9]{1,4}$' AND (p_ritmo->>'intervalo_min')::int <= 1440) THEN RETURN false; END IF;
  IF p_ritmo ? 'parar_com_leads' AND NOT (COALESCE(p_ritmo->>'parar_com_leads', '') ~ '^[0-9]{1,4}$' AND (p_ritmo->>'parar_com_leads')::int BETWEEN 1 AND 1000) THEN RETURN false; END IF;
  IF p_ritmo ? 'parar_em' THEN
    IF COALESCE(p_ritmo->>'parar_em', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN false; END IF;
    BEGIN PERFORM (p_ritmo->>'parar_em')::date; EXCEPTION WHEN others THEN RETURN false; END;
  END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_valido(jsonb) IS 'Workflow 10: o ritmo da prospecção vale? por_dia, intervalo_min, parar_em e parar_com_leads, todos opcionais (DEC-101).';

-- O que o ritmo segura agora numa prospecção: o limite do dia (as mensagens a frio que saíram hoje, mais as que estão
-- saindo), o intervalo desde a última, a data de parar e o número de leads de parar. NULL: o ritmo deixa sair.
CREATE OR REPLACE FUNCTION ml.ritmo_segura(p_missao bigint)
RETURNS text
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi     ml.missoes;
  rt     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Duas rodadas do 22 ao mesmo tempo (o minuto e o "Enviar agora") não furam o ritmo: a segunda não pega a vez da
  -- missão que a primeira está olhando, e a mensagem espera a rodada seguinte (sem esperar o lock, para não travar).
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.ritmo'), hashtext(p_missao::text)) THEN RETURN 'intervalo'; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  rt := mi.ritmo_prospeccao;
  IF rt IS NULL OR jsonb_typeof(rt) <> 'object' THEN RETURN NULL; END IF;
  IF rt ? 'parar_em' AND (rt->>'parar_em')::date < v_hoje THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'parar_com_leads' AND (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = p_missao AND k.estado = 'lead')
       >= (rt->>'parar_com_leads')::int THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'por_dia' AND (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                         WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id)
                           AND ((m.estado = 'enviada' AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)
                                OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '2 minutes')))
       >= (rt->>'por_dia')::int THEN RETURN 'limite_do_dia'; END IF;
  IF COALESCE((rt->>'intervalo_min')::int, 0) > 0
     AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                 WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id)
                   AND ((m.estado = 'enviada' AND m.enviada_em > now() - make_interval(mins => (rt->>'intervalo_min')::int))
                        OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '2 minutes'))) THEN
    RETURN 'intervalo';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_segura(bigint) IS 'Workflow 22: o que o ritmo da prospecção segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL (trava 30, DEC-101).';

-- A mesma ml.liberar_envio do 010, com o ritmo da prospecção na iniciativa dela.
CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN v_descartar := 'bloqueado';      -- trava 1
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN v_descartar := 'nao_responder'; -- trava 28
  ELSIF m.contato_id IS NULL THEN v_descartar := 'sem_contato';
  END IF;
  IF v_descartar IS NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
    IF k.estado = 'saiu' THEN v_descartar := 'saiu';
    ELSIF l.recusado THEN v_descartar := 'lote_recusado';
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  IF mi.estado = 'encerrada' THEN NULL;                                                  -- só o agradecimento chega aqui
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') = 'recado' AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  IF NOT ml.sai_na_hora(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: parar tudo, número no ar, bloqueio, lista, missão, lote liberado; a janela e o ritmo da prospecção só para a iniciativa dela (travas 1, 2, 7, 12, 13, 28 e 30; DEC-093, DEC-097, DEC-101).';

-- A mesma ml.fila_para_enviar do 010, com uma mensagem a frio por prospecção em cada rodada.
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
      RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
        (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: as mensagens que podem sair agora, da mais velha para a mais nova, uma a frio por prospecção em cada rodada, já liberadas (ml.liberar_envio), com o texto limpo e conferidas (DEC-083, DEC-097, DEC-098, DEC-101).';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A conversa da prospecção (o 21) e o comando (o 10)
-- ---------------------------------------------------------------------------------------------------------------
-- A mesma ml.contexto_da_resposta do 005, com o papel, o negócio e o roteiro do nicho.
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
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto)
        ORDER BY x.criada_em, x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_resposta(bigint, bigint) IS 'Workflow 21: o manual, o briefing (sem dado do Jean), o roteiro do nicho na prospecção e só esta conversa, as últimas 60 mensagens (travas 8 e 23; DEC-105).';

-- A mesma ml.gravar_resposta do 009, com os estados da prospecção (interessado, lead, sem_interesse).
CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text,
                                              p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean'))
          OR (mi.papel <> 'prospeccao' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta na fila, os campos (trava 10) e o estado do contato, de uma lista fixa por papel; o lead avisa o Jean, o sem interesse não volta ao negócio por 6 meses (DEC-083, DEC-093, DEC-103, DEC-104).';

-- A mesma ml.comando_criar_missao do 010, com a prospecção: o papel, o negócio, o ritmo, o roteiro e as duas aberturas.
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
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro do nicho e as duas aberturas, e sem quem disse não ao negócio há menos de 6 meses (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105).';

-- ---------------------------------------------------------------------------------------------------------------
-- 6. O 41, o 30 e a leitura
-- ---------------------------------------------------------------------------------------------------------------
-- A mesma ml.vigiar_prazos do 008, só no orçamento: a prospecção não tem parecer (o relatório é no Projeto, DEC-104).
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
  WHERE mi.id = k.missao_id AND mi.estado = 'em_andamento' AND mi.prazo_decisao < v_hoje AND mi.papel = 'orcamento'
    AND k.ativo AND k.estado = 'contatado';
  FOR r IN
    WITH base AS (
      SELECT mi.id, mi.prazo_decisao,
             (SELECT max(l.criado_em) FROM ml.lotes l WHERE l.missao_id = mi.id) AS ponto,
             (SELECT max(p.criado_em) FROM ml.pareceres p WHERE p.missao_id = mi.id) AS ultimo_parecer
      FROM ml.missoes mi
      WHERE mi.estado = 'em_andamento'                                            -- nunca a que já está com o parecer pronto
        AND mi.papel = 'orcamento'                                    -- a prospecção não tem parecer: o relatório é no Projeto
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
COMMENT ON FUNCTION ml.vigiar_prazos() IS 'Workflow 41: no orçamento, "sem resposta" para quem recebeu e não respondeu até o prazo; as missões que ganham o parecer agora, sem repetir (DEC-088, DEC-104).';

-- A mesma ml.contatos_para_lembrar do 005, só no orçamento: na prospecção, um segundo toque a frio fica de fora
-- (DEC-104), para não somar mensagem a frio ao número.
CREATE OR REPLACE FUNCTION ml.contatos_para_lembrar()
RETURNS TABLE (contato_id bigint)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.estado = 'contatado' AND mi.estado = 'em_andamento' AND mi.papel = 'orcamento'   -- a prospecção não tem lembrete (DEC-104)
    AND (mi.prazo_decisao IS NULL OR mi.prazo_decisao >= (now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    AND (SELECT count(*) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada') = 1
    -- Entre 2 e 3 dias depois: o 23, uma vez por dia, pergunta à IA uma vez só; se ela não quis lembrar, fica assim.
    AND (SELECT max(s.enviada_em) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
        BETWEEN now() - interval '3 days' AND now() - interval '2 days'
  ORDER BY k.id;
$fn$;
COMMENT ON FUNCTION ml.contatos_para_lembrar() IS 'Workflow 23: no orçamento, quem recebeu uma só mensagem entre 2 e 3 dias atrás e não respondeu; um lembrete no máximo (DEC-083, DEC-104).';

-- A mesma ml.aviso_vai_agora do 008, com o lead entre os avisos que seguem a preferência da missão.
CREATE OR REPLACE FUNCTION ml.aviso_vai_agora(p_evento text, p_missao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento NOT IN ('quer_fechar', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'parecer_pronto', 'lead') OR p_missao IS NULL THEN true
    ELSE NOT COALESCE((SELECT ml.simplificar(p.preferencia) ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis|so (no |pelo |por )?resumo|apenas (no |pelo |por )?resumo)'
                       FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao), false)
  END;
$fn$;
COMMENT ON FUNCTION ml.aviso_vai_agora(text, bigint) IS 'Workflow 30: o aviso que segue a preferência da missão (quer fechar, precisa do Jean, lead, mensagem depois do parecer, parecer pronto) vai agora? Os de trava vão sempre (DEC-088, DEC-104).';

-- A mesma ml.ler_estado do 004, com o nome, o papel, o negócio, o ritmo, o roteiro e os números da prospecção.
CREATE OR REPLACE FUNCTION ml.ler_estado()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'geral', (SELECT jsonb_build_object('parado', g.parado, 'numero_no_ar', g.numero_no_ar, 'numero_conferido_em', g.numero_conferido_em,
                'ia_reserva', g.ia_reserva, 'ia_parada', g.ia_parada) FROM ml.estado_geral g WHERE g.id),
    'missoes', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', mi.id, 'nome', ml.nome_da_missao(mi.id), 'papel', mi.papel, 'negocio', mi.negocio,
        'ritmo_prospeccao', mi.ritmo_prospeccao,
        'roteiro', (SELECT jsonb_build_object('roteiro_id', ro.id, 'nicho', ro.nicho, 'versao', ro.versao,
                      'abertura_a', ro.abertura_a, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes,
                      'quando_chamar', ro.quando_chamar, 'motivo', ro.motivo) FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
        'numeros', CASE WHEN mi.papel = 'prospeccao' THEN ml.numeros_da_prospeccao(mi.id) END,
        'ritmo_parou', CASE WHEN mi.papel = 'prospeccao' THEN ml.ritmo_parou(mi.id) END,
        'estado', mi.estado, 'objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
        'prazo_decisao', mi.prazo_decisao, 'em_nome_de', mi.em_nome_de, 'aprovar_antes', mi.aprovar_antes,
        'pode_dizer', mi.pode_dizer, 'janela', mi.janela, 'criada_em', mi.criada_em, 'encerrada_em', mi.encerrada_em,
        'aviso', (SELECT p.preferencia FROM ml.avisos_preferencias p WHERE p.missao_id = mi.id),
        'lotes_esperando', (SELECT COALESCE(jsonb_agg(jsonb_build_object('lote_id', l.id, 'tipo', l.tipo, 'criado_em', l.criado_em)), '[]')
                            FROM ml.lotes l WHERE l.missao_id = mi.id AND NOT l.liberado AND NOT l.recusado),
        'contatos', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'contato_id', k.id, 'tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'ativo', k.ativo, 'origem', k.origem,
            'versao', k.versao,
            'final_numero', CASE WHEN k.tipo <> 'grupo' AND k.numero IS NOT NULL THEN right(k.numero, 4) END,
            'preco', c.preco, 'prazo', c.prazo, 'condicoes', c.condicoes) ORDER BY k.id), '[]')
          FROM ml.contatos k LEFT JOIN ml.campos_extraidos c ON c.contato_id = k.id WHERE k.missao_id = mi.id),
        'pareceres', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'texto', p.texto, 'citacoes', p.citacoes,
            'criado_em', p.criado_em) ORDER BY p.id), '[]') FROM ml.pareceres p WHERE p.missao_id = mi.id)
      ) ORDER BY mi.id DESC), '[]') FROM ml.missoes mi
      WHERE mi.estado <> 'encerrada' OR mi.encerrada_em > now() - interval '30 days'),
    'ultimos_comandos', (SELECT COALESCE(jsonb_agg(jsonb_build_object('comando', x.comando, 'missao_id', x.missao_id,
        'quando', x.quando, 'feito', x.feito, 'motivo', x.motivo, 'recusas', x.recusas) ORDER BY x.id DESC), '[]')
      FROM (SELECT * FROM ml.comandos ORDER BY id DESC LIMIT 20) x),
    'ultimos_avisos', (SELECT COALESCE(jsonb_agg(jsonb_build_object('evento', a.evento, 'missao_id', a.missao_id,
        'canal', a.canal, 'enviado_em', a.enviado_em) ORDER BY a.id DESC), '[]')
      FROM (SELECT * FROM ml.avisos ORDER BY id DESC LIMIT 20) a),
    'falhas_abertas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('workflow', f.workflow_nome, 'tipo', f.tipo,
        'vezes', f.vezes, 'ultima_em', f.ultima_em)), '[]') FROM ml.falhas f WHERE f.resolvida_em IS NULL),
    'nao_responder', (SELECT COALESCE(jsonb_agg(jsonb_build_object('final_numero', n.final_numero, 'rotulo', n.rotulo,
        'mensagens_ignoradas', n.mensagens_ignoradas)), '[]') FROM ml.nao_responder n)
  );
$fn$;
COMMENT ON FUNCTION ml.ler_estado() IS 'Workflows 18 e 17, "Ler estado": o estado sem o texto das mensagens, sem os bloqueios, sem telefone inteiro e sem o código dos lotes (DEC-066); com as recusas, o nome de cada missão e, na prospecção, o roteiro do nicho e os números por versão (DEC-080, DEC-105, DEC-106).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
