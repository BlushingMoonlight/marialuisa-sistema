-- 190_ordens_diretas.sql — A Maria só conversa, passo 2 (o banco): o grupo de cada ordem pelo catálogo, o registro e o
-- limite das ordens diretas e o desfazer (DEC-404, DEC-406, DEC-407; travas 115, 116 e 119; docs/fluxo/conversa.md,
-- seções 2.1, 2.2 e 6).
-- O que é: o touch point geral.ordens_diretas (desligado e ainda não construído: a tradução no 17 vem no PR seguinte;
--   enquanto ele estiver desligado, tudo continua como hoje); a tabela ml.ordens_diretas, o registro de cada ordem
--   direta (a frase do Jean com os números longos mascarados, o item, os campos, de onde veio e a hora); a
--   ml.grupo_da_ordem, que dá o grupo (direto ou pode) só pelo catálogo das ordens publicado do git
--   (manuais/ordens.json, o manual "ordens"), nunca pela IA; a ml.registrar_ordem_direta, que confere o touch point, o
--   grupo e o limite de 20 por hora (uma de cada vez, pg_advisory_xact_lock) e registra; e a ml.desfazer_ultima_ordem,
--   que devolve o contrário da última ordem direta, em até 24 horas, com o grupo do contrário.
-- Quem usa: o 17 (a tradução pelo WhatsApp), no PR seguinte; o 18 e a lista fechada, no passo 3.
-- Pode rodar de novo: sim. IF NOT EXISTS, CREATE OR REPLACE FUNCTION e ON CONFLICT DO NOTHING.
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O touch point: desligado e não construído (trava 87). Só o Jean liga, depois do PR da tradução no 17.
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.ordens_diretas', NULL, 'as ordens do dia a dia saem direto, sem o "pode", com a frase de confirmação e o jeito de desfazer (DEC-404, DEC-406)', false, false, 93)
ON CONFLICT (nome) DO NOTHING;

CREATE TABLE IF NOT EXISTS ml.ordens_diretas (
  id          bigserial   PRIMARY KEY,
  item        text        NOT NULL CHECK (item ~ '^[a-z_]{2,40}$'),
  campos      jsonb       NOT NULL DEFAULT '{}'::jsonb,
  frase       text        CHECK (length(frase) <= 2000),
  de          text        NOT NULL CHECK (de IN ('whatsapp', 'projeto')),
  desfaz      bigint      REFERENCES ml.ordens_diretas (id) ON DELETE SET NULL,
  feita_em    timestamptz NOT NULL DEFAULT now(),
  desfeita_em timestamptz
);
COMMENT ON TABLE  ml.ordens_diretas IS 'O registro das ordens diretas do Jean, as que saem sem o "pode" (trava 119, DEC-404): até 20 por hora; a última, em até 24 horas, se desfaz pelo contrário do catálogo (DEC-407). Guarda até 30 dias.';
COMMENT ON COLUMN ml.ordens_diretas.id IS 'O número da ordem direta.';
COMMENT ON COLUMN ml.ordens_diretas.item IS 'O item do catálogo das ordens (manuais/ordens.json).';
COMMENT ON COLUMN ml.ordens_diretas.campos IS 'Os campos da ordem, já conferidos pelo n8n (trava 115).';
COMMENT ON COLUMN ml.ordens_diretas.frase IS 'A frase do Jean que virou a ordem, com os números de 8 dígitos ou mais mascarados.';
COMMENT ON COLUMN ml.ordens_diretas.de IS 'De onde veio: o WhatsApp do Jean (o 17) ou o Projeto (o 18 e a lista fechada).';
COMMENT ON COLUMN ml.ordens_diretas.desfaz IS 'Quando esta ordem é o desfazer de outra, o número da ordem desfeita.';
COMMENT ON COLUMN ml.ordens_diretas.feita_em IS 'Quando ela saiu.';
COMMENT ON COLUMN ml.ordens_diretas.desfeita_em IS 'Quando o Jean a desfez (o contrário saiu direto); vazio se não foi desfeita.';
CREATE INDEX IF NOT EXISTS ordens_diretas_feita_em ON ml.ordens_diretas (feita_em);

-- O grupo de uma ordem, só pelo catálogo do git (trava 116): 'direto', 'pode', ou vazio quando o item não está no
-- catálogo (o n8n recusa, trava 115) ou o catálogo não foi publicado. O touch point: ligar é direto só nos da lista
-- direto_ao_ligar; desligar é direto, menos nos da lista pode_ao_desligar (o * vale para qualquer marca).
CREATE OR REPLACE FUNCTION ml.grupo_da_ordem(p_item text, p_campos jsonb)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE cat jsonb; it jsonb; tp text;
BEGIN
  BEGIN cat := ml.ler_manual('ordens')::jsonb; EXCEPTION WHEN others THEN RETURN NULL; END;
  IF cat IS NULL OR jsonb_typeof(cat->'itens') <> 'array' THEN RETURN NULL; END IF;
  SELECT x INTO it FROM jsonb_array_elements(cat->'itens') x WHERE x->>'item' = p_item LIMIT 1;
  IF it IS NULL THEN RETURN NULL; END IF;
  IF it->>'grupo' IN ('direto', 'pode') THEN RETURN it->>'grupo'; END IF;
  IF it->>'grupo' <> 'pelo_touch_point' THEN RETURN NULL; END IF;
  tp := COALESCE(p_campos->>'nome', '');
  IF tp !~ '^[a-z]{2,20}\.[a-z_]{2,40}$' THEN RETURN NULL; END IF;
  IF p_item = 'ligar_touch_point' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM jsonb_array_elements_text(cat->'touch_points'->'direto_ao_ligar') d WHERE d = tp)
                THEN 'direto' ELSE 'pode' END;
  END IF;
  IF p_item = 'desligar_touch_point' THEN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM jsonb_array_elements_text(cat->'touch_points'->'pode_ao_desligar') d
                             WHERE tp LIKE replace(replace(d, '_', '\_'), '*', '%'))
                THEN 'pode' ELSE 'direto' END;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.grupo_da_ordem(text, jsonb) IS 'O grupo de uma ordem (direto ou pode), só pelo catálogo das ordens publicado do git; vazio quando o item não está no catálogo (DEC-406; travas 115 e 116).';

