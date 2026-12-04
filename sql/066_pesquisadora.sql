-- 066_pesquisadora.sql — A Pesquisadora (DEC-204, DEC-205, DEC-216, DEC-224, DEC-237; travas 58 e 68): os leads que a
-- busca do Google Maps achou e o código deixou passar, a ficha de cada um, o lote do Batch e o registro do art. 37.
--
-- Quem usa: o workflow 70 (Pesquisar leads: guarda a busca, os leads que passaram no código, o que o Maps publicou de
--   cada um e o lote mandado ao Batch) e o 71 (Ler as pesquisas: fecha o lote, grava as fichas e o custo, limpa o que
--   venceu). A Diretora e o "bora trabalhar" (PR 7) chamam o 70 e a Maria lê a ficha (ml.ficha_do_lead).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, os testes dos nichos com ON CONFLICT DO NOTHING,
--   CREATE OR REPLACE.
-- O que é:
--   - ml.testes_li: o teste de legítimo interesse de cada nicho (a versão em docs/juridico/); nicho sem teste não é
--     pesquisado (DEC-218).
--   - ml.buscas_frente: a busca do Maps de um nicho numa cidade, guardada 7 dias para os outros leads dele (o cache).
--   - ml.leads: a empresa que passou no código (o número comercial publicado no Maps, sem conversa nos 6 meses, fora
--     do CRM, da lista dos que ela não responde e de quem pediu para sair), com o registro do art. 37 (a origem, a
--     data, a base legal e a versão do teste) e o que o Maps publicou dela. Sai em 90 dias.
--   - ml.fichas: a ficha do lead, até 10 fatos com o link, o trecho e a data; o código só aceita o fato cujo link é do
--     lead e cujo trecho está no que o Maps publicou (nada inventado). Vence em 90 dias.
--   - ml.pesquisa_lotes: cada lote mandado ao Batch da Anthropic e o que voltou.
-- Apaga dado: o que venceu (ml.limpar_leads, chamado pelo 71): o lead de mais de 90 dias, a ficha vencida, a busca de
--   mais de 7 dias e o lote fechado há 90 dias. Nada de agora.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- Os testes de legítimo interesse de cada nicho (DEC-218) ----------
CREATE TABLE IF NOT EXISTS ml.testes_li (
  nicho   text PRIMARY KEY CHECK (nicho ~ '^[a-z_]{2,40}$'),
  negocio text NOT NULL CHECK (negocio IN ('rxsync', 'avx')),
  versao  text NOT NULL CHECK (versao ~ '^[0-9]{4}-[0-9]{2}-v[0-9]{1,3}$'),
  arquivo text NOT NULL CHECK (arquivo ~ '^docs/juridico/[a-z0-9-]{1,60}\.md$')
);
COMMENT ON TABLE  ml.testes_li IS 'O teste de legítimo interesse de cada nicho da prospecção (DEC-218): nicho sem teste não é pesquisado. Muda por PR, com o documento.';
COMMENT ON COLUMN ml.testes_li.nicho IS 'O nicho (a chave da frente).';
COMMENT ON COLUMN ml.testes_li.negocio IS 'O negócio do nicho.';
COMMENT ON COLUMN ml.testes_li.versao IS 'A versão do teste (AAAA-MM-vN), que o registro de cada lead guarda.';
COMMENT ON COLUMN ml.testes_li.arquivo IS 'O documento do teste no repositório.';
INSERT INTO ml.testes_li (nicho, negocio, versao, arquivo) VALUES
  ('clinicas', 'rxsync', '2026-12-v2', 'docs/juridico/legitimo-interesse-clinicas.md'),
  ('arquitetura', 'avx', '2026-12-v2', 'docs/juridico/legitimo-interesse-arquitetura.md')
ON CONFLICT (nicho) DO NOTHING;

-- ---------- A busca de uma frente, guardada 7 dias ----------
CREATE TABLE IF NOT EXISTS ml.buscas_frente (
  nicho     text        NOT NULL REFERENCES ml.testes_li,
  cidade    text        NOT NULL CHECK (length(cidade) BETWEEN 1 AND 80),
  termo     text        NOT NULL CHECK (length(termo) BETWEEN 1 AND 80),
  itens     jsonb       NOT NULL CHECK (jsonb_typeof(itens) = 'array'),
  buscada_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (nicho, cidade, termo)
);
COMMENT ON TABLE  ml.buscas_frente IS 'A busca do Google Maps de um nicho numa cidade (o 07), guardada 7 dias para os outros leads dela (DEC-237): só o que a empresa publicou.';
COMMENT ON COLUMN ml.buscas_frente.nicho IS 'O nicho.';
COMMENT ON COLUMN ml.buscas_frente.cidade IS 'A cidade.';
COMMENT ON COLUMN ml.buscas_frente.termo IS 'O termo buscado.';
COMMENT ON COLUMN ml.buscas_frente.itens IS 'As empresas que o 07 devolveu (o nome, o bairro, a nota, o telefone público, o lugar e o site).';
COMMENT ON COLUMN ml.buscas_frente.buscada_em IS 'Quando a busca foi feita: conta os 7 dias.';

