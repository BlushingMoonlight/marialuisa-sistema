-- 004_comandos.sql — Os comandos 10 a 16 pelo n8n: a fila do lote e as recusas que o Projeto lê.
--
-- O que é: o que faltava para os workflows 10 a 16 (DEC-080). O "criar missão" e o "pausar missão" passam a levar o
--   texto da mensagem do lote (a primeira abordagem, a retomada, o recado ou o agradecimento), que entra na fila junto
--   com o lote, na mesma transação; a fila só deixa sair pela ml.liberar_envio e pela conferência de saída (travas 1 a
--   8). As recusas de cada comando (a posição do contato na lista e o motivo, nunca o dado) ficam em ml.comandos, e a
--   ml.ler_estado passa a mostrá-las.
-- Quem usa: o 10 (ml.comando_criar_missao), o 12 (ml.comando_pausar_missao), o 13 (ml.recusar_comando) e o 18
--   (ml.ler_estado).
-- Pode rodar de novo: sim. Tudo é IF NOT EXISTS ou CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.comandos ADD COLUMN IF NOT EXISTS recusas jsonb;
COMMENT ON COLUMN ml.comandos.recusas IS 'As recusas do comando: a posição do contato na lista e o motivo (um código fixo); nunca o nome nem o número (DEC-080).';

