-- 062_tabela_de_modelos.sql — A tabela de modelos: cada papel da empresa de agentes com a empresa, o modelo, a reserva,
-- o esforço e o Batch (DEC-205, trava 63).
--
-- Quem usa: o 06 (a Maria, nas conversas e nas ordens do Jean) lê o modelo dela pela ml.modelo_do_papel; os outros
--   papéis leem a mesma tabela quando forem construídos (os PRs 4 a 8 da ordem, docs/fluxo/empresa.md, seção 11).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, as linhas de partida com ON CONFLICT DO NOTHING (o que o Jean
--   trocou não volta), o preço do Opus só se ainda não existe, CREATE OR REPLACE.
-- O que é: o modelo sai do arquivo do workflow e vai para esta tabela. Ela muda por um SQL novo, num PR, ou pelo
--   comando "trocar modelo" do Jean (que entra com o ADR 0009), e a troca só vale depois de o papel passar no próprio
--   conjunto de testes (`testes/papeis/`, trava 63). Todo modelo da tabela precisa ter o preço na ml.ia_config, para o
--   gasto ser somado (a conferência é o gatilho ml.modelos_conferir).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O preço do Opus 5.5 (a Diretora, a Supervisora e a Analista), por milhão de tokens, em dólares (a tabela de preços
-- da Anthropic, conferida em 04/12/2026). O Batch custa a metade; a soma do gasto entra com o diário de bordo (PR 3).
UPDATE ml.ia_config
SET precos = precos || '{"claude-opus-5-5": {"provedor": "claude", "entrada": 4, "saida": 20, "cache_leitura": 0.2}}'::jsonb
WHERE id AND NOT precos ? 'claude-opus-5-5';

CREATE TABLE IF NOT EXISTS ml.modelos (
  papel          text        PRIMARY KEY CHECK (papel IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista')),
  empresa        text        NOT NULL CHECK (empresa IN ('anthropic', 'openai')),
  modelo         text        NOT NULL CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  reserva        text        CHECK (reserva ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  esforco        text        NOT NULL DEFAULT 'medium' CHECK (esforco IN ('low', 'medium', 'high')),
  batch          boolean     NOT NULL DEFAULT false,
  mudou_em       timestamptz NOT NULL DEFAULT now(),
  mudou_por      text        NOT NULL DEFAULT 'pr' CHECK (mudou_por IN ('pr', 'jean')),
  CHECK ((empresa = 'anthropic') = (reserva IS NOT NULL))
);
COMMENT ON TABLE  ml.modelos IS 'A tabela de modelos (DEC-205): cada papel da empresa de agentes com a empresa e o modelo. Muda por SQL novo ou pelo "trocar modelo", só depois de o papel passar no conjunto de testes (trava 63).';
COMMENT ON COLUMN ml.modelos.papel IS 'O papel: diretora, supervisora, pesquisadora, maria, revisora ou analista (DEC-204).';
COMMENT ON COLUMN ml.modelos.empresa IS 'Quem responde: anthropic ou openai.';
COMMENT ON COLUMN ml.modelos.modelo IS 'O identificador do modelo, que precisa ter o preço na ml.ia_config.';
COMMENT ON COLUMN ml.modelos.reserva IS 'O modelo da OpenAI que responde quando os créditos da Anthropic acabam (DEC-069, DEC-205): obrigatório no papel da Anthropic, vazio no da OpenAI.';
COMMENT ON COLUMN ml.modelos.esforco IS 'O esforço do raciocínio pedido ao modelo: low, medium ou high.';
COMMENT ON COLUMN ml.modelos.batch IS 'O papel roda pelo Batch, pela metade do preço, quando a pressa não importa (DEC-204).';
COMMENT ON COLUMN ml.modelos.mudou_em IS 'Quando a linha mudou pela última vez.';
COMMENT ON COLUMN ml.modelos.mudou_por IS 'Quem mudou: um PR (pr) ou o comando do Jean (jean).';

-- Todo modelo da tabela tem preço, e da empresa certa: sem isso, o gasto não é somado e o teto não corta (trava 62).
CREATE OR REPLACE FUNCTION ml.modelos_conferir()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_precos jsonb := (SELECT precos FROM ml.ia_config WHERE id);
BEGIN
  IF v_precos -> NEW.modelo IS NULL THEN RAISE EXCEPTION 'modelo sem preço na ml.ia_config: %', NEW.modelo; END IF;
  IF v_precos -> NEW.modelo ->> 'provedor' IS DISTINCT FROM (CASE NEW.empresa WHEN 'anthropic' THEN 'claude' ELSE 'openai' END) THEN
    RAISE EXCEPTION 'o modelo % não é da empresa %', NEW.modelo, NEW.empresa;
  END IF;
  IF NEW.reserva IS NOT NULL AND v_precos -> NEW.reserva ->> 'provedor' IS DISTINCT FROM 'openai' THEN
    RAISE EXCEPTION 'a reserva % não é um modelo da OpenAI com preço', NEW.reserva;
  END IF;
  NEW.mudou_em := now();
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.modelos_conferir() IS 'Gatilho da ml.modelos: o modelo e a reserva têm preço e são da empresa certa (DEC-205).';
REVOKE ALL ON FUNCTION ml.modelos_conferir() FROM PUBLIC;
DROP TRIGGER IF EXISTS modelos_conferir ON ml.modelos;
CREATE TRIGGER modelos_conferir BEFORE INSERT OR UPDATE ON ml.modelos FOR EACH ROW EXECUTE FUNCTION ml.modelos_conferir();

-- Os modelos de partida (DEC-205): a reserva da OpenAI é a do mesmo porte (DEC-069). A Maria segue com o esforço baixo
-- de hoje (o 06).
INSERT INTO ml.modelos (papel, empresa, modelo, reserva, esforco, batch) VALUES
  ('diretora',     'anthropic', 'claude-opus-5-5',   'gpt-6.2-sol', 'medium', true),
  ('supervisora',  'anthropic', 'claude-opus-5-5',   'gpt-6.2-sol', 'medium', false),
  ('pesquisadora', 'anthropic', 'claude-haiku-5-5',  'gpt-6-luna',  'low',    true),
  ('maria',        'anthropic', 'claude-sonnet-5-5', 'gpt-6.2-sol', 'low',    false),
  ('revisora',     'anthropic', 'claude-haiku-5-5',  'gpt-6-luna',  'low',    false),
  ('analista',     'anthropic', 'claude-opus-5-5',   'gpt-6.2-sol', 'medium', true)
ON CONFLICT (papel) DO NOTHING;

-- O modelo de um papel, para o workflow que chama a IA.
CREATE OR REPLACE FUNCTION ml.modelo_do_papel(p_papel text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('papel', m.papel, 'empresa', m.empresa, 'modelo', m.modelo, 'reserva', m.reserva,
                            'esforco', m.esforco, 'batch', m.batch)
  FROM ml.modelos m WHERE m.papel = p_papel;
$fn$;
COMMENT ON FUNCTION ml.modelo_do_papel(text) IS 'O modelo de um papel (a empresa, o modelo, a reserva, o esforço e o Batch), da tabela de modelos (DEC-205).';
REVOKE ALL ON FUNCTION ml.modelo_do_papel(text) FROM PUBLIC;
