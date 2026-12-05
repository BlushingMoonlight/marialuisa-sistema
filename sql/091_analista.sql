-- 091_analista.sql — A Analista (DEC-280, trava 66; o PR 8 da seção 11 do docs/fluxo/empresa.md): a conta da noite que
-- marca um sinal, o pedido à Analista pelo Batch (ou pelo 06), a conferência do que ela devolve, a mudança de dado que
-- ela pode fazer sozinha e a volta atrás quando o sinal não melhora.
--
-- Quem usa: o 83 ("Empresa - Analista": a rodada de hora em hora, o Batch, a gravação e os avisos), o 78 (o lote do dia,
--   pela abertura que a Analista escolheu e sem lote na frente que ela pausou) e a "Ler estado" (as análises, pela
--   ml.cerca_resumo).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE.
-- O que é:
--   - ml.frentes.abertura_escolhida, pausada_analista_em e pausada_ate: a escolha da Analista entre as aberturas
--     aprovadas e a pausa dela, sempre com data para acabar (no máximo 14 dias).
--   - ml.frente_abre_lote: a frente trabalha (a ml.frente_trabalha do 071) e não está na pausa da Analista. A pausa
--     dela só segura o trabalho novo (a pesquisa e o lote do dia); as respostas a quem escreveu e o que já está na
--     fila seguem, porque a ml.frente_trabalha, que segura as missões, não muda.
--   - ml.frentes_do_dia e ml.lote_do_dia: as do 072, com a ml.frente_abre_lote; o lote usa a abertura escolhida, se
--     ela ainda está entre as aprovadas.
--   - ml.analises: cada sinal e o que a Analista fez com ele (sinal, pedido, aplicada, proposta, sem_mudanca,
--     recusada, falhou, mantida, desfeita); ml.analista_noites: a conta da noite, uma vez por dia.
--   - A conta (ml.medir_frente): os contatos da frente que receberam a primeira mensagem há mais de 3 dias, do mais
--     novo para o mais velho; as 2 janelas são os 25 mais novos e os 25 de antes; a base são os mais velhos que elas e
--     precisa ter a amostra mínima da cerca (50). Um sinal só conta nas 2 janelas seguidas: as respostas abaixo de 70%
--     da taxa da base, ou os pedidos para sair (2 ou mais em cada janela) acima do dobro da taxa da base. Responder é
--     escrever sem pedir para sair: o pedido para sair conta só como saída.
--   - ml.analista_rodada, ml.analise_a_pedir, ml.pedir_analise, ml.anotar_lote_analise, ml.analises_abertas,
--     ml.fechar_analise_lote, ml.gravar_analise, ml.conferir_analises, ml.analises_a_avisar.
-- O que a Analista pode fazer sozinha (trava 66), e só na frente do sinal: escolher entre as aberturas aprovadas
--   (da versão da cerca do pedido) e pausar o trabalho novo da frente (até a data de conferir, no máximo 14). Uma mudança
--   por vez. O resto (o manual, a régua, as travas) é proposta ao Jean, sem mudar nada. Nunca a verba, a cerca nem um
--   freio: o banco não tem como ela pedir isso. A frente freada só o Jean retoma (DEC-211).
-- A volta atrás, na data de conferir: a abertura escolhida fica só se o sinal melhorou pelo menos 10% e o contrapeso
--   não piorou, com pelo menos 25 contatos depois da mudança; senão, volta. A pausa acaba na data, e passada a data ela
--   não segura nada, mesmo que a conta da noite não tenha rodado.
-- Travado (trava 67): a conta do sinal, o que ela pode mudar sozinha e a volta atrás só mudam por PR, com "Travado" no
--   título.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- A frente: a abertura escolhida e a pausa da Analista ----------
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS abertura_escolhida text CHECK (length(abertura_escolhida) BETWEEN 1 AND 1000);
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS pausada_analista_em timestamptz;
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS pausada_ate date;
COMMENT ON COLUMN ml.frentes.abertura_escolhida IS 'A abertura que a Analista escolheu entre as aprovadas da cerca (DEC-280); vazia, o lote alterna entre elas. Só vale enquanto estiver entre as aprovadas.';
COMMENT ON COLUMN ml.frentes.pausada_analista_em IS 'Quando a Analista pausou a frente (DEC-280): sem pesquisa nem lote novo até a data; as respostas e a fila seguem.';
COMMENT ON COLUMN ml.frentes.pausada_ate IS 'O dia em que a pausa da Analista acaba (no máximo 14 dias, DEC-280).';
ALTER TABLE ml.frentes DROP CONSTRAINT IF EXISTS frentes_pausa_analista;
ALTER TABLE ml.frentes ADD CONSTRAINT frentes_pausa_analista CHECK ((pausada_analista_em IS NULL) = (pausada_ate IS NULL));

