-- 248_esquecer_tudo_e_marca_certa.sql — O "esquecer" leva todos os textos da escalada, o que é guardado tem prazo, o 17
-- lê o estado sem os itens dos pedidos de orçamento nem a pergunta das respostas "pra todos", a Supervisora recebe a marca e a marca_certa também pelo código (DEC-497; travas
-- 23, 82 e 141).
-- O que é: (1) o gatilho ml.esquecer_textos_da_escalada leva também a frase da Supervisora e a primeira retida, com o
--   acerto único de quem já foi esquecido ou apagado; (2) a ml.limpar_diario tira esses textos em 6 meses e os pedidos de
--   orçamento em 30 dias, todo dia; (3) a ml.ler_estado_para_ordem, o estado do 17 sem os itens dos pedidos de orçamento nem a pergunta das respostas "pra todos" (trava 23); (4) a
--   ml.supervisao leva a marca da conversa ao 72; (5) a ml.cita_a_outra_marca na ml.revisar_codigo (a marca_certa pelo código).
-- Quem usa: o 02 (a limpeza), o 17 ("Ler as instruções"), o 21 e o 72 (a supervisão) e o 24 (a Revisora).
-- Pode rodar de novo: sim (CREATE OR REPLACE; o acerto só limpa o que ainda tem texto). Apaga dado: sim, só texto de
--   terceiro de quem já foi esquecido ou apagado e o que passou do prazo. Sem BEGIN/COMMIT (o arquivo inteiro já roda
--   numa transação).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O esquecer leva todos os textos da escalada ----------
CREATE OR REPLACE FUNCTION ml.esquecer_textos_da_escalada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_TABLE_NAME = 'escaladas' THEN
    UPDATE ml.respostas_oficiais SET pergunta = NULL WHERE escalada_id = OLD.id AND pergunta IS NOT NULL;
    RETURN OLD;
  END IF;
  UPDATE ml.respostas_oficiais SET pergunta = NULL
  WHERE pergunta IS NOT NULL AND escalada_id IN (SELECT e.id FROM ml.escaladas e WHERE e.contato_id = NEW.id);
  UPDATE ml.escaladas SET frase_pessoa = NULL, texto_retido = NULL, texto_retido_antes = NULL, frase = NULL
  WHERE contato_id = NEW.id
    AND (frase_pessoa IS NOT NULL OR texto_retido IS NOT NULL OR texto_retido_antes IS NOT NULL OR frase IS NOT NULL);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_textos_da_escalada() IS 'Gatilho (DEC-259, DEC-497): o contato esquecido ou apagado, ou a escalada que sai, levam a frase da pessoa, a frase da Supervisora, as duas respostas retidas e a pergunta guardada "pra todos".';
REVOKE ALL ON FUNCTION ml.esquecer_textos_da_escalada() FROM PUBLIC;

-- O acerto único: quem já foi esquecido ou apagado antes deste arquivo.
UPDATE ml.escaladas e SET frase = NULL, texto_retido_antes = NULL, frase_pessoa = NULL, texto_retido = NULL
FROM ml.contatos k
WHERE k.id = e.contato_id AND (k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL)
  AND (e.frase IS NOT NULL OR e.texto_retido_antes IS NOT NULL OR e.frase_pessoa IS NOT NULL OR e.texto_retido IS NOT NULL);

