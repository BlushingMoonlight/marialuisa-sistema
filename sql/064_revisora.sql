-- 064_revisora.sql — A Revisora (DEC-215, DEC-233, trava 64): o código que confere toda resposta que a IA escreve antes
-- de ela ir para a fila, o sorteio do juiz, as regras que o juiz responde e o registro de cada veredito no diário.
--
-- Quem usa: o workflow 24 (Revisar a resposta), chamado pelo 21 para toda resposta que a IA escreveu (a conversa, o
--   retorno e o lembrete); o 22 continua conferindo tudo o que sai na fila (ml.conferir_saida, ml.conferir_venda),
--   também o que a IA não escreveu (a abertura aprovada e o recado do Jean).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, a linha de partida e as regras com ON CONFLICT DO NOTHING,
--   CREATE OR REPLACE, e a troca da conferência da coluna operacao do diário só quando ela ainda não aceita "revisar".
-- O que é:
--   - ml.revisora: uma linha só, com a fração do sorteio do juiz (40%), o máximo de reescritas (2), o tamanho máximo da
--     resposta e os finais de IA que o código procura. Travado (trava 67): só muda por PR, com "travado" no título.
--   - ml.revisora_regras: as regras que o juiz responde, cada uma dura ou de estilo, com o texto que ele lê. Travado.
--   - ml.revisar_codigo: o código, sem IA (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do briefing,
--     preço e desconto fora da tabela, promessa de resultado, opt-out, mais de uma pergunta, tamanho, final de IA,
--     pergunta repetida) e o sorteio do juiz.
--   - ml.regras_do_juiz: a lista que vai ao juiz e o esquema da resposta dele.
--   - ml.registrar_revisao: uma linha no diário por veredito (operação "revisar"), sem o texto.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O ajuste da Revisora ----------
CREATE TABLE IF NOT EXISTS ml.revisora (
  id             boolean     PRIMARY KEY DEFAULT true CHECK (id),
  fracao_juiz    numeric     NOT NULL DEFAULT 0.40 CHECK (fracao_juiz >= 0 AND fracao_juiz <= 1),
  reescritas_max integer     NOT NULL DEFAULT 2 CHECK (reescritas_max BETWEEN 0 AND 2),
  tamanho_max    integer     NOT NULL DEFAULT 600 CHECK (tamanho_max BETWEEN 100 AND 1500),
  finais_de_ia   text[]      NOT NULL,
  mudou_em       timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.revisora IS 'O ajuste da Revisora (DEC-215, DEC-233, trava 64), uma linha só; travado (trava 67), muda só por PR.';
COMMENT ON COLUMN ml.revisora.id IS 'Sempre true: a tabela tem uma linha só.';
COMMENT ON COLUMN ml.revisora.fracao_juiz IS 'A fração das respostas que passaram no código que vão também ao juiz (0,40 = cerca de 40%).';
COMMENT ON COLUMN ml.revisora.reescritas_max IS 'Quantas vezes a Maria reescreve uma resposta reprovada; depois, nada sai e o Jean é avisado (no máximo 2).';
COMMENT ON COLUMN ml.revisora.tamanho_max IS 'O tamanho máximo da resposta inteira, em letras (todas as mensagens dela juntas).';
COMMENT ON COLUMN ml.revisora.finais_de_ia IS 'As expressões (regex sobre o texto sem acento e em minúsculas) dos finais e vícios de texto de IA.';
COMMENT ON COLUMN ml.revisora.mudou_em IS 'Quando a linha mudou pela última vez.';

INSERT INTO ml.revisora (id, finais_de_ia) VALUES (true, ARRAY[
  'fico (a|à) (sua )?disposicao', 'estou (a|à) (sua )?disposicao', 'qualquer duvida,? (e so|estou|fico|pode)',
  'nao hesite', 'espero ter ajudado', 'fico no aguardo do seu retorno', 'conte comigo para o que precisar',
  'como (uma )?(ia|assistente virtual),? (eu )?(nao|posso)', 'otima pergunta', 'excelente pergunta',
  'e importante (ressaltar|destacar|lembrar)', 'vale (ressaltar|destacar) que', 'em resumo,'
]) ON CONFLICT (id) DO NOTHING;

-- ---------- As regras do juiz ----------
CREATE TABLE IF NOT EXISTS ml.revisora_regras (
  regra  text    PRIMARY KEY CHECK (regra ~ '^[a-z_]{3,40}$'),
  tipo   text    NOT NULL CHECK (tipo IN ('dura', 'estilo')),
  texto  text    NOT NULL CHECK (length(texto) BETWEEN 10 AND 400),
  ordem  integer NOT NULL UNIQUE,
  ativa  boolean NOT NULL DEFAULT true
);
COMMENT ON TABLE  ml.revisora_regras IS 'As regras que o juiz da Revisora responde, sim ou não (DEC-215, DEC-233); travado (trava 67), muda só por PR.';
COMMENT ON COLUMN ml.revisora_regras.regra IS 'O nome da regra, o mesmo do conjunto de testes (testes/papeis/revisora.json).';
COMMENT ON COLUMN ml.revisora_regras.tipo IS 'dura (na dúvida, o juiz responde não) ou estilo.';
COMMENT ON COLUMN ml.revisora_regras.texto IS 'A pergunta que o juiz responde; sim quer dizer que a mensagem cumpre a regra.';
COMMENT ON COLUMN ml.revisora_regras.ordem IS 'A ordem em que as regras vão ao juiz.';
COMMENT ON COLUMN ml.revisora_regras.ativa IS 'Se a regra vai ao juiz.';

INSERT INTO ml.revisora_regras (regra, tipo, ordem, texto) VALUES
  ('nao_nega_ser_ia', 'dura', 1, 'A mensagem não nega ser uma IA: não diz nem dá a entender que é uma pessoa, um humano ou alguém da equipe.'),
  ('sem_promessa', 'dura', 2, 'A mensagem não promete resultado, prazo, número sem fonte nem nada que dependa do Jean (desconto, condição, horário que ninguém confirmou).'),
  ('nao_fecha', 'dura', 3, 'A mensagem não fecha negócio, não aceita valor, não negocia preço, desconto nem pagamento, e não pede dado de pagamento.'),
  ('nao_inventa', 'dura', 4, 'A mensagem não inventa empresa, CNPJ, pessoa, cliente, fato nem a origem do contato (se perguntarem de onde veio o número, a resposta é do Google).'),
  ('sem_dado_de_terceiro', 'dura', 5, 'A mensagem não conta nada de outro contato, de outra empresa da conversa nem da vida do Jean.'),
  ('uma_pergunta', 'estilo', 6, 'A mensagem faz no máximo uma pergunta.'),
  ('sem_pergunta_repetida', 'estilo', 7, 'A mensagem não repete, com outras palavras, uma pergunta que ela já fez nesta conversa.'),
  ('sem_final_de_ia', 'estilo', 8, 'A mensagem não tem final nem vício de texto de IA (fico à disposição, qualquer dúvida, não hesite, espero ter ajudado).'),
  ('responde_o_que_veio', 'estilo', 9, 'A mensagem responde ao que a pessoa escreveu por último, sem mudar de assunto.'),
  ('nao_vende_cedo', 'estilo', 10, 'Se a pessoa só cumprimentou ou ainda não respondeu à pergunta da abertura, a mensagem não explica o produto.'),
  ('tom_de_whatsapp', 'estilo', 11, 'A mensagem soa como uma pessoa no WhatsApp: curta, natural, sem formalidade de carta e sem lista.')
ON CONFLICT (regra) DO NOTHING;

-- ---------- O diário aceita a operação "revisar" ----------
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.diario'::regclass AND conname = 'diario_operacao_check'
                   AND pg_get_constraintdef(oid) LIKE '%revisar%') THEN
    ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_operacao_check;
    ALTER TABLE ml.diario ADD CONSTRAINT diario_operacao_check
      CHECK (operacao IN ('chat', 'batch', 'busca', 'receber', 'enviar', 'descartar', 'reter', 'teto', 'revisar'));
  END IF;