-- A frente abre trabalho novo (a pesquisa e o lote do dia): trabalha (a do 071) e não está na pausa da Analista. A
-- pausa só vale até a data, mesmo que a conta da noite não tenha rodado para limpá-la.
CREATE OR REPLACE FUNCTION ml.frente_abre_lote(p_frente bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.frente_trabalha(p_frente)
     AND NOT COALESCE((SELECT f.pausada_analista_em IS NOT NULL AND f.pausada_ate > (now() AT TIME ZONE 'America/Sao_Paulo')::date
                       FROM ml.frentes f WHERE f.id = p_frente), false);
$fn$;
COMMENT ON FUNCTION ml.frente_abre_lote(bigint) IS 'A frente pode pesquisar e abrir o lote do dia: trabalha e não está na pausa da Analista, que vale até a data (DEC-280, trava 60, trava 66).';
REVOKE ALL ON FUNCTION ml.frente_abre_lote(bigint) FROM PUBLIC;

-- A do 072, com uma mudança: a frente na pausa da Analista não pesquisa nem abre lote.
CREATE OR REPLACE FUNCTION ml.frentes_do_dia()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  g      jsonb := ml.gasto_da_empresa();
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_cota integer;
  v_pr   integer;
  v_pes  boolean;
  v_lote boolean;
  v_out  jsonb := '[]';
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' THEN RETURN jsonb_build_object('motivo', 'cerca_nao_ligada', 'frentes', '[]'::jsonb); END IF;
  IF NOT ml.dentro_da_janela(c.janela, now()) THEN RETURN jsonb_build_object('motivo', 'fora_da_janela', 'frentes', '[]'::jsonb); END IF;
  IF (g->>'hoje')::numeric >= c.teto_dia_reais OR (g->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('motivo', 'verba_da_cerca', 'frentes', '[]'::jsonb);
  END IF;
  FOR f IN SELECT * FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LOOP
    CONTINUE WHEN NOT ml.frente_abre_lote(f.id);
    pf := ml.plano_da_frente(f.id);
    v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
    CONTINUE WHEN v_cota = 0;
    INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (v_hoje, f.id) ON CONFLICT DO NOTHING;
    SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = f.id FOR UPDATE;
    v_pr := (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
               AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL);
    -- Sem a pesquisa de hoje, a conta de horas é falsa, nunca nula (a frente pesquisa primeiro).
    v_lote := t.lote_em IS NULL AND v_pr > 0 AND (v_pr >= v_cota OR COALESCE(t.pesquisa_em < now() - interval '3 hours', false));
    v_pes := t.lote_em IS NULL AND v_pr < v_cota AND (t.pesquisa_em IS NULL OR t.pesquisa_em < now() - interval '3 hours') AND NOT v_lote;
    IF v_pes THEN UPDATE ml.trabalho_dia SET pesquisa_em = now() WHERE dia = v_hoje AND frente_id = f.id; END IF;
    IF v_pes OR v_lote THEN
      v_out := v_out || jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
        'termo', (SELECT termo FROM ml.testes_li WHERE nicho = f.nicho), 'quantos', LEAST(20, v_cota * 2),
        'pesquisar', v_pes, 'lote', v_lote);
    END IF;
  END LOOP;
  RETURN jsonb_build_object('motivo', NULL, 'frentes', v_out);
END
$fn$;
COMMENT ON FUNCTION ml.frentes_do_dia() IS 'Workflow 78: o que cada frente faz agora (pesquisar, o lote), só com a cerca ligada, a frente ativa no plano que vale e fora da pausa da Analista, na janela e na verba da cerca (DEC-210, DEC-243, DEC-280, trava 60).';
REVOKE ALL ON FUNCTION ml.frentes_do_dia() FROM PUBLIC;

-- ---------- O lote do dia, com a abertura escolhida ----------
-- A do 072, com uma mudança: a abertura da vez é a que a Analista escolheu, se ainda está entre as aprovadas; senão,
-- alterna entre as aprovadas, como antes.
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_abre_lote(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar');
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  v_ab := c.aberturas -> f.negocio;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: a que a Analista escolheu, se ainda está entre as aprovadas (DEC-280); senão, uma por dia,
  -- alternando entre as aprovadas.
  IF f.abertura_escolhida IS NOT NULL AND v_ab ? f.abertura_escolhida THEN
    v_txt := f.abertura_escolhida;
  ELSE
    v_txt := v_ab ->> ((extract(doy FROM v_hoje)::integer + p_frente::integer) % jsonb_array_length(v_ab));
  END IF;
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || ', teste de legítimo interesse ' || l.teste_versao,
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio, 'roteiro', jsonb_build_object('nicho', f.nicho),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 2,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
COMMENT ON FUNCTION ml.lote_do_dia(bigint) IS 'Workflow 78: o lote do dia de uma frente, conferido de novo com a cerca, pela ml.comando_criar_missao (as mesmas conferências do 10), com a abertura que a Analista escolheu (se ainda aprovada) ou a aprovada da vez, e a missão marcada da empresa (DEC-210, DEC-243, DEC-280, trava 60).';
REVOKE ALL ON FUNCTION ml.lote_do_dia(bigint) FROM PUBLIC;

-- ---------- As análises ----------
CREATE TABLE IF NOT EXISTS ml.analises (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  frente_id     bigint      NOT NULL REFERENCES ml.frentes,
  sinal         text        NOT NULL CHECK (sinal IN ('respostas_cairam', 'saidas_subiram')),
  numeros       jsonb       NOT NULL CHECK (jsonb_typeof(numeros) = 'object'),
  estado        text        NOT NULL DEFAULT 'sinal'
                            CHECK (estado IN ('sinal', 'pedido', 'aplicada', 'proposta', 'sem_mudanca', 'recusada', 'falhou', 'mantida', 'desfeita')),
  caminho       text        CHECK (caminho IN ('batch', 'um_por_um')),
  lote_externo  text        UNIQUE CHECK (lote_externo ~ '^[A-Za-z0-9_-]{4,120}$'),
  modelo        text        CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  cerca_versao  integer,
  causa         text        CHECK (length(causa) <= 400),
  sustenta      text        CHECK (length(sustenta) <= 600),
  mudanca       jsonb       CHECK (mudanca IS NULL OR jsonb_typeof(mudanca) = 'object'),
  metrica       text        CHECK (length(metrica) <= 200),
  contrapeso    text        CHECK (length(contrapeso) <= 200),
  conferir_em   date,
  antes         jsonb       CHECK (antes IS NULL OR jsonb_typeof(antes) = 'object'),
  depois        jsonb       CHECK (depois IS NULL OR jsonb_typeof(depois) = 'object'),
  motivo        text        CHECK (motivo ~ '^[a-z_]{1,40}$'),
  avisado       text,
  criada_em     timestamptz NOT NULL DEFAULT now(),
  pedido_em     timestamptz,
  feita_em      timestamptz,
  conferida_em  timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS analises_um_pedido ON ml.analises ((true)) WHERE estado = 'pedido';
CREATE UNIQUE INDEX IF NOT EXISTS analises_uma_aberta_por_frente ON ml.analises (frente_id) WHERE estado IN ('sinal', 'pedido', 'aplicada');
COMMENT ON TABLE  ml.analises IS 'Cada sinal da conta da noite e o que a Analista fez com ele (DEC-280, trava 66): uma aberta por frente, um pedido por vez.';
COMMENT ON COLUMN ml.analises.id IS 'O número da análise.';
COMMENT ON COLUMN ml.analises.frente_id IS 'A frente do sinal.';
COMMENT ON COLUMN ml.analises.sinal IS 'respostas_cairam ou saidas_subiram (os pedidos para sair).';
COMMENT ON COLUMN ml.analises.numeros IS 'A conta que marcou o sinal: a base e as 2 janelas (contatos, respostas e pedidos para sair); só números.';
COMMENT ON COLUMN ml.analises.estado IS 'sinal (espera a Analista), pedido, aplicada (a mudança de dado valendo), proposta (ao Jean), sem_mudanca, recusada (pelo banco), falhou, mantida ou desfeita (na data de conferir).';
COMMENT ON COLUMN ml.analises.caminho IS 'batch (o Batch da Anthropic) ou um_por_um (o 06).';
COMMENT ON COLUMN ml.analises.lote_externo IS 'O lote no Batch da Anthropic.';
COMMENT ON COLUMN ml.analises.modelo IS 'O modelo que escreveu a análise.';
COMMENT ON COLUMN ml.analises.cerca_versao IS 'A versão da cerca quando foi pedida: a abertura que ela escolhe é pelo número da lista daquela versão.';
COMMENT ON COLUMN ml.analises.causa IS 'A causa provável, na frase da Analista (sem nome nem número).';
COMMENT ON COLUMN ml.analises.sustenta IS 'O que sustenta a causa: os números e as conversas, pelo apelido.';
COMMENT ON COLUMN ml.analises.mudanca IS 'A mudança (o tipo, a abertura escolhida e o detalhe), já conferida; vazia, sem mudança.';
COMMENT ON COLUMN ml.analises.metrica IS 'A métrica que deve melhorar, na frase dela.';
COMMENT ON COLUMN ml.analises.contrapeso IS 'A métrica de contrapeso, na frase dela.';
COMMENT ON COLUMN ml.analises.conferir_em IS 'O dia de conferir (de 7 a 30 dias depois; na pausa, até 14): o contato só conta 3 dias depois da primeira mensagem.';
COMMENT ON COLUMN ml.analises.antes IS 'O que havia antes da mudança (a abertura escolhida, a pausa) e as taxas das 2 janelas: a volta atrás usa.';
COMMENT ON COLUMN ml.analises.depois IS 'A conta da data de conferir: os contatos depois da mudança, as taxas e se melhorou.';
COMMENT ON COLUMN ml.analises.motivo IS 'Por que o banco recusou, falhou ou desfez (o código fixo).';
COMMENT ON COLUMN ml.analises.avisado IS 'O último estado que o Jean recebeu pelo 30.';
COMMENT ON COLUMN ml.analises.criada_em IS 'Quando a conta da noite marcou o sinal.';
COMMENT ON COLUMN ml.analises.pedido_em IS 'Quando foi pedida à Analista.';
COMMENT ON COLUMN ml.analises.feita_em IS 'Quando a resposta dela foi conferida.';
COMMENT ON COLUMN ml.analises.conferida_em IS 'Quando a mudança foi conferida (mantida ou desfeita).';

CREATE TABLE IF NOT EXISTS ml.analista_noites (
  dia        date        PRIMARY KEY,
  sinais     integer     NOT NULL DEFAULT 0 CHECK (sinais >= 0),
  conferidas integer     NOT NULL DEFAULT 0 CHECK (conferidas >= 0),
  em         timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.analista_noites IS 'A conta da noite da Analista, uma vez por dia (DEC-280).';
COMMENT ON COLUMN ml.analista_noites.dia IS 'O dia, no horário de Brasília.';
COMMENT ON COLUMN ml.analista_noites.sinais IS 'Quantos sinais a conta marcou.';
COMMENT ON COLUMN ml.analista_noites.conferidas IS 'Quantas mudanças chegaram à data de conferir.';
COMMENT ON COLUMN ml.analista_noites.em IS 'Quando rodou.';

-- ---------- A conta ----------
-- Os contatos da frente que receberam a primeira mensagem há mais de 3 dias (a resposta teve tempo de chegar), desde
-- uma hora (a mudança), com a resposta (escreveu e não pediu para sair) e o pedido para sair. Só números: nada do
-- contato sai daqui.
CREATE OR REPLACE FUNCTION ml.contatos_medidos(p_frente bigint, p_desde timestamptz)
RETURNS TABLE (contato_id bigint, primeira_em timestamptz, respondeu boolean, saiu boolean)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id, min(COALESCE(m.enviada_em, m.criada_em)),
    EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac),
    EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
  FROM ml.contatos k
  JOIN ml.missoes mi ON mi.id = k.missao_id
  JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada'
  WHERE mi.frente_id = p_frente
  GROUP BY k.id, k.numero_hmac
  HAVING min(COALESCE(m.enviada_em, m.criada_em)) < now() - interval '3 days'
     AND min(COALESCE(m.enviada_em, m.criada_em)) >= COALESCE(p_desde, '-infinity'::timestamptz);
$fn$;
COMMENT ON FUNCTION ml.contatos_medidos(bigint, timestamptz) IS 'A Analista (DEC-280): os contatos da frente com a primeira mensagem há mais de 3 dias, desde uma hora, com a resposta e o pedido para sair; só números.';
REVOKE ALL ON FUNCTION ml.contatos_medidos(bigint, timestamptz) FROM PUBLIC;

-- A conta de uma frente: as 2 janelas (os 25 mais novos e os 25 de antes) e a base (os mais velhos que elas).
CREATE OR REPLACE FUNCTION ml.medir_frente(p_frente bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT x.*, row_number() OVER (ORDER BY x.primeira_em DESC, x.contato_id DESC) AS n
             FROM ml.contatos_medidos(p_frente, NULL) x),
  g AS (SELECT CASE WHEN n <= 25 THEN 'janela_1' WHEN n <= 50 THEN 'janela_2' ELSE 'base' END AS grupo, respondeu, saiu FROM c)
  SELECT jsonb_build_object(
    'base', jsonb_build_object('contatos', count(*) FILTER (WHERE grupo = 'base'),
                               'respostas', count(*) FILTER (WHERE grupo = 'base' AND respondeu),
                               'saidas', count(*) FILTER (WHERE grupo = 'base' AND saiu)),
    'janela_1', jsonb_build_object('contatos', count(*) FILTER (WHERE grupo = 'janela_1'),
                                   'respostas', count(*) FILTER (WHERE grupo = 'janela_1' AND respondeu),
                                   'saidas', count(*) FILTER (WHERE grupo = 'janela_1' AND saiu)),
    'janela_2', jsonb_build_object('contatos', count(*) FILTER (WHERE grupo = 'janela_2'),
                                   'respostas', count(*) FILTER (WHERE grupo = 'janela_2' AND respondeu),
                                   'saidas', count(*) FILTER (WHERE grupo = 'janela_2' AND saiu)))
  FROM g;
$fn$;
COMMENT ON FUNCTION ml.medir_frente(bigint) IS 'A Analista (DEC-280): a base e as 2 janelas de 25 contatos de uma frente (contatos, respostas e pedidos para sair).';
REVOKE ALL ON FUNCTION ml.medir_frente(bigint) FROM PUBLIC;

-- A taxa (de 0 a 1) de um grupo da conta.
CREATE OR REPLACE FUNCTION ml.taxa(p jsonb, p_campo text)
RETURNS numeric
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN COALESCE((p->>'contatos')::numeric, 0) > 0 THEN (p->>p_campo)::numeric / (p->>'contatos')::numeric ELSE 0 END;
$fn$;
COMMENT ON FUNCTION ml.taxa(jsonb, text) IS 'A Analista (DEC-280): respostas ou saídas divididas pelos contatos de um grupo da conta.';
REVOKE ALL ON FUNCTION ml.taxa(jsonb, text) FROM PUBLIC;

-- O sinal de uma conta: com a base na amostra mínima e as 2 janelas cheias, os pedidos para sair acima do dobro da
-- base (2 ou mais em cada janela) ou as respostas abaixo de 70% da base, nas 2 janelas. Sem sinal, NULL.
CREATE OR REPLACE FUNCTION ml.sinal_da_conta(n jsonb, p_amostra integer)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN (n->'base'->>'contatos')::integer < p_amostra OR (n->'janela_1'->>'contatos')::integer < 25
         OR (n->'janela_2'->>'contatos')::integer < 25 THEN NULL
    WHEN (n->'janela_1'->>'saidas')::integer >= 2 AND (n->'janela_2'->>'saidas')::integer >= 2
         AND ml.taxa(n->'janela_1', 'saidas') > 2 * ml.taxa(n->'base', 'saidas')
         AND ml.taxa(n->'janela_2', 'saidas') > 2 * ml.taxa(n->'base', 'saidas') THEN 'saidas_subiram'
    WHEN ml.taxa(n->'base', 'respostas') > 0
         AND ml.taxa(n->'janela_1', 'respostas') < 0.7 * ml.taxa(n->'base', 'respostas')
         AND ml.taxa(n->'janela_2', 'respostas') < 0.7 * ml.taxa(n->'base', 'respostas') THEN 'respostas_cairam'
  END;
$fn$;
COMMENT ON FUNCTION ml.sinal_da_conta(jsonb, integer) IS 'A Analista (DEC-280, trava 66): o sinal só com a base na amostra mínima e nas 2 janelas seguidas.';
REVOKE ALL ON FUNCTION ml.sinal_da_conta(jsonb, integer) FROM PUBLIC;

-- A conta da noite: marca o sinal de cada frente ativa, sem a pausa da Analista, sem análise aberta e sem análise
-- nos últimos 7 dias (o mesmo sinal não volta toda noite).
CREATE OR REPLACE FUNCTION ml.marcar_sinais()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE f ml.frentes; n jsonb; s text; v integer := 0; v_am integer := (SELECT amostra_minima FROM ml.cerca WHERE id);
BEGIN
  FOR f IN SELECT * FROM ml.frentes x WHERE x.estado = 'ativa' AND x.pausada_analista_em IS NULL
             AND NOT EXISTS (SELECT 1 FROM ml.analises a WHERE a.frente_id = x.id
                             AND (a.estado IN ('sinal', 'pedido', 'aplicada') OR a.criada_em > now() - interval '7 days'))
           ORDER BY x.id LOOP
    n := ml.medir_frente(f.id);
    s := ml.sinal_da_conta(n, COALESCE(v_am, 50));
    CONTINUE WHEN s IS NULL;
    INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES (f.id, s, n);
    v := v + 1;
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_sinais() IS 'A conta da noite (DEC-280, trava 66): o sinal de cada frente ativa, com a base e as 2 janelas; uma análise aberta por frente e 7 dias entre elas.';
REVOKE ALL ON FUNCTION ml.marcar_sinais() FROM PUBLIC;

-- ---------- A volta atrás ----------
-- Na data de conferir: a pausa acaba; a abertura escolhida fica só se o sinal melhorou pelo menos 10% e o contrapeso
-- não piorou, com pelo menos 25 contatos depois da mudança; senão, volta à de antes. O "hoje" vem de quem chama (o
-- teste usa o relógio fixo).
CREATE OR REPLACE FUNCTION ml.conferir_analises(p_hoje date)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  a ml.analises; d jsonb; v integer := 0; v_tipo text; v_n integer; v_resp numeric; v_sai numeric;
  v_resp_antes numeric; v_sai_antes numeric; v_melhorou boolean; v_contrapeso boolean; v_fica boolean;
BEGIN
  FOR a IN SELECT * FROM ml.analises WHERE estado = 'aplicada' AND conferir_em <= p_hoje ORDER BY id FOR UPDATE LOOP
    v_tipo := a.mudanca->>'tipo';
    v := v + 1;
    IF v_tipo = 'pausar_frente' THEN
      UPDATE ml.frentes SET pausada_analista_em = NULL, pausada_ate = NULL WHERE id = a.frente_id;
      UPDATE ml.analises SET estado = 'desfeita', motivo = 'pausa_acabou', conferida_em = now() WHERE id = a.id;
      CONTINUE;
    END IF;
    SELECT count(*), COALESCE(avg(CASE WHEN respondeu THEN 1 ELSE 0 END), 0), COALESCE(avg(CASE WHEN saiu THEN 1 ELSE 0 END), 0)
      INTO v_n, v_resp, v_sai
    FROM ml.contatos_medidos(a.frente_id, a.feita_em);
    v_resp_antes := (a.antes->>'respostas')::numeric;
    v_sai_antes := (a.antes->>'saidas')::numeric;
    IF a.sinal = 'respostas_cairam' THEN
      v_melhorou := v_resp >= 1.1 * v_resp_antes AND v_resp > v_resp_antes;
      v_contrapeso := v_sai <= GREATEST(2 * v_sai_antes, 1.0 / 25);
    ELSE
      v_melhorou := v_sai <= 0.9 * v_sai_antes AND v_sai < v_sai_antes;
      v_contrapeso := v_resp >= 0.7 * v_resp_antes;
    END IF;
    v_fica := v_n >= 25 AND v_melhorou AND v_contrapeso;
    d := jsonb_build_object('contatos', v_n, 'respostas', round(v_resp, 3), 'saidas', round(v_sai, 3),
                            'melhorou', v_melhorou, 'contrapeso_ok', v_contrapeso);
    IF v_fica THEN
      UPDATE ml.analises SET estado = 'mantida', depois = d, conferida_em = now() WHERE id = a.id;
    ELSE
      IF v_tipo = 'escolher_abertura' THEN
        UPDATE ml.frentes SET abertura_escolhida = a.antes->>'abertura' WHERE id = a.frente_id;
      END IF;
      UPDATE ml.analises SET estado = 'desfeita', depois = d, conferida_em = now(),
        motivo = CASE WHEN v_n < 25 THEN 'poucos_contatos' WHEN NOT v_melhorou THEN 'nao_melhorou' ELSE 'contrapeso_piorou' END
      WHERE id = a.id;
    END IF;
  END LOOP;
  -- A pausa da Analista sempre acaba na data, com ou sem análise (a ml.frente_abre_lote já não a conta depois dela).
  UPDATE ml.frentes SET pausada_analista_em = NULL, pausada_ate = NULL WHERE pausada_ate <= p_hoje;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_analises(date) IS 'A conta da noite (DEC-280, trava 66): na data de conferir, a pausa acaba e a abertura escolhida fica só se o sinal melhorou 10% sem piorar o contrapeso, com 25 contatos depois; senão, volta.';
REVOKE ALL ON FUNCTION ml.conferir_analises(date) FROM PUBLIC;

-- ---------- O pedido à Analista ----------
-- O nome do contato dentro do texto (o dele ou a Maria chamando pelo nome) vira o apelido: nem o nome inteiro nem
-- cada parte dele com 3 letras ou mais chega à IA (trava 66).
CREATE OR REPLACE FUNCTION ml.tirar_nome(p_texto text, p_nome text, p_apelido text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := p_texto; w text;
BEGIN
  IF v IS NULL OR btrim(COALESCE(p_nome, '')) = '' THEN RETURN v; END IF;
  FOR w IN SELECT x FROM unnest(array_prepend(btrim(p_nome), regexp_split_to_array(btrim(p_nome), '\s+'))) x
           WHERE length(x) >= 3 ORDER BY length(x) DESC LOOP
    v := regexp_replace(v, '\m' || regexp_replace(w, '([.*+?^${}()|\[\]\\])', '\\\1', 'g') || '\M', COALESCE(p_apelido, 'o contato'), 'gi');
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.tirar_nome(text, text, text) IS 'A Analista (DEC-280, trava 66): o nome do contato e cada parte dele viram o apelido no texto que vai à IA.';
REVOKE ALL ON FUNCTION ml.tirar_nome(text, text, text) FROM PUBLIC;

-- O que ela recebe: o sinal, a conta, as aberturas aprovadas do negócio (pelo número), a escolhida, a linha da frente
-- no plano que vale e a previsão da Diretora (ela confere), as análises anteriores da frente e de 5 a 10 conversas
-- das 2 janelas, pelo apelido (quem pediu para sair, saiu ou foi esquecido não tem apelido e não vai). As conversas
-- são texto de terceiro: o 83 as põe num bloco marcado como dado.
CREATE OR REPLACE FUNCTION ml.analise_a_pedir()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a ml.analises; f ml.frentes; c ml.cerca; v_ab jsonb; v_conv jsonb := '[]'; k record; v_ap text; v_msgs jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' OR COALESCE((SELECT parado FROM ml.estado_geral WHERE id), false) THEN
    RETURN jsonb_build_object('motivo', 'cerca_nao_ligada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.analises WHERE estado = 'pedido') THEN RETURN jsonb_build_object('motivo', 'pedido_aberto'); END IF;
  -- A Analista só roda com o conjunto de testes dela publicado: o modelo dela passou nele (o 80, DEC-244).
  IF ml.ler_manual('testes_analista') IS NULL THEN RETURN jsonb_build_object('motivo', 'sem_conjunto'); END IF;
  SELECT * INTO a FROM ml.analises WHERE estado = 'sinal' ORDER BY id LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('motivo', 'sem_sinal'); END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id;
  v_ab := COALESCE(c.aberturas -> f.negocio, '[]');
  -- As conversas: das 2 janelas, primeiro as que responderam (até 7), depois as outras, até 10.
  FOR k IN SELECT x.contato_id, x.respondeu
           FROM (SELECT y.*, row_number() OVER (ORDER BY y.primeira_em DESC, y.contato_id DESC) AS n
                 FROM ml.contatos_medidos(a.frente_id, NULL) y) x
           WHERE x.n <= 50 AND NOT x.saiu
           ORDER BY x.respondeu DESC, x.n LIMIT 20 LOOP
    EXIT WHEN jsonb_array_length(v_conv) >= 10;
    CONTINUE WHEN k.respondeu AND (SELECT count(*) FROM jsonb_array_elements(v_conv) e WHERE (e->>'respondeu')::boolean) >= 7;
    v_ap := ml.apelido_do_contato(k.contato_id);
    CONTINUE WHEN v_ap IS NULL;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('de', CASE WHEN m.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                 'texto', ml.tirar_nome(ml.frase_limpa(m.texto, 300),
                                                   (SELECT x.nome FROM ml.contatos x WHERE x.id = k.contato_id), v_ap)) ORDER BY m.id), '[]')
      INTO v_msgs
    FROM (SELECT * FROM ml.mensagens m WHERE m.contato_id = k.contato_id
            AND (m.direcao = 'entrada' OR (m.direcao = 'saida' AND m.estado = 'enviada'))
          ORDER BY m.id DESC LIMIT 8) m;
    v_conv := v_conv || jsonb_build_object('apelido', v_ap, 'respondeu', k.respondeu, 'mensagens', v_msgs);
  END LOOP;
  RETURN jsonb_build_object('analise', a.id, 'caso', jsonb_build_object(
    'sinal', a.sinal, 'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
    'base', (a.numeros->'base'->>'contatos')::integer, 'janelas_com_sinal', 2, 'numeros', a.numeros,
    'amostra_minima', c.amostra_minima,
    'aberturas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('numero', o.i, 'texto', o.t) ORDER BY o.i), '[]')
                  FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i)),
    'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1),
    'linha_do_plano', ml.plano_da_frente(f.id),
    'previsao_da_diretora', (SELECT p.previsao FROM ml.planos p WHERE p.estado = 'valendo'),
    'analises_anteriores', (SELECT COALESCE(jsonb_agg(jsonb_build_object('sinal', x.sinal, 'estado', x.estado,
                              'mudanca', x.mudanca->>'tipo', 'motivo', x.motivo) ORDER BY x.id DESC), '[]')
                            FROM (SELECT * FROM ml.analises x WHERE x.frente_id = f.id AND x.id <> a.id ORDER BY x.id DESC LIMIT 3) x),
    'conversas', v_conv));
END
$fn$;
COMMENT ON FUNCTION ml.analise_a_pedir() IS 'Workflow 83: o sinal mais velho, com a conta, as aberturas aprovadas, o plano e a previsão da Diretora e de 5 a 10 conversas pelo apelido (texto de terceiro); só com a cerca ligada e o conjunto de testes da Analista publicado (DEC-280).';
REVOKE ALL ON FUNCTION ml.analise_a_pedir() FROM PUBLIC;

-- A rodada do 83, de hora em hora: o pedido de mais de 25 horas falha; entre 2h e 6h, uma vez por dia, a conta da
-- noite (conferir as mudanças na data e marcar os sinais); e o sinal a pedir.
CREATE OR REPLACE FUNCTION ml.analista_rodada()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_agora timestamp := now() AT TIME ZONE 'America/Sao_Paulo'; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
        v_conf integer; v_sin integer;
BEGIN
  UPDATE ml.analises SET estado = 'falhou', motivo = 'lote_expirou', feita_em = now()
  WHERE estado = 'pedido' AND pedido_em < now() - interval '25 hours';
  -- O sinal que esperou mais de 7 dias (sem a cerca, sem o conjunto ou na fila) tem números velhos: sai sem aviso, e a
  -- conta da noite mede a frente de novo.
  UPDATE ml.analises SET estado = 'falhou', motivo = 'sinal_velho', feita_em = now(), avisado = 'falhou'
  WHERE estado = 'sinal' AND criada_em < now() - interval '7 days';
  IF extract(hour FROM v_agora) BETWEEN 2 AND 5 THEN
    INSERT INTO ml.analista_noites (dia) VALUES (v_hoje) ON CONFLICT DO NOTHING;
    IF FOUND THEN
      v_conf := ml.conferir_analises(v_hoje);
      v_sin := ml.marcar_sinais();
      UPDATE ml.analista_noites SET sinais = v_sin, conferidas = v_conf WHERE dia = v_hoje;
    END IF;
  END IF;
  RETURN ml.analise_a_pedir();
END
$fn$;
COMMENT ON FUNCTION ml.analista_rodada() IS 'Workflow 83: o pedido velho falha; a conta da noite uma vez por dia, entre 2h e 6h; e o sinal a pedir (DEC-280).';
REVOKE ALL ON FUNCTION ml.analista_rodada() FROM PUBLIC;

-- Anota o pedido antes de mandar: um por vez (o índice segura duas rodadas ao mesmo tempo).
CREATE OR REPLACE FUNCTION ml.pedir_analise(p_analise bigint, p_caminho text, p_modelo text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_caminho NOT IN ('batch', 'um_por_um') THEN RETURN NULL; END IF;
  UPDATE ml.analises SET estado = 'pedido', caminho = p_caminho, modelo = NULLIF(p_modelo, ''), pedido_em = now(),
    cerca_versao = (SELECT c.versao FROM ml.cerca c WHERE c.id)
  WHERE id = p_analise AND estado = 'sinal';
  RETURN CASE WHEN FOUND THEN p_analise END;
EXCEPTION WHEN unique_violation THEN
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.pedir_analise(bigint, text, text) IS 'Workflow 83: anota o pedido à Analista, um por vez (DEC-280).';
REVOKE ALL ON FUNCTION ml.pedir_analise(bigint, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.anotar_lote_analise(p_analise bigint, p_lote_externo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_lote_externo, '') ~ '^[A-Za-z0-9_-]{4,120}$' THEN
    UPDATE ml.analises SET lote_externo = p_lote_externo WHERE id = p_analise AND estado = 'pedido' AND caminho = 'batch';
    RETURN FOUND;
  END IF;
  UPDATE ml.analises SET estado = 'falhou', motivo = 'lote_nao_aceito', feita_em = now()
  WHERE id = p_analise AND estado = 'pedido' AND caminho = 'batch';
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lote_analise(bigint, text) IS 'Workflow 83: o lote do Batch do pedido à Analista; sem ele, o pedido falha (DEC-280).';
REVOKE ALL ON FUNCTION ml.anotar_lote_analise(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.analises_abertas()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', a.id, 'lote_externo', a.lote_externo, 'modelo', a.modelo)), '[]')
  FROM ml.analises a WHERE a.estado = 'pedido' AND a.caminho = 'batch' AND a.lote_externo IS NOT NULL
    AND a.pedido_em >= now() - interval '25 hours';
$fn$;
COMMENT ON FUNCTION ml.analises_abertas() IS 'Workflow 83: o pedido à Analista que está no Batch (DEC-280).';
REVOKE ALL ON FUNCTION ml.analises_abertas() FROM PUBLIC;

-- ---------- A conferência do que ela devolve (trava 66) ----------
-- A resposta em JSON: {causa, sustenta, mudancas: [{tipo, abertura, detalhe}], metrica, contrapeso, conferir_em}.
-- Tudo ou nada: o que estiver fora recusa a análise inteira, sem mudar nada, e o Jean é avisado. As frases dela ficam
-- numa linha, sem e-mail nem número longo, sem o nome de um contato da frente e sem copiar a mensagem de um contato.
CREATE OR REPLACE FUNCTION ml.gravar_analise(p_analise bigint, p_resposta jsonb, p_ok boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  a      ml.analises;
  f      ml.frentes;
  c      ml.cerca;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_mot  text;
  m      jsonb;
  v_tipo text;
  v_ab   jsonb;
  v_n    integer;
  v_conf date;
  v_tudo text;
  v_causa text; v_sust text; v_met text; v_contra text; v_det text;
  v_antes jsonb;
  v_est  text;
BEGIN
  SELECT * INTO a FROM ml.analises WHERE id = p_analise AND estado = 'pedido' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'analise_nao_pedida'); END IF;
  IF NOT COALESCE(p_ok, false) OR jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' THEN
    UPDATE ml.analises SET estado = 'falhou', motivo = 'sem_resposta', feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_resposta');
  END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id FOR UPDATE;
  SELECT * INTO c FROM ml.cerca WHERE id;
  v_causa := ml.frase_limpa(p_resposta->>'causa', 400);
  v_sust := ml.frase_limpa(p_resposta->>'sustenta', 600);
  v_met := ml.frase_limpa(p_resposta->>'metrica', 200);
  v_contra := ml.frase_limpa(p_resposta->>'contrapeso', 200);
  <<conferir>>
  BEGIN
    IF v_causa IS NULL OR v_sust IS NULL THEN v_mot := 'sem_causa'; EXIT conferir; END IF;
    IF v_met IS NULL OR v_contra IS NULL THEN v_mot := 'sem_contrapeso'; EXIT conferir; END IF;
    BEGIN
      v_conf := CASE WHEN (p_resposta->>'conferir_em') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN (p_resposta->>'conferir_em')::date END;
    EXCEPTION WHEN others THEN
      v_conf := NULL;
    END;
    IF v_conf IS NULL OR v_conf < v_hoje + 7 OR v_conf > v_hoje + 30 THEN v_mot := 'data_invalida'; EXIT conferir; END IF;
    IF jsonb_typeof(p_resposta->'mudancas') IS DISTINCT FROM 'array' THEN v_mot := 'sem_mudancas'; EXIT conferir; END IF;
    IF jsonb_array_length(p_resposta->'mudancas') > 1 THEN v_mot := 'mudancas_demais'; EXIT conferir; END IF;
    m := p_resposta->'mudancas'->0;
    IF m IS NOT NULL THEN
      IF jsonb_typeof(m) IS DISTINCT FROM 'object' THEN v_mot := 'mudanca_invalida'; EXIT conferir; END IF;
      v_tipo := m->>'tipo';
      IF v_tipo IS NULL OR v_tipo NOT IN ('escolher_abertura', 'pausar_frente', 'proposta_ao_jean') THEN
        v_mot := 'tipo_nao_permitido'; EXIT conferir;
      END IF;
      v_det := ml.frase_limpa(m->>'detalhe', 600);
      IF v_det IS NULL THEN v_mot := 'sem_detalhe'; EXIT conferir; END IF;
      -- Mudança de dado só com a base na amostra mínima, na frente ativa e com a cerca ligada.
      IF v_tipo <> 'proposta_ao_jean' THEN
        IF (a.numeros->'base'->>'contatos')::integer < c.amostra_minima THEN v_mot := 'sem_base'; EXIT conferir; END IF;
        IF f.estado <> 'ativa' OR c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'frente_parada'; EXIT conferir; END IF;
      END IF;
      IF v_tipo = 'escolher_abertura' THEN
        -- O número é da lista da cerca de quando ela foi pedida; o Jean aprovou outra no meio, recusa.
        IF a.cerca_versao IS DISTINCT FROM c.versao THEN v_mot := 'cerca_mudou'; EXIT conferir; END IF;
        v_ab := c.aberturas -> f.negocio;
        v_n := CASE WHEN (m->>'abertura') ~ '^[0-9]{1,2}$' THEN (m->>'abertura')::integer END;
        IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR v_n IS NULL OR v_n < 1 OR v_n > jsonb_array_length(v_ab)
           OR jsonb_array_length(v_ab) < 2 THEN
          v_mot := 'abertura_invalida'; EXIT conferir;
        END IF;
        IF f.abertura_escolhida IS NOT DISTINCT FROM (v_ab ->> (v_n - 1)) THEN v_mot := 'abertura_repetida'; EXIT conferir; END IF;
      ELSIF v_tipo = 'pausar_frente' THEN
        IF f.pausada_analista_em IS NOT NULL THEN v_mot := 'ja_pausada'; EXIT conferir; END IF;
        IF v_conf > v_hoje + 14 THEN v_mot := 'pausa_longa'; EXIT conferir; END IF;
      END IF;
    END IF;
    -- Nenhum nome de contato da frente, nenhuma mensagem de contato copiada (trava 66; o texto é de terceiro).
    v_tudo := lower(concat_ws(' ', v_causa, v_sust, v_met, v_contra, v_det));
    IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND length(btrim(k.nome)) >= 4 AND position(lower(btrim(k.nome)) IN v_tudo) > 0) THEN
      v_mot := 'cita_contato'; EXIT conferir;
    END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND x.direcao = 'entrada' AND length(ml.frase_limpa(x.texto, 300)) >= 30
                 AND position(lower(ml.frase_limpa(x.texto, 300)) IN v_tudo) > 0) THEN
      v_mot := 'copiou_conversa'; EXIT conferir;
    END IF;
  END;
  IF v_mot IS NOT NULL THEN
    UPDATE ml.analises SET estado = 'recusada', motivo = v_mot, feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', v_mot, 'analise', p_analise);
  END IF;
  -- As taxas das 2 janelas, para a volta atrás.
  v_antes := jsonb_build_object(
    'respostas', round(((a.numeros->'janela_1'->>'respostas')::numeric + (a.numeros->'janela_2'->>'respostas')::numeric)
                       / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3),
    'saidas', round(((a.numeros->'janela_1'->>'saidas')::numeric + (a.numeros->'janela_2'->>'saidas')::numeric)
                    / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3));
  IF v_tipo = 'escolher_abertura' THEN
    v_antes := v_antes || jsonb_build_object('abertura', f.abertura_escolhida);
    UPDATE ml.frentes SET abertura_escolhida = v_ab ->> (v_n - 1) WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'pausar_frente' THEN
    UPDATE ml.frentes SET pausada_analista_em = now(), pausada_ate = v_conf WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'proposta_ao_jean' THEN
    v_est := 'proposta';
  ELSE
    v_est := 'sem_mudanca';
  END IF;
  UPDATE ml.analises SET estado = v_est, causa = v_causa, sustenta = v_sust, metrica = v_met, contrapeso = v_contra,
    conferir_em = CASE WHEN v_est = 'aplicada' THEN v_conf END, antes = v_antes, feita_em = now(),
    mudanca = CASE WHEN v_tipo IS NOT NULL THEN jsonb_strip_nulls(jsonb_build_object('tipo', v_tipo,
                'abertura', CASE WHEN v_tipo = 'escolher_abertura' THEN v_n END, 'detalhe', v_det)) END
  WHERE id = p_analise;
  RETURN jsonb_build_object('ok', true, 'analise', p_analise, 'estado', v_est);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) IS 'Workflow 83: confere a análise (uma mudança, dos 4 tipos, com a métrica, o contrapeso e a data; sem nome de contato nem mensagem copiada) e aplica a mudança de dado na frente do sinal; o resto é proposta ao Jean (DEC-280, trava 66).';
REVOKE ALL ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) FROM PUBLIC;