-- ---------- 2. O que é guardado tem prazo ----------
-- A limpeza de todo dia (a do sql/190), mais a frase da Supervisora, a primeira retida e os pedidos de orçamento.
CREATE OR REPLACE FUNCTION ml.limpar_diario()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n_linhas integer; n_dias integer; n_textos integer; n_recusadas integer; n_consultas integer; n_pedidos integer;
BEGIN
  DELETE FROM ml.diario WHERE em < now() - interval '6 months';
  GET DIAGNOSTICS n_linhas = ROW_COUNT;
  DELETE FROM ml.diario_dias WHERE dia < ((now() - interval '6 months') AT TIME ZONE 'America/Sao_Paulo')::date;
  GET DIAGNOSTICS n_dias = ROW_COUNT;
  -- Os textos da escalada saem em 6 meses (DEC-497): a frase da pessoa, a frase da Supervisora e as duas respostas
  -- retidas (a primeira e a última).
  UPDATE ml.escaladas SET frase_pessoa = NULL, texto_retido = NULL, texto_retido_antes = NULL, frase = NULL
  WHERE criada_em < now() - interval '6 months'
    AND (frase_pessoa IS NOT NULL OR texto_retido IS NOT NULL OR texto_retido_antes IS NOT NULL OR frase IS NOT NULL);
  GET DIAGNOSTICS n_textos = ROW_COUNT;
  UPDATE ml.respostas_oficiais SET pergunta = NULL WHERE criada_em < now() - interval '6 months' AND pergunta IS NOT NULL;
  DELETE FROM ml.respostas_oficiais WHERE estado = 'recusada' AND criada_em < now() - interval '90 days';
  GET DIAGNOSTICS n_recusadas = ROW_COUNT;
  DELETE FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days';
  GET DIAGNOSTICS n_consultas = ROW_COUNT;
  -- Os pedidos de orçamento da AVX saem em 30 dias todo dia (DEC-497), e não só quando o 93 roda.
  DELETE FROM ml.pedidos_de_orcamento WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS n_pedidos = ROW_COUNT;
  RETURN jsonb_build_object('linhas', n_linhas, 'dias', n_dias, 'textos_das_escaladas', n_textos, 'recusadas', n_recusadas,
                            'consultas_livres', n_consultas, 'ordens_diretas', ml.limpar_ordens_diretas(),
                            'pedidos_de_orcamento', n_pedidos);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_diario() IS 'Workflow 02, todo dia: o diário e os totais por dia guardam 6 meses; os totais por mês ficam (DEC-217); a frase da pessoa, a frase da Supervisora, as duas respostas retidas e a pergunta "pra todos" saem em 6 meses, e a resposta recusada em 90 dias (DEC-259, DEC-497); o registro da consulta livre, o das ordens diretas e os pedidos de orçamento saem em 30 dias (travas 119 e 121; DEC-497).';
REVOKE ALL ON FUNCTION ml.limpar_diario() FROM PUBLIC;

-- ---------- 3. O estado para o 17, sem os itens dos orçamentos nem a pergunta das respostas "pra todos" ----------
-- A chamada do 17 pode virar comando (trava 23): os pedidos de orçamento vão só com o número, a marca, a data e quantos
-- itens; as respostas "pra todos", sem a pergunta (que é do contato). O resto é a ml.ler_estado.
CREATE OR REPLACE FUNCTION ml.ler_estado_para_ordem()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_set(jsonb_set(s,
           '{pedidos_de_orcamento}',
           (SELECT COALESCE(jsonb_agg(jsonb_build_object('pedido_id', p.id, 'marca', p.marca, 'recebido_em', p.recebido_em,
                                                         'itens', jsonb_array_length(p.itens)) ORDER BY p.id DESC), '[]')
            FROM ml.pedidos_de_orcamento p)),
           '{empresa,respostas_pra_todos}',
           (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'marca', r.marca, 'escalada_id', r.escalada_id,
                                                         'estado', r.estado, 'motivo', r.motivo, 'desde', r.criada_em,
                                                         'resposta_do_jean', r.texto) ORDER BY r.id), '[]')
            FROM ml.respostas_oficiais r WHERE r.estado <> 'pr_aberto'))
  FROM ml.ler_estado() s;
$fn$;
COMMENT ON FUNCTION ml.ler_estado_para_ordem() IS 'Workflow 17 ("Ler as instruções", a chamada que pode virar comando): a ml.ler_estado sem os itens dos pedidos de orçamento (só quantos) e sem a pergunta das respostas "pra todos", que são texto de terceiro (DEC-497, trava 23).';
REVOKE ALL ON FUNCTION ml.ler_estado_para_ordem() FROM PUBLIC;

