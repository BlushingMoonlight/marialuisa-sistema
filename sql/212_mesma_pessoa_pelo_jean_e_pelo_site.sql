-- 212_mesma_pessoa_pelo_jean_e_pelo_site.sql — A mesma pessoa com outro número: as frases do Jean pelo 17 e a ficha do
-- site pelo 93 (seção 11 do docs/fluxo/crm.md; DEC-446, DEC-448, DEC-452; trava 133).
-- Quem usa: o 17 (as frases do Jean) e o 93 (a ficha do site). Desligado o geral.mesma_pessoa, nada muda.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE). Apaga dado: só o "visto" com mais de 2 dias, sem texto.
-- O que é:
-- - ml.mesma_pessoa_e_o_jean (sobre a do sql/209): o dono_hmac é o número dela (sql/108), não o do Jean, e com ele o
--   Jean nunca passava. Como no 16 (trava 28), o 17 manda o HMAC do ML_JEAN_WHATSAPP (o 20 só leva a ele o número do
--   Jean); o banco recusa o vazio, o número dela e o de qualquer contato ou pessoa dela;
-- - ml.mesma_pessoa_jean_conta_frase: o "o número que termina em NNNN é o fulano"; acha a marca pelo final (ou a dita)
--   e só junta quando toda leitura da frase (o nome inteiro, ou o nome e a empresa) acha a mesma pessoa, uma só;
-- - ml.mesma_pessoa_site_vistos e ml.mesma_pessoa_do_site: a ficha do site que virou contato novo com o mesmo e-mail,
--   ou o mesmo nome com a mesma empresa, de uma pessoa da marca vira só a sugestão ao Jean (DEC-446), uma vez por contato.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Só o número do Jean ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_e_o_jean(p_quem_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_quem_hmac ~ '^[0-9a-f]{64}$'
    AND p_quem_hmac IS DISTINCT FROM (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id)
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_quem_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.numero_hmac = p_quem_hmac), false);
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_e_o_jean(text) IS 'Só o número do Jean junta, recusa ou desfaz (trava 133): o 17 manda o HMAC do ML_JEAN_WHATSAPP (o 20 só leva a ele o número do Jean), como o p_hmac_jean do 16; o banco recusa o vazio, o número dela (o dono_hmac da instância, sql/108) e o de qualquer contato ou pessoa dela (DEC-452).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_e_o_jean(text) FROM PUBLIC;

-- ---------- 2. O "o número que termina em NNNN é o fulano" ----------
-- p_texto: o que o Jean escreveu depois do "é o" (o nome, e talvez "da empresa X"); p_marca: a marca que ele disse, ou
-- vazio. Devolve o mesmo que a ml.mesma_pessoa_jean_conta, ou {ok: false, motivo: 'qual_marca'} quando o final está em
-- mais de uma marca e ele não disse qual.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_jean_conta_frase(p_quem_hmac text, p_final text, p_texto text, p_marca text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marcas text[]; v_marca text; v_hmac text; v_texto text := btrim(regexp_replace(COALESCE(p_texto, ''), '\s+', ' ', 'g'));
  v_campos jsonb[]; v_c jsonb; v_pessoas bigint[]; v_achou bigint[] := '{}'; v_escolhido jsonb;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF NOT ml.mesma_pessoa_e_o_jean(p_quem_hmac) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'so_o_jean'); END IF;
  IF COALESCE(p_final, '') !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'final_invalido'); END IF;
  -- O artigo do começo ("o João", "a Lia") não é nome.
  v_texto := regexp_replace(v_texto, '^(o|a)\s+', '', 'i');
  IF v_texto = '' OR length(v_texto) > 200 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  -- A marca: a que ele disse, ou a única em que o final aparece (trava 73: a procura nunca cruza marcas).
  v_marcas := ARRAY(SELECT DISTINCT x.marca FROM ml.contatos x
    WHERE x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
      AND (NULLIF(p_marca, '') IS NULL OR x.marca = p_marca));
  IF cardinality(v_marcas) = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'numero_nao_e_um_so'); END IF;
  IF cardinality(v_marcas) > 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'qual_marca'); END IF;
  v_marca := v_marcas[1];
  -- O número novo: o mesmo que a ml.mesma_pessoa_jean_conta vai achar (um só, senão ela recusa).
  SELECT x.numero_hmac INTO v_hmac FROM ml.contatos x
  WHERE x.marca = v_marca AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
  -- As leituras da frase: o nome inteiro; e, a cada "da", "do", "de", "das" ou "dos", o nome antes e a empresa depois.
  v_campos := ARRAY[jsonb_build_object('nome', v_texto)];
  -- Cada ponto de corte conta ("Maria da Silva da Clínica X" tem dois).
  v_campos := v_campos || ARRAY(
    SELECT jsonb_build_object('nome', array_to_string(w[1:i], ' '), 'empresa', array_to_string(w[i + 2:], ' '))
    FROM (SELECT string_to_array(v_texto, ' ') AS w) z, generate_series(1, cardinality(z.w) - 2) i
    WHERE lower(w[i + 1]) IN ('da', 'do', 'de', 'das', 'dos'));
  FOREACH v_c IN ARRAY v_campos LOOP
    v_pessoas := ARRAY(SELECT f.pessoa_id FROM ml.mesma_pessoa_procurar(v_marca, v_hmac, v_c) f);
    IF cardinality(v_pessoas) > 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
    IF cardinality(v_pessoas) = 1 THEN
      v_achou := v_achou || v_pessoas[1];
      IF v_escolhido IS NULL THEN v_escolhido := v_c; END IF;
    END IF;
  END LOOP;
  -- Toda leitura que acha alguém tem de achar a mesma pessoa; senão, ela pergunta.
  IF cardinality(ARRAY(SELECT DISTINCT unnest(v_achou))) <> 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  RETURN ml.mesma_pessoa_jean_conta(p_quem_hmac, v_marca, p_final, v_escolhido) || jsonb_build_object('marca', v_marca);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_jean_conta_frase(text, text, text, text) IS 'Workflow 17: o "o número que termina em NNNN é o fulano" do Jean; acha a marca pelo final (ou a que ele disse) e lê o nome e a empresa da frase de todos os jeitos; só junta (pela ml.mesma_pessoa_jean_conta) quando toda leitura que acha alguém acha a mesma pessoa; senão devolve o que faltou (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_jean_conta_frase(text, text, text, text) FROM PUBLIC;