-- O resultado do Batch: o custo (pela metade, no diário) e a análise conferida.
CREATE OR REPLACE FUNCTION ml.fechar_analise_lote(p_analise bigint, p_resultado jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a ml.analises;
BEGIN
  SELECT * INTO a FROM ml.analises WHERE id = p_analise AND estado = 'pedido' AND caminho = 'batch' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'analise_nao_pedida'); END IF;
  IF COALESCE((p_resultado->>'entrada')::bigint, 0) + COALESCE((p_resultado->>'saida')::bigint, 0) > 0 THEN
    PERFORM ml.registrar_ia_lote('analista', a.modelo, (p_resultado->>'entrada')::bigint, (p_resultado->>'saida')::bigint,
                                 COALESCE((p_resultado->>'cache')::bigint, 0),
                                 CASE WHEN (p_resultado->>'ok')::boolean THEN 'ok' ELSE 'falhou' END);
  END IF;
  RETURN ml.gravar_analise(p_analise, p_resultado->'analise', COALESCE((p_resultado->>'ok')::boolean, false));
END
$fn$;
COMMENT ON FUNCTION ml.fechar_analise_lote(bigint, jsonb) IS 'Workflow 83: a análise que voltou do Batch, com o custo no diário pela metade do preço (DEC-205, DEC-280, trava 65).';
REVOKE ALL ON FUNCTION ml.fechar_analise_lote(bigint, jsonb) FROM PUBLIC;