-- ---------- Os leads ----------
CREATE TABLE IF NOT EXISTS ml.leads (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  negocio       text        NOT NULL CHECK (negocio IN ('rxsync', 'avx')),
  nicho         text        NOT NULL REFERENCES ml.testes_li,
  cidade        text        NOT NULL CHECK (length(cidade) BETWEEN 1 AND 80),
  nome          text        NOT NULL CHECK (length(nome) BETWEEN 1 AND 120),
  numero        text        NOT NULL CHECK (numero ~ '^55[1-9][1-9][0-9]{8,9}$'),
  numero_hmac   text        NOT NULL CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  place_id      text        NOT NULL CHECK (length(place_id) BETWEEN 1 AND 200),
  site          text        CHECK (site ~ '^https?://'),
  origem        text        NOT NULL DEFAULT 'google_maps' CHECK (origem = 'google_maps'),
  buscado_em    timestamptz NOT NULL,
  base_legal    text        NOT NULL DEFAULT 'legitimo_interesse' CHECK (base_legal = 'legitimo_interesse'),
  teste_versao  text        NOT NULL,
  dados         jsonb       CHECK (dados IS NULL OR jsonb_typeof(dados) = 'array'),
  buscas        integer     NOT NULL DEFAULT 0 CHECK (buscas BETWEEN 0 AND 3),
  estado        text        NOT NULL DEFAULT 'novo' CHECK (estado IN ('novo', 'pronto', 'pesquisando', 'com_ficha', 'sem_ficha', 'falhou')),
  criado_em     timestamptz NOT NULL DEFAULT now(),
  mudou_em      timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS leads_numero ON ml.leads (numero_hmac);
CREATE UNIQUE INDEX IF NOT EXISTS leads_lugar ON ml.leads (place_id);
COMMENT ON TABLE  ml.leads IS 'A empresa que a busca do Google Maps achou e o código deixou passar (DEC-216, DEC-224, trava 68), com o registro do art. 37. Sai em 90 dias.';
COMMENT ON COLUMN ml.leads.id IS 'O número do lead.';
COMMENT ON COLUMN ml.leads.negocio IS 'O negócio da frente.';
COMMENT ON COLUMN ml.leads.nicho IS 'O nicho da frente (com o teste de legítimo interesse).';
COMMENT ON COLUMN ml.leads.cidade IS 'A cidade da frente.';
COMMENT ON COLUMN ml.leads.nome IS 'O nome que a empresa publicou no Maps.';
COMMENT ON COLUMN ml.leads.numero IS 'O número comercial publicado no Maps, normalizado (nunca o de um sócio).';
COMMENT ON COLUMN ml.leads.numero_hmac IS 'O número embaralhado (HMAC), para as conferências.';
COMMENT ON COLUMN ml.leads.place_id IS 'O identificador do lugar no Maps.';
COMMENT ON COLUMN ml.leads.site IS 'O site que a empresa publicou no Maps, se houver.';
COMMENT ON COLUMN ml.leads.origem IS 'Art. 37: de onde veio o número (só o Google Maps, DEC-224).';
COMMENT ON COLUMN ml.leads.buscado_em IS 'Art. 37: a data da busca.';
COMMENT ON COLUMN ml.leads.base_legal IS 'Art. 37: a base legal (o legítimo interesse, art. 7º, IX).';
COMMENT ON COLUMN ml.leads.teste_versao IS 'Art. 37: a versão do teste de legítimo interesse do nicho que valia na busca (DEC-218).';
COMMENT ON COLUMN ml.leads.dados IS 'O que o Maps publicou do lugar, em pedaços fixos [{campo, texto}], marcado como texto de terceiro: a única fonte da ficha.';
COMMENT ON COLUMN ml.leads.buscas IS 'Quantas buscas foram feitas para este lead (no máximo 3, DEC-205).';
COMMENT ON COLUMN ml.leads.estado IS 'novo (passou no código), pronto (com o que o Maps publicou), pesquisando (no Batch), com_ficha, sem_ficha ou falhou.';
COMMENT ON COLUMN ml.leads.criado_em IS 'Quando entrou: conta os 90 dias.';
COMMENT ON COLUMN ml.leads.mudou_em IS 'A última mudança de estado.';

-- ---------- As fichas ----------
CREATE TABLE IF NOT EXISTS ml.fichas (
  lead_id   bigint      PRIMARY KEY REFERENCES ml.leads ON DELETE CASCADE,
  fatos     jsonb       NOT NULL CHECK (jsonb_typeof(fatos) = 'array' AND jsonb_array_length(fatos) <= 10),
  modelo    text        NOT NULL CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  feita_em  timestamptz NOT NULL DEFAULT now(),
  vence_em  timestamptz NOT NULL
);
COMMENT ON TABLE  ml.fichas IS 'A ficha do lead (DEC-205, DEC-237): até 10 fatos públicos da empresa, cada um com o link, o trecho e a data; vence em 90 dias.';
COMMENT ON COLUMN ml.fichas.lead_id IS 'O lead.';
COMMENT ON COLUMN ml.fichas.fatos IS 'Os fatos [{fato, link, trecho, data}], só os que o código aceitou.';
COMMENT ON COLUMN ml.fichas.modelo IS 'O modelo que montou a ficha.';
COMMENT ON COLUMN ml.fichas.feita_em IS 'Quando a ficha foi feita.';
COMMENT ON COLUMN ml.fichas.vence_em IS 'Quando os fatos vencem (90 dias).';

-- ---------- Os lotes do Batch ----------
CREATE TABLE IF NOT EXISTS ml.pesquisa_lotes (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lote_externo text        NOT NULL UNIQUE CHECK (lote_externo ~ '^[A-Za-z0-9_-]{4,120}$'),
  modelo       text        NOT NULL CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  leads        bigint[]    NOT NULL,
  estado       text        NOT NULL DEFAULT 'enviado' CHECK (estado IN ('enviado', 'fechado', 'expirado')),
  enviado_em   timestamptz NOT NULL DEFAULT now(),
  fechado_em   timestamptz
);
COMMENT ON TABLE  ml.pesquisa_lotes IS 'Cada lote de pesquisas mandado ao Batch da Anthropic (DEC-205, DEC-237): o 70 abre, o 71 fecha.';
COMMENT ON COLUMN ml.pesquisa_lotes.id IS 'O número do lote.';
COMMENT ON COLUMN ml.pesquisa_lotes.lote_externo IS 'O identificador do lote na Anthropic.';
COMMENT ON COLUMN ml.pesquisa_lotes.modelo IS 'O modelo do lote.';
COMMENT ON COLUMN ml.pesquisa_lotes.leads IS 'Os leads do lote.';
COMMENT ON COLUMN ml.pesquisa_lotes.estado IS 'enviado, fechado (as fichas gravadas) ou expirado (passou de 25 horas sem fim: os leads voltam a pronto).';
COMMENT ON COLUMN ml.pesquisa_lotes.enviado_em IS 'Quando o lote foi mandado.';
COMMENT ON COLUMN ml.pesquisa_lotes.fechado_em IS 'Quando o lote foi fechado.';

-- ---------- A busca guardada ----------
CREATE OR REPLACE FUNCTION ml.busca_da_frente(p_nicho text, p_cidade text, p_termo text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT b.itens FROM ml.buscas_frente b
  WHERE b.nicho = p_nicho AND b.cidade = p_cidade AND b.termo = p_termo AND b.buscada_em > now() - interval '7 days';
$fn$;
COMMENT ON FUNCTION ml.busca_da_frente(text, text, text) IS 'Workflow 70: a busca do Maps desta frente feita nos últimos 7 dias, ou nada (DEC-237).';
REVOKE ALL ON FUNCTION ml.busca_da_frente(text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.guardar_busca_frente(p_nicho text, p_cidade text, p_termo text, p_itens jsonb)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF jsonb_typeof(p_itens) IS DISTINCT FROM 'array' THEN RETURN 0; END IF;
  INSERT INTO ml.buscas_frente (nicho, cidade, termo, itens) VALUES (p_nicho, p_cidade, p_termo, p_itens)
  ON CONFLICT (nicho, cidade, termo) DO UPDATE SET itens = EXCLUDED.itens, buscada_em = now();
  RETURN jsonb_array_length(p_itens);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_busca_frente(text, text, text, jsonb) IS 'Workflow 70: guarda a busca do Maps da frente por 7 dias (DEC-237).';
REVOKE ALL ON FUNCTION ml.guardar_busca_frente(text, text, text, jsonb) FROM PUBLIC;

-- ---------- O código: quem pode ser pesquisado (trava 68) ----------
-- Da busca, entra como lead só a empresa com o número comercial publicado no Maps e com WhatsApp (ou sem a conferência),
-- num nicho com o teste de legítimo interesse, que não conversou com ela no negócio nos 6 meses, não é a mesma empresa
-- de outro lead ou de alguém do CRM, não está na lista dos que ela não responde nem pediu para sair, e que não foi
-- pesquisada nos últimos 90 dias. p_hmacs: o HMAC de cada número normalizado ({"5511...": "<hmac>"}).
CREATE OR REPLACE FUNCTION ml.leads_da_busca(p_negocio text, p_nicho text, p_cidade text, p_itens jsonb, p_hmacs jsonb,
                                             p_quantos integer DEFAULT 20)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t ml.testes_li; e jsonb; v_num text; v_hmac text; v_motivo text; v_id bigint;
  v_novos bigint[] := '{}'; v_lugares jsonb := '[]'::jsonb; v_fora jsonb := '{}'::jsonb; v_chaves text[]; v_vistas text[] := '{}';
  v_limite integer := LEAST(GREATEST(COALESCE(p_quantos, 20), 1), 60);
BEGIN
  SELECT * INTO t FROM ml.testes_li WHERE nicho = p_nicho;
  IF NOT FOUND OR t.negocio IS DISTINCT FROM p_negocio THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nicho_sem_teste', 'novos', '[]'::jsonb);
  END IF;
  IF jsonb_typeof(p_itens) IS DISTINCT FROM 'array' OR btrim(COALESCE(p_cidade, '')) = '' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'busca_vazia', 'novos', '[]'::jsonb);
  END IF;
  FOR e IN SELECT x FROM jsonb_array_elements(p_itens) x LOOP
    EXIT WHEN cardinality(v_novos) >= v_limite;
    v_num := ml.normalizar_numero(e->>'telefone');
    v_hmac := COALESCE(p_hmacs->>v_num, '');
    v_chaves := array_remove(ARRAY['site:' || ml.dominio_do_site(e->>'site'), 'lugar:' || NULLIF(btrim(e->>'place_id'), '')], NULL);
    v_motivo := CASE
      WHEN v_num IS NULL OR v_num !~ '^55[1-9][1-9][0-9]{8,9}$' THEN 'sem_numero_comercial'
      WHEN (e->>'tem_whatsapp') = 'false' THEN 'sem_whatsapp'
      WHEN v_hmac !~ '^[0-9a-f]{64}$' THEN 'sem_hmac'
      WHEN btrim(COALESCE(e->>'place_id', '')) = '' THEN 'sem_lugar'
      WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_hmac) THEN 'pediu_para_sair'
      WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = v_hmac) THEN 'nao_responder'
      WHEN EXISTS (SELECT 1 FROM ml.leads l WHERE l.numero_hmac = v_hmac OR l.place_id = e->>'place_id') THEN 'ja_pesquisado'
      WHEN ml.no_crm_recente(v_hmac, p_negocio) THEN 'conversou_6_meses'
      WHEN EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.numero_hmac = v_hmac) THEN 'ja_no_crm'
      WHEN ml.empresa_de_fora(v_hmac, v_chaves, v_vistas, p_negocio)
        OR EXISTS (SELECT 1 FROM ml.leads l WHERE l.negocio = p_negocio AND l.site IS NOT NULL
                     AND ('site:' || ml.dominio_do_site(l.site)) = ANY (v_chaves)) THEN 'mesma_empresa'
    END;
    IF v_motivo IS NOT NULL THEN
      v_fora := jsonb_set(v_fora, ARRAY[v_motivo], to_jsonb(COALESCE((v_fora->>v_motivo)::integer, 0) + 1));
      CONTINUE;
    END IF;
    INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, site, buscado_em, teste_versao)
    VALUES (p_negocio, p_nicho, left(btrim(p_cidade), 80), left(COALESCE(NULLIF(btrim(e->>'nome'), ''), 'sem nome'), 120),
            v_num, v_hmac, left(e->>'place_id', 200), CASE WHEN e->>'site' ~ '^https?://' THEN left(e->>'site', 300) END,
            now(), t.versao)
    ON CONFLICT DO NOTHING RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      v_fora := jsonb_set(v_fora, '{ja_pesquisado}', to_jsonb(COALESCE((v_fora->>'ja_pesquisado')::integer, 0) + 1));
      CONTINUE;
    END IF;
    v_novos := v_novos || v_id; v_vistas := v_vistas || v_chaves;
    v_lugares := v_lugares || jsonb_build_array(jsonb_build_object('lead_id', v_id, 'place_id', left(e->>'place_id', 200)));
    v_id := NULL;
  END LOOP;
  -- Os leads desta frente que pararam no meio (há mais de 1 hora): o lugar que não foi lido (a SerpAPI falhou, o 70
  -- parou) é lido de novo, até 3 buscas; o que ficou pronto sem ficha (o teto, a IA parada, o lote que expirou uma vez)
  -- vai de novo à Pesquisadora.
  SELECT v_lugares || COALESCE(jsonb_agg(jsonb_build_object('lead_id', l.id, 'place_id', l.place_id)), '[]'::jsonb) INTO v_lugares
  FROM (SELECT id, place_id FROM ml.leads WHERE negocio = p_negocio AND nicho = p_nicho AND cidade = left(btrim(p_cidade), 80)
          AND estado = 'novo' AND buscas < 3 AND mudou_em < now() - interval '1 hour' AND NOT (id = ANY (v_novos))
        ORDER BY id LIMIT v_limite) l;
  RETURN jsonb_build_object('ok', true, 'novos', to_jsonb(v_novos), 'lugares', v_lugares, 'fora', v_fora,
    'prontos', COALESCE((SELECT jsonb_agg(id ORDER BY id) FROM (SELECT id FROM ml.leads
                           WHERE negocio = p_negocio AND nicho = p_nicho AND cidade = left(btrim(p_cidade), 80)
                             AND estado = 'pronto' AND mudou_em < now() - interval '1 hour' ORDER BY id LIMIT v_limite) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.leads_da_busca(text, text, text, jsonb, jsonb, integer) IS 'Workflow 70: o código que decide quem vira lead (DEC-216, DEC-224, DEC-237, trava 68): número comercial do Maps, nicho com teste, fora dos 6 meses, do CRM, da lista e do opt-out.';
REVOKE ALL ON FUNCTION ml.leads_da_busca(text, text, text, jsonb, jsonb, integer) FROM PUBLIC;

-- ---------- O que o Maps publicou do lugar ----------
-- O 70 manda os pedaços fixos do lugar (a descrição, o tipo, o endereço comercial, o horário, os serviços, o site), já
-- sem avaliação de cliente (podem citar paciente) e sem e-mail ou telefone dentro do texto. Conta a busca (até 3).
CREATE OR REPLACE FUNCTION ml.guardar_dados_lead(p_lead bigint, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads; v_dados jsonb;
BEGIN
  SELECT * INTO l FROM ml.leads WHERE id = p_lead FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  IF l.buscas >= 3 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'tres_buscas'); END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('campo', d->>'campo', 'texto', left(regexp_replace(d->>'texto', '[[:cntrl:]]+', ' ', 'g'), 600))), '[]'::jsonb)
    INTO v_dados
  FROM (SELECT d FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_dados) = 'array' THEN p_dados ELSE '[]'::jsonb END) d
        WHERE d->>'campo' IN ('nome', 'tipo', 'descricao', 'endereco', 'horario', 'servicos', 'site', 'nota')
          AND btrim(COALESCE(d->>'texto', '')) <> ''
          AND d->>'texto' !~* '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}'
          AND d->>'texto' !~ '[0-9]{8,}' AND d->>'texto' !~ '\(?[0-9]{2}\)?[ .-]?9?[0-9]{4}[ .-][0-9]{4}'
        LIMIT 20) s;
  UPDATE ml.leads SET dados = v_dados, buscas = buscas + 1,
         estado = CASE WHEN jsonb_array_length(v_dados) > 0 THEN 'pronto' ELSE 'sem_ficha' END, mudou_em = now()
  WHERE id = p_lead;
  RETURN jsonb_build_object('ok', true, 'pedacos', jsonb_array_length(v_dados));
