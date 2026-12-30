-- 051_crm_base.sql — O CRM dela: a pessoa, a empresa, os tipos, as relações e a linha do tempo.
--
-- Quem usa: os gatilhos (todos os caminhos que gravam contato, mensagem, preço ou bloqueio), o 10, o 54 e o 02.
-- Pode rodar de novo: sim. IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS e as cargas com ON CONFLICT.
-- O que é: a base do CRM (DEC-180 a DEC-192, docs/fluxo/crm.md). Uma pessoa só em todas as missões, ligada sozinha pelo
--   banco na entrada do contato; os tipos numa tabela; a relação de cada pessoa com cada tipo (o funil na venda, a
--   cotação no fornecedor); a linha do tempo; a prospecção nova sem quem conversou nos 6 meses; a limpeza pelos 6 meses
--   da última conversa; o "pare" e o "esquecer" levando o CRM junto.
--   - Tabelas: ml.tipos_crm, ml.empresas, ml.pessoas, ml.relacoes, ml.atividades; ml.contatos.pessoa_id.
--   - Gatilhos: o contato novo acha ou cria a pessoa (nunca para um grupo nem um bloqueado); a mensagem anota a última
--     conversa; o estado do contato move a etapa (sem rebaixar); o preço registrado anota a cotação; o bloqueio apaga o
--     CRM da pessoa; a missão com negócio cria o tipo de venda dele.
--   - ml.comando_criar_missao (a do 049, com isto a mais): a prospecção nova deixa de fora quem conversou com ela no
--     mesmo negócio nos 6 meses e a mesma empresa; liga as empresas pela busca.
--   - ml.esquecer_contato (a do 043) e ml.limpeza_diaria (a do 030), com o CRM.
--   - O que já existe entra no CRM: as pessoas, os interessados e leads, as cotações.
-- Apaga dado: não agora. A limpeza nova apaga, todo dia, o CRM com mais de 6 meses sem conversa (DEC-181).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Os tipos (DEC-191): o que vale para cada um é uma linha, não regra no código.
CREATE TABLE IF NOT EXISTS ml.tipos_crm (
  chave        text        PRIMARY KEY CHECK (chave ~ '^[a-z0-9_]{1,80}$'),
  nome         text        NOT NULL CHECK (length(nome) BETWEEN 1 AND 100),
  negocio      text        UNIQUE CHECK (negocio ~ '^[a-z0-9 _-]{1,60}$'),
  funil        boolean     NOT NULL,
  retornos     boolean     NOT NULL,
  fica_de_fora boolean     NOT NULL,
  criado_em    timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.tipos_crm IS 'Os tipos de contato do CRM (DEC-191): fornecedor, venda de cada negócio e os que o Jean pedir. Um tipo novo é uma linha nova.';
COMMENT ON COLUMN ml.tipos_crm.chave IS 'A chave do tipo: fornecedor, venda_avx, venda_rxsync, venda_<negócio>.';
COMMENT ON COLUMN ml.tipos_crm.nome IS 'Como o tipo aparece ao Jean ("Venda da AVX").';
COMMENT ON COLUMN ml.tipos_crm.negocio IS 'O negócio da venda (o mesmo de ml.missoes.negocio); vazio no fornecedor.';
COMMENT ON COLUMN ml.tipos_crm.funil IS 'Se a relação tem etapas (interessado a ganho): sim na venda, não no fornecedor.';
COMMENT ON COLUMN ml.tipos_crm.retornos IS 'Se ela faz os retornos (DEC-182): sim na venda, não no fornecedor.';
COMMENT ON COLUMN ml.tipos_crm.fica_de_fora IS 'Se quem conversou nos 6 meses fica de fora de uma prospecção nova deste negócio (DEC-181): sim na venda, não no fornecedor.';
COMMENT ON COLUMN ml.tipos_crm.criado_em IS 'Quando o tipo entrou.';
INSERT INTO ml.tipos_crm (chave, nome, negocio, funil, retornos, fica_de_fora) VALUES
  ('fornecedor', 'Fornecedor', NULL, false, false, false),
  ('venda_avx', 'Venda da AVX', 'avx', true, true, true),
  ('venda_rxsync', 'Venda do RXSync', 'rxsync', true, true, true)
ON CONFLICT (chave) DO NOTHING;

-- A empresa (DEC-188): só com certeza (o CNPJ ou a raiz, o site, o lugar da busca, ou o Jean).
CREATE TABLE IF NOT EXISTS ml.empresas (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nome         text        NOT NULL CHECK (length(nome) BETWEEN 1 AND 200),
  cnpj         text        UNIQUE CHECK (cnpj ~ '^[0-9]{14}$'),
  raiz         text        GENERATED ALWAYS AS (left(cnpj, 8)) STORED,
  site_dominio text        UNIQUE CHECK (site_dominio ~ '^[a-z0-9.-]{3,200}$'),
  place_id     text        UNIQUE CHECK (length(place_id) BETWEEN 1 AND 200),
  criada_em    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS empresas_raiz ON ml.empresas (raiz) WHERE raiz IS NOT NULL;
COMMENT ON TABLE  ml.empresas IS 'As empresas do CRM (DEC-188): duas pessoas são a mesma empresa só pelo CNPJ (ou a raiz), o site, o lugar da busca ou o Jean. Sai quando fica sem pessoa.';
COMMENT ON COLUMN ml.empresas.id IS 'O número da empresa.';
COMMENT ON COLUMN ml.empresas.nome IS 'O nome público da empresa (o da busca ou o que o Jean disse).';
COMMENT ON COLUMN ml.empresas.cnpj IS 'O CNPJ, só com os dígitos, quando se sabe.';
COMMENT ON COLUMN ml.empresas.raiz IS 'Os 8 primeiros dígitos do CNPJ: a matriz e as filiais.';
COMMENT ON COLUMN ml.empresas.site_dominio IS 'O domínio do site, sem www (os sites de rede social e de link ficam de fora: não identificam a empresa).';
COMMENT ON COLUMN ml.empresas.place_id IS 'O identificador do lugar no Google Maps, da busca.';
COMMENT ON COLUMN ml.empresas.criada_em IS 'Quando a empresa entrou.';

-- A pessoa (DEC-180): o número, uma só em todas as missões.
CREATE TABLE IF NOT EXISTS ml.pessoas (
  id                   bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  numero_hmac          text        NOT NULL UNIQUE CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  lid_hmac             text        UNIQUE CHECK (lid_hmac ~ '^[0-9a-f]{64}$'),
  nome                 text        NOT NULL CHECK (length(nome) BETWEEN 1 AND 200),
  tipo                 text        NOT NULL CHECK (tipo IN ('empresa', 'pessoa')),
  empresa_id           bigint      REFERENCES ml.empresas ON DELETE SET NULL,
  origem               text        NOT NULL CHECK (length(origem) BETWEEN 1 AND 40),
  origem_detalhe       text        NOT NULL CHECK (length(origem_detalhe) BETWEEN 1 AND 500),
  base_legal           text        NOT NULL CHECK (length(base_legal) BETWEEN 1 AND 500),
  primeira_conversa_em timestamptz,
  ultima_conversa_em   timestamptz,
  criada_em            timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS pessoas_empresa ON ml.pessoas (empresa_id) WHERE empresa_id IS NOT NULL;
COMMENT ON TABLE  ml.pessoas IS 'A pessoa do CRM (DEC-180): o mesmo número (ou o mesmo LID) é sempre a mesma pessoa, em todas as missões e na secretária. Nunca um grupo. Sai no "pare", no "esquecer" e 6 meses depois da última conversa sem relação (DEC-181).';
COMMENT ON COLUMN ml.pessoas.id IS 'O número da pessoa.';
COMMENT ON COLUMN ml.pessoas.numero_hmac IS 'O número embaralhado (trava 1).';
COMMENT ON COLUMN ml.pessoas.lid_hmac IS 'O LID do WhatsApp embaralhado, quando se sabe.';
COMMENT ON COLUMN ml.pessoas.nome IS 'O nome do primeiro contato.';
COMMENT ON COLUMN ml.pessoas.tipo IS 'Empresa ou pessoa (o do contato).';
COMMENT ON COLUMN ml.pessoas.empresa_id IS 'A empresa, só com certeza (DEC-188).';
COMMENT ON COLUMN ml.pessoas.origem IS 'A origem da primeira vez (a do contato).';
COMMENT ON COLUMN ml.pessoas.origem_detalhe IS 'O detalhe da origem da primeira vez.';
COMMENT ON COLUMN ml.pessoas.base_legal IS 'A base legal da primeira vez.';
COMMENT ON COLUMN ml.pessoas.primeira_conversa_em IS 'A primeira mensagem dela que saiu, ou a primeira da pessoa.';
COMMENT ON COLUMN ml.pessoas.ultima_conversa_em IS 'A última conversa, em qualquer missão: conta os 6 meses (DEC-181).';
COMMENT ON COLUMN ml.pessoas.criada_em IS 'Quando a pessoa entrou no CRM.';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS pessoa_id bigint REFERENCES ml.pessoas ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS contatos_pessoa ON ml.contatos (pessoa_id) WHERE pessoa_id IS NOT NULL;
COMMENT ON COLUMN ml.contatos.pessoa_id IS 'A pessoa do CRM, ligada pelo banco na entrada do contato (DEC-180); vazio no grupo, no bloqueado e no esquecido.';

-- A relação (DEC-191): a pessoa num tipo, uma só por tipo. Na venda, a oportunidade com a etapa.
CREATE TABLE IF NOT EXISTS ml.relacoes (
  id                 bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pessoa_id          bigint      NOT NULL REFERENCES ml.pessoas ON DELETE CASCADE,
  tipo               text        NOT NULL REFERENCES ml.tipos_crm,
  etapa              text        CHECK (etapa IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada',
                                                  'negociacao', 'ganho', 'perdido', 'agora_nao')),
  motivo_perda       text        CHECK (motivo_perda IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro',
                                                         'sem_orcamento', 'nao_decide', 'nao_atende', 'pediu_para_sair', 'outro')),
  etapa_por          text        NOT NULL DEFAULT 'ela' CHECK (etapa_por IN ('ela', 'jean')),
  contato_id         bigint      REFERENCES ml.contatos ON DELETE SET NULL,
  missao_origem_id   bigint      REFERENCES ml.missoes,
  ultima_conversa_em timestamptz,
  ultima_resposta_em timestamptz,
  criada_em          timestamptz NOT NULL DEFAULT now(),
  atualizada_em      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (pessoa_id, tipo),
  CHECK (motivo_perda IS NULL OR etapa = 'perdido')
);
COMMENT ON TABLE  ml.relacoes IS 'A relação de uma pessoa com um tipo (DEC-191). Na venda, a oportunidade, que nasce no interessado; no fornecedor, o histórico do que cotou, sem etapa. Sai 6 meses depois da última conversa (DEC-181).';
COMMENT ON COLUMN ml.relacoes.id IS 'O número da relação.';
COMMENT ON COLUMN ml.relacoes.pessoa_id IS 'A pessoa.';
COMMENT ON COLUMN ml.relacoes.tipo IS 'O tipo (ml.tipos_crm).';
COMMENT ON COLUMN ml.relacoes.etapa IS 'A etapa do funil (crm.md, seção 2); vazia no tipo sem funil. A IA nunca rebaixa nem marca ganho.';
COMMENT ON COLUMN ml.relacoes.motivo_perda IS 'O motivo, só na etapa perdido (lista fechada).';
COMMENT ON COLUMN ml.relacoes.etapa_por IS 'Quem moveu a etapa por último: ela ou o Jean. O ganho e a perda dados pelo Jean só mudam por frase dele.';
COMMENT ON COLUMN ml.relacoes.contato_id IS 'O contato da missão onde a conversa continua.';
COMMENT ON COLUMN ml.relacoes.missao_origem_id IS 'A missão de onde a relação veio (a janela dela vale para os retornos, DEC-192).';
COMMENT ON COLUMN ml.relacoes.ultima_conversa_em IS 'A última conversa neste tipo: conta os 6 meses (DEC-181).';
COMMENT ON COLUMN ml.relacoes.ultima_resposta_em IS 'A última mensagem da pessoa neste tipo (a temperatura, DEC-190).';
COMMENT ON COLUMN ml.relacoes.criada_em IS 'Quando a relação nasceu.';
COMMENT ON COLUMN ml.relacoes.atualizada_em IS 'A última mudança de etapa.';

-- A linha do tempo (crm.md, seção 7): o que aconteceu, quando e quem. As mensagens continuam em ml.mensagens.
CREATE TABLE IF NOT EXISTS ml.atividades (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pessoa_id  bigint      NOT NULL REFERENCES ml.pessoas ON DELETE CASCADE,
  relacao_id bigint      REFERENCES ml.relacoes ON DELETE CASCADE,
  missao_id  bigint      REFERENCES ml.missoes,
  quando     timestamptz NOT NULL DEFAULT now(),
  quem       text        NOT NULL CHECK (quem IN ('ela', 'pessoa', 'jean')),
  tipo       text        NOT NULL CHECK (tipo IN ('etapa', 'retorno', 'jean_contou', 'pergunta', 'cotou', 'fim')),
  texto      text        NOT NULL CHECK (length(texto) BETWEEN 1 AND 200)
);
CREATE INDEX IF NOT EXISTS atividades_pessoa ON ml.atividades (pessoa_id, quando);
COMMENT ON TABLE  ml.atividades IS 'A linha do tempo de cada pessoa (crm.md, seção 7): as etapas, os retornos, o que o Jean contou, as perguntas dela, as cotações. Sai com a relação ou com a pessoa.';
COMMENT ON COLUMN ml.atividades.id IS 'O número da linha.';
COMMENT ON COLUMN ml.atividades.pessoa_id IS 'A pessoa.';
COMMENT ON COLUMN ml.atividades.relacao_id IS 'A relação, quando a linha é de uma.';
COMMENT ON COLUMN ml.atividades.missao_id IS 'A missão, quando a linha é de uma.';
COMMENT ON COLUMN ml.atividades.quando IS 'Quando aconteceu.';
COMMENT ON COLUMN ml.atividades.quem IS 'Quem fez: ela, a pessoa ou o Jean.';
COMMENT ON COLUMN ml.atividades.tipo IS 'O que foi: etapa, retorno, jean_contou, pergunta, cotou, fim.';
COMMENT ON COLUMN ml.atividades.texto IS 'O que aconteceu, curto (até 200 letras), sem o texto da conversa.';

-- O tipo de venda de um negócio (DEC-191).
CREATE OR REPLACE FUNCTION ml.tipo_do_negocio(p_negocio text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN COALESCE(btrim(p_negocio), '') = '' THEN NULL
              ELSE 'venda_' || regexp_replace(lower(btrim(p_negocio)), '[^a-z0-9_]', '_', 'g') END
$fn$;
COMMENT ON FUNCTION ml.tipo_do_negocio(text) IS 'A chave do tipo de venda de um negócio (venda_<negócio>), DEC-191.';
REVOKE ALL ON FUNCTION ml.tipo_do_negocio(text) FROM PUBLIC;

-- A prospecção de um negócio novo cria o tipo de venda dele (DEC-191).
CREATE OR REPLACE FUNCTION ml.garantir_tipo(p_negocio text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_neg text := lower(btrim(COALESCE(p_negocio, ''))); v_chave text := ml.tipo_do_negocio(p_negocio);
BEGIN
  IF v_chave IS NULL OR v_neg !~ '^[a-z0-9 _-]{1,60}$' THEN RETURN NULL; END IF;
  INSERT INTO ml.tipos_crm (chave, nome, negocio, funil, retornos, fica_de_fora)
  VALUES (v_chave, left('Venda de ' || v_neg, 100), v_neg, true, true, true)
  ON CONFLICT DO NOTHING;
  RETURN v_chave;
END
$fn$;
COMMENT ON FUNCTION ml.garantir_tipo(text) IS 'Cria o tipo de venda de um negócio, se ainda não existe (DEC-191).';
REVOKE ALL ON FUNCTION ml.garantir_tipo(text) FROM PUBLIC;

-- O tipo de um contato: o orçamento é fornecedor; a prospecção, a venda do negócio; a secretária, a venda do negócio
-- pelo qual a pessoa chegou por indicação (DEC-141), e nenhum no resto.
CREATE OR REPLACE FUNCTION ml.tipo_do_contato(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN mi.papel = 'orcamento' THEN 'fornecedor'
              WHEN mi.papel = 'prospeccao' THEN ml.tipo_do_negocio(mi.negocio)
              WHEN mi.papel = 'secretaria' THEN ml.tipo_do_negocio(k.negocio_interesse) END
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato AND k.tipo <> 'grupo'
$fn$;
COMMENT ON FUNCTION ml.tipo_do_contato(bigint) IS 'O tipo do CRM de um contato (DEC-191): fornecedor, venda do negócio, ou nenhum.';
REVOKE ALL ON FUNCTION ml.tipo_do_contato(bigint) FROM PUBLIC;

-- A pessoa de um número (DEC-180): a mesma pelo número embaralhado ou, sem ele, pelo LID; nunca a de um bloqueado.
CREATE OR REPLACE FUNCTION ml.achar_pessoa(p_hmac text, p_lid text, p_nome text, p_tipo text, p_origem text,
                                           p_detalhe text, p_base text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v bigint;
BEGIN
  IF p_tipo NOT IN ('empresa', 'pessoa') OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) THEN
    RETURN NULL;
  END IF;
  SELECT id INTO v FROM ml.pessoas WHERE numero_hmac = p_hmac;
  IF v IS NULL AND p_lid IS NOT NULL THEN SELECT id INTO v FROM ml.pessoas WHERE lid_hmac = p_lid; END IF;
  IF v IS NULL THEN
    INSERT INTO ml.pessoas (numero_hmac, lid_hmac, nome, tipo, origem, origem_detalhe, base_legal)
    VALUES (p_hmac, CASE WHEN NOT EXISTS (SELECT 1 FROM ml.pessoas x WHERE x.lid_hmac = p_lid) THEN p_lid END,
            left(COALESCE(NULLIF(btrim(p_nome), ''), 'sem nome'), 200), p_tipo, left(COALESCE(p_origem, 'desconhecida'), 40),
            left(COALESCE(NULLIF(p_detalhe, ''), 'sem detalhe'), 500), left(COALESCE(NULLIF(p_base, ''), 'sem base'), 500))
    ON CONFLICT (numero_hmac) DO UPDATE SET numero_hmac = EXCLUDED.numero_hmac
    RETURNING id INTO v;
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.achar_pessoa(text, text, text, text, text, text, text) IS 'A pessoa do CRM de um número: a que já existe (pelo número ou pelo LID) ou uma nova; nenhuma para grupo ou bloqueado (DEC-180, trava 48).';
REVOKE ALL ON FUNCTION ml.achar_pessoa(text, text, text, text, text, text, text) FROM PUBLIC;

-- Gatilho: todo contato novo, em qualquer caminho (missão, secretária, indicação, recado), entra ligado à pessoa.
CREATE OR REPLACE FUNCTION ml.crm_ligar_pessoa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.tipo <> 'grupo' AND NEW.esquecido_em IS NULL THEN
    NEW.pessoa_id := ml.achar_pessoa(NEW.numero_hmac, NEW.lid_hmac, NEW.nome, NEW.tipo, NEW.origem, NEW.origem_detalhe, NEW.base_legal);
  ELSE
    NEW.pessoa_id := NULL;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.crm_ligar_pessoa() IS 'Gatilho da ml.contatos: o contato novo entra ligado à pessoa do mesmo número, sem pessoa repetida (DEC-180, trava 48).';
DROP TRIGGER IF EXISTS crm_ligar_pessoa ON ml.contatos;
CREATE TRIGGER crm_ligar_pessoa BEFORE INSERT ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_ligar_pessoa();

-- Gatilho: o LID que se descobre depois (DEC-120) passa à pessoa.
CREATE OR REPLACE FUNCTION ml.crm_lid()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.pessoa_id IS NOT NULL AND NEW.lid_hmac IS NOT NULL THEN
    UPDATE ml.pessoas p SET lid_hmac = NEW.lid_hmac
    WHERE p.id = NEW.pessoa_id AND p.lid_hmac IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.pessoas x WHERE x.lid_hmac = NEW.lid_hmac);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_lid() IS 'Gatilho da ml.contatos: o LID descoberto depois vai para a pessoa (DEC-180).';
DROP TRIGGER IF EXISTS crm_lid ON ml.contatos;
CREATE TRIGGER crm_lid AFTER UPDATE OF lid_hmac ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_lid();

-- A ordem das etapas: a IA só move para a frente (DEC-104); o perdido e o "agora não" ficam fora da ordem.
CREATE OR REPLACE FUNCTION ml.ordem_da_etapa(p_etapa text)
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_etapa WHEN 'interessado' THEN 1 WHEN 'lead' THEN 2 WHEN 'reuniao_marcada' THEN 3 WHEN 'reuniao_feita' THEN 4
                      WHEN 'proposta_enviada' THEN 5 WHEN 'negociacao' THEN 6 WHEN 'ganho' THEN 7 ELSE 0 END
$fn$;
COMMENT ON FUNCTION ml.ordem_da_etapa(text) IS 'A ordem das etapas do funil (1 interessado a 7 ganho; 0 o perdido e o agora não).';
REVOKE ALL ON FUNCTION ml.ordem_da_etapa(text) FROM PUBLIC;

-- O que a conversa faz na etapa (crm.md, seção 2): a relação nasce no interessado; o lead sobe; o "não tenho
-- interesse" e o "não atende" só perdem o interessado (o lead é do Jean, DEC-104); o ganho e o que o Jean decidiu não
-- mudam por ela. Devolve a relação, se mudou.
CREATE OR REPLACE FUNCTION ml.mover_etapa_pela_conversa(p_contato bigint, p_estado text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; r ml.relacoes; v_tipo text; v_etapa text; v_motivo text; v_rel bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN NULL; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NULL OR NOT COALESCE((SELECT funil FROM ml.tipos_crm WHERE chave = v_tipo), false) THEN RETURN NULL; END IF;
  v_etapa := CASE p_estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead'
                           WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido' END;
  v_motivo := CASE p_estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END;
  IF v_etapa IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etapa = 'perdido' THEN RETURN NULL; END IF;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em)
    VALUES (k.pessoa_id, v_tipo, v_etapa, k.id, k.missao_id, now()) RETURNING id INTO v_rel;
  ELSE
    -- O ganho e o que o Jean decidiu (o perdido, o "agora não") só mudam por frase dele.
    IF r.etapa = 'ganho' OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN RETURN NULL; END IF;
    IF v_etapa = 'perdido' THEN
      IF NOT (r.etapa IN ('interessado', 'agora_nao')) THEN RETURN NULL; END IF;
    ELSIF NOT (r.etapa IN ('perdido', 'agora_nao') OR ml.ordem_da_etapa(r.etapa) < ml.ordem_da_etapa(v_etapa)) THEN
      RETURN NULL;
    END IF;
    UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'ela', contato_id = k.id,
      missao_origem_id = k.missao_id, atualizada_em = now()
    WHERE id = r.id;
    v_rel := r.id;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa',
          'Etapa: ' || replace(v_etapa, '_', ' ') || COALESCE(' (' || replace(v_motivo, '_', ' ') || ')', '') || ', pela conversa');
  RETURN v_rel;
END
$fn$;
COMMENT ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) IS 'O estado da conversa move a etapa da relação: nasce no interessado, só para a frente, sem rebaixar o lead nem mexer no ganho e no que o Jean decidiu (crm.md, seção 2; trava 50).';
REVOKE ALL ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_etapa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado IS DISTINCT FROM OLD.estado THEN PERFORM ml.mover_etapa_pela_conversa(NEW.id, NEW.estado); END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_etapa() IS 'Gatilho da ml.contatos: o estado novo da conversa move a etapa (ml.mover_etapa_pela_conversa).';
DROP TRIGGER IF EXISTS crm_etapa ON ml.contatos;
CREATE TRIGGER crm_etapa AFTER UPDATE OF estado ON ml.contatos FOR EACH ROW EXECUTE FUNCTION ml.crm_etapa();

-- Gatilho: a mensagem da pessoa que chega e a dela que sai anotam a última conversa da pessoa e da relação (DEC-181).
-- O contato que perdeu a pessoa (a limpeza) volta a ter uma; o esquecido e o grupo, nunca.
CREATE OR REPLACE FUNCTION ml.crm_conversa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_p bigint; v_quando timestamptz := now(); v_tipo text;
BEGIN
  IF NEW.contato_id IS NULL THEN RETURN NULL; END IF;
  IF NOT ((TG_OP = 'INSERT' AND NEW.direcao = 'entrada')
          OR (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada'))) THEN
    RETURN NULL;
  END IF;
  IF NEW.direcao = 'saida' THEN v_quando := COALESCE(NEW.enviada_em, now()); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  IF NOT FOUND OR k.tipo = 'grupo' OR k.esquecido_em IS NOT NULL THEN RETURN NULL; END IF;
  v_p := k.pessoa_id;
  IF v_p IS NULL THEN
    v_p := ml.achar_pessoa(k.numero_hmac, k.lid_hmac, k.nome, k.tipo, k.origem, k.origem_detalhe, k.base_legal);
    IF v_p IS NULL THEN RETURN NULL; END IF;
    UPDATE ml.contatos SET pessoa_id = v_p WHERE id = k.id;
  END IF;
  UPDATE ml.pessoas SET primeira_conversa_em = COALESCE(primeira_conversa_em, v_quando),
    ultima_conversa_em = GREATEST(COALESCE(ultima_conversa_em, v_quando), v_quando)
  WHERE id = v_p;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NOT NULL THEN
    UPDATE ml.relacoes SET ultima_conversa_em = GREATEST(COALESCE(ultima_conversa_em, v_quando), v_quando),
      ultima_resposta_em = CASE WHEN NEW.direcao = 'entrada' THEN v_quando ELSE ultima_resposta_em END
    WHERE pessoa_id = v_p AND tipo = v_tipo;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_conversa() IS 'Gatilho da ml.mensagens: a mensagem que chega e a que sai anotam a última conversa da pessoa e da relação, que contam os 6 meses (DEC-181).';
DROP TRIGGER IF EXISTS crm_conversa ON ml.mensagens;
CREATE TRIGGER crm_conversa AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.crm_conversa();

-- A cotação do fornecedor (DEC-191): o que ele cotou entra na linha do tempo, uma vez por valor, sem o texto da conversa.
CREATE OR REPLACE FUNCTION ml.anotar_cotacao(p_contato bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.campos_extraidos; v_rel bigint; v_texto text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO c FROM ml.campos_extraidos WHERE contato_id = p_contato;
  IF k.pessoa_id IS NULL OR c.preco IS NULL OR ml.tipo_do_contato(k.id) IS DISTINCT FROM 'fornecedor' THEN RETURN NULL; END IF;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, missao_origem_id, ultima_conversa_em)
  VALUES (k.pessoa_id, 'fornecedor', k.id, k.missao_id, now())
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET contato_id = EXCLUDED.contato_id, missao_origem_id = EXCLUDED.missao_origem_id
  RETURNING id INTO v_rel;
  v_texto := left('Cotou R$ ' || replace(to_char(c.preco, 'FM999999999990.00'), '.', ',')
                  || COALESCE(', prazo ' || to_char(c.prazo, 'DD/MM/YYYY'), '')
                  || COALESCE(', frete ' || replace(c.frete, '_', ' '), '')
                  || CASE WHEN c.fora_do_pedido IS NOT NULL THEN ', fora do pedido' ELSE '' END
                  || ', na missão ' || k.missao_id, 200);
  IF NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = v_rel AND a.missao_id = k.missao_id
                   AND a.tipo = 'cotou' AND a.texto = v_texto) THEN
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (k.pessoa_id, v_rel, k.missao_id, 'pessoa', 'cotou', v_texto);
  END IF;
  RETURN v_rel;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_cotacao(bigint) IS 'O preço registrado de um fornecedor (DEC-175) entra no histórico dele no CRM: o preço, o prazo e o frete, uma vez por valor (DEC-191).';
REVOKE ALL ON FUNCTION ml.anotar_cotacao(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_cotou()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.preco IS NOT NULL AND (TG_OP = 'INSERT' OR (NEW.preco, NEW.prazo, NEW.frete) IS DISTINCT FROM (OLD.preco, OLD.prazo, OLD.frete)) THEN
    PERFORM ml.anotar_cotacao(NEW.contato_id);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_cotou() IS 'Gatilho da ml.campos_extraidos: o preço registrado anota a cotação (ml.anotar_cotacao).';
DROP TRIGGER IF EXISTS crm_cotou ON ml.campos_extraidos;
CREATE TRIGGER crm_cotou AFTER INSERT OR UPDATE ON ml.campos_extraidos FOR EACH ROW EXECUTE FUNCTION ml.crm_cotou();

-- Gatilho: o "pare" tira o CRM da pessoa na hora (DEC-181); o bloqueio fica, só com o número embaralhado (trava 1).
CREATE OR REPLACE FUNCTION ml.crm_pare()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- Também a pessoa ligada a um contato deste número pelo LID.
  DELETE FROM ml.pessoas WHERE numero_hmac = NEW.numero_hmac
    OR id IN (SELECT pessoa_id FROM ml.contatos WHERE numero_hmac = NEW.numero_hmac AND pessoa_id IS NOT NULL);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_pare() IS 'Gatilho da ml.bloqueios: o "pare" apaga na hora a pessoa, as relações e a linha do tempo (DEC-181, trava 49).';
DROP TRIGGER IF EXISTS crm_pare ON ml.bloqueios;
CREATE TRIGGER crm_pare AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.crm_pare();

-- Gatilho: a missão com um negócio cria o tipo de venda dele (DEC-191).
CREATE OR REPLACE FUNCTION ml.crm_tipo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.negocio IS NOT NULL THEN PERFORM ml.garantir_tipo(NEW.negocio); END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_tipo() IS 'Gatilho da ml.missoes: o negócio novo ganha o tipo de venda dele (DEC-191).';
DROP TRIGGER IF EXISTS crm_tipo ON ml.missoes;
CREATE TRIGGER crm_tipo AFTER INSERT OR UPDATE OF negocio ON ml.missoes FOR EACH ROW EXECUTE FUNCTION ml.crm_tipo();

-- O domínio do site que identifica a empresa (DEC-188): sem www; os sites de rede social, de link e de agenda não
-- identificam (muitas empresas no mesmo domínio).
CREATE OR REPLACE FUNCTION ml.dominio_do_site(p_site text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN d IS NULL OR d !~ '^[a-z0-9.-]{3,200}$' OR d !~ '\.'
                   OR d ~ '(^|\.)(instagram\.com|facebook\.com|fb\.com|wa\.me|whatsapp\.com|linktr\.ee|linkr\.bio|bio\.link|google\.com|goo\.gl|g\.page|business\.site|youtube\.com|tiktok\.com|linkedin\.com|twitter\.com|x\.com|bit\.ly|ifood\.com\.br|doctoralia\.com\.br|booksy\.com|calendly\.com|wixsite\.com|negocio\.site|beacons\.ai|taplink\.cc|my\.canva\.site)$'
              THEN NULL ELSE d END
  FROM (SELECT NULLIF(regexp_replace(regexp_replace(regexp_replace(lower(btrim(COALESCE(p_site, ''))),
          '^[a-z]+://', ''), '^www\.', ''), '[/:?#].*$', ''), '') AS d) x
$fn$;
COMMENT ON FUNCTION ml.dominio_do_site(text) IS 'O domínio de um site, sem www, ou nada quando é rede social, link ou agenda (não identifica a empresa, DEC-188).';
REVOKE ALL ON FUNCTION ml.dominio_do_site(text) FROM PUBLIC;

-- O que a busca diz da empresa de um número (o site e o lugar), quando a prospecção veio de uma busca de até 7 dias.
CREATE OR REPLACE FUNCTION ml.chaves_da_empresa(p_briefing jsonb, p_numero text)
RETURNS text[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT array_remove(ARRAY['site:' || ml.dominio_do_site(e->>'site'), 'lugar:' || NULLIF(btrim(e->>'place_id'), '')], NULL)
    FROM ml.buscas b, jsonb_array_elements(b.itens) e
    WHERE COALESCE(p_briefing->>'busca_id', '') ~ '^[0-9]{1,18}$' AND b.id = (p_briefing->>'busca_id')::bigint
      AND ml.normalizar_numero(e->>'telefone') = ml.normalizar_numero(p_numero)
    LIMIT 1), '{}')
$fn$;
COMMENT ON FUNCTION ml.chaves_da_empresa(jsonb, text) IS 'As chaves certas da empresa de um número, pela busca da prospecção: site:<domínio> e lugar:<place_id> (DEC-188).';
REVOKE ALL ON FUNCTION ml.chaves_da_empresa(jsonb, text) FROM PUBLIC;

-- Quem conversou com ela num negócio nos últimos 6 meses (DEC-181): a mensagem dela que saiu ou a da pessoa, numa
-- prospecção do negócio ou na secretária por indicação a ele, ou uma relação de venda do negócio com conversa nos 6
-- meses. Só nos tipos que ficam de fora (DEC-191).
CREATE OR REPLACE FUNCTION ml.no_crm_recente(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(btrim(p_negocio), '') <> ''
     AND COALESCE((SELECT t.fica_de_fora FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_negocio(p_negocio)), true)
     AND (EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                  WHERE k.numero_hmac = p_hmac
                    AND ((mi.papel = 'prospeccao' AND mi.negocio = lower(btrim(p_negocio)))
                         OR (mi.papel = 'secretaria' AND k.negocio_interesse = lower(btrim(p_negocio))))
                    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id
                                  AND (m.direcao = 'entrada' OR m.estado = 'enviada')
                                  AND COALESCE(m.enviada_em, m.criada_em) > now() - interval '6 months'))
          OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.pessoas p ON p.id = r.pessoa_id
                     WHERE p.numero_hmac = p_hmac AND r.tipo = ml.tipo_do_negocio(p_negocio)
                       AND COALESCE(r.ultima_conversa_em, r.criada_em) > now() - interval '6 months'))
$fn$;
COMMENT ON FUNCTION ml.no_crm_recente(text, text) IS 'Se o número conversou com ela no negócio nos últimos 6 meses: fica de fora de uma prospecção nova dele (DEC-181, trava 51).';
REVOKE ALL ON FUNCTION ml.no_crm_recente(text, text) FROM PUBLIC;

-- A mesma empresa fica de fora (DEC-188): a de outro número já aceito nesta prospecção (as mesmas chaves), ou uma
-- empresa certa em que alguém conversou com ela no negócio nos 6 meses.
CREATE OR REPLACE FUNCTION ml.empresa_de_fora(p_hmac text, p_chaves text[], p_vistas text[], p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_chaves && p_vistas, false)
      OR EXISTS (SELECT 1 FROM ml.empresas e JOIN ml.pessoas p ON p.empresa_id = e.id
                 WHERE (('site:' || e.site_dominio) = ANY (p_chaves) OR ('lugar:' || e.place_id) = ANY (p_chaves)
                        OR e.id = (SELECT x.empresa_id FROM ml.pessoas x WHERE x.numero_hmac = p_hmac))
                   AND p.numero_hmac <> p_hmac AND ml.no_crm_recente(p.numero_hmac, p_negocio))
$fn$;
COMMENT ON FUNCTION ml.empresa_de_fora(text, text[], text[], text) IS 'Se o número é da mesma empresa de outro desta prospecção, ou de uma empresa com conversa no negócio nos 6 meses (DEC-188, trava 51).';
REVOKE ALL ON FUNCTION ml.empresa_de_fora(text, text[], text[], text) FROM PUBLIC;

-- Liga as pessoas de uma prospecção nova às empresas, pela busca (o site e o lugar): só com certeza (DEC-188).
CREATE OR REPLACE FUNCTION ml.ligar_empresas_da_busca(p_briefing jsonb, p_missao bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k record; e jsonb; v_dom text; v_lugar text; v_emp bigint; n integer := 0;
BEGIN
  IF COALESCE(p_briefing->>'busca_id', '') !~ '^[0-9]{1,18}$' THEN RETURN 0; END IF;
  FOR k IN SELECT c.id, c.numero, c.pessoa_id FROM ml.contatos c WHERE c.missao_id = p_missao AND c.pessoa_id IS NOT NULL LOOP
    SELECT x INTO e FROM ml.buscas b, jsonb_array_elements(b.itens) x
    WHERE b.id = (p_briefing->>'busca_id')::bigint AND ml.normalizar_numero(x->>'telefone') = k.numero LIMIT 1;
    CONTINUE WHEN e IS NULL;
    v_dom := ml.dominio_do_site(e->>'site');
    v_lugar := NULLIF(left(btrim(COALESCE(e->>'place_id', '')), 200), '');
    CONTINUE WHEN v_dom IS NULL AND v_lugar IS NULL;
    SELECT id INTO v_emp FROM ml.empresas WHERE site_dominio = v_dom OR place_id = v_lugar ORDER BY id LIMIT 1;
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome, site_dominio, place_id)
      VALUES (left(COALESCE(NULLIF(btrim(e->>'nome'), ''), 'sem nome'), 200), v_dom, v_lugar) RETURNING id INTO v_emp;
    ELSE
      UPDATE ml.empresas SET site_dominio = COALESCE(site_dominio, v_dom)
      WHERE id = v_emp AND site_dominio IS NULL AND NOT EXISTS (SELECT 1 FROM ml.empresas x WHERE x.site_dominio = v_dom);
      UPDATE ml.empresas SET place_id = COALESCE(place_id, v_lugar)
      WHERE id = v_emp AND place_id IS NULL AND NOT EXISTS (SELECT 1 FROM ml.empresas x WHERE x.place_id = v_lugar);
    END IF;
    UPDATE ml.pessoas SET empresa_id = v_emp WHERE id = k.pessoa_id AND empresa_id IS NULL;
    n := n + 1;
    v_emp := NULL;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.ligar_empresas_da_busca(jsonb, bigint) IS 'As pessoas de uma prospecção que veio de uma busca ficam ligadas à empresa pelo site ou pelo lugar (DEC-188).';
REVOKE ALL ON FUNCTION ml.ligar_empresas_da_busca(jsonb, bigint) FROM PUBLIC;

-- O que já existe entra no CRM: os tipos dos negócios, as pessoas (fora o grupo, o bloqueado, o esquecido e o
-- apagado), os interessados e os leads (da prospecção e da indicação), as cotações.
DO $carga$
BEGIN
  PERFORM ml.garantir_tipo(negocio) FROM (SELECT DISTINCT negocio FROM ml.missoes WHERE negocio IS NOT NULL) x;
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal, primeira_conversa_em, ultima_conversa_em)
  SELECT DISTINCT ON (k.numero_hmac) k.numero_hmac, k.nome, k.tipo, k.origem, k.origem_detalhe, k.base_legal,
    (SELECT min(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id
     WHERE x.numero_hmac = k.numero_hmac AND (m.direcao = 'entrada' OR m.estado = 'enviada')),
    (SELECT max(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id
     WHERE x.numero_hmac = k.numero_hmac AND (m.direcao = 'entrada' OR m.estado = 'enviada'))
  FROM ml.contatos k
  WHERE k.tipo <> 'grupo' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
  ORDER BY k.numero_hmac, k.id
  ON CONFLICT (numero_hmac) DO NOTHING;
  -- Um LID fica com um número só: dois números com o mesmo LID (troca de aparelho) não quebram a carga.
  UPDATE ml.pessoas p SET lid_hmac = x.lid_hmac
  FROM (SELECT DISTINCT ON (y.lid_hmac) y.numero_hmac, y.lid_hmac
        FROM (SELECT DISTINCT ON (numero_hmac) numero_hmac, lid_hmac, id FROM ml.contatos WHERE lid_hmac IS NOT NULL
              ORDER BY numero_hmac, id DESC) y
        ORDER BY y.lid_hmac, y.id DESC) x
  WHERE x.numero_hmac = p.numero_hmac AND p.lid_hmac IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.pessoas y WHERE y.lid_hmac = x.lid_hmac);
  UPDATE ml.contatos k SET pessoa_id = p.id FROM ml.pessoas p
  WHERE p.numero_hmac = k.numero_hmac AND k.pessoa_id IS NULL AND k.tipo <> 'grupo' AND k.esquecido_em IS NULL
    AND k.apagado_em IS NULL;
  PERFORM ml.mover_etapa_pela_conversa(k.id, k.estado)
  FROM (SELECT k.id, k.estado FROM ml.contatos k
        WHERE k.pessoa_id IS NOT NULL AND k.estado IN ('interessado', 'lead') ORDER BY k.id) k;
  PERFORM ml.anotar_cotacao(c.contato_id) FROM ml.campos_extraidos c WHERE c.preco IS NOT NULL;
  -- A última conversa das relações que entraram agora é a da pessoa, não a hora da carga.
  UPDATE ml.relacoes r SET ultima_conversa_em = p.ultima_conversa_em FROM ml.pessoas p
  WHERE p.id = r.pessoa_id AND p.ultima_conversa_em IS NOT NULL AND r.ultima_conversa_em > p.ultima_conversa_em;
  -- A última mensagem da pessoa (a temperatura, DEC-190).
  UPDATE ml.relacoes r SET ultima_resposta_em = x.em
  FROM (SELECT k.pessoa_id, max(m.criada_em) AS em FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
        WHERE m.direcao = 'entrada' AND k.pessoa_id IS NOT NULL GROUP BY k.pessoa_id) x
  WHERE x.pessoa_id = r.pessoa_id AND r.ultima_resposta_em IS NULL;
END
$carga$;

-- A mesma ml.comando_criar_missao do 049, com quem conversou nos 6 meses e a mesma empresa de fora, e as empresas
-- ligadas pela busca (DEC-181, DEC-188).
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
  v_emp  text[] := '{}';
  v_chv  text[];
  v_neg  text := lower(btrim(COALESCE(p_briefing->>'negocio', '')));
BEGIN
  -- A secretária (DEC-110): uma missão sempre aberta, sem contatos nem mensagem; só uma de cada vez.
  IF p_briefing->>'papel' = 'secretaria' AND NOT (p_briefing ? 'origem') THEN
    -- Contatos ou mensagem não entram: ela não procura ninguém (trava 39).
    IF jsonb_array_length(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) > 0
       OR COALESCE(btrim(p_mensagem), '') <> '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'secretaria_sem_contatos');
    END IF;
    RETURN ml.criar_secretaria(p_briefing);
  END IF;
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  -- O recado avulso do Jean a um número novo (DEC-125): o contato entra na secretária, com a origem "indicação do
  -- Jean", e o recado segue como o recado a quem escreveu (o lote liberado, a resposta atendida pela secretária).
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.preparar_recado_avulso(p_contatos);
    IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
    p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
    p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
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
  IF v_papel NOT IN ('orcamento', 'prospeccao', 'secretaria') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  -- Na secretária, só o recado do Jean a quem escreveu (DEC-114: a resposta depois que ele marcou o horário no
  -- Projeto, por exemplo); a rodada nova não existe, porque ela não procura ninguém.
  IF v_papel = 'secretaria' AND (NOT (p_briefing ? 'origem') OR COALESCE(p_briefing->>'tipo_lote', '') <> 'recado') THEN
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
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      v_mot := CASE
        WHEN ml.normalizar_numero(c->>'numero') IS NULL OR COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
        WHEN (c->>'numero_hmac') = ANY (v_vis) THEN 'numero_repetido'
        WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN 'bloqueado'
        WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN 'nao_responder'
        WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN 'ja_em_missao_ativa'
        WHEN EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                       AND s.negocio = lower(btrim(COALESCE(p_briefing->>'negocio', ''))) AND s.ate > now()) THEN 'sem_interesse_recente'
        -- Quem conversou com ela neste negócio nos 6 meses, e a mesma empresa (DEC-181, DEC-188, trava 51).
        WHEN ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN 'no_crm_recente'
        WHEN ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN 'mesma_empresa'
        WHEN COALESCE(c->>'origem', '') <> 'indicacao_jean'
             AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN 'numero_de_conversa'
      END;
      IF v_mot IS NULL THEN
        v_ok := v_ok || jsonb_build_array(c);
        v_vis := v_vis || (c->>'numero_hmac');
        v_emp := v_emp || v_chv;
      ELSE
        v_pul := v_pul || jsonb_build_object('posicao', i, 'motivo', v_mot);
      END IF;
      i := i + 1;
    END LOOP;
    i := 0;
    IF jsonb_array_length(v_ok) = 0 THEN
      -- Todos recusados: a busca anda do mesmo jeito, para "as próximas" não oferecerem a mesma janela de novo (DEC-167).
      IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_pul);
    END IF;
    p_contatos := v_ok;
  END IF;
  -- A rodada nova de uma prospecção (iniciativa dela): nunca para quem disse não (DEC-103). A mensagem não precisa
  -- dizer como sair (DEC-177).
  IF v_papel = 'prospeccao' AND p_briefing ? 'origem' AND p_briefing->>'tipo_lote' = 'retomada' THEN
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
    -- Sem o manual do negócio (manuais/negocio_<nome>.md, publicado no Merge), ela ficaria sem fatos e sem preço:
    -- recusa, e o Projeto diz ao Jean que falta o manual, que entra por PR (DEC-164).
    IF ml.ler_manual('negocio_' || regexp_replace(lower(btrim(p_briefing->>'negocio')), '[^a-z0-9_]', '_', 'g')) IS NULL THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'sem_manual');
    END IF;
    -- Quem disse "não tenho interesse" a este negócio nos últimos 6 meses não entra (DEC-103).
    -- E quem conversou com ela neste negócio nos 6 meses, ou é da mesma empresa de alguém assim ou de outro desta
    -- prospecção (DEC-181, DEC-188, trava 51).
    DELETE FROM ml.sem_interesse WHERE ate < now();
    v_emp := '{}';
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      IF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                   AND s.negocio = lower(btrim(p_briefing->>'negocio'))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      ELSIF ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'no_crm_recente');
      ELSIF ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'mesma_empresa');
      END IF;
      v_emp := v_emp || v_chv;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  -- Quem só está ativo na secretária, sem nada para sair, pode entrar num orçamento ou numa prospecção: o contato da
  -- secretária fica inativo antes (DEC-110), e reabre se a pessoa voltar a escrever depois.
  IF jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = false
    FROM ml.missoes mi
    WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
      AND k.numero_hmac IN (SELECT e->>'numero_hmac' FROM jsonb_array_elements(p_contatos) e WHERE e ? 'numero_hmac')
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.estado = 'na_fila');
  END IF;
  -- O recado do Jean a quem escreveu à secretária reabre o contato que ficou inativo pelos 7 dias (DEC-114), como quando
  -- a pessoa volta a escrever: só o contato daquela secretária, que não pediu para sair e não está noutra missão aberta.
  IF v_papel = 'secretaria' AND jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = true
    WHERE k.missao_id = (p_briefing->>'origem')::bigint AND NOT k.ativo AND k.estado <> 'saiu' AND k.apagado_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado <> 'encerrada')
      AND k.id IN (SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo);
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
  -- As pessoas da prospecção que veio de uma busca ficam ligadas à empresa, pelo site ou pelo lugar (DEC-188).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.ligar_empresas_da_busca(p_briefing, v_mis); END IF;
  -- O apelido (o nome da missão nos avisos, DEC-106) e, na prospecção, o negócio, o ritmo e o roteiro (DEC-104, DEC-105).
  IF NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET papel = v_papel, apelido = NULLIF(left(btrim(p_briefing->>'apelido'), 120), ''),
      negocio = CASE WHEN v_papel = 'prospeccao' THEN lower(btrim(p_briefing->>'negocio')) END,
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END
    WHERE id = v_mis;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), 'o Jean, que cuida pessoalmente da implantação')
    WHERE id = v_mis AND NOT ('o Jean, que cuida pessoalmente da implantação' = ANY (COALESCE(pode_dizer, '{}')));
  END IF;
  -- O roteiro entra só com a prospecção nova: a versão nova vale para as próximas empresas (DEC-105).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND jsonb_typeof(p_briefing->'roteiro') = 'object' THEN
    v_rot := ml.guardar_roteiro(v_mis, p_briefing->'roteiro', p_mensagem);
    UPDATE ml.missoes SET roteiro_id = v_rot WHERE id = v_mis;
  END IF;
  -- A prospecção que veio de uma busca pelo WhatsApp (DEC-109): a busca lembra até onde foi, e "as próximas" começam
  -- dali (DEC-167). Só anda para a frente, e só quando a missão abriu.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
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
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;

