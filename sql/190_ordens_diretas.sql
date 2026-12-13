-- 190_ordens_diretas.sql — A Maria só conversa, passo 2 (o banco): o grupo de cada ordem pelo catálogo, o registro e o
-- limite das ordens diretas e o desfazer (DEC-404, DEC-406, DEC-407; travas 115, 116 e 119; docs/fluxo/conversa.md,
-- seções 2.1, 2.2 e 6).
-- O que é: o touch point geral.ordens_diretas (desligado; enquanto estiver, tudo continua como hoje); a tabela ml.ordens_diretas, o registro de cada ordem
--   direta (a frase do Jean com os números longos mascarados, o item, os campos, de onde veio e a hora); a
--   ml.grupo_da_ordem, que dá o grupo (direto ou pode) só pelo catálogo das ordens publicado do git
--   (manuais/ordens.json, o manual "ordens"), nunca pela IA; a ml.registrar_ordem_direta, que confere o touch point, o
--   grupo e o limite de 20 por hora (uma de cada vez, pg_advisory_xact_lock) e registra; e a ml.desfazer_ultima_ordem,
--   que devolve o contrário da última ordem direta, em até 24 horas, com o grupo do contrário.
--   Para o 17: a ml.catalogo_das_ordens, a ml.guardar_ordem, a ml.pedir_mudar_touch_point de novo e a limpeza.
-- Quem usa: o 17 (a tradução pelo WhatsApp) e o 02 (a limpeza); o 18 e a lista fechada, no passo 3.
-- Pode rodar de novo: sim. IF NOT EXISTS, CREATE OR REPLACE FUNCTION e ON CONFLICT DO NOTHING.
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O touch point: desligado e construído (a tradução no 17 saiu junto). Só o Jean liga (trava 87).
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.ordens_diretas', NULL, 'as ordens do dia a dia saem direto, sem o "pode", com a frase de confirmação e o jeito de desfazer (DEC-404, DEC-406)', false, true, 93)
ON CONFLICT (nome) DO NOTHING;

CREATE TABLE IF NOT EXISTS ml.ordens_diretas (
  id          bigserial   PRIMARY KEY,
  item        text        NOT NULL CHECK (item ~ '^[a-z_]{2,40}$'),
  campos      jsonb       NOT NULL DEFAULT '{}'::jsonb,
  frase       text        CHECK (length(frase) <= 2000),
  de          text        NOT NULL CHECK (de IN ('whatsapp', 'projeto')),
  desfaz      bigint      REFERENCES ml.ordens_diretas (id) ON DELETE SET NULL,
  feita_em    timestamptz NOT NULL DEFAULT now(),
  desfeita_em timestamptz,
  sem_efeito  boolean     NOT NULL DEFAULT false
);
COMMENT ON TABLE  ml.ordens_diretas IS 'O registro das ordens diretas do Jean, as que saem sem o "pode" (trava 119, DEC-404): até 20 por hora; a última, em até 24 horas, se desfaz pelo contrário do catálogo (DEC-407). Guarda até 30 dias.';
COMMENT ON COLUMN ml.ordens_diretas.id IS 'O número da ordem direta.';
COMMENT ON COLUMN ml.ordens_diretas.item IS 'O item do catálogo das ordens (manuais/ordens.json).';
COMMENT ON COLUMN ml.ordens_diretas.campos IS 'Os campos da ordem, já conferidos pelo n8n (trava 115), sem o número (o "numero" sai; fica o numero_hmac e o final, como na lista dos Números que ela não responde) e com as sequências de 8 dígitos ou mais mascaradas.';
COMMENT ON COLUMN ml.ordens_diretas.frase IS 'A frase do Jean que virou a ordem, com os números de 8 dígitos ou mais mascarados.';
COMMENT ON COLUMN ml.ordens_diretas.de IS 'De onde veio: o WhatsApp do Jean (o 17) ou o Projeto (o 18 e a lista fechada).';
COMMENT ON COLUMN ml.ordens_diretas.desfaz IS 'Quando esta ordem é o desfazer de outra, o número da ordem desfeita.';
COMMENT ON COLUMN ml.ordens_diretas.feita_em IS 'Quando ela saiu.';
COMMENT ON COLUMN ml.ordens_diretas.desfeita_em IS 'Quando o Jean a desfez (o contrário saiu direto); vazio se não foi desfeita.';
COMMENT ON COLUMN ml.ordens_diretas.sem_efeito IS 'A ordem rodou e não mudou nada (o comando falhou ou recusou): não se desfaz.';
CREATE INDEX IF NOT EXISTS ordens_diretas_feita_em ON ml.ordens_diretas (feita_em);

