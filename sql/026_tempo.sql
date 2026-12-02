-- 026_tempo.sql — A noção de tempo: o momento exato de cada mensagem na conversa que vai à IA.
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-139). A IA recebia cada mensagem só como "[DD/MM HH:MM]". Agora a
--   ml.contexto_da_resposta manda também o momento exato ("em"): quando a do contato chegou e quando a dela saiu. O 21
--   escreve com isso o dia da semana, o ano e o tempo entre uma e outra ("ele respondeu 3 dias depois").
-- Quem usa: o 21 (ml.contexto_da_resposta).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- O que muda: a ml.contexto_da_resposta do 025, com o "em" em cada mensagem da conversa.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ml.contexto_da_resposta do 025, com o momento exato de cada mensagem.
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao'); END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao),
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN mi.papel = 'prospeccao' AND mi.negocio = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_resposta(bigint, bigint) IS 'Workflow 21: o manual, o briefing (sem dado do Jean), o roteiro do nicho na prospecção e só esta conversa, as últimas 60 mensagens; na prospecção, também a base de vendas e o manual do negócio (travas 8 e 23; DEC-105, DEC-128); cada mensagem com o momento exato (DEC-139).';

REVOKE ALL ON FUNCTION ml.contexto_da_resposta(bigint, bigint) FROM PUBLIC;