END
$fn$;
COMMENT ON FUNCTION ml.guardar_dados_lead(bigint, jsonb) IS 'Workflow 70: guarda o que o Maps publicou do lugar (pedaços fixos, sem avaliação, e-mail nem telefone) e conta a busca (até 3, DEC-205).';
REVOKE ALL ON FUNCTION ml.guardar_dados_lead(bigint, jsonb) FROM PUBLIC;

-- Os links que valem na ficha de um lead: o lugar no Maps e o site que a empresa publicou lá.
CREATE OR REPLACE FUNCTION ml.links_do_lead(p_lead bigint)
RETURNS text[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT array_remove(ARRAY['https://www.google.com/maps/place/?q=place_id:' || l.place_id, l.site], NULL)
  FROM ml.leads l WHERE l.id = p_lead;
$fn$;
COMMENT ON FUNCTION ml.links_do_lead(bigint) IS 'Os links que valem num fato da ficha: o lugar no Maps e o site publicado lá (DEC-237).';
REVOKE ALL ON FUNCTION ml.links_do_lead(bigint) FROM PUBLIC;
-- Os leads prontos para a Pesquisadora: o que ela recebe (o nome, o nicho, a cidade, o link do lugar e os pedaços).
CREATE OR REPLACE FUNCTION ml.leads_para_pesquisar(p_leads bigint[])
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('lead_id', l.id, 'nome', l.nome, 'nicho', l.nicho, 'cidade', l.cidade,
           'links', to_jsonb(ml.links_do_lead(l.id)), 'dados', l.dados) ORDER BY l.id), '[]'::jsonb)
  FROM ml.leads l WHERE l.id = ANY (p_leads) AND l.estado = 'pronto';
