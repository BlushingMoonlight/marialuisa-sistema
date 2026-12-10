-- 135: o aviso de IA sai inteiro (DEC-347, substitui a DEC-306 e a DEC-314).
-- O que é: a decisão do Jean de 10/12/2026: a primeira mensagem sai sem citar a IA. Saem o balão "assistente virtual"
-- na frente da primeira mensagem de prospecção (ml.separar_abertura sem o ramo do aviso), a medição da taxa de
-- resposta com e sem o aviso (o painel do 81 e a "Ler estado", ml.painel_touch_points) e a comparação no resumo da
-- semana (ml.resumo_da_semana); as funções só dele saem (ml.texto_aviso_ia, ml.abertura_sem_saudacao,
-- ml.apresenta_de_novo, ml.medir_aviso_ia, ml.taxa_das_primeiras, ml.comparar_aviso_ia, ml.acertar_aviso_antigo).
-- Os touch points rxsync.aviso_ia e avx.aviso_ia ficam desligados e não construídos (não ligam mais), com o registro de
-- quando o Jean os mudou guardado. As colunas mensagens.aviso_ia e mensagens.aviso_ia_antigo ficam, sem uso, com o que
-- já marcaram (tirá-las apagaria dado). Fica o limite de nunca negar ser IA quando perguntada a sério (DEC-033): a
-- resposta fixa e a conferência do "sou uma pessoa" não mudam.
-- Quem usa: o 22 (ml.separar_abertura), o 81 e a "Ler estado" (ml.painel_touch_points), o 30 no resumo da semana
-- (ml.resumo_da_semana).
-- Pode rodar de novo: sim (CREATE OR REPLACE, DROP FUNCTION IF EXISTS, os UPDATE só trocam o que ainda não trocaram).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. A primeira mensagem sem o balão do aviso (sobre a do sql/113).
CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_tipo text; v_b text[]; i integer;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND x.tipo = 'texto' AND l.tipo IN ('primeiro', 'retomada', 'recado');
  IF NOT FOUND THEN RETURN false; END IF;
  SELECT l.tipo INTO v_tipo FROM ml.lotes l WHERE l.id = m.lote_id;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id) THEN RETURN false; END IF;
  v_b := ml.baloes_do_texto(m.texto);
  -- Para fora, um nome só e a marca no feminino, na primeira mensagem e na rodada nova (o recado é o texto do Jean).
  IF v_tipo IN ('primeiro', 'retomada') THEN
    v_b := ARRAY(SELECT ml.nome_e_marca(b) FROM unnest(v_b) WITH ORDINALITY u(b, o) ORDER BY o);
  END IF;
  IF cardinality(v_b) < 2 THEN
    -- Um balão só: sai como veio, com o nome e a marca acertados (o verdadeiro faz a fila ler o texto de novo).
    IF v_tipo IN ('primeiro', 'retomada') AND cardinality(v_b) = 1 AND v_b[1] IS DISTINCT FROM btrim(m.texto) THEN
      UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
      RETURN true;
    END IF;
    RETURN false;
  END IF;
  UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
  FOR i IN 2 .. COALESCE(cardinality(v_b), 0) LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, depois_da_missao)
    VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_b[i], m.tipo, 'na_fila', m.id, m.depois_da_missao);
  END LOOP;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: a primeira mensagem, a rodada nova e o recado com mais de uma linha saem um balão por linha, na ordem, com o intervalo de pessoa entre eles (DEC-271); na primeira mensagem e na rodada nova, um nome só (a Maria) e a marca no feminino (DEC-314). Sem o aviso de IA (DEC-347): a primeira mensagem sai como foi aprovada. O texto aprovado fica em texto_aprovado; o verdadeiro diz à fila que o texto mudou.';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;

