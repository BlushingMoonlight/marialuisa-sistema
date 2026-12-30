-- 252_feriados_analista_e_numero_do_jean.sql — O feriado nacional fora da cota e do lote, a escolha da Analista pelo
-- roteiro e o número que o Jean passou na prospecção (DEC-501; travas 18 e 126).
-- Quem usa: o 22 (a ml.reservar_envio e a ml.liberar_envio, pela ml.horario_de_abordagem), o 78 (a ml.frentes_do_dia e a
--   ml.lote_do_dia, pela ml.frente_abre_lote e pela ml.abordagens_livres_hoje), o 83 (a ml.pedir_analise e a
--   ml.gravar_analise), o 10 (a ml.comando_criar_missao) e o 21 (a ml.numero_que_o_jean_passou, no "Ler o contexto").
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE). Apaga dado: não. Muda dado: não.
-- O que é: em 3 partes.
--   1. O feriado nacional não é dia útil: a ml.feriado_nacional conhece os feriados nacionais fixos (1º/1, 21/4, 1º/5,
--      7/9, 12/10, 2/11, 15/11, 20/11 e 25/12) e a Sexta-feira da Paixão, calculada pela Páscoa (o repositório não tinha
--      a lista). Num feriado nacional não há horário de abordagem (nenhuma primeira mensagem da empresa sai), nenhuma
--      abordagem nova cabe no dia e a frente não pesquisa nem abre o lote.
--   2. A escolha da Analista pelo roteiro: o pedido guarda o roteiro cujas aberturas ela viu numeradas; se outra versão
--      do roteiro ficou testada antes da resposta, o número apontaria para outro texto, e a escolha é recusada
--      (roteiro_mudou).
--   3. O número que o Jean passou (o Jean decidiu em 19/12/2026): um número que ele soube por outro meio, não pelo
--      Google, entra numa prospecção nova com a origem indicacao_jean; o servidor grava a origem "o Jean passou" e a
--      base legal da indicação do Jean (legítimo interesse, LGPD, art. 7º, IX), e recusa a primeira mensagem que cita o
--      Jean ou o Google. Na conversa, a IA sabe que o número veio de uma indicação.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O feriado nacional ----------
-- O domingo de Páscoa do ano (o cálculo gregoriano de Meeus, Jones e Butcher).
CREATE OR REPLACE FUNCTION ml.domingo_de_pascoa(p_ano integer)
RETURNS date
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a int; b int; c int; d int; e int; f int; g int; h int; i int; k int; l int; m int; mes int; dia int;
BEGIN
  IF p_ano IS NULL THEN RETURN NULL; END IF;
  a := p_ano % 19; b := p_ano / 100; c := p_ano % 100; d := b / 4; e := b % 4; f := (b + 8) / 25;
  g := (b - f + 1) / 3; h := (19 * a + b - d - g + 15) % 30; i := c / 4; k := c % 4;
  l := (32 + 2 * e + 2 * i - h - k) % 7; m := (a + 11 * h + 22 * l) / 451;
  mes := (h + l - 7 * m + 114) / 31; dia := ((h + l - 7 * m + 114) % 31) + 1;
  RETURN make_date(p_ano, mes, dia);
END
$fn$;
COMMENT ON FUNCTION ml.domingo_de_pascoa(integer) IS 'O domingo de Páscoa do ano, pelo calendário gregoriano (DEC-501): a base da Sexta-feira da Paixão.';
REVOKE ALL ON FUNCTION ml.domingo_de_pascoa(integer) FROM PUBLIC;

-- O dia é feriado nacional? Os fixos da lei e a Sexta-feira da Paixão (2 dias antes da Páscoa). Carnaval e Corpus
-- Christi são ponto facultativo, não feriado nacional, e ficam de fora (Q-193 em docs/questoes-abertas.md).
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_dia IS NOT NULL AND (
    to_char(p_dia, 'MM-DD') IN ('01-01', '04-21', '05-01', '09-07', '10-12', '11-02', '11-15', '11-20', '12-25')
    OR p_dia = ml.domingo_de_pascoa(extract(year FROM p_dia)::int) - 2);