$fn$;
REVOKE ALL ON FUNCTION ml.leads_para_pesquisar(bigint[]) FROM PUBLIC;

COMMENT ON FUNCTION ml.leads_para_pesquisar(bigint[]) IS 'Workflow 70: os leads prontos, com o que a Pesquisadora recebe (DEC-237).';

-- ---------- A ficha ----------
-- O código confere cada fato antes de gravar (nada inventado, trava 68): o link é um dos do lead, o trecho está no que
-- o Maps publicou (sem diferença de maiúscula e de espaço), sem e-mail, telefone, rede social nem paciente; o fato e o
-- trecho curtos e numa linha; no máximo 10. A data é a da busca, posta pelo código.
CREATE OR REPLACE FUNCTION ml.gravar_ficha_lead(p_lead bigint, p_fatos jsonb, p_modelo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads; v_links text[]; v_fonte text; f jsonb; v_ok jsonb := '[]'::jsonb; v_fora integer := 0;
        v_fato text; v_trecho text; v_link text;
  -- o texto para comparar: minúsculas e um espaço só
BEGIN
  SELECT * INTO l FROM ml.leads WHERE id = p_lead FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  v_links := ml.links_do_lead(p_lead);
  v_fonte := lower(regexp_replace((SELECT string_agg(d->>'texto', ' ') FROM jsonb_array_elements(COALESCE(l.dados, '[]'::jsonb)) d), '\s+', ' ', 'g'));
  FOR f IN SELECT x FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_fatos) = 'array' THEN p_fatos ELSE '[]'::jsonb END) x LOOP
    v_fato := btrim(regexp_replace(COALESCE(f->>'fato', ''), '\s+', ' ', 'g'));
    v_trecho := btrim(regexp_replace(COALESCE(f->>'trecho', ''), '\s+', ' ', 'g'));
    v_link := btrim(COALESCE(f->>'link', ''));
    IF jsonb_array_length(v_ok) >= 10
       OR v_fato = '' OR length(v_fato) > 200 OR length(v_trecho) < 15 OR length(v_trecho) > 300
       OR NOT (v_link = ANY (v_links))
       OR v_fonte IS NULL OR strpos(v_fonte, lower(v_trecho)) = 0
       OR (v_fato || ' ' || v_trecho) ~* '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}'
       OR (v_fato || ' ' || v_trecho) ~ '[0-9]{8,}' OR (v_fato || ' ' || v_trecho) ~ '\(?[0-9]{2}\)?[ .-]?9?[0-9]{4}[ .-][0-9]{4}'
       -- O fato não inventa: cada palavra dele de 5 letras ou mais está no que o Maps publicou.
       OR EXISTS (SELECT 1 FROM regexp_split_to_table(lower(v_fato), '[^[:alpha:]]+') p WHERE length(p) >= 5 AND strpos(v_fonte, p) = 0)
       OR (v_fato || ' ' || v_trecho || ' ' || v_link) ~* '(instagram|facebook|tiktok|linkedin|twitter|x\.com|youtube)'
       OR (v_fato || ' ' || v_trecho) ~* 'pacient'
    THEN
      v_fora := v_fora + 1;
      CONTINUE;
    END IF;
    v_ok := v_ok || jsonb_build_array(jsonb_build_object('fato', v_fato, 'link', v_link, 'trecho', v_trecho,
                                                         'data', to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD')));
  END LOOP;
  INSERT INTO ml.fichas (lead_id, fatos, modelo, vence_em) VALUES (p_lead, v_ok, p_modelo, now() + interval '90 days')
  ON CONFLICT (lead_id) DO UPDATE SET fatos = EXCLUDED.fatos, modelo = EXCLUDED.modelo, feita_em = now(), vence_em = EXCLUDED.vence_em;
  UPDATE ml.leads SET estado = CASE WHEN jsonb_array_length(v_ok) > 0 THEN 'com_ficha' ELSE 'sem_ficha' END, mudou_em = now()
  WHERE id = p_lead;
  RETURN jsonb_build_object('ok', true, 'fatos', jsonb_array_length(v_ok), 'recusados', v_fora);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_ficha_lead(bigint, jsonb, text) IS 'Workflows 70 e 71: grava a ficha do lead só com os fatos que o código aceita (o link do lead, o trecho no que o Maps publicou, sem dado pessoal), até 10 (DEC-237, trava 68).';
REVOKE ALL ON FUNCTION ml.gravar_ficha_lead(bigint, jsonb, text) FROM PUBLIC;

-- A ficha que a Maria lê: os fatos que não venceram, e o registro do art. 37 do lead.
CREATE OR REPLACE FUNCTION ml.ficha_do_lead(p_lead bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('lead_id', l.id, 'nome', l.nome, 'nicho', l.nicho, 'cidade', l.cidade,
           'fatos', CASE WHEN f.vence_em > now() THEN f.fatos ELSE '[]'::jsonb END,
           'registro', jsonb_build_object('origem', l.origem, 'buscado_em', l.buscado_em, 'base_legal', l.base_legal,
                                          'teste_versao', l.teste_versao))
  FROM ml.leads l LEFT JOIN ml.fichas f ON f.lead_id = l.id WHERE l.id = p_lead;
$fn$;
COMMENT ON FUNCTION ml.ficha_do_lead(bigint) IS 'A ficha do lead (os fatos que não venceram) e o registro do art. 37 (DEC-218, DEC-237).';
REVOKE ALL ON FUNCTION ml.ficha_do_lead(bigint) FROM PUBLIC;

-- ---------- O lote do Batch ----------
CREATE OR REPLACE FUNCTION ml.abrir_lote_pesquisa(p_lote_externo text, p_modelo text, p_leads bigint[])
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint;
BEGIN
  INSERT INTO ml.pesquisa_lotes (lote_externo, modelo, leads) VALUES (p_lote_externo, p_modelo, p_leads) RETURNING id INTO v_id;
  UPDATE ml.leads SET estado = 'pesquisando', mudou_em = now() WHERE id = ANY (p_leads) AND estado = 'pronto';
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_lote_pesquisa(text, text, bigint[]) IS 'Workflow 70: anota o lote mandado ao Batch e marca os leads como em pesquisa (DEC-237).';
REVOKE ALL ON FUNCTION ml.abrir_lote_pesquisa(text, text, bigint[]) FROM PUBLIC;

-- O 71: os lotes abertos; o de mais de 25 horas expira, e os leads dele voltam a pronto (uma vez só: o que já voltou
-- uma vez vira falhou).
CREATE OR REPLACE FUNCTION ml.lotes_abertos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM ml.pesquisa_lotes WHERE estado = 'enviado' AND enviado_em < now() - interval '25 hours' FOR UPDATE LOOP
    UPDATE ml.pesquisa_lotes SET estado = 'expirado', fechado_em = now() WHERE id = r.id;
    UPDATE ml.leads l SET estado = CASE WHEN EXISTS (SELECT 1 FROM ml.pesquisa_lotes o WHERE o.id <> r.id AND l.id = ANY (o.leads))
                                        THEN 'falhou' ELSE 'pronto' END, mudou_em = now()
    WHERE l.id = ANY (r.leads) AND l.estado = 'pesquisando';
  END LOOP;
  RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'lote_externo', lote_externo, 'modelo', modelo) ORDER BY id)
                   FROM ml.pesquisa_lotes WHERE estado = 'enviado'), '[]'::jsonb);