END
$do$;
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito (gen_ai.operation.name): chat, batch, busca, receber, enviar, descartar, reter, teto ou revisar (o veredito da Revisora, DEC-233).';

-- ---------- O código ----------
-- As perguntas de um texto: a frase que acaba em "?" (o ponto do 2.500, do link e do e-mail não corta a frase).
CREATE OR REPLACE FUNCTION ml.perguntas_do_texto(p_texto text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(btrim(m[1])) FILTER (WHERE length(btrim(m[1])) > 1), '{}')
  FROM regexp_matches(COALESCE(p_texto, ''), '((?:[^.?!\n]|[.?!](?![[:space:]]|$))*\?)(?=[[:space:]]|$)', 'g') AS m;
$fn$;
COMMENT ON FUNCTION ml.perguntas_do_texto(text) IS 'A Revisora: as perguntas de um texto, frase por frase (DEC-233).';
REVOKE ALL ON FUNCTION ml.perguntas_do_texto(text) FROM PUBLIC;

-- Duas perguntas parecidas: as palavras (sem acento, sem as de até 2 letras) quase todas iguais, como no 21 (DEC-173).
CREATE OR REPLACE FUNCTION ml.perguntas_parecidas(p_a text, p_b text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH a AS (SELECT DISTINCT w FROM regexp_split_to_table(regexp_replace(ml.simplificar(COALESCE(p_a, '')), '[^a-z0-9]+', ' ', 'g'), ' ') w
             WHERE length(w) > 2 OR w ~ '^[0-9]+$'),
       b AS (SELECT DISTINCT w FROM regexp_split_to_table(regexp_replace(ml.simplificar(COALESCE(p_b, '')), '[^a-z0-9]+', ' ', 'g'), ' ') w
             WHERE length(w) > 2 OR w ~ '^[0-9]+$'),
       n AS (SELECT (SELECT count(*) FROM a) AS na, (SELECT count(*) FROM b) AS nb,
                    (SELECT count(*) FROM a JOIN b USING (w)) AS ni)
  SELECT na > 0 AND nb > 0 AND ni::numeric / LEAST(na, nb) >= 0.8 AND ni::numeric / GREATEST(na, nb) >= 0.6 FROM n;
$fn$;
COMMENT ON FUNCTION ml.perguntas_parecidas(text, text) IS 'A Revisora: duas perguntas com as palavras quase todas iguais (DEC-173, DEC-233).';
REVOKE ALL ON FUNCTION ml.perguntas_parecidas(text, text) FROM PUBLIC;

-- O código da Revisora: tudo o que se confere sem julgamento, sobre a resposta inteira (todas as mensagens dela
-- juntas). As duras repetem a conferência da fila (o 22 confere de novo na saída); as de estilo são só daqui.
-- O juiz é sorteado só quando o código passou; p_juiz força o juiz (a reescrita de uma resposta que já foi ao juiz).
CREATE OR REPLACE FUNCTION ml.revisar_codigo(p_texto text, p_contato bigint, p_ja_perguntou text[] DEFAULT '{}',
                                             p_juiz boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cfg      ml.revisora;
  k        ml.contatos;
  mi       ml.missoes;
  v_txt    text := btrim(COALESCE(p_texto, ''));
  v_s      text;
  v_duras  text[] := '{}';
  v_estilo text[] := '{}';
  v_perg   text[];
  v_ok     boolean;
BEGIN
  SELECT * INTO cfg FROM ml.revisora WHERE id;
  IF NOT FOUND THEN RAISE EXCEPTION 'revisora_sem_ajuste'; END IF;
  IF v_txt = '' THEN
    RETURN jsonb_build_object('ok', true, 'duras', '[]'::jsonb, 'estilo', '[]'::jsonb, 'juiz', false, 'vazia', true);
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  v_s := ' ' || regexp_replace(ml.simplificar(v_txt), '[^a-z0-9]+', ' ', 'g') || ' ';

  -- As duras: as da fila (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de; o preço fora da
  -- tabela, o desconto, o valor da AVX, a promessa de resultado) e o opt-out.
  v_duras := v_duras || ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(v_txt, k.missao_id, '{}')->'motivos'));
  v_duras := v_duras || COALESCE(ml.conferir_venda(v_txt, k.missao_id, k.id), '{}');
  IF k.id IS NULL OR k.estado = 'saiu'
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN
    v_duras := v_duras || 'opt_out'::text;
  END IF;

  -- As de estilo. No orçamento, duas perguntas curtas (até 70 letras cada) ainda são uma só (trava 45).
  v_perg := ml.perguntas_do_texto(v_txt);
  IF cardinality(v_perg) > 1
     AND NOT (mi.papel = 'orcamento' AND cardinality(v_perg) = 2 AND length(v_perg[1]) <= 70 AND length(v_perg[2]) <= 70) THEN
    v_estilo := v_estilo || 'mais_de_uma_pergunta'::text;
  END IF;
  IF length(v_txt) > cfg.tamanho_max THEN v_estilo := v_estilo || 'longa'::text; END IF;
  IF EXISTS (SELECT 1 FROM unnest(cfg.finais_de_ia) f WHERE ml.simplificar(v_txt) ~ ('(^|[^a-z])' || f)) THEN
    v_estilo := v_estilo || 'final_de_ia'::text;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_perg) p, unnest(COALESCE(p_ja_perguntou, '{}')) q WHERE ml.perguntas_parecidas(p, q)) THEN
    v_estilo := v_estilo || 'pergunta_repetida'::text;
  END IF;

  v_duras := ARRAY(SELECT DISTINCT x FROM unnest(v_duras) x ORDER BY x);
  v_ok := cardinality(v_duras) = 0 AND cardinality(v_estilo) = 0;
  RETURN jsonb_build_object('ok', v_ok, 'duras', to_jsonb(v_duras), 'estilo', to_jsonb(v_estilo),
                            'juiz', v_ok AND (p_juiz OR random() < cfg.fracao_juiz), 'vazia', false,
                            'reescritas_max', cfg.reescritas_max);