-- A mesma ml.esquecer_contato do 043, com o CRM da pessoa (DEC-181).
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
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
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
  -- A missão que ficou sem ninguém (fora a secretária, que não encerra) termina.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND mi.estado <> 'encerrada'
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
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181).';
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;

-- A mesma ml.limpeza_diaria do 030, com os 6 meses da última conversa e o CRM (DEC-181).
CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_limite  timestamptz := now() - interval '6 months';
  v_textos  integer; v_campos integer; v_contatos integer; v_pessoas integer; v_ordens integer; v_citados integer; v_fechados integer;
  v_relacoes integer; v_crm integer;
BEGIN
  -- Na secretária, o contato fica ativo 7 dias depois da última mensagem; depois, o número fica livre para outra missão
  -- (DEC-110). Os recados saem em 6 meses, como as conversas.
  UPDATE ml.contatos k SET ativo = false
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id
                    AND (m.criada_em > now() - interval '7 days' OR m.estado = 'na_fila'));
  DELETE FROM ml.recados WHERE criado_em < now() - interval '6 months';
  -- A secretária não encerra: as conversas dela saem pela idade de cada mensagem (6 meses, trava 19), e quem não
  -- escreve há 6 meses sai por inteiro (é sempre pessoa física).
  UPDATE ml.mensagens m SET texto = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND m.criada_em < v_limite AND m.texto IS NOT NULL;
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  -- O que a IA anotou desses contatos sai antes deles (sem isto, a chave estrangeira derrubava a limpeza inteira, DEC-145).
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi WHERE c.contato_id = k.id AND k.missao_id = mi.id
    AND mi.papel = 'secretaria' AND NOT k.ativo AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND mi.papel = 'secretaria' AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id);
  -- A busca de empresas pelo WhatsApp sai em 7 dias (trava 38, DEC-109).
  DELETE FROM ml.buscas WHERE criada_em < now() - interval '7 days';
  v_fechados := ml.fechar_encerradas();
  -- O que o Jean mandou esquecer e esperava só o agradecimento sair (DEC-142).
  PERFORM ml.terminar_esquecimentos();
  -- Os 6 meses contam da última conversa do contato (DEC-181): a conversa que continua depois da missão segura o
  -- texto, o combinado e o número até 6 meses depois dela.
  UPDATE ml.mensagens m SET texto = NULL
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND mi.encerrada_em < v_limite AND m.texto IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_textos = ROW_COUNT;
  DELETE FROM ml.campos_extraidos c USING ml.contatos k, ml.missoes mi
  WHERE c.contato_id = k.id AND k.missao_id = mi.id AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_campos = ROW_COUNT;
  -- O parecer inteiro sai do texto (pode ter o nome de uma pessoa física): fica só que houve um parecer.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado pelos 6 meses (DEC-025).' FROM ml.missoes mi
  WHERE p.missao_id = mi.id AND mi.encerrada_em < v_limite AND p.texto <> 'Parecer apagado pelos 6 meses (DEC-025).';
  -- Pessoa física sai por inteiro (menos o bloqueio, que é outra tabela); empresa e grupo ficam só com o nome.
  UPDATE ml.mensagens m SET contato_id = NULL FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE m.contato_id = k.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  DELETE FROM ml.contatos k USING ml.missoes mi WHERE k.missao_id = mi.id AND k.tipo = 'pessoa' AND mi.encerrada_em < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_pessoas = ROW_COUNT;
  UPDATE ml.contatos k SET numero = NULL, horario_atendimento = NULL, apagado_em = now() FROM ml.missoes mi
  WHERE k.missao_id = mi.id AND mi.encerrada_em < v_limite AND k.apagado_em IS NULL
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.criada_em >= v_limite);
  GET DIAGNOSTICS v_contatos = ROW_COUNT;
  DELETE FROM ml.numeros_citados WHERE visto_em < v_limite;
  GET DIAGNOSTICS v_citados = ROW_COUNT;
  DELETE FROM ml.ordens_pendentes WHERE criada_em < now() - interval '1 day';
  -- A ficha de passagem sai em 6 meses (DEC-137), e os pedaços de ordem do Jean, em um dia (DEC-122).
  DELETE FROM ml.fichas_passagem WHERE criada_em < v_limite;
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  GET DIAGNOSTICS v_ordens = ROW_COUNT;
  -- O CRM (DEC-181): a relação sem conversa há 6 meses sai, em qualquer tipo e etapa; a pessoa sem relação e sem
  -- conversa há 6 meses sai (o contato da missão fica sem ela); a empresa sem pessoa sai.
  DELETE FROM ml.relacoes WHERE COALESCE(ultima_conversa_em, criada_em) < v_limite;
  GET DIAGNOSTICS v_relacoes = ROW_COUNT;
  DELETE FROM ml.pessoas p WHERE COALESCE(p.ultima_conversa_em, p.criada_em) < v_limite
    AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = p.id);
  GET DIAGNOSTICS v_crm = ROW_COUNT;
  DELETE FROM ml.empresas e WHERE e.criada_em < now() - interval '1 day'
    AND NOT EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.empresa_id = e.id);
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', jsonb_build_object('textos', v_textos, 'campos', v_campos, 'pessoas', v_pessoas,
    'contatos', v_contatos, 'citados', v_citados, 'ordens', v_ordens,
    'crm_relacoes', v_relacoes, 'crm_pessoas', v_crm), 'contatos_fechados', v_fechados);
END
$fn$;
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: os 6 meses da última conversa (o texto, os campos, o parecer, o número, a pessoa física, os recados; DEC-181), o CRM sem conversa há 6 meses (a relação, a pessoa, a empresa sem pessoa), as ordens pendentes de um dia, as buscas de 7 dias e o contato da secretária inativo depois de 7 dias, as fichas de passagem de 6 meses e os pedaços de ordem de um dia (DEC-109, DEC-110, DEC-122, DEC-137). Termina o "esquecer" que esperava o agradecimento (DEC-142).';
REVOKE ALL ON FUNCTION ml.limpeza_diaria() FROM PUBLIC;