-- Os campos que ficam no registro (dado de terceiro): sem o número (sai o "numero", em qualquer nível; o numero_hmac e o
-- final ficam) e com cada texto pela ml.mascarar_digitos; número solto de 8 dígitos ou mais vira ########.
CREATE OR REPLACE FUNCTION ml.campos_do_registro(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  RETURN CASE jsonb_typeof(p)
    WHEN 'string' THEN to_jsonb(ml.mascarar_digitos(p #>> '{}'))
    WHEN 'number' THEN CASE WHEN length(regexp_replace(p::text, '\D', '', 'g')) >= 8 THEN to_jsonb('########'::text) ELSE p END
    WHEN 'object' THEN COALESCE((SELECT jsonb_object_agg(e.key, ml.campos_do_registro(e.value)) FROM jsonb_each(p) e WHERE e.key NOT IN ('numero', 'numeros')), '{}'::jsonb)
    WHEN 'array' THEN COALESCE((SELECT jsonb_agg(ml.campos_do_registro(a.v) ORDER BY a.o) FROM jsonb_array_elements(p) WITH ORDINALITY a(v, o)), '[]'::jsonb)
    ELSE p END;
END
$fn$;
COMMENT ON FUNCTION ml.campos_do_registro(jsonb) IS 'Os campos da ordem direta como ficam no registro: sem o número e com os dígitos longos mascarados (dado de terceiro, trava 119).';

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
  VALUES (p_item, ml.campos_do_registro(COALESCE(p_campos, '{}'::jsonb)), left(ml.mascarar_digitos(p_frase), 2000), p_de, p_desfaz)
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
  IF o.sem_efeito THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_efeito', 'item', o.item); END IF;
  BEGIN cat := ml.ler_manual('ordens')::jsonb; EXCEPTION WHEN others THEN cat := NULL; END;
  SELECT x->>'contrario' INTO c FROM jsonb_array_elements(COALESCE(cat->'itens', '[]'::jsonb)) x WHERE x->>'item' = o.item LIMIT 1;
  IF c IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contrario', 'item', o.item); END IF;
  g := ml.grupo_da_ordem(c, o.campos);
  IF g IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contrario', 'item', o.item); END IF;
  RETURN jsonb_build_object('ok', true, 'desfaz', o.id, 'item_desfeito', o.item, 'item', c, 'campos', o.campos, 'grupo', g);
END
$fn$;
COMMENT ON FUNCTION ml.desfazer_ultima_ordem() IS 'O desfazer: o contrário da última ordem direta, em até 24 horas, com os mesmos campos e o grupo do contrário (DEC-407; trava 116). Só lê; o n8n faz.';

-- Depois de rodar: a ordem direta que não mudou nada (o comando falhou ou recusou) fica sem efeito, e não se desfaz.
-- Devolve se ela se desfaz (para a frase "Se quiser desfazer, é só falar.").
CREATE OR REPLACE FUNCTION ml.anotar_ordem_direta(p_id text, p_resultado jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_id, '') !~ '^[0-9]{1,18}$' THEN RETURN false; END IF;
  IF NOT COALESCE((p_resultado->>'feito')::boolean, false) THEN
    UPDATE ml.ordens_diretas SET sem_efeito = true WHERE id = p_id::bigint;
    RETURN false;
  END IF;
  RETURN COALESCE((ml.desfazer_ultima_ordem()->>'ok')::boolean, false)
    AND (SELECT max(id) FROM ml.ordens_diretas) = p_id::bigint;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_ordem_direta(text, jsonb) IS 'Workflow 17, depois do comando: a ordem direta que não mudou nada fica sem efeito e não se desfaz; devolve se ela se desfaz (DEC-407; trava 119).';

-- O que passa de 30 dias sai do registro (a limpeza de todo dia, a ml.limpar_diario do 02, abaixo).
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

-- A ordem pendente aceita também os tipos que hoje rodam direto: com o geral.ordens_diretas ligado, a 21ª da hora
-- espera o "pode" (trava 119). Desligado, eles continuam rodando direto, como hoje.
DO $do$
BEGIN
  ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
  ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
    CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                       'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                       'soltar_mensagem','pausar_missao','parar_tudo','mudar_avisos','pedir_parecer','lembrete','atualizar_crm'));
END
$do$;
COMMENT ON COLUMN ml.ordens_pendentes.comando IS 'O comando pedido (a lista da CHECK; os tipos que rodam direto entram no sql/190, para a 21ª ordem direta da hora, trava 119).';

-- O que a IA do 17 recebe com as ordens diretas ligadas: o catálogo publicado do git e os touch points construídos
-- (o nome fixo, se está ligado e o que faz). Desligadas, nada (NULL), e o 17 segue como antes.
CREATE OR REPLACE FUNCTION ml.catalogo_das_ordens()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.touch_point_ligado('geral.ordens_diretas') THEN jsonb_build_object(
    'catalogo', ml.ler_manual('ordens')::jsonb,
    'touch_points', (SELECT jsonb_agg(jsonb_build_object('nome', t.nome, 'o_que', t.o_que, 'ligado', t.ligado) ORDER BY t.nome)
                     FROM ml.touch_points t WHERE t.construido AND t.comando IS NULL)) END;
$fn$;
COMMENT ON FUNCTION ml.catalogo_das_ordens() IS 'Workflow 17: com o geral.ordens_diretas ligado, o catálogo das ordens e os touch points para a tradução (DEC-406, trava 115).';

-- O comando do 17 e o item do catálogo, nos dois sentidos: o "nao_responder" e o "mudar_touch_point" do 17 têm dois
-- itens cada (pela acao dos campos); os outros têm o mesmo nome.
CREATE OR REPLACE FUNCTION ml.item_da_ordem(p_comando text, p_campos jsonb)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_comando
    WHEN 'nao_responder' THEN CASE lower(COALESCE(p_campos->>'acao', '')) WHEN 'incluir' THEN 'nao_responder_incluir' WHEN 'tirar' THEN 'nao_responder_tirar' END
    WHEN 'mudar_touch_point' THEN CASE lower(COALESCE(p_campos->>'acao', '')) WHEN 'ligar' THEN 'ligar_touch_point' WHEN 'desligar' THEN 'desligar_touch_point' END
    -- A missão sem envio (nada sai antes de o Jean aprovar o lote; o briefing continua antes) é direta; com envio, o "pode".
    WHEN 'criar_missao' THEN CASE WHEN lower(COALESCE(p_campos->'briefing'->>'aprovar_antes', '')) = 'true'
                                   AND COALESCE(p_campos->'briefing'->>'papel', '') NOT IN ('secretaria', 'prospeccao')
                                   AND COALESCE(p_campos->'briefing'->>'tipo_lote', '') <> 'recado'
                                  THEN 'criar_missao_sem_envio' ELSE 'criar_missao' END
    ELSE p_comando END;
$fn$;
COMMENT ON FUNCTION ml.item_da_ordem(text, jsonb) IS 'O item do catálogo das ordens de um comando do 17, com os campos (trava 115).';

CREATE OR REPLACE FUNCTION ml.comando_do_item(p_item text, p_campos jsonb)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_item IN ('nao_responder_incluir', 'nao_responder_tirar')
      THEN jsonb_build_object('comando', 'nao_responder', 'campos', COALESCE(p_campos, '{}'::jsonb) || jsonb_build_object('acao', CASE WHEN p_item = 'nao_responder_incluir' THEN 'incluir' ELSE 'tirar' END))
    WHEN p_item = 'criar_missao_sem_envio' THEN jsonb_build_object('comando', 'criar_missao', 'campos', COALESCE(p_campos, '{}'::jsonb))
    WHEN p_item IN ('ligar_touch_point', 'desligar_touch_point')
      THEN jsonb_build_object('comando', 'mudar_touch_point', 'campos', jsonb_build_object('acao', CASE WHEN p_item = 'ligar_touch_point' THEN 'ligar' ELSE 'desligar' END, 'nome', p_campos->>'nome'))
    ELSE jsonb_build_object('comando', p_item, 'campos', COALESCE(p_campos, '{}'::jsonb) - 'acao') END;
$fn$;
COMMENT ON FUNCTION ml.comando_do_item(text, jsonb) IS 'O comando do 17 e os campos de um item do catálogo (o contrário do desfazer).';

-- A tradução no 17 (trava 116): a ordem que a IA traduziu, já conferida pelo código do 17, vira direta ou pendente,
-- pelo catálogo e pelo banco, nunca pela IA. O "desfazer" vira o contrário da última ordem direta (DEC-407), com o
-- grupo dele. Devolve o mesmo que a ml.criar_ordem_pendente (ou a ml.pedir_esquecer) devolvia, mais: direta (saiu na
-- hora: o 17 roda o comando), id, comando e campos (os que valem, no desfazer os do contrário), limite (a 21ª da
-- hora), desfaz (o item desfeito) e desfazivel (a ordem direta tem contrário). O esquecer sempre espera o "pode" (DEC-142).
CREATE OR REPLACE FUNCTION ml.guardar_ordem(p_comando text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c text := p_comando; k jsonb := COALESCE(p_campos, '{}'::jsonb); d jsonb; x jsonb; r jsonb; v_desfaz bigint; v_desfeito text;
BEGIN
  IF c = 'desfazer' THEN
    d := ml.desfazer_ultima_ordem();
    IF NOT COALESCE((d->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'desfazer_' || COALESCE(d->>'motivo', 'nada_a_desfazer'), 'item', d->>'item');
    END IF;
    x := ml.comando_do_item(d->>'item', d->'campos');
    c := x->>'comando'; k := x->'campos'; v_desfaz := (d->>'desfaz')::bigint; v_desfeito := d->>'item_desfeito';
  END IF;
  IF c = 'esquecer' THEN RETURN ml.pedir_esquecer(k) || jsonb_build_object('direta', false, 'comando', c); END IF;
  -- O touch point confere antes, sem mudar (o ensaio da ml.pedir_mudar_touch_point): o que não muda não registra.
  IF c = 'mudar_touch_point' THEN
    BEGIN
      x := ml.mudar_touch_point(jsonb_build_object('acao', k->>'acao', 'nome', k->>'nome'));
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF NOT COALESCE((x->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'touch_point_' || COALESCE(x->>'motivo', 'nao_deu'), 'comando', c, 'campos', k);
    END IF;
  END IF;
  -- Já está assim (conversa.md, seção 2.2, passo 6): ela diz que já está, sem registrar nada e sem mudar o rótulo do
  -- número que já está na lista (o "esquecido a pedido" continua). Só com as ordens diretas ligadas; desligadas, como hoje.
  IF ml.touch_point_ligado('geral.ordens_diretas') AND (CASE ml.item_da_ordem(c, k)
      WHEN 'pausar_missao' THEN EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id::text = k->>'missao_id' AND m.estado = 'pausada')
      WHEN 'retomar_missao' THEN EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id::text = k->>'missao_id' AND m.estado = 'em_andamento')
      WHEN 'parar_tudo' THEN COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
      WHEN 'desligar_parar_tudo' THEN NOT COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
      WHEN 'nao_responder_incluir' THEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k->>'numero_hmac')
      WHEN 'nao_responder_tirar' THEN k ? 'numero_hmac' AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k->>'numero_hmac')
      ELSE false END) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', ml.item_da_ordem(c, k), 'comando', c, 'campos', k);
  END IF;
  r := ml.registrar_ordem_direta(ml.item_da_ordem(c, k), k, p_frase, 'whatsapp', v_desfaz);
  IF COALESCE((r->>'direta')::boolean, false) THEN
    PERFORM ml.descartar_pendentes();
    RETURN jsonb_build_object('ok', true, 'direta', true, 'id', r->'id', 'comando', c, 'campos', k, 'desfaz', v_desfeito,
                              'desfazivel', COALESCE((ml.desfazer_ultima_ordem()->>'ok')::boolean, false));
  END IF;
  -- Desligado e fora do catálogo: a ordem pendente de sempre. O tipo que hoje roda direto só chega aqui ligado (a 21ª).
  RETURN ml.criar_ordem_pendente(c, k)
    || jsonb_build_object('direta', false, 'comando', c, 'campos', k, 'limite', r->>'motivo' = 'limite', 'desfaz', v_desfeito);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_ordem(text, jsonb, text) IS 'Workflow 17: a ordem traduzida sai direta (o geral.ordens_diretas ligado, o grupo direto pelo catálogo, menos de 20 na hora) ou espera o "pode" como sempre; o "desfazer" vira o contrário da última ordem direta, com o grupo dele (DEC-404, DEC-406, DEC-407; travas 116 e 119).';

-- O "liga rxsync.lead" escrito com o nome fixo (DEC-259): confere sem mudar, como antes; com o geral.ordens_diretas
-- ligado e o grupo direto pelo catálogo, muda na hora (a mesma ml.mudar_touch_point do 81) e registra; senão, a ordem
-- espera o "pode", como sempre.
CREATE OR REPLACE FUNCTION ml.pedir_mudar_touch_point(p_acao text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; g jsonb; v_nome text := lower(btrim(COALESCE(p_nome, ''))); v_acao text := CASE lower(COALESCE(p_acao, '')) WHEN 'liga' THEN 'ligar' WHEN 'desliga' THEN 'desligar' ELSE lower(COALESCE(p_acao, '')) END;
BEGIN
  IF v_acao NOT IN ('ligar', 'desligar') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'acao_invalida'); END IF;
  -- O ensaio: a mesma função do 81, desfeita logo depois (a variável guarda o resultado).
  BEGIN
    r := ml.mudar_touch_point(jsonb_build_object('acao', v_acao, 'nome', v_nome));
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', COALESCE(r->>'motivo', 'nao_deu'), 'comando', r->>'comando', 'nome', v_nome);
  END IF;
  g := ml.registrar_ordem_direta(v_acao || '_touch_point', jsonb_build_object('nome', v_nome), v_acao || ' ' || v_nome, 'whatsapp');
  IF COALESCE((g->>'direta')::boolean, false) THEN
    PERFORM ml.descartar_pendentes();
    r := ml.mudar_touch_point(jsonb_build_object('acao', v_acao, 'nome', v_nome));
    RETURN r || jsonb_build_object('direta', true, 'acao', v_acao, 'nome', v_nome, 'o_que', (SELECT t.o_que FROM ml.touch_points t WHERE t.nome = v_nome),
                                   'desfazivel', COALESCE((ml.desfazer_ultima_ordem()->>'ok')::boolean, false));
  END IF;
  RETURN ml.criar_ordem_pendente('mudar_touch_point', jsonb_build_object('acao', v_acao, 'nome', v_nome))
    || jsonb_build_object('acao', v_acao, 'nome', v_nome, 'o_que', (SELECT t.o_que FROM ml.touch_points t WHERE t.nome = v_nome),
                          'limite', g->>'motivo' = 'limite');
END
$fn$;
COMMENT ON FUNCTION ml.pedir_mudar_touch_point(text, text) IS 'Workflow 17: "liga" ou "desliga" um touch point pelo WhatsApp do Jean; confere sem mudar; com o geral.ordens_diretas ligado e o grupo direto pelo catálogo, muda na hora e registra; senão guarda a ordem que espera o "pode" (trava 29, DEC-259; DEC-406, trava 116).';

-- A limpeza de todo dia (a do sql/188), mais o registro das ordens diretas, que sai em 30 dias (trava 119).
CREATE OR REPLACE FUNCTION ml.limpar_diario()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n_linhas integer; n_dias integer; n_textos integer; n_recusadas integer; n_consultas integer;
BEGIN
  DELETE FROM ml.diario WHERE em < now() - interval '6 months';
  GET DIAGNOSTICS n_linhas = ROW_COUNT;
  DELETE FROM ml.diario_dias WHERE dia < ((now() - interval '6 months') AT TIME ZONE 'America/Sao_Paulo')::date;
  GET DIAGNOSTICS n_dias = ROW_COUNT;
  UPDATE ml.escaladas SET frase_pessoa = NULL, texto_retido = NULL
  WHERE criada_em < now() - interval '6 months' AND (frase_pessoa IS NOT NULL OR texto_retido IS NOT NULL);
  GET DIAGNOSTICS n_textos = ROW_COUNT;
  UPDATE ml.respostas_oficiais SET pergunta = NULL WHERE criada_em < now() - interval '6 months' AND pergunta IS NOT NULL;
  DELETE FROM ml.respostas_oficiais WHERE estado = 'recusada' AND criada_em < now() - interval '90 days';
  GET DIAGNOSTICS n_recusadas = ROW_COUNT;
  DELETE FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days';
  GET DIAGNOSTICS n_consultas = ROW_COUNT;
  RETURN jsonb_build_object('linhas', n_linhas, 'dias', n_dias, 'textos_das_escaladas', n_textos, 'recusadas', n_recusadas,
                            'consultas_livres', n_consultas, 'ordens_diretas', ml.limpar_ordens_diretas());
END
$fn$;
COMMENT ON FUNCTION ml.limpar_diario() IS 'Workflow 02, todo dia: o diário e os totais por dia guardam 6 meses; os totais por mês ficam (DEC-217); a frase da pessoa, o texto retido e a pergunta "pra todos" saem em 6 meses, e a resposta recusada em 90 dias (DEC-259); o registro da consulta livre e o das ordens diretas saem em 30 dias (travas 119 e 121).';

-- O "esquecer" (a ml.esquecer_contato do sql/188, com o mesmo texto) tira também o registro das ordens diretas que cita
-- a pessoa (trava 119).
CREATE OR REPLACE FUNCTION ml.esquecer_contato(p_contato bigint, p_nao_responder boolean, p_agradecer boolean, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v jsonb; v_ids bigint[]; v_missoes bigint[]; v_lids text[]; v_lote bigint; v_final text; v_lista boolean := false;
BEGIN
  v := ml.ver_esquecer(p_contato);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL ORDER BY x.id);
  -- Fica só o número embaralhado (e o resumo do e-mail), para a importação dos contatos antigos da AVX nunca trazer a
  -- pessoa de volta (DEC-331): de todas as marcas no "esquecer" do Jean; só da marca que pediu quando vem do
  -- pessoa.esquecer de um negócio (a ml.api_esquecer_pessoa marca isso na transação).
  INSERT INTO ml.esquecidos (numero_hmac, marca)
  SELECT DISTINCT h, COALESCE(NULLIF(current_setting('ml.esquecer_marca', true), ''), 'todas') FROM unnest(ARRAY[k.numero_hmac]
    || ARRAY(SELECT ml.marca_do_email(x.email) FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.email IS NOT NULL)) h
  ON CONFLICT DO NOTHING;
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
  -- O registro da consulta livre que cita o nome da pessoa (na pergunta do Jean ou na consulta) sai junto (trava 121).
  DELETE FROM ml.consultas_livres c
  WHERE EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                              UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE NULLIF(btrim(n.nome), '') IS NOT NULL
                  AND (position(lower(btrim(n.nome)) IN lower(COALESCE(c.pergunta, ''))) > 0
                       OR position(lower(btrim(n.nome)) IN lower(COALESCE(c.consulta, ''))) > 0));
  -- O registro das ordens diretas que cita a pessoa (o contato, o número embaralhado ou o nome, na frase ou nos campos)
  -- sai junto (trava 119): guarda até 30 dias e sai antes a pedido.
  DELETE FROM ml.ordens_diretas o
  WHERE (o.campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (o.campos->>'contato_id')::bigint = ANY (v_ids)
     OR o.campos->>'numero_hmac' = k.numero_hmac
     OR EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                               UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE NULLIF(btrim(n.nome), '') IS NOT NULL
                  AND (position(lower(btrim(n.nome)) IN lower(COALESCE(o.frase, ''))) > 0
                       OR position(lower(btrim(n.nome)) IN lower(o.campos::text)) > 0));
  -- As conversas, o combinado, os recados, as fichas e o teto, de todas as missões com o mesmo número; as mensagens de
  -- fora do mesmo número (que já não têm texto) e o que ele escreveu num grupo.
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids) OR (contato_id IS NULL AND numero_hmac = k.numero_hmac)
    OR (direcao = 'entrada' AND numero_hmac = k.numero_hmac);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.sem_numero_avisados WHERE lid_hmac = ANY (v_lids);
  -- O CRM da pessoa (a pessoa, as relações, a linha do tempo) sai junto (DEC-142, DEC-181).
  DELETE FROM ml.pessoas WHERE numero_hmac = k.numero_hmac OR lid_hmac = ANY (v_lids);
  -- A ordem de esquecer usada não guarda mais nada da pessoa (o agradecimento, o final do número): só "feito".
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE comando = 'esquecer' AND (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém termina, fora a secretária e a permanente da marca (DEC-387), que nunca encerram.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND NOT mi.permanente AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  IF p_nao_responder AND v_final IS NOT NULL THEN
    INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (k.numero_hmac, v_final, 'esquecido a pedido')
    ON CONFLICT (numero_hmac) DO NOTHING;
    v_lista := true;
  END IF;
  PERFORM ml.anotar_comando('esquecer', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'apagados', v - 'ok' - 'nome' - 'contato_id' - 'tipo', 'nao_responder', v_lista, 'agradecer', p_agradecer);
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos, para a importação da AVX recusar (DEC-331). A permanente da marca não encerra quando fica vazia (DEC-387). O registro da consulta livre que cita o nome da pessoa sai junto (trava 121), e o das ordens diretas que cita a pessoa também (trava 119).';

REVOKE ALL ON FUNCTION ml.grupo_da_ordem(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.registrar_ordem_direta(text, jsonb, text, text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.desfazer_ultima_ordem() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpar_ordens_diretas() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.catalogo_das_ordens() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.item_da_ordem(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.comando_do_item(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_ordem(text, jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.pedir_mudar_touch_point(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpar_diario() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.campos_do_registro(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.anotar_ordem_direta(text, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;
