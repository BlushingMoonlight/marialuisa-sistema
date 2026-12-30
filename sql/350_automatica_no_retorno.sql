-- O que é: a resposta automática no meio do retorno não é resposta de gente (DEC-612, travas 52, 53 e 129).
--   1. O resto do retorno (e da iniciativa dela) sai no ritmo normal, como na abertura (DEC-515), pelo mesmo reconhecimento.
--   2. A quem já conversou com ela, a automática não marca "só um robô", não para os retornos, não apaga o próximo e não zera a conta.
--   A pessoa que escreve no meio continua tirando o resto da fila (DEC-346), e quem só um robô respondeu continua sem retorno (DEC-370).
--   3. O "voltar os retornos" do Jean solta quem estava como "só um robô", menos quem pediu para sair, a lista e o número da assistente.
-- Quem usa: o 60 (o CRM), o 22 (a ml.parte_pode_sair), o 21 (a ml.calar_resposta_automatica e o "Gravar a resposta") e o 61 (os retornos).
-- Pode rodar de novo: sim, só recria funções; nenhum dado muda.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O reconhecimento da abertura (sql/264), agora também no retorno e na iniciativa dela.
CREATE OR REPLACE FUNCTION ml.automatica_da_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT e.automatica IS NOT NULL
        OR (NOT ml.pessoa_leu_a_abertura(e.texto)
            -- Fora da abertura (o retorno e a iniciativa dela, DEC-612), a pessoa já a conhece: o texto pronto só conta inteiro ou
            -- rápido demais para alguém ter escrito; e quem a chama pelo nome já estava escrevendo quando o balão chegou, é pessoa.
            AND ((ml.resposta_automatica(e.texto) IS NOT NULL
                  AND (h.abertura OR ml.so_texto_pronto(e.texto)
                       OR (ml.texto_plano(e.texto) !~ '\mmaria\M'
                           AND ml.rapido_demais(e.texto, extract(epoch FROM e.criada_em - h.enviada_em)::numeric))))
                 OR (ml.cara_de_saudacao(e.texto) AND (h.abertura OR ml.texto_plano(e.texto) !~ '\mmaria\M') AND ml.rapido_demais(e.texto, extract(epoch FROM e.criada_em - h.enviada_em)::numeric))
                 -- A segunda mensagem da mesma saudação, até 3 segundos depois da primeira.
                 OR EXISTS (SELECT 1 FROM ml.mensagens o
                            WHERE o.contato_id = e.contato_id AND o.direcao = 'entrada' AND o.id < e.id AND o.tipo = 'texto'
                              AND o.criada_em >= h.enviada_em AND o.criada_em > e.criada_em - interval '3 seconds'
                              AND NOT ml.pessoa_leu_a_abertura(o.texto) AND ml.cara_de_saudacao(o.texto)
                              AND (h.abertura OR ml.texto_plano(o.texto) !~ '\mmaria\M')
                              AND ml.rapido_demais(o.texto, extract(epoch FROM o.criada_em - h.enviada_em)::numeric))))
    FROM ml.mensagens e
    -- O primeiro balão da abertura (ou da rodada nova), do retorno ou da iniciativa dela (DEC-612) que saiu até 5 minutos antes;
    -- o recado do Jean e a resposta a quem escreveu, nunca.
    CROSS JOIN LATERAL (SELECT x.enviada_em, NOT x.retorno AND x.iniciativa IS NULL AS abertura
                        FROM ml.mensagens x LEFT JOIN ml.lotes l ON l.id = x.lote_id
                        WHERE x.contato_id = e.contato_id AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL
                          AND (x.retorno OR l.tipo IN ('primeiro', 'retomada') OR (x.iniciativa IS NOT NULL AND l.tipo IS DISTINCT FROM 'recado'))
                          AND x.enviada_em <= e.criada_em
                          AND x.enviada_em > e.criada_em - interval '5 minutes'
                        ORDER BY x.enviada_em DESC LIMIT 1) h
    WHERE e.id = p_mensagem AND e.direcao = 'entrada' AND e.tipo = 'texto'), false);
$fn$;