END
$fn$;
COMMENT ON FUNCTION ml.lotes_abertos() IS 'Workflow 71: os lotes do Batch que ainda não fecharam; o de mais de 25 horas expira, e os leads voltam a pronto uma vez (DEC-237).';
REVOKE ALL ON FUNCTION ml.lotes_abertos() FROM PUBLIC;

-- O custo de uma resposta do Batch: a metade do preço (DEC-205). O ciclo dos créditos soma a metade dos tokens; o diário
-- guarda os tokens de verdade e o custo pela metade, na operação "batch". Na mesma transação (trava 65).
CREATE OR REPLACE FUNCTION ml.registrar_ia_lote(p_papel text, p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint,
                                                p_resultado text DEFAULT 'ok')
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_preco jsonb; v_custo numeric; v_cambio numeric; r jsonb;
BEGIN
  r := ml.somar_uso(p_modelo, ceil(COALESCE(p_entrada, 0) / 2.0)::bigint, ceil(COALESCE(p_saida, 0) / 2.0)::bigint,
                    ceil(COALESCE(p_cache, 0) / 2.0)::bigint);
  v_preco := (SELECT precos -> p_modelo FROM ml.ia_config WHERE id);
  v_custo := (COALESCE(p_entrada, 0) * (v_preco->>'entrada')::numeric + COALESCE(p_saida, 0) * (v_preco->>'saida')::numeric
            + COALESCE(p_cache, 0) * (v_preco->>'cache_leitura')::numeric) / 1000000 / 2;
  v_custo := COALESCE(v_custo, 0);   -- o modelo sem preço não trava o lote; o gatilho da tabela de modelos já exige o preço
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, resultado, empresa, modelo,
                         tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel), 'batch', p_papel, 'anthropic',
          CASE WHEN p_resultado ~ '^[a-z_]{1,40}$' THEN p_resultado ELSE 'ok' END, 'anthropic', p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), v_custo, v_custo * v_cambio, COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, text) IS 'Workflow 71: o custo de uma resposta do Batch, pela metade do preço, no diário (operação batch) e no ciclo dos créditos (DEC-205, DEC-237, trava 65).';