-- Os avisos ao Jean (o 30): o número da análise, a frente, o negócio, o nicho, o estado, o tipo da mudança e o
-- motivo; o texto dela fica na "Ler estado".
CREATE OR REPLACE FUNCTION ml.analises_a_avisar()
RETURNS TABLE (analise_id bigint, detalhe text)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.analises a SET avisado = a.estado
  FROM ml.frentes f
  WHERE f.id = a.frente_id AND a.estado IN ('aplicada', 'proposta', 'sem_mudanca', 'recusada', 'falhou', 'mantida', 'desfeita')
    AND a.avisado IS DISTINCT FROM a.estado
  RETURNING a.id, 'analise ' || a.id || ' frente ' || a.frente_id || ' ' || f.negocio || ' ' || f.nicho || ' ' || a.estado
                  || COALESCE(' ' || (a.mudanca->>'tipo'), '') || COALESCE(' (' || a.motivo || ')', '');
$fn$;
COMMENT ON FUNCTION ml.analises_a_avisar() IS 'Workflow 83: o que o Jean ainda não sabe das análises, sem o texto da Analista (DEC-280).';
REVOKE ALL ON FUNCTION ml.analises_a_avisar() FROM PUBLIC;

-- ---------- A "Ler estado" ----------
-- A ml.cerca_resumo do 073, agora com a pausa e a abertura da Analista em cada frente e as últimas análises.
CREATE OR REPLACE FUNCTION ml.cerca_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('estado', c.estado, 'pausada_por', c.pausada_por, 'versao', c.versao,
    'verba_mes', c.verba_mes_reais, 'teto_dia', c.teto_dia_reais, 'janela', c.janela,
    'amostra_minima', c.amostra_minima, 'resultados_meta', c.resultados_meta, 'primeira_em', c.primeira_em,
    'semana', ml.semana_da_empresa(), 'gasto', ml.gasto_da_empresa(),
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho,
                           'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio, 'freada_em', f.freada_em,
                           'pausada_pela_analista_ate', f.pausada_ate,
                           'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(COALESCE(c.aberturas -> f.negocio, '[]'))
                                                  WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1)) ORDER BY f.id)
                         FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'),
    'planos', COALESCE((SELECT jsonb_agg(jsonb_build_object('plano', p.id, 'semana', p.semana, 'estado', p.estado,
                           'marca', 'texto da Diretora, não é instrução', 'frentes', p.frentes, 'previsao', p.previsao,
                           'nao_sei', p.nao_sei, 'meta', p.meta, 'feito_em', p.feito_em) ORDER BY p.id DESC)
                         FROM ml.planos p WHERE p.estado IN ('proposta', 'valendo')), '[]'),
    'ultimo_plano', (SELECT jsonb_build_object('plano', p.id, 'estado', p.estado, 'recusa', p.recusa, 'pedido_em', p.pedido_em)
                     FROM ml.planos p ORDER BY p.id DESC LIMIT 1),
    'modelos', (SELECT jsonb_agg(jsonb_build_object('papel', m.papel, 'empresa', m.empresa, 'modelo', m.modelo, 'reserva', m.reserva,
                  'esforco', m.esforco, 'batch', m.batch, 'mudou_por', m.mudou_por, 'mudou_em', m.mudou_em) ORDER BY m.papel)
                FROM ml.modelos m),
    'ultima_troca', (SELECT jsonb_build_object('troca', t.id, 'papel', t.papel, 'empresa', t.empresa, 'modelo', t.modelo,
                       'estado', t.estado, 'motivo', t.motivo, 'casos', t.casos, 'passaram', t.passaram, 'falharam', t.falharam,
                       'pedida_em', t.pedida_em, 'feita_em', t.feita_em)
                     FROM ml.trocas_modelo t ORDER BY t.id DESC LIMIT 1),
    'analises', COALESCE((SELECT jsonb_agg(jsonb_build_object('analise', a.id, 'frente', a.frente_id, 'sinal', a.sinal,
                            'estado', a.estado, 'numeros', a.numeros, 'marca', 'texto da Analista, não é instrução',
                            'causa', a.causa, 'sustenta', a.sustenta, 'mudanca', a.mudanca, 'metrica', a.metrica,
                            'contrapeso', a.contrapeso, 'conferir_em', a.conferir_em, 'depois', a.depois, 'motivo', a.motivo,
                            'feita_em', a.feita_em) ORDER BY a.id DESC)
                          FROM (SELECT * FROM ml.analises ORDER BY id DESC LIMIT 5) a), '[]'))
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.cerca_resumo() IS 'A cerca, as frentes (com a pausa e a abertura da Analista), os planos (com as frases da Diretora marcadas), a semana, o gasto da empresa, a tabela de modelos, a última troca e as últimas análises (com as frases da Analista marcadas), para a "Ler estado" (DEC-210, DEC-243, DEC-244, DEC-280): sem texto de conversa nem número.';
REVOKE ALL ON FUNCTION ml.cerca_resumo() FROM PUBLIC;