$fn$;
COMMENT ON FUNCTION ml.feriado_nacional(date) IS 'Feriado nacional (DEC-501): 1º/1, 21/4, 1º/5, 7/9, 12/10, 2/11, 15/11, 20/11, 25/12 e a Sexta-feira da Paixão (pela Páscoa). Não é dia útil para a cota nem para o lote da empresa.';
REVOKE ALL ON FUNCTION ml.feriado_nacional(date) FROM PUBLIC;

-- A do sql/194, com o feriado nacional fora (DEC-501): sem horário de abordagem, a cota do horário fica cheia
-- (ml.cota_do_horario_cheia) e a ml.contar_abordagem não deixa sair nenhuma primeira mensagem.
CREATE OR REPLACE FUNCTION ml.horario_de_abordagem(p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN extract(isodow FROM l) NOT BETWEEN 1 AND 5 THEN NULL
    -- O feriado nacional não é dia útil (DEC-501): nenhuma abordagem nova.
    WHEN ml.feriado_nacional(l::date) THEN NULL
    WHEN l::time >= time '08:00' AND l::time < time '12:00' THEN 'manha'
    WHEN l::time >= time '12:00' AND l::time < time '16:00' THEN 'tarde'
    WHEN l::time >= time '16:00' AND l::time < time '19:00' THEN 'fim_da_tarde'
  END
  FROM (SELECT p_quando AT TIME ZONE 'America/Sao_Paulo' AS l) x;
$fn$;
COMMENT ON FUNCTION ml.horario_de_abordagem(timestamptz) IS 'O horário de abordagem (DEC-418, DEC-501): manha (8h às 12h), tarde (12h às 16h) ou fim_da_tarde (16h às 19h), de segunda a sexta, fora dos feriados nacionais, pela hora de Brasília; fora disso, nada.';
REVOKE ALL ON FUNCTION ml.horario_de_abordagem(timestamptz) FROM PUBLIC;

-- A do sql/194: no feriado nacional, nenhuma cabe (o lote do dia grava cota_do_dia, DEC-501).
CREATE OR REPLACE FUNCTION ml.abordagens_livres_hoje()
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 0
    ELSE GREATEST(0, 15 - (SELECT count(*) FROM ml.abordagens a
                            WHERE a.dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date))::integer END;
$fn$;
COMMENT ON FUNCTION ml.abordagens_livres_hoje() IS 'As abordagens novas que ainda cabem hoje (DEC-418, DEC-501): 15 menos as contadas hoje, e nenhuma no feriado nacional; o lote do dia não enche a fila além disso, e cada horário só manda 5 (ml.contar_abordagem).';
REVOKE ALL ON FUNCTION ml.abordagens_livres_hoje() FROM PUBLIC;

-- A do sql/091: no feriado nacional, a frente não pesquisa nem abre o lote (nada se gasta no Maps à toa, DEC-501).
CREATE OR REPLACE FUNCTION ml.frente_abre_lote(p_frente bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.frente_trabalha(p_frente)
     AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date)
     AND NOT COALESCE((SELECT f.pausada_analista_em IS NOT NULL AND f.pausada_ate > (now() AT TIME ZONE 'America/Sao_Paulo')::date
                       FROM ml.frentes f WHERE f.id = p_frente), false);
$fn$;
COMMENT ON FUNCTION ml.frente_abre_lote(bigint) IS 'A frente pode pesquisar e abrir o lote do dia: trabalha, não está na pausa da Analista, que vale até a data, e hoje não é feriado nacional (DEC-280, DEC-501, trava 60, trava 66, trava 126).';
REVOKE ALL ON FUNCTION ml.frente_abre_lote(bigint) FROM PUBLIC;

-- ---------- 2. A escolha da Analista pelo roteiro ----------
ALTER TABLE ml.analises ADD COLUMN IF NOT EXISTS roteiro_id bigint;
COMMENT ON COLUMN ml.analises.roteiro_id IS 'O roteiro (ml.roteiros.id) cujas aberturas a Analista viu numeradas no pedido (DEC-501): a escolha pelo número vale só para ele; vazio nos pedidos de antes do sql/252.';

-- A do sql/091, guardando também o roteiro.
CREATE OR REPLACE FUNCTION ml.pedir_analise(p_analise bigint, p_caminho text, p_modelo text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_caminho NOT IN ('batch', 'um_por_um') THEN RETURN NULL; END IF;
  UPDATE ml.analises SET estado = 'pedido', caminho = p_caminho, modelo = NULLIF(p_modelo, ''), pedido_em = now(),
    cerca_versao = (SELECT c.versao FROM ml.cerca c WHERE c.id),
    -- O roteiro cujas aberturas a Analista vê numeradas (DEC-501): a escolha vale só para ele.
    roteiro_id = (SELECT (ml.abertura_do_nicho(f.nicho)->>'roteiro_id')::bigint FROM ml.frentes f WHERE f.id = ml.analises.frente_id)
  WHERE id = p_analise AND estado = 'sinal';
  RETURN CASE WHEN FOUND THEN p_analise END;
EXCEPTION WHEN unique_violation THEN
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.pedir_analise(bigint, text, text) IS 'Workflow 83: anota o pedido à Analista, um por vez, com a versão da cerca e o roteiro das aberturas que ela vê (DEC-280, DEC-501).';
REVOKE ALL ON FUNCTION ml.pedir_analise(bigint, text, text) FROM PUBLIC;

-- A do sql/194, com a escolha conferida pelo roteiro do pedido (DEC-501).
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
        IF (a.numeros->'base'->>'contatos')::integer < COALESCE(f.amostra_minima, c.amostra_minima) THEN v_mot := 'sem_base'; EXIT conferir; END IF;
        IF f.estado <> 'ativa' OR c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'frente_parada'; EXIT conferir; END IF;
      END IF;
      IF v_tipo = 'escolher_abertura' THEN
        -- O número é da lista da cerca de quando ela foi pedida; o Jean aprovou outra no meio, recusa.
        IF a.cerca_versao IS DISTINCT FROM c.versao THEN v_mot := 'cerca_mudou'; EXIT conferir; END IF;
        -- O número é da lista do roteiro de quando ela foi pedida (DEC-501): uma versão nova do roteiro ficou testada no
        -- meio, o número apontaria para outro texto, e recusa. O pedido de antes do sql/252 (sem o roteiro) segue como era.
        IF a.roteiro_id IS NOT NULL AND a.roteiro_id IS DISTINCT FROM (ml.abertura_do_nicho(f.nicho)->>'roteiro_id')::bigint THEN
          v_mot := 'roteiro_mudou'; EXIT conferir;
        END IF;
        v_ab := ml.aberturas_do_nicho(f.nicho);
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
COMMENT ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) IS 'Workflow 83: confere a análise (uma mudança, dos 4 tipos, com a métrica, o contrapeso e a data; sem nome de contato nem mensagem copiada; a mudança de dado só com a base na amostra mínima da frente, DEC-288) e aplica a mudança permitida ou guarda a proposta ao Jean (DEC-280, trava 66). Desde a DEC-501, a escolha da abertura vale só para o roteiro do pedido (roteiro_mudou).';
REVOKE ALL ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) FROM PUBLIC;