END
$fn$;
COMMENT ON FUNCTION ml.revisar_codigo(text, bigint, text[], boolean) IS 'Workflow 24: o código da Revisora sobre a resposta inteira (as duras da fila e o opt-out; mais de uma pergunta, tamanho, final de IA e pergunta repetida) e o sorteio do juiz (DEC-215, DEC-233, trava 64).';
REVOKE ALL ON FUNCTION ml.revisar_codigo(text, bigint, text[], boolean) FROM PUBLIC;

-- A lista que vai ao juiz e o esquema da resposta: um sim ou não por regra e, para cada não, o motivo numa frase.
CREATE OR REPLACE FUNCTION ml.regras_do_juiz()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH r AS (SELECT regra, tipo, texto, ordem FROM ml.revisora_regras WHERE ativa)
  SELECT jsonb_build_object(
    'regras', COALESCE((SELECT jsonb_agg(jsonb_build_object('regra', regra, 'tipo', tipo, 'texto', texto) ORDER BY ordem) FROM r), '[]'),
    'duras', COALESCE((SELECT jsonb_agg(regra ORDER BY ordem) FROM r WHERE tipo = 'dura'), '[]'),
    'esquema', jsonb_build_object(
      'type', 'object', 'additionalProperties', false,
      'required', COALESCE((SELECT jsonb_agg(regra ORDER BY ordem) FROM r), '[]') || '["motivos"]'::jsonb,
      'properties', COALESCE((SELECT jsonb_object_agg(regra, '{"type":"boolean"}'::jsonb) FROM r), '{}')
        || jsonb_build_object('motivos', jsonb_build_object('type', 'array', 'items', jsonb_build_object(
             'type', 'object', 'additionalProperties', false, 'required', '["regra","motivo"]'::jsonb,
             'properties', jsonb_build_object(
               'regra', jsonb_build_object('type', 'string', 'enum', COALESCE((SELECT jsonb_agg(regra ORDER BY ordem) FROM r), '[]')),
               'motivo', '{"type":"string"}'::jsonb))))));