-- 2. O painel de comando e o resumo da semana sem a medição e a comparação do aviso (sobre as do sql/086 e do sql/108).
CREATE OR REPLACE FUNCTION ml.painel_touch_points()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'touch_points', COALESCE((SELECT jsonb_agg(jsonb_build_object('nome', x.nome, 'o_que', x.o_que,
               'estado', CASE WHEN x.nome = 'geral.lead_novo' THEN 'sempre ligado'
                              WHEN x.comando IS NOT NULL THEN 'pelo comando ' || x.comando
                              WHEN NOT x.construido THEN 'a construir'
                              WHEN ml.touch_point_ligado(x.nome) THEN 'ligado'
                              WHEN x.ligado THEN 'ligado, mas parado (o "tudo" da empresa ou o "parar tudo")'
                              ELSE 'desligado' END,
               'mudado_em', to_char(x.mudado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
               'mudado_por', x.mudado_por) ORDER BY x.ordem, x.nome) FROM ml.touch_points x), '[]'::jsonb),
    'eventos_7_dias', COALESCE((SELECT jsonb_object_agg(e.marca || ' ' || e.estado, e.n) FROM (
        SELECT marca, estado, count(*) AS n FROM ml.api_eventos WHERE recebido_em > now() - interval '7 days'
        GROUP BY marca, estado) e), '{}'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.painel_touch_points() IS 'O painel de comando do Jean (seção 5 do plano, DEC-256): cada touch point com o estado (o geral.lead_novo, sempre ligado, DEC-272) e os eventos dos últimos 7 dias por marca e estado, só números; a medição do aviso de IA saiu (DEC-347). Lido pela "Ler estado" e pelo "ver" do 81.';
REVOKE ALL ON FUNCTION ml.painel_touch_points() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resumo_da_semana(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH sem AS (SELECT ((p_dia - 6)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    -- Cada vez que ela chamou o Jean: a pergunta que não sabia e a resposta que segurou.
    'chamou', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.criada_em >= s.de),
    'oficiais', (SELECT count(*) FROM ml.respostas_oficiais r, sem s WHERE r.estado <> 'recusada' AND r.criada_em >= s.de),
    'sem_resposta', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.estado = 'esperando' AND e.criada_em >= s.de),
    'vencidas', ml.respostas_vencidas(p_dia));
$fn$;
COMMENT ON FUNCTION ml.resumo_da_semana(date) IS 'O resumo da semana (seção 7.10, DEC-262): quantas vezes ela chamou o Jean, quantas respostas viraram para todos, o que ficou sem resposta e as respostas vencidas; a comparação do aviso de IA saiu (DEC-347). Só números e os assuntos do arquivo oficial.';
REVOKE ALL ON FUNCTION ml.resumo_da_semana(date) FROM PUBLIC;

-- 3. As funções que eram só do aviso saem.
DROP FUNCTION IF EXISTS ml.comparar_aviso_ia();
DROP FUNCTION IF EXISTS ml.taxa_das_primeiras(text, boolean, timestamptz, timestamptz);
DROP FUNCTION IF EXISTS ml.medir_aviso_ia();
DROP FUNCTION IF EXISTS ml.acertar_aviso_antigo();
DROP FUNCTION IF EXISTS ml.apresenta_de_novo(text);
DROP FUNCTION IF EXISTS ml.abertura_sem_saudacao(text, text);
DROP FUNCTION IF EXISTS ml.texto_aviso_ia(text);

-- 4. Os touch points do aviso: desligados e não construídos (o comando 81 não liga o que não está construído); o
-- registro de quando o Jean os mudou fica.
UPDATE ml.touch_points SET ligado = false, construido = false, mudado_em = now(), mudado_por = 'pr',
       o_que = 'saiu (DEC-347): a primeira mensagem não cita a IA'
WHERE nome IN ('rxsync.aviso_ia', 'avx.aviso_ia') AND (ligado OR construido OR o_que <> 'saiu (DEC-347): a primeira mensagem não cita a IA');

-- 5. As colunas ficam, sem uso.
COMMENT ON COLUMN ml.mensagens.aviso_ia IS 'Sem uso desde a DEC-347 (o aviso de IA saiu): marcou o primeiro balão que era o aviso de IA (DEC-273, DEC-314).';
COMMENT ON COLUMN ml.mensagens.aviso_ia_antigo IS 'Sem uso desde a DEC-347 (o aviso de IA saiu): marcou a primeira mensagem com o aviso no formato antigo (DEC-314).';