-- O 21 tira da fila o que ela ainda não mandou antes de chamar a IA: o resto do retorno fica, se no meio só chegou a automática.
CREATE OR REPLACE FUNCTION ml.outra_no_meio_do_retorno(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.mensagens m JOIN ml.mensagens h ON h.id = m.parte_de AND h.estado = 'enviada'
      JOIN ml.mensagens e ON e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.criada_em >= h.enviada_em
      JOIN ml.mensagens s ON s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > e.id AND s.estado IN ('na_fila', 'retida', 'enviada')
    WHERE m.id = p_mensagem AND (m.retorno OR m.iniciativa = 'retomada') AND s.id <> h.id AND s.parte_de IS DISTINCT FROM h.id);
$fn$;
COMMENT ON FUNCTION ml.outra_no_meio_do_retorno(bigint) IS 'Depois do primeiro balão deste retorno chegou uma mensagem, e outra saída (a resposta dela ou o recado do Jean) já foi escrita: o resto do retorno não sai por cima (DEC-612).';
REVOKE ALL ON FUNCTION ml.outra_no_meio_do_retorno(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.so_automatica_no_retorno(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT NOT ml.outra_no_meio_do_retorno(m.id) AND (
        SELECT bool_and(ml.automatica_da_abertura(e.id)) FROM ml.mensagens e
        WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.criada_em >= h.enviada_em)
    FROM ml.mensagens m JOIN ml.mensagens h ON h.id = m.parte_de AND h.estado = 'enviada'
    WHERE m.id = p_mensagem AND (m.retorno OR m.iniciativa = 'retomada')), false);
$fn$;
COMMENT ON FUNCTION ml.so_automatica_no_retorno(bigint) IS 'O balão do retorno (ou da retomada) em que, desde o primeiro, só chegou a resposta automática da empresa: ele fica na fila (DEC-612).';
REVOKE ALL ON FUNCTION ml.so_automatica_no_retorno(bigint) FROM PUBLIC;

-- A do sql/264, com a resposta escrita no meio do retorno.
CREATE OR REPLACE FUNCTION ml.parte_pode_sair(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; a ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.parte_de IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO a FROM ml.mensagens p
  WHERE (p.id = m.parte_de OR p.parte_de = m.parte_de) AND p.id < m.id ORDER BY p.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF a.estado IN ('descartada', 'retida') THEN RETURN 'parte_sem_a_anterior'; END IF;
  IF a.estado <> 'enviada' THEN RETURN 'esperar'; END IF;
  a.enviada_em := COALESCE(a.enviada_em, a.criada_em);
  -- O contato escreveu depois da anterior: o resto dela (os balões da abertura, da rodada nova, as partes da resposta)
  -- não sai, e a resposta seguinte lê o que ele disse (DEC-346; o retorno já era assim). O recado do Jean e o material
  -- que ela prometeu ("te mando a apresentação") saem inteiros.
  IF m.tipo <> 'material' AND (m.retorno OR NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'))
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                   AND e.criada_em >= a.enviada_em
                   -- A resposta automática da empresa não é a pessoa (DEC-515, trava 129): a pergunta da abertura sai.
                   AND NOT ml.automatica_da_abertura(e.id)) THEN
    RETURN 'respondeu_a_primeira';
  END IF;
  -- A automática que a IA leu como pessoa e respondeu, ou a que o Jean respondeu, no meio do retorno (DEC-612): o resto não sai por cima.
  IF ml.outra_no_meio_do_retorno(m.id) THEN RETURN 'respondeu_a_primeira'; END IF;
  IF (m.lote_id IS NOT NULL OR m.retorno) AND a.enviada_em < now() - interval '2 hours' THEN RETURN 'parte_velha'; END IF;
  IF a.enviada_em > now() - ml.intervalo_entre_partes(m.texto, m.id) THEN RETURN 'esperar'; END IF;
  RETURN NULL;
END
$fn$;

-- A do sql/244, que não tira o resto do retorno por uma automática.
CREATE OR REPLACE FUNCTION ml.tirar_respostas_na_fila(p_contato bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; m integer;
BEGIN
  -- A resposta dela que ainda não saiu, inteira (também a parte cuja primeira já saiu: a nova lê o que ele disse).
  -- A que está saindo agora (o "digitando...") não volta atrás.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
    AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes')
    -- A frase do roteiro da retida (DEC-491, trava 143), com as partes dela, fica: o "Gravar a resposta" do 21 roda logo
    -- depois do "Registrar a retida", e ela é a resposta desta mensagem. Só sai se a pessoa escreveu de novo depois dela.
    AND NOT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas s
                    WHERE s.contato_id = p_contato AND s.mensagem_id IS NOT NULL
                      AND (ml.mensagens.id = s.mensagem_id OR ml.mensagens.parte_de = s.mensagem_id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e
                                      WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id > s.mensagem_id))
    -- O resto do retorno, quando no meio só chegou a automática da empresa (DEC-612): quem decide é a ml.parte_pode_sair.
    AND NOT ml.so_automatica_no_retorno(ml.mensagens.id);
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- A resposta dela que ficou retida (fora a conversa segurada e o envio incerto) também dá lugar à nova, e o "pode"
  -- que esperava por ela sai: nada velho se solta depois (DEC-346).
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'soltar_mensagem' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.mensagens x
                WHERE x.id = NULLIF(regexp_replace(COALESCE(o.campos->>'mensagem_id', ''), '[^0-9]', '', 'g'), '')::bigint
                  AND x.contato_id = p_contato AND x.lote_id IS NULL);
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'retida' AND lote_id IS NULL AND tipo = 'texto'
    AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
    AND COALESCE(motivo, '') NOT IN ('segurada') AND NOT ml.nao_se_solta(motivo)
    AND tentativas = 0;
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- Os balões dela (a abertura, a rodada nova) que ainda não saíram: cancelados; o recado do Jean sai inteiro.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'respondeu_a_primeira'
  FROM ml.lotes l
  WHERE l.id = x.lote_id AND l.tipo <> 'recado' AND x.contato_id = p_contato AND x.direcao = 'saida'
    AND x.estado = 'na_fila' AND x.parte_de IS NOT NULL
    AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- E a fila não reescreve depois deles: quem responde é o 21, agora (nada em dobro).
  UPDATE ml.mensagens h SET baloes_conferidos_em = now()
  FROM ml.lotes l
  WHERE l.id = h.lote_id AND l.tipo <> 'recado' AND h.contato_id = p_contato AND h.direcao = 'saida'
    AND h.parte_de IS NULL AND h.baloes_conferidos_em IS NULL AND h.estado = 'enviada';
  -- A correção que esperava o "pode" dá lugar à resposta nova (DEC-346): as duas não saem.
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'aprovar_lote' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
                WHERE c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado AND l.id::text = o.campos->>'lote_id');
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE x.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND x.estado = 'na_fila';
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  RETURN n;
END
$fn$;