REVOKE ALL ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, text) FROM PUBLIC;

-- O 71, com o que voltou do Batch: [{lead_id, ok, fatos, entrada, saida, cache}]. Grava a ficha de cada lead do lote
-- (só os do lote), o custo de cada resposta, e fecha o lote; o lead sem resposta boa vira falhou.
CREATE OR REPLACE FUNCTION ml.fechar_lote_pesquisa(p_lote bigint, p_resultados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE lt ml.pesquisa_lotes; x jsonb; v_lead bigint; v_fichas integer := 0; v_falhas integer := 0; v_vistos bigint[] := '{}';
        num CONSTANT text := '^[0-9]{1,12}$';
BEGIN
  SELECT * INTO lt FROM ml.pesquisa_lotes WHERE id = p_lote FOR UPDATE;
  IF NOT FOUND OR lt.estado <> 'enviado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'lote_fechado'); END IF;
  FOR x IN SELECT y FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_resultados) = 'array' THEN p_resultados ELSE '[]'::jsonb END) y LOOP
    v_lead := CASE WHEN x->>'lead_id' ~ '^[0-9]{1,18}$' THEN (x->>'lead_id')::bigint END;
    -- Só os leads do lote, cada um uma vez (uma resposta repetida não cobra duas vezes).
    IF v_lead IS NULL OR NOT (v_lead = ANY (lt.leads)) OR v_lead = ANY (v_vistos) THEN CONTINUE; END IF;
    v_vistos := v_vistos || v_lead;
    IF (x->>'entrada') ~ num THEN
      PERFORM ml.registrar_ia_lote('pesquisadora', lt.modelo, (x->>'entrada')::bigint,
                                   CASE WHEN (x->>'saida') ~ num THEN (x->>'saida')::bigint ELSE 0 END,
                                   CASE WHEN (x->>'cache') ~ num THEN (x->>'cache')::bigint ELSE 0 END,
                                   CASE WHEN (x->>'ok') = 'true' THEN 'ok' ELSE 'falhou' END);
    END IF;
    IF (x->>'ok') = 'true' AND EXISTS (SELECT 1 FROM ml.leads WHERE id = v_lead AND estado = 'pesquisando') THEN
      PERFORM ml.gravar_ficha_lead(v_lead, x->'fatos', lt.modelo);
      v_fichas := v_fichas + 1;
    END IF;
  END LOOP;
  UPDATE ml.leads SET estado = 'falhou', mudou_em = now() WHERE id = ANY (lt.leads) AND estado = 'pesquisando';
  GET DIAGNOSTICS v_falhas = ROW_COUNT;
  UPDATE ml.pesquisa_lotes SET estado = 'fechado', fechado_em = now() WHERE id = p_lote;
  RETURN jsonb_build_object('ok', true, 'fichas', v_fichas, 'falhas', v_falhas);