-- ---------- 3. O número que o Jean passou ----------
-- A origem gravada: "o Jean passou", a data e, se ele disse, de onde (até 200 letras, numa linha).
CREATE OR REPLACE FUNCTION ml.origem_jean_passou(p_detalhe text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT 'o Jean passou, por outro meio (não veio do Google), em ' || to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
         || COALESCE(': ' || NULLIF(left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 200), ''), '');
$fn$;
COMMENT ON FUNCTION ml.origem_jean_passou(text) IS 'A origem do número que o Jean passou para uma prospecção (DEC-501, trava 18): "o Jean passou", a data e o detalhe dele.';
REVOKE ALL ON FUNCTION ml.origem_jean_passou(text) FROM PUBLIC;

-- A base legal da indicação do Jean (a mesma do recado avulso, sql/023: o legítimo interesse), para a prospecção.
CREATE OR REPLACE FUNCTION ml.base_legal_jean_passou()
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT 'legítimo interesse (LGPD, art. 7º, IX): o número que o Jean passou, para uma oferta ligada à atividade da pessoa ou da empresa; quem pede para sair sai para sempre'::text;
$fn$;
COMMENT ON FUNCTION ml.base_legal_jean_passou() IS 'A base legal do número que o Jean passou para uma prospecção (DEC-501, trava 18): o legítimo interesse, como na indicação do Jean.';
REVOKE ALL ON FUNCTION ml.base_legal_jean_passou() FROM PUBLIC;