-- Uma pessoa já conversou com ela neste número: escreveu antes, e ela respondeu ou continuou depois. A que só um robô respondeu, não.
CREATE OR REPLACE FUNCTION ml.ja_falou_com_pessoa(p_contato bigint, p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NOT ml.so_robo_na_pessoa(p_contato) AND EXISTS (
    SELECT 1 FROM ml.mensagens e JOIN ml.mensagens o ON o.contato_id = e.contato_id AND o.direcao = 'entrada' AND o.id <> e.id
    WHERE e.id = p_mensagem AND e.contato_id = p_contato
      AND o.automatica IS NULL AND ml.mensagem_automatica(o.id) IS NULL AND NOT ml.automatica_da_abertura(o.id)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada'
                    AND s.enviada_em > o.criada_em AND s.enviada_em <= e.criada_em));
$fn$;
COMMENT ON FUNCTION ml.ja_falou_com_pessoa(bigint, bigint) IS 'Uma pessoa já conversou com ela neste contato, antes desta mensagem (DEC-612): a automática de agora não a transforma em "só um robô".';
REVOKE ALL ON FUNCTION ml.ja_falou_com_pessoa(bigint, bigint) FROM PUBLIC;

-- A ml.crm_conversa contou a automática como resposta quando ela chegou (a conta zerada, a base nova): volta ao que era, pela última
-- palavra da pessoa. Assim o próximo retorno fica marcado, e a automática a cada retorno nunca faz a conta recomeçar.
CREATE OR REPLACE FUNCTION ml.automatica_nao_conta(p_contato bigint, p_mensagem bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v_pessoa timestamptz; v_dela timestamptz; v_jean timestamptz; v_n integer; v_ultimo timestamptz;
BEGIN
  v_pessoa := (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id <> p_mensagem
                 AND e.automatica IS NULL AND ml.mensagem_automatica(e.id) IS NULL AND NOT ml.automatica_da_abertura(e.id));
  IF v_pessoa IS NULL THEN RETURN; END IF;
  v_dela := (SELECT max(s.enviada_em) FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' AND NOT s.retorno);
  FOR x IN SELECT r.id FROM ml.relacoes r JOIN ml.contatos k ON k.id = p_contato
           WHERE r.pessoa_id = k.pessoa_id AND r.tipo = ml.tipo_do_contato(k.id) AND r.aberta FOR UPDATE OF r LOOP
    -- O Jean que mudou a etapa ou mandou os retornos voltarem recomeçou a conta: só o que veio depois.
    v_jean := (SELECT max(a.quando) FROM ml.atividades a WHERE a.relacao_id = x.id AND (a.tipo = 'jean_contou' OR a.texto LIKE '%os retornos volta%' OR a.texto LIKE 'Os retornos volta%'));
    SELECT count(*), max(a.quando) INTO v_n, v_ultimo FROM ml.atividades a
    WHERE a.relacao_id = x.id AND a.tipo = 'retorno' AND a.texto ~ '^Retorno [0-9]+( enviado|: achou)' AND a.quando > GREATEST(v_pessoa, v_jean);
    UPDATE ml.relacoes SET retornos_feitos = v_n, ultimo_retorno_em = v_ultimo, ultima_resposta_em = v_pessoa,
      retorno_base_em = GREATEST(v_pessoa, v_dela, v_jean) WHERE id = x.id;
    PERFORM ml.agendar_retorno(x.id);
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.automatica_nao_conta(bigint, bigint) IS 'Desfaz no acompanhamento o que a resposta automática contou como resposta da pessoa: a conta dos retornos, a base e o próximo (DEC-612).';
REVOKE ALL ON FUNCTION ml.automatica_nao_conta(bigint, bigint) FROM PUBLIC;

-- A do sql/196, com a exceção de quem já conversou com ela.
CREATE OR REPLACE FUNCTION ml.marcar_so_robo(p_contato bigint, p_humano boolean DEFAULT false)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_pessoa boolean; v_papel text; v_tipo text; v_seguidas integer; v_ultima timestamptz; v_entrada bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- Uma vez por mensagem do contato: a mesma respondida de novo (o 22, o 05) não conta duas vezes.
  v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
  -- Quem já conversou com ela não vira "só um robô" (DEC-612): a automática não para os retornos nem apaga o próximo.
  v_pessoa := ml.ja_falou_com_pessoa(k.id, v_entrada);
  UPDATE ml.contatos SET so_robo_em = CASE WHEN v_pessoa THEN so_robo_em ELSE COALESCE(so_robo_em, now()) END,
         robo_seguidas = robo_seguidas + CASE WHEN v_entrada IS NOT NULL AND v_entrada = robo_ultima_entrada THEN 0 ELSE 1 END,
         robo_ultima_entrada = v_entrada
  WHERE id = k.id RETURNING robo_seguidas INTO v_seguidas;
  SELECT mi.papel INTO v_papel FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF v_pessoa THEN
    -- Também a que só a IA reconheceu fica marcada: sem a marca, ela seria a "última palavra da pessoa" do retorno seguinte, e a conta
    -- nunca chegaria ao limite.
    UPDATE ml.mensagens SET automatica = COALESCE(automatica, 'saudacao') WHERE id = v_entrada;
    PERFORM ml.automatica_nao_conta(k.id, v_entrada);
  ELSIF v_papel = 'prospeccao' THEN
    v_tipo := ml.tipo_do_contato(k.id);
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now(), retorno_em = NULL
    WHERE NOT retornos_parados
      AND (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id AND tipo = v_tipo));
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'so_robo'
    WHERE m.retorno AND m.estado IN ('na_fila', 'retida')
      AND m.contato_id IN (SELECT x.id FROM ml.contatos x
                           WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac
                              OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  END IF;
  -- O robô seguido (DEC-373): a resposta dela à mensagem automática não sai. A resposta automática de ausência ou de
  -- saudação (DEC-424, trava 129) não recebe resposta já na primeira: ela espera a resposta de uma pessoa. Só a dela a esta conversa (sem lote: o
  -- recado e a ordem do Jean ficam), gravada depois da última entrada do contato.
  IF v_seguidas >= 2 OR ml.entrada_automatica(k.id, p_humano) IS NOT NULL THEN
    v_ultima := (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = CASE WHEN v_seguidas >= 2 THEN 'robo_seguido' ELSE 'resposta_automatica' END
    WHERE m.contato_id = k.id AND m.direcao = 'saida' AND NOT m.retorno AND m.lote_id IS NULL
      AND m.estado IN ('na_fila', 'retida') AND m.criada_em >= COALESCE(v_ultima, '-infinity'::timestamptz);
  END IF;
  RETURN k.so_robo_em IS NULL AND NOT v_pessoa;
END
$fn$;

-- A do sql/348, com o "voltar os retornos" do Jean soltando também quem estava como "só um robô".
CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  v_robo   boolean := false;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa', 'mudar_retorno') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      -- Já eram, pela busca ou por outra palavra: agora com a do Jean sobre estas duas, que tira a dúvida da ml.mesma_clinica (DEC-574). As
      -- duas linhas vão juntas, na mesma hora: é assim que a palavra vale para o par.
      INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto)
      SELECT u.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM' FROM unnest(ARRAY[v_pes.id, v_outra.id]) u(id)
      WHERE NOT EXISTS (SELECT 1 FROM ml.atividades a JOIN ml.atividades b ON b.quando = a.quando
                        WHERE a.pessoa_id = v_pes.id AND b.pessoa_id = v_outra.id AND a.quem = 'jean' AND b.quem = 'jean'
                          AND a.texto = 'O Jean contou: é a mesma empresa de outra pessoa do CRM' AND b.texto = a.texto);
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    -- O negócio que o Jean disse vai junto (DEC-393); sem ele, o que a empresa já tinha, e senão vazio.
    UPDATE ml.pessoas SET empresa_id = v_emp,
      empresa_negocio = COALESCE(CASE WHEN p_pedido->>'negocio' IN ('avx', 'rxsync') THEN p_pedido->>'negocio' END,
                                 v_pes.empresa_negocio, v_outra.empresa_negocio)
    WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos', 'mudar_retorno') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    -- O "voltar" solta também quem estava como "só um robô" (DEC-612): a marca mora no contato e, sem tirá-la, nada voltava. Vale para
    -- todo contato com um número da pessoa; nunca com um número que pediu para sair, está na lista do não responder ou é o da assistente.
    IF v_acao = 'voltar_retornos' AND NOT EXISTS (
         SELECT 1 FROM ml.contatos x WHERE (x.pessoa_id = v_pes.id OR x.numero_hmac IN (SELECT y.numero_hmac FROM ml.contatos y WHERE y.pessoa_id = v_pes.id))
           AND (x.estado = 'saiu' OR ml.pediu_silencio(x.numero_hmac) OR ml.numero_e_da_assistente(x.numero_hmac))) THEN
      UPDATE ml.contatos x SET so_robo_em = NULL, robo_seguidas = 0, robo_ultima_entrada = NULL
      WHERE x.so_robo_em IS NOT NULL
        AND (x.pessoa_id = v_pes.id OR x.numero_hmac IN (SELECT y.numero_hmac FROM ml.contatos y WHERE y.pessoa_id = v_pes.id));
      v_robo := FOUND;
    END IF;
    -- A marca do Jean (DEC-385): o "parar" grava a data em parados_pelo_jean_em, que o robô nunca tira; o "voltar" tira
    -- a marca dele e a do robô.
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos'),
           parados_pelo_jean_em = CASE WHEN v_acao = 'parar_retornos' THEN now() END,
           parados_por_robo_em = CASE WHEN v_acao = 'parar_retornos' THEN parados_por_robo_em END,
           -- Solto do robô, a conta começa de agora: nem o retorno nem o fim saem na hora (trava 53).
           retorno_base_em = CASE WHEN v_robo THEN now() ELSE retorno_base_em END,
           retornos_feitos = CASE WHEN v_robo THEN 0 ELSE retornos_feitos END,
           ultimo_retorno_em = CASE WHEN v_robo THEN NULL ELSE ultimo_retorno_em END
    WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    -- No número da assistente da clínica, nada volta (DEC-609): o Jean sabe na resposta.
    IF v_acao = 'voltar_retornos' AND NOT EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.pessoa_id = v_pes.id AND x.tipo = ANY (v_lista) AND NOT x.retornos_parados)
       AND EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.pessoa_id = v_pes.id AND x.tipo = ANY (v_lista) AND x.parados_pela_assistente_em IS NOT NULL) THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'numero_da_assistente');
      RETURN jsonb_build_object('ok', false, 'motivo', 'numero_da_assistente', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- A data do próximo retorno (DEC-569).
  IF v_acao = 'mudar_retorno' THEN
    RETURN ml.marcar_o_retorno(r.id, p_pedido->>'data') || jsonb_build_object('acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    -- A data que ele tinha marcado para o retorno sai junto (DEC-569): vale a etapa nova.
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_marcado_em = NULL, retorno_marcado_no = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;