END
$fn$;
COMMENT ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) IS 'Workflow 71: grava as fichas e o custo do que voltou do Batch e fecha o lote; o lead sem resposta boa vira falhou (DEC-237).';
REVOKE ALL ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) FROM PUBLIC;

-- ---------- A limpeza ----------
CREATE OR REPLACE FUNCTION ml.limpar_leads()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_leads integer; v_fichas integer; v_buscas integer;
BEGIN
  DELETE FROM ml.fichas WHERE vence_em < now();
  GET DIAGNOSTICS v_fichas = ROW_COUNT;
  DELETE FROM ml.leads WHERE criado_em < now() - interval '90 days' AND estado <> 'pesquisando';
  GET DIAGNOSTICS v_leads = ROW_COUNT;
  DELETE FROM ml.buscas_frente WHERE buscada_em < now() - interval '7 days';
  GET DIAGNOSTICS v_buscas = ROW_COUNT;
  DELETE FROM ml.pesquisa_lotes WHERE estado <> 'enviado' AND fechado_em < now() - interval '90 days';
  RETURN jsonb_build_object('leads', v_leads, 'fichas', v_fichas, 'buscas', v_buscas);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_leads() IS 'Workflow 71: apaga o lead de mais de 90 dias, a ficha vencida, a busca de mais de 7 dias e o lote fechado há 90 dias (DEC-237).';
REVOKE ALL ON FUNCTION ml.limpar_leads() FROM PUBLIC;
