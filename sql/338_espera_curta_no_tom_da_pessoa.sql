-- 338_espera_curta_no_tom_da_pessoa.sql — Na AVX, a espera curta também sai leve, menos a quem trata a Maria por senhora (DEC-598; travas 64 e 76).
-- Quem usa: o 21 e o 61, pela ml.registrar_retida e pela pergunta ao Jean (ml.espera_curta).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Nenhuma frase nova: as duas listas são as de sempre.
-- O que é: a espera saía formal em toda conversa da AVX. Agora sai leve, e a formal vai só a quem trata a Maria por "senhor", "senhora" ou "prezada".
--   Falar de uma senhora ou de um senhor não conta. Nas outras marcas nada muda: a leve de sempre.
-- Função recriada a partir da última versão: espera_curta (076).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.trata_por_senhora(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- 1. "a senhora pode", "o senhor consegue". 2. Os outros verbos, só numa pergunta. 3. "sim, senhora", "sim senhor". 4. "Prezada," abrindo a fala.
  SELECT COALESCE(p_texto ~* '\m(a senhora|o senhor|as senhoras|os senhores) (também |ainda |já )?(pode|podem|poderia|poderiam|consegue|conseguem|conseguiria)\M'
    OR p_texto ~* '\m(a senhora|o senhor|as senhoras|os senhores) (também |ainda |já )?(sabe|saberia|tem|teria|atende|atendem|trabalha|trabalham|faz|fazem|me|acha|recomenda|indica)\M[^.!?\n]*[?]'
    OR p_texto ~* '\m(sim|não|obrigad[oa]|bom dia|boa tarde|boa noite),? senhora?[[:space:]]*($|[.,!?\n])'
    OR p_texto ~* '(^|[\n.,!?]|\m(oi|olá|bom dia|boa tarde|boa noite))[[:space:]]*prezad[oa]s?\M', false);
$fn$;
COMMENT ON FUNCTION ml.trata_por_senhora(text) IS 'Se quem escreveu trata a Maria por senhora, senhor ou prezada (DEC-598); na dúvida, não. Só a ml.espera_curta usa, e só na AVX.';
REVOKE ALL ON FUNCTION ml.trata_por_senhora(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.espera_curta(p_contato bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_lista text[];
  v_whats text[] := ARRAY['vou confirmar isso e já te falo', 'deixa eu ver isso direitinho e te respondo', 'vou conferir aqui e volto a falar contigo'];
  v_formal text[] := ARRAY['Vou confirmar essa informação e retorno em seguida.', 'Permita-me confirmar e já retorno.', 'Vou verificar com cuidado e volto a falar com você.'];
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN ''; END IF;
  -- A formal só na AVX e só para quem tratou a Maria por "senhor", "senhora" ou "prezada" (DEC-598). Falar de uma senhora ou de um senhor não conta.
  v_lista := CASE WHEN k.marca = 'avx' AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND ml.trata_por_senhora(m.texto))
    THEN v_formal ELSE v_whats END;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada')
               AND m.texto = ANY (v_whats || v_formal)
               AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    RETURN '';
  END IF;
  RETURN v_lista[1 + (k.id % cardinality(v_lista))::integer];
END
$fn$;
COMMENT ON FUNCTION ml.espera_curta(bigint) IS 'A espera curta da lista fixa (trava 64, DEC-259): uma por dia por contato; a formal só na AVX, a quem trata a Maria por senhora, senhor ou prezada (DEC-598).';
REVOKE ALL ON FUNCTION ml.espera_curta(bigint) FROM PUBLIC;