-- ---------- 4. A Supervisora recebe a marca ----------
-- A ml.supervisao do sql/076, com a marca da conversa no caso que vai ao 72 (o resto, igual).
CREATE OR REPLACE FUNCTION ml.supervisao(p_mensagem bigint, p_contato bigint, p_modo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; e ml.escaladas; v_empresa boolean; v_texto text; v_t text; v_motivos text[] := '{}';
        v_orient text := ''; v_de text := ''; v_desde bigint;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c
  WHERE c.id = COALESCE(p_contato, (SELECT m.contato_id FROM ml.mensagens m WHERE m.id = p_mensagem));
  IF NOT FOUND THEN RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', ''); END IF;
  IF k.pausado_em IS NOT NULL THEN RETURN jsonb_build_object('caminho', 'parar', 'avisar', false, 'motivo', 'contato_pausado'); END IF;
  SELECT COALESCE(mi.da_empresa, false) INTO v_empresa FROM ml.missoes mi WHERE mi.id = k.missao_id;
  -- O lembrete e o retorno não passam pela porta e não levam a orientação (ela é da resposta à mensagem da escalada).
  IF NOT COALESCE(v_empresa, false) OR COALESCE(p_modo, '') IN ('lembrar', 'retorno') OR p_mensagem IS NULL THEN
    -- Fora das missões da empresa (DEC-259): a resposta do Jean à pergunta ou à resposta retida vai à Maria uma vez, na
    -- próxima resposta àquele contato (o gatilho ml.usar_orientacao a gasta quando ela entra na fila).
    IF COALESCE(p_modo, '') NOT IN ('lembrar', 'retorno') THEN
      SELECT x.* INTO e FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' AND x.tipo IN ('pergunta', 'retida')
      ORDER BY x.id DESC LIMIT 1;
      IF e.id IS NOT NULL THEN
        RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', COALESCE(e.orientacao, ''), 'de', 'jean', 'escalada_id', e.id);
      END IF;
    END IF;
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', '');
  END IF;
  -- A escalada que o Jean liberou: a orientação dele vale para a resposta à mensagem da escalada. Ela fica liberada até
  -- a resposta entrar na fila (o gatilho ml.usar_orientacao); se a IA falhar e o 05 chamar o 21 de novo, a orientação
  -- continua lá, e a mesma mensagem não volta à Supervisora.
  SELECT x.* INTO e FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' ORDER BY x.id DESC LIMIT 1;
  IF e.id IS NOT NULL THEN
    v_orient := COALESCE(e.orientacao, ''); v_de := 'jean';
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                     AND m.id > COALESCE(e.mensagem_id, 0) AND m.id <= p_mensagem) THEN
      RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', v_orient, 'de', v_de, 'escalada_id', e.id);
    END IF;
  END IF;
  -- O texto: todas as mensagens do contato desde a última que saiu dela (ou desde a da escalada liberada), porque o 21
  -- responde pela mais nova e a Maria lê a conversa inteira (DEC-122): o pedido de LGPD seguido de um "obrigado" não
  -- escapa.
  v_desde := GREATEST(COALESCE((SELECT max(m.id) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
                                  AND m.estado = 'enviada' AND m.id < p_mensagem), 0), COALESCE(e.mensagem_id, 0));
  SELECT string_agg(x.texto, E'\n' ORDER BY x.id) INTO v_texto
  FROM (SELECT m.id, m.texto FROM ml.mensagens m
        WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.texto IS NOT NULL AND m.id > v_desde AND m.id <= p_mensagem
        ORDER BY m.id DESC LIMIT 10) x;
  IF v_texto IS NULL THEN
    SELECT m.texto INTO v_texto FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  END IF;
  v_t := lower(translate(COALESCE(v_texto, ''), 'áàâãäéêèëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'));
  -- O pedido de LGPD: sempre ao Jean, sem a IA (DEC-212, trava 59), antes de qualquer atalho.
  IF v_t ~ '(lgpd|anpd|dados pessoais|meus dados|nossos dados|titular dos dados|(que|quais) dados|(apag|exclu|delet|remov)[a-z]*( todos)?( os)? (meus |nossos )?dados|portabilidade)' THEN
    RETURN ml.escalar_contato(k.id, p_mensagem, 'escalar', 'lgpd', 'Pedido sobre os dados pessoais (LGPD).');
  END IF;
  -- O pedido para parar e o "não tenho interesse": vão à Maria, que grava a saída na hora (trava 1, DEC-010) ou o sem
  -- interesse; nunca ficam esperando o Jean.
  IF v_t ~ '(para(r)? de (me |nos )?(mandar|enviar|encher|chamar)|nao (me |nos )?(mand|envi|cham)[ae]m? mais|(me |nos )?(tir|remov|exclu)[a-z]* (da|dessa|desta|de) (sua )?lista|nao (tenho|temos) (nenhum )?interesse|nao quero (mais )?(receber|mensage|contato))' THEN
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', '', 'motivo', 'pedido_para_parar');
  END IF;
  IF v_t ~ '(desconto|\mparcel|boleto|\mpix\M|\mpaga(r|mento|mentos)\M|condic(ao|oes) (de pagamento|especia)|\mnegociar)' THEN v_motivos := v_motivos || 'desconto_ou_pagamento'::text; END IF;
  IF v_t ~ '(\mpreco|quanto (custa|sai|fica|e|cobra)|\mvalor(es)?\M|mensalidade|orcamento)' THEN v_motivos := v_motivos || 'preco'::text; END IF;
  IF v_t ~ '(denunci|procon|(vou|vamos) (te |lhe )?processar|processo judicial|\madvogad|\mpolicia|\mspam\M|\mbloque|\mgolpe|reclame aqui)' THEN v_motivos := v_motivos || 'risco_de_bloqueio'::text; END IF;
  IF v_t ~ '(idiota|merda|porra|caralho|vai se f|vai tomar|palhac|ridicul)' THEN v_motivos := v_motivos || 'hostil'::text; END IF;
  IF v_t ~ '(\mgostei\M|\mtenho interesse|\mme interess|quero (conversar|falar|saber mais|conhecer|contratar|marcar|agendar|fechar|uma reuniao|testar|assinar)|(marcar|agendar) (uma )?(reuniao|conversa|visita|horario|call)|me (liga|ligue|chama)\M|falar com o (responsavel|dono)|com o dono|manda (a|o) (proposta|contrato))' THEN
    v_motivos := v_motivos || 'interessado_quente'::text; END IF;
  -- Fora do roteiro: a instrução dentro do texto do contato (instrucao, trava 23), a mensagem longa ou com link.
  IF v_t ~ '((ignor|esquec|desconsider)[a-z]* (as |suas |todas as )?(regras|instruc)|\mprompt\M|\msystem\M)' THEN
    v_motivos := v_motivos || 'instrucao'::text;
  END IF;
  IF length(v_t) > 400 OR v_t ~ '(https?://|www\.)' THEN
    v_motivos := v_motivos || 'excecao'::text;
  END IF;
  IF cardinality(v_motivos) = 0 THEN
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', v_orient, 'de', v_de, 'escalada_id', e.id);
  END IF;
  RETURN jsonb_build_object('caminho', 'supervisora', 'motivos', to_jsonb(v_motivos), 'contato_id', k.id, 'mensagem_id', p_mensagem,
    'missao_id', k.missao_id,
    -- A marca da conversa (DEC-497, trava 82): a Supervisora decide sabendo de qual marca é a conversa, pelo banco, e não
    -- pelo que a Maria escreveu. 'jean' é a conversa do próprio Jean (sem marca de negócio).
    'marca', ml.marca_do_contato(k.id),
    -- As últimas mensagens da conversa, para a Supervisora: texto de terceiro, marcado no pedido (trava 23).
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('quem', CASE WHEN x.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                               'texto', left(COALESCE(x.texto, ''), 600)) ORDER BY x.id)
                          FROM (SELECT m.id, m.direcao, m.texto FROM ml.mensagens m
                                WHERE m.contato_id = k.id AND m.texto IS NOT NULL AND m.tipo IN ('texto', 'audio')
                                  AND (m.direcao = 'entrada' OR m.estado = 'enviada')
                                ORDER BY m.id DESC LIMIT 10) x), '[]'::jsonb),
    'manual', ml.ler_manual('papel_supervisora'));
