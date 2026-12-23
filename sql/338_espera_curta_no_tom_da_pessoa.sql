-- 338_espera_curta_no_tom_da_pessoa.sql — A espera curta segue o tom da pessoa, e não a marca (DEC-598; travas 64 e 76).
-- Quem usa: o 21 e o 61, pela ml.registrar_retida e pela pergunta ao Jean (ml.espera_curta).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Nenhuma frase nova: as duas listas são as de sempre.
-- O que é: a espera saía formal em toda conversa da AVX. Agora a formal vai só a quem usou "senhor" ou "senhora", ou à missão com o tom formal, em
--   qualquer marca. O tom da AVX fica escrito num lugar só, o manual dela.
-- Função recriada a partir da última versão: espera_curta (076).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
  -- A mesma leitura do "Acabar o tom" do 21 (DEC-156): o tom formal do briefing, ou o contato que usou "senhor", "senhora" ou "prezado".
  v_lista := CASE WHEN EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.tom ~* '(^|[^[:alpha:]-])formal($|[^[:alpha:]])'
        AND mi.tom !~* '(não|nao|nada|sem|pouco|menos|nem)[[:space:]]+([[:alpha:]]+[[:space:]]+){0,2}formal($|[^[:alpha:]])')
      OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
        AND regexp_replace(m.texto, '(nossa[[:space:]]+senhora|sim[[:space:]]+senhor|meu[[:space:]]+senhor)', '', 'gi') ~* '(^|[^[:alpha:]])(senhor(a|es|as)?|prezad[oa]s?)($|[^[:alpha:]])')
    THEN v_formal ELSE v_whats END;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada')
               AND m.texto = ANY (v_whats || v_formal)
               AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    RETURN '';
  END IF;
  RETURN v_lista[1 + (k.id % cardinality(v_lista))::integer];
END
$fn$;
COMMENT ON FUNCTION ml.espera_curta(bigint) IS 'A espera curta da lista fixa (trava 64, DEC-259): uma por dia por contato; a formal só a quem usou "senhor" ou "senhora", ou com o tom formal na missão (DEC-598).';
REVOKE ALL ON FUNCTION ml.espera_curta(bigint) FROM PUBLIC;