-- ---------- 3. A ficha do site: só a sugestão ao Jean (DEC-446) ----------
CREATE TABLE IF NOT EXISTS ml.mesma_pessoa_site_vistos (
  contato_id bigint      PRIMARY KEY REFERENCES ml.contatos ON DELETE CASCADE,
  visto_em   timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.mesma_pessoa_site_vistos IS 'O contato novo da ficha do site que o 93 já olhou para a mesma pessoa (DEC-452): cada um uma vez só. Sem texto; sai em 2 dias.';
COMMENT ON COLUMN ml.mesma_pessoa_site_vistos.contato_id IS 'O contato novo que a ficha do site criou.';
COMMENT ON COLUMN ml.mesma_pessoa_site_vistos.visto_em IS 'Quando o 93 olhou.';

-- Devolve {avisos: [{evento: 'mesma_pessoa', detalhe}]}: o detalhe é o aviso_jean da ml.mesma_pessoa_sugerir, só para o
-- Jean (trava 76), só com os finais. Só o contato novo da última hora, sem mensagem nenhuma, que nasceu da ficha do site
-- (a DEC-356 não juntou); só a sugestão: com o mesmo e-mail, ou com o mesmo nome e a mesma empresa, e uma pessoa só.
-- Nenhuma ou mais de uma não avisa nada: o contato novo segue calado, como antes.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_do_site()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_campos jsonb; v_bate text[]; v_achadas text[]; r jsonb; v_avisos jsonb := '[]';
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('avisos', v_avisos); END IF;
  DELETE FROM ml.mesma_pessoa_site_vistos WHERE visto_em < now() - interval '2 days';
  FOR k IN
    SELECT x.* FROM ml.contatos x
    WHERE x.origem = 'site' AND x.tipo = 'pessoa' AND x.marca IN ('avx', 'rxsync')
      AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
      AND NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_site_vistos v WHERE v.contato_id = x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id)
      AND (SELECT min(o.em) FROM ml.origens_do_contato o WHERE o.contato_id = x.id) > now() - interval '1 hour'
    ORDER BY x.id LIMIT 50
  LOOP
    INSERT INTO ml.mesma_pessoa_site_vistos (contato_id) VALUES (k.id) ON CONFLICT DO NOTHING;
    v_campos := jsonb_strip_nulls(jsonb_build_object(
      'nome', CASE WHEN ml.nome_e_rotulo(k.nome) THEN NULL ELSE k.nome END,
      'empresa', k.empresa_site, 'email', k.email, 'origem', 'site'));
    -- DEC-446: o mesmo e-mail (com outro nome), ou o mesmo nome com a mesma empresa; uma pessoa só.
    v_achadas := ARRAY(SELECT array_to_string(f.bate, ',') FROM ml.mesma_pessoa_procurar(k.marca, k.numero_hmac, v_campos) f);
    CONTINUE WHEN cardinality(v_achadas) <> 1;
    v_bate := string_to_array(v_achadas[1], ',');
    CONTINUE WHEN NOT COALESCE('email' = ANY (v_bate) OR ('nome' = ANY (v_bate) AND 'empresa' = ANY (v_bate)), false);
    r := ml.mesma_pessoa_sugerir(k.id, v_campos);
    IF COALESCE((r->>'sugestao')::boolean, false) AND jsonb_typeof(r->'aviso_jean') = 'object' THEN
      v_avisos := v_avisos || jsonb_build_array(jsonb_build_object('evento', 'mesma_pessoa', 'detalhe', r->'aviso_jean'));
    END IF;
  END LOOP;
  RETURN jsonb_build_object('avisos', v_avisos);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_do_site() IS 'Workflow 93, depois de trabalhar os eventos: a ficha do site que virou contato novo (a DEC-356 não juntou) com o mesmo e-mail de uma pessoa da marca, ou com o mesmo nome e a mesma empresa, vira só a sugestão ao Jean, sem juntar sozinha (DEC-446, DEC-452, trava 133); cada contato uma vez; desligado, nada.';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_do_site() FROM PUBLIC;