-- A primeira mensagem a um número que o Jean passou: não cita o Jean (a primeira mensagem nunca cita) nem diz que o
-- número veio do Google (não veio). Devolve o motivo da recusa, ou nada.
CREATE OR REPLACE FUNCTION ml.abertura_do_numero_do_jean(p_a text, p_b text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN concat_ws(' ', p_a, p_b) ~* '\mjean\M' THEN 'abertura_cita_o_jean'
              WHEN concat_ws(' ', p_a, p_b) ~* '\mgoogle\M' THEN 'abertura_cita_google' END;
$fn$;
COMMENT ON FUNCTION ml.abertura_do_numero_do_jean(text, text) IS 'A primeira mensagem (a A e a B) da prospecção com um número que o Jean passou (DEC-501, trava 18): recusa a que cita o Jean (abertura_cita_o_jean) ou o Google (abertura_cita_google).';
REVOKE ALL ON FUNCTION ml.abertura_do_numero_do_jean(text, text) FROM PUBLIC;

-- Para o 21: o contato é um número que o Jean passou numa prospecção? A IA sabe que veio de uma indicação e, se
-- perguntarem, diz isso, sem dizer de quem e nunca "do Google".
CREATE OR REPLACE FUNCTION ml.numero_que_o_jean_passou(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT k.origem = 'indicacao_jean' AND mi.papel = 'prospeccao'
                   FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.numero_que_o_jean_passou(bigint) IS 'Workflow 21 (DEC-501): o contato de uma prospecção com a origem indicacao_jean; a IA diz que o número veio de uma indicação, sem dizer de quem, nunca "do Google".';
REVOKE ALL ON FUNCTION ml.numero_que_o_jean_passou(bigint) FROM PUBLIC;

-- A ml.comando_criar_missao do sql/247, com o número que o Jean passou (DEC-501). O resto é igual.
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
  v_quem jsonb := '{}';
BEGIN
  -- A prospecção da AVX (DEC-462, trava 140): só com o avx.prospeccao ligado e só nos nichos da AVX da lista; o nicho da
  -- AVX nunca numa prospecção de outro negócio. Antes de tudo, também para a rodada nova e a indicação.
  v_mot := ml.prospeccao_avx_recusa(p_briefing);
  IF v_mot IS NOT NULL THEN
    RETURN ml.recusar_comando('criar_missao',
      CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, v_mot);
  END IF;
  -- A indicação de quem decide, pela ordem do Jean (DEC-465): o caminho da DEC-196 numa prospecção que já existe.
  IF p_briefing->>'tipo_lote' = 'indicacao' THEN
    RETURN ml.indicacao_do_jean(p_briefing, p_contatos, p_mensagem);
  END IF;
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
  -- O recado a um contato que já está no banco (DEC-354): pelo número dele no banco (o contato_id) ou pelo nome do
  -- CRM, sem o Jean digitar o telefone. Vira o recado na missão do contato, como o recado a quem escreveu.
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.contato_do_recado(p_contatos);
    IF r IS NOT NULL THEN
      IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
      v_quem := jsonb_build_object('para', jsonb_build_object('contato_id', (r->>'contato_id')::bigint, 'nome', r->>'nome'));
      p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
      p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
    END IF;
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
  -- Os retornos da prospecção (DEC-182, DEC-183): 0, 1 ou 2 (vazio é 2) e o retorno a frio, ligado ou não.
  IF (p_briefing ? 'retornos' AND NOT (jsonb_typeof(p_briefing->'retornos') = 'number' AND p_briefing->>'retornos' IN ('0', '1', '2')))
     OR (p_briefing ? 'retorno_a_frio' AND jsonb_typeof(p_briefing->'retorno_a_frio') <> 'boolean') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'retornos_invalidos');
  END IF;
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_contatos');
  END IF;
  -- O número que o Jean passou (DEC-501, trava 18): numa prospecção nova, o contato de origem indicacao_jean entra com
  -- a origem "o Jean passou" e a base legal da indicação do Jean, gravadas pelo servidor; a primeira mensagem (a A e a
  -- B) não cita o Jean nem diz que o número veio do Google, porque não veio.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem')
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_contatos) e WHERE jsonb_typeof(e) = 'object' AND e->>'origem' = 'indicacao_jean') THEN
    v_mot := ml.abertura_do_numero_do_jean(p_mensagem, p_briefing->'roteiro'->>'abertura_b');
    IF v_mot IS NOT NULL THEN RETURN ml.recusar_comando('criar_missao', NULL, v_mot); END IF;
    SELECT jsonb_agg(CASE WHEN jsonb_typeof(x.e) = 'object' AND x.e->>'origem' = 'indicacao_jean'
                          THEN x.e || jsonb_build_object('origem_detalhe', ml.origem_jean_passou(x.e->>'origem_detalhe'),
                                                         'base_legal', ml.base_legal_jean_passou())
                          ELSE x.e END ORDER BY x.o)
      INTO p_contatos FROM jsonb_array_elements(p_contatos) WITH ORDINALITY x(e, o);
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
        -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51).
        WHEN COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN 'ja_recebeu_a_frio'
        -- Uma marca não aborda a frio quem já é contato da outra (DEC-496, fluxo prospeccao-avx.md seção 5); a pessoa que o
        -- Jean nomeia (indicacao_jean) segue livre (DEC-342).
        WHEN COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
             AND ml.contato_da_outra_marca(c->>'numero_hmac', v_neg) THEN 'contato_da_outra_marca'
        WHEN ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN 'mesma_empresa'
        WHEN COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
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
      -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51);
      -- a pessoa que o Jean nomeia (indicacao_jean) segue livre (DEC-342).
      ELSIF COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'ja_recebeu_a_frio');
      ELSIF COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
            AND ml.contato_da_outra_marca(c->>'numero_hmac', v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'contato_da_outra_marca');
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
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END,
      retornos = CASE WHEN v_papel = 'prospeccao' THEN (p_briefing->>'retornos')::smallint END,
      retorno_a_frio = v_papel = 'prospeccao' AND COALESCE((p_briefing->>'retorno_a_frio')::boolean, false),
      -- A marca e o papel 4 da prospecção (DEC-256, DEC-462): o gatilho missoes_marca rodou antes do papel e do negócio.
      marca = CASE WHEN v_papel = 'prospeccao' AND v_neg IN ('rxsync', 'avx') THEN v_neg ELSE marca END,
      papel_negocio = CASE WHEN v_papel = 'prospeccao' THEN 4 ELSE papel_negocio END
    WHERE id = v_mis;
    IF v_papel = 'prospeccao' THEN
      UPDATE ml.contatos k SET marca = mi.marca, papel_negocio = mi.papel_negocio
      FROM ml.missoes mi WHERE mi.id = v_mis AND k.missao_id = v_mis
        AND (k.marca IS DISTINCT FROM mi.marca OR k.papel_negocio IS DISTINCT FROM mi.papel_negocio);
    END IF;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  -- Na RXSync e na AVX, para fora é sempre a equipe, nunca o nome do Jean (trava 101, DEC-333, DEC-462, DEC-496): a
  -- frase do manual de cada uma; só o negócio de outro nome (sem manual de marca) segue com o Jean.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    v_mot := CASE WHEN v_neg = 'avx' THEN 'a equipe da AVX, que cuida pessoalmente de cada projeto'
                  WHEN v_neg = 'rxsync' THEN 'a equipe da RXSync, que cuida pessoalmente da implantação'
                  ELSE 'o Jean, que cuida pessoalmente da implantação' END;
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), v_mot)
    WHERE id = v_mis AND NOT (v_mot = ANY (COALESCE(pode_dizer, '{}')));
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
  RETURN r || jsonb_build_object('na_fila', n) || v_quem;
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272); quem já recebeu mensagem a frio dela, de uma lista, fica de fora (DEC-391); a indicação de quem decide pela ordem do Jean, no tipo_lote indicacao (DEC-465); a prospecção da AVX só com o avx.prospeccao ligado e só nos nichos da AVX, e o nicho da AVX só na AVX; na AVX, o pode dizer leva a equipe, nunca o Jean; a prospecção nova com a marca do negócio e o papel 4 (DEC-256, DEC-462, trava 140, trava 101). A prospecção de um negócio recusa (contato_da_outra_marca) quem já é contato do outro, salvo a pessoa que o Jean indica (DEC-496); o pode dizer da RXSync e da AVX leva "a equipe", nunca o Jean (trava 101). Desde a DEC-501: na prospecção nova, o número que o Jean passou (indicacao_jean) entra com a origem "o Jean passou" e a base legal da indicação do Jean, e a primeira mensagem não cita o Jean nem o Google.';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