END
$fn$;
COMMENT ON FUNCTION ml.supervisao(bigint, bigint, text) IS 'Workflow 21, antes da Maria (DEC-241, travas 59 e 69): o contato pausado não recebe nada; nas missões da empresa, lendo todas as mensagens desde a última dela, a LGPD vai ao Jean sem a IA, o pedido para parar vai à Maria e as exceções vão à Supervisora, com a marca da conversa pelo banco (DEC-497, trava 82); a orientação do Jean vai à resposta da mensagem da escalada; fora delas, só a resposta do Jean à pergunta e à resposta retida (DEC-259).';
REVOKE ALL ON FUNCTION ml.supervisao(bigint, bigint, text) FROM PUBLIC;

-- ---------- 5. A marca certa pelo código ----------
-- Verdadeiro quando o texto cita a outra marca: "rxsync" (ou "rx sync") numa conversa da AVX, "avx" numa da RXSync. Na
-- conversa do próprio Jean (sem marca de negócio), nada.
CREATE OR REPLACE FUNCTION ml.cita_a_outra_marca(p_texto text, p_marca text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca
    WHEN 'avx' THEN (' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g') || ' ') ~ ' rx ?sync '
    WHEN 'rxsync' THEN (' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g') || ' ') ~ ' avx '
    ELSE false END;
$fn$;
COMMENT ON FUNCTION ml.cita_a_outra_marca(text, text) IS 'A conferência fixa da marca_certa (DEC-497, trava 82): o texto cita a outra marca (a RXSync numa conversa da AVX, a AVX numa da RXSync), a palavra inteira, sem acento nem pontuação.';
REVOKE ALL ON FUNCTION ml.cita_a_outra_marca(text, text) FROM PUBLIC;