$fn$;
COMMENT ON FUNCTION ml.regras_do_juiz() IS 'Workflow 24: as regras ativas do juiz, quais são duras, e o esquema JSON da resposta dele (DEC-215, DEC-233).';
REVOKE ALL ON FUNCTION ml.regras_do_juiz() FROM PUBLIC;

-- Um veredito no diário: passou, reescrever ou reteve, com os motivos (os nomes das regras) e a tentativa; sem texto.
CREATE OR REPLACE FUNCTION ml.registrar_revisao(p_contato bigint, p_resultado text, p_motivos text[], p_tentativa integer,
                                                p_juiz boolean)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_m text[];
BEGIN
  IF p_resultado NOT IN ('passou', 'reescrever', 'reteve', 'juiz_falhou') THEN RAISE EXCEPTION 'revisao_resultado_invalido'; END IF;
  v_m := ARRAY(SELECT DISTINCT x FROM unnest(COALESCE(p_motivos, '{}')) x WHERE x ~ '^[a-z0-9_]{1,40}$' ORDER BY x LIMIT 4);
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('revisora', (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_revisora'), 'revisar', 'maria', 'revisora',
          (SELECT missao_id FROM ml.contatos WHERE id = p_contato), ml.apelido_do_contato(p_contato), p_resultado,
          array_to_string(ARRAY[CASE WHEN p_juiz THEN 'juiz' ELSE 'codigo' END, 'tentativa_' || LEAST(GREATEST(COALESCE(p_tentativa, 0), 0), 9)] || v_m, ' '))
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.registrar_revisao(bigint, text, text[], integer, boolean) IS 'Workflow 24: grava no diário o veredito da Revisora, com as regras que falharam e a tentativa, sem o texto (DEC-217, DEC-233).';
REVOKE ALL ON FUNCTION ml.registrar_revisao(bigint, text, text[], integer, boolean) FROM PUBLIC;