-- A ordem direta: só com o geral.ordens_diretas ligado, o grupo direto pelo catálogo e menos de 20 na última hora; aí
-- registra e devolve {direta: true, id}. Senão, {direta: false, motivo}: 'desligado' (tudo como hoje), 'pode' (o grupo
-- do catálogo), 'limite' (a 21ª da hora espera o "pode", e ela avisa) ou 'fora_do_catalogo' (o n8n recusa).
-- p_desfaz: o número da ordem que esta desfaz (vindo da ml.desfazer_ultima_ordem); ela fica marcada como desfeita.
CREATE OR REPLACE FUNCTION ml.registrar_ordem_direta(p_item text, p_campos jsonb, p_frase text, p_de text,
                                                     p_desfaz bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g text; v bigint;
BEGIN
  IF NOT ml.touch_point_ligado('geral.ordens_diretas') THEN
    RETURN jsonb_build_object('direta', false, 'motivo', 'desligado');
  END IF;
  g := ml.grupo_da_ordem(p_item, COALESCE(p_campos, '{}'::jsonb));
  IF g IS NULL THEN RETURN jsonb_build_object('direta', false, 'motivo', 'fora_do_catalogo'); END IF;
  IF g = 'pode' THEN RETURN jsonb_build_object('direta', false, 'motivo', 'pode'); END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.ordens_diretas'));
  IF (SELECT count(*) FROM ml.ordens_diretas WHERE feita_em > now() - interval '1 hour') >= 20 THEN
    RETURN jsonb_build_object('direta', false, 'motivo', 'limite');
  END IF;
  INSERT INTO ml.ordens_diretas (item, campos, frase, de, desfaz)
  VALUES (p_item, COALESCE(p_campos, '{}'::jsonb), left(ml.mascarar_digitos(p_frase), 2000), p_de, p_desfaz)
  RETURNING id INTO v;
  IF p_desfaz IS NOT NULL THEN
    UPDATE ml.ordens_diretas SET desfeita_em = now() WHERE id = p_desfaz AND desfeita_em IS NULL;
  END IF;
  RETURN jsonb_build_object('direta', true, 'id', v);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ordem_direta(text, jsonb, text, text, bigint) IS 'Se a ordem sai direto: o geral.ordens_diretas ligado, o grupo direto pelo catálogo e menos de 20 na última hora (uma de cada vez); então registra a frase (números mascarados), o item e os campos e devolve {direta, id}; senão {direta: false, motivo} (DEC-404, DEC-406; travas 116 e 119).';

-- O desfazer (DEC-407): só a última ordem direta, em até 24 horas, ainda não desfeita, e só se o catálogo tem o
-- contrário dela. Devolve o contrário, com os mesmos campos e o grupo dele: se ele pede o "pode", o desfazer também pede.
-- Não muda nada: quem faz é o n8n, pela ml.registrar_ordem_direta com o p_desfaz (direto) ou pela ordem pendente (pode).
-- A ordem com o "pode" não está neste registro, então não se desfaz por aqui. Nenhum item desfaz um opt-out.
CREATE OR REPLACE FUNCTION ml.desfazer_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_diretas; cat jsonb; c text; g text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.ordens_diretas') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  SELECT * INTO o FROM ml.ordens_diretas ORDER BY id DESC LIMIT 1;
  IF NOT FOUND OR o.feita_em < now() - interval '24 hours' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_a_desfazer'); END IF;
  IF o.desfeita_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_desfeita', 'item', o.item); END IF;
  BEGIN cat := ml.ler_manual('ordens')::jsonb; EXCEPTION WHEN others THEN cat := NULL; END;
  SELECT x->>'contrario' INTO c FROM jsonb_array_elements(COALESCE(cat->'itens', '[]'::jsonb)) x WHERE x->>'item' = o.item LIMIT 1;
  IF c IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contrario', 'item', o.item); END IF;
  g := ml.grupo_da_ordem(c, o.campos);
  IF g IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contrario', 'item', o.item); END IF;
  RETURN jsonb_build_object('ok', true, 'desfaz', o.id, 'item_desfeito', o.item, 'item', c, 'campos', o.campos, 'grupo', g);
END
$fn$;
COMMENT ON FUNCTION ml.desfazer_ultima_ordem() IS 'O desfazer: o contrário da última ordem direta, em até 24 horas, com os mesmos campos e o grupo do contrário (DEC-407; trava 116). Só lê; o n8n faz.';

-- O que passa de 30 dias sai do registro (a limpeza de todo dia, a ml.limpar_diario do 02, passa a chamar esta no PR da
-- tradução no 17).
CREATE OR REPLACE FUNCTION ml.limpar_ordens_diretas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  DELETE FROM ml.ordens_diretas WHERE feita_em < now() - interval '30 days';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.limpar_ordens_diretas() IS 'Tira do registro das ordens diretas o que passa de 30 dias (trava 119).';

REVOKE ALL ON FUNCTION ml.grupo_da_ordem(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.registrar_ordem_direta(text, jsonb, text, text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.desfazer_ultima_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpar_ordens_diretas() FROM PUBLIC;