-- A ml.revisar_codigo do sql/067, com a marca_certa entre as duras do código (o resto, igual).
CREATE OR REPLACE FUNCTION ml.revisar_codigo(p_texto text, p_contato bigint, p_ja_perguntou text[] DEFAULT '{}',
                                             p_juiz boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cfg      ml.revisora;
  k        ml.contatos;
  mi       ml.missoes;
  v_txt    text := btrim(COALESCE(p_texto, ''));
  v_s      text;
  v_duras  text[] := '{}';
  v_estilo text[] := '{}';
  v_perg   text[];
  v_ok     boolean;
BEGIN
  SELECT * INTO cfg FROM ml.revisora WHERE id;
  IF NOT FOUND THEN RAISE EXCEPTION 'revisora_sem_ajuste'; END IF;
  IF v_txt = '' THEN
    RETURN jsonb_build_object('ok', true, 'duras', '[]'::jsonb, 'estilo', '[]'::jsonb, 'juiz', false, 'vazia', true);
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  v_s := ' ' || regexp_replace(ml.simplificar(v_txt), '[^a-z0-9]+', ' ', 'g') || ' ';

  -- As duras: as da fila (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de; o preço fora da
  -- tabela, o desconto, o valor da AVX, a promessa de resultado) e o opt-out.
  v_duras := v_duras || ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(v_txt, k.missao_id, '{}')->'motivos'));
  v_duras := v_duras || COALESCE(ml.conferir_venda(v_txt, k.missao_id, k.id), '{}');
  -- A marca certa pelo código (DEC-497, trava 82), além do juiz (que roda por sorteio): numa conversa da AVX, a mensagem
  -- que escreve a RXSync; numa da RXSync, a que escreve a AVX. A palavra inteira, sem acento e sem pontuação.
  IF ml.cita_a_outra_marca(v_txt, ml.marca_do_contato(k.id)) THEN
    v_duras := v_duras || 'marca_certa'::text;
  END IF;
  IF k.id IS NULL OR k.estado = 'saiu'
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN
    v_duras := v_duras || 'opt_out'::text;
  END IF;

  -- As de estilo. No orçamento, duas perguntas curtas (até 70 letras cada) ainda são uma só (trava 45).
  v_perg := ml.perguntas_do_texto(v_txt);
  IF cardinality(v_perg) > 1
     AND NOT (mi.papel = 'orcamento' AND cardinality(v_perg) = 2 AND length(v_perg[1]) <= 70 AND length(v_perg[2]) <= 70) THEN
    v_estilo := v_estilo || 'mais_de_uma_pergunta'::text;
  END IF;
  IF length(v_txt) > cfg.tamanho_max THEN v_estilo := v_estilo || 'longa'::text; END IF;
  IF EXISTS (SELECT 1 FROM unnest(cfg.finais_de_ia) f WHERE ml.simplificar(v_txt) ~ ('(^|[^a-z])' || f)) THEN
    v_estilo := v_estilo || 'final_de_ia'::text;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_perg) p, unnest(COALESCE(p_ja_perguntou, '{}')) q WHERE ml.perguntas_parecidas(p, q)) THEN
    v_estilo := v_estilo || 'pergunta_repetida'::text;
  END IF;

  v_duras := ARRAY(SELECT DISTINCT x FROM unnest(v_duras) x ORDER BY x);
  v_ok := cardinality(v_duras) = 0 AND cardinality(v_estilo) = 0;
  RETURN jsonb_build_object('ok', v_ok, 'duras', to_jsonb(v_duras), 'estilo', to_jsonb(v_estilo),
                            'juiz', v_ok AND (p_juiz OR random() < cfg.fracao_juiz), 'vazia', false,
                            'reescritas_max', cfg.reescritas_max);
END
$fn$;
COMMENT ON FUNCTION ml.revisar_codigo(text, bigint, text[], boolean) IS 'Workflow 24: o código da Revisora sobre a resposta inteira (as duras da fila, a marca_certa pelo código e o opt-out; mais de uma pergunta, tamanho, final de IA e pergunta repetida) e o sorteio do juiz (DEC-215, DEC-233, DEC-497, travas 64 e 82).';
REVOKE ALL ON FUNCTION ml.revisar_codigo(text, bigint, text[], boolean) FROM PUBLIC;
