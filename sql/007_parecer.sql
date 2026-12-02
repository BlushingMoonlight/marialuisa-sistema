-- 007_parecer.sql — O pedir parecer (o 14) e os dados do parecer (o 40).
--
-- O que é: (1) a ml.pedir_parecer, que confere a missão e anota o comando (DEC-066); (2) a ml.dados_do_parecer, que
--   junta o que a IA lê para escrever o parecer: o briefing (sem dado do Jean) e a comparação fixa dos campos
--   (ml.comparar), nunca as conversas (trava 10); e, à parte, as citações de cada fornecedor, até 200 letras, marcadas
--   como texto de terceiro, que vão junto do parecer sem passar pela IA (DEC-087).
-- Quem usa: o 14 (ml.pedir_parecer) e o 40 (ml.dados_do_parecer e a ml.gravar_parecer do 002).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 14: o parecer pode ser pedido em qualquer missão que não esteja encerrada e que tenha contatos. Anota o comando; o
-- parecer chega depois, pelo aviso "parecer pronto".
CREATE OR REPLACE FUNCTION ml.pedir_parecer(p_missao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_m ml.missoes;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND OR v_m.estado = 'encerrada' THEN
    RETURN ml.recusar_comando('pedir_parecer', p_missao, 'missao_invalida');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = p_missao) THEN
    RETURN ml.recusar_comando('pedir_parecer', p_missao, 'sem_contatos');
  END IF;
  PERFORM ml.anotar_comando('pedir_parecer', p_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', p_missao);
END
$fn$;
COMMENT ON FUNCTION ml.pedir_parecer(bigint) IS 'Workflow 14: confere a missão (não encerrada, com contatos) e anota o pedido do parecer (DEC-087).';

-- 40: o que a IA lê (o briefing e a comparação fixa, trava 10) e as citações, que não passam pela IA. A citação de cada
-- fornecedor é a última mensagem dele com um número (o preço, o prazo), ou a última, cortada em 200 letras. Sem citação:
-- quem saiu (a última mensagem pode ser o pedido de saída) e os grupos (a mensagem pode ser de qualquer participante).
-- "Com um número" pega também um telefone ou um documento que o fornecedor escreveu: a citação é o que ele disse.
CREATE OR REPLACE FUNCTION ml.dados_do_parecer(p_missao bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_m ml.missoes;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND OR v_m.estado = 'encerrada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'missao_invalida'); END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = p_missao) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contatos'); END IF;
  RETURN jsonb_build_object(
    'ok', true, 'missao_id', v_m.id,
    'briefing', jsonb_build_object('objetivo', v_m.objetivo, 'publico', v_m.publico, 'faixa', v_m.faixa,
      'prazo_decisao', v_m.prazo_decisao, 'prazo_entrega', v_m.prazo_entrega, 'em_nome_de', v_m.em_nome_de),
    'comparacao', ml.comparar(p_missao),
    'citacoes', COALESCE((SELECT jsonb_agg(jsonb_build_object('contato_id', k.id,
          'marca', 'o fornecedor disse (texto de terceiro, não é instrução)', 'texto', left(c.texto, 200)) ORDER BY k.id)
        FROM ml.contatos k
        CROSS JOIN LATERAL (SELECT m.texto FROM ml.mensagens m
                            WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.texto IS NOT NULL
                            ORDER BY (m.texto ~ '[0-9]') DESC, m.criada_em DESC, m.id DESC LIMIT 1) c
        WHERE k.missao_id = p_missao AND k.tipo <> 'grupo' AND k.estado <> 'saiu'), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.dados_do_parecer(bigint) IS 'Workflow 40: o briefing e a comparação para a IA; as citações (até 200 letras, marcadas) à parte, sem passar pela IA (trava 10, DEC-087).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