-- Recusa um comando que chegou com um campo que não vale, anotando o motivo (DEC-066). Devolve o mesmo formato das
-- outras funções de comando.
CREATE OR REPLACE FUNCTION ml.recusar_comando(p_comando text, p_missao bigint, p_motivo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.anotar_comando(p_comando, p_missao, false, p_motivo);
  RETURN jsonb_build_object('ok', false, 'motivo', p_motivo);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_comando(text, bigint, text) IS 'Anota e devolve a recusa de um comando com campo que não vale (DEC-080).';

-- Põe na fila a mensagem de um lote para cada contato escolhido da missão do lote (ativo e que não saiu). Só uma vez
-- por lote. Nada sai daqui: o 22 libera pela ml.liberar_envio e confere pela ml.conferir_saida (travas 1 a 8).
CREATE OR REPLACE FUNCTION ml.enfileirar_lote(p_lote bigint, p_texto text, p_contatos bigint[])
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  IF EXISTS (SELECT 1 FROM ml.mensagens WHERE lote_id = p_lote) THEN RETURN 0; END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k.id, k.numero_hmac, l.id, 'saida', p_texto, 'texto', 'na_fila'
  FROM ml.lotes l JOIN ml.contatos k ON k.missao_id = l.missao_id
  WHERE l.id = p_lote AND k.ativo AND k.estado <> 'saiu' AND k.id = ANY (COALESCE(p_contatos, '{}'))
  ORDER BY k.id;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_lote(bigint, text, bigint[]) IS 'Põe na fila a mensagem do lote para os contatos escolhidos; a saída segue as travas da ml.liberar_envio (DEC-080).';

-- 10: o "criar missão" com o texto da mensagem do lote. Sem texto, recusa (sem_mensagem); com mais de 4000 letras, também (mensagem_longa). Com a missão (ou o lote novo) criada, põe a
-- mensagem na fila para todos os contatos da missão nova, ou só para os da lista na retomada e no recado. Recusado,
-- guarda as recusas (posição e motivo) no comando, para o Projeto mostrar ao Jean.
CREATE OR REPLACE FUNCTION ml.comando_criar_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r     jsonb;
  v_ids bigint[];
  n     integer;
BEGIN
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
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
  n := ml.enfileirar_lote((r->>'lote_id')::bigint, p_mensagem, v_ids);
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; recusado, as recusas ficam no comando (DEC-080).';

-- 12: o "pausar missão" com o texto do agradecimento. Encerrar agradecendo sem texto é recusado; com texto, o
-- agradecimento entra na fila para quem respondeu, menos os escolhidos.
CREATE OR REPLACE FUNCTION ml.comando_pausar_missao(p_missao bigint, p_acao text, p_agradecer boolean, p_escolhidos bigint[], p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r jsonb;
  n integer := 0;
BEGIN
  IF p_acao = 'encerrar' AND COALESCE(p_agradecer, false) AND COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('pausar_missao', p_missao, 'sem_mensagem');
  END IF;
  IF p_acao = 'encerrar' AND COALESCE(p_agradecer, false) AND length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('pausar_missao', p_missao, 'mensagem_longa');
  END IF;
  r := ml.encerrar_missao(p_missao, p_acao, p_agradecer, p_escolhidos);
  IF (r->>'ok')::boolean AND jsonb_typeof(r->'lote_agradecimento') = 'number' THEN
    n := ml.enfileirar_lote((r->>'lote_agradecimento')::bigint, p_mensagem,
                            ARRAY(SELECT jsonb_array_elements_text(r->'agradecer_a')::bigint));
  END IF;
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_pausar_missao(bigint, text, boolean, bigint[], text) IS 'Workflow 12: a ml.encerrar_missao com o agradecimento na fila (DEC-080).';

-- 18: a "Ler estado" de antes, agora com as recusas de cada comando.
CREATE OR REPLACE FUNCTION ml.ler_estado()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'geral', (SELECT jsonb_build_object('parado', g.parado, 'numero_no_ar', g.numero_no_ar, 'numero_conferido_em', g.numero_conferido_em,
                'ia_reserva', g.ia_reserva, 'ia_parada', g.ia_parada) FROM ml.estado_geral g WHERE g.id),
    'missoes', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', mi.id, 'estado', mi.estado, 'objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
        'prazo_decisao', mi.prazo_decisao, 'em_nome_de', mi.em_nome_de, 'aprovar_antes', mi.aprovar_antes,
        'pode_dizer', mi.pode_dizer, 'janela', mi.janela, 'criada_em', mi.criada_em, 'encerrada_em', mi.encerrada_em,
        'aviso', (SELECT p.preferencia FROM ml.avisos_preferencias p WHERE p.missao_id = mi.id),
        'lotes_esperando', (SELECT COALESCE(jsonb_agg(jsonb_build_object('lote_id', l.id, 'tipo', l.tipo, 'criado_em', l.criado_em)), '[]')
                            FROM ml.lotes l WHERE l.missao_id = mi.id AND NOT l.liberado AND NOT l.recusado),
        'contatos', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'contato_id', k.id, 'tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'ativo', k.ativo, 'origem', k.origem,
            'final_numero', CASE WHEN k.tipo <> 'grupo' AND k.numero IS NOT NULL THEN right(k.numero, 4) END,
            'preco', c.preco, 'prazo', c.prazo, 'condicoes', c.condicoes) ORDER BY k.id), '[]')
          FROM ml.contatos k LEFT JOIN ml.campos_extraidos c ON c.contato_id = k.id WHERE k.missao_id = mi.id),
        'pareceres', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'texto', p.texto, 'citacoes', p.citacoes,
            'criado_em', p.criado_em) ORDER BY p.id), '[]') FROM ml.pareceres p WHERE p.missao_id = mi.id)
      ) ORDER BY mi.id DESC), '[]') FROM ml.missoes mi
      WHERE mi.estado <> 'encerrada' OR mi.encerrada_em > now() - interval '30 days'),
    'ultimos_comandos', (SELECT COALESCE(jsonb_agg(jsonb_build_object('comando', x.comando, 'missao_id', x.missao_id,
        'quando', x.quando, 'feito', x.feito, 'motivo', x.motivo, 'recusas', x.recusas) ORDER BY x.id DESC), '[]')
      FROM (SELECT * FROM ml.comandos ORDER BY id DESC LIMIT 20) x),
    'ultimos_avisos', (SELECT COALESCE(jsonb_agg(jsonb_build_object('evento', a.evento, 'missao_id', a.missao_id,
        'canal', a.canal, 'enviado_em', a.enviado_em) ORDER BY a.id DESC), '[]')
      FROM (SELECT * FROM ml.avisos ORDER BY id DESC LIMIT 20) a),
    'falhas_abertas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('workflow', f.workflow_nome, 'tipo', f.tipo,
        'vezes', f.vezes, 'ultima_em', f.ultima_em)), '[]') FROM ml.falhas f WHERE f.resolvida_em IS NULL),
    'nao_responder', (SELECT COALESCE(jsonb_agg(jsonb_build_object('final_numero', n.final_numero, 'rotulo', n.rotulo,
        'mensagens_ignoradas', n.mensagens_ignoradas)), '[]') FROM ml.nao_responder n)
  );
$fn$;
COMMENT ON FUNCTION ml.ler_estado() IS 'Workflow 18, "Ler estado": o estado sem o texto das mensagens, sem os bloqueios, sem telefone inteiro e sem o código dos lotes (DEC-066); com as recusas de cada comando (a posição e o motivo, DEC-080).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
