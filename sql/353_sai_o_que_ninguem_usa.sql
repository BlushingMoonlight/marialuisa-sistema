-- 353_sai_o_que_ninguem_usa.sql. O que é: a segunda metade da limpeza de 28/12/2026, ordem do Jean (DEC-615 e DEC-616): sai do banco o que só
--   servia ao 33, ao 62, ao 85, ao resumo do dia e ao da semana e ao pedido de orçamento da AVX.
-- Roda: depois dos workflows (o passo 7 da publicação, DEC-615): os que chamavam estas funções já saíram ou já subiram sem elas.
-- Quem usa: ninguém. Pode rodar de novo: sim.
-- Apaga dado: não. A tabela com linha fica como está; a vazia sai. O registro de quem ligou e desligou as funções fica inteiro.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As funções ----------
-- As melhorias que viravam Issue (o 85).
DROP FUNCTION IF EXISTS ml.ver_melhorias(timestamptz);
DROP FUNCTION IF EXISTS ml.melhorias_a_criar();
DROP FUNCTION IF EXISTS ml.melhoria_criada(bigint, integer);
DROP FUNCTION IF EXISTS ml.melhoria_comentada(bigint);
DROP FUNCTION IF EXISTS ml.texto_da_melhoria(bigint);
DROP FUNCTION IF EXISTS ml.risco_da_melhoria(text, text);
DROP FUNCTION IF EXISTS ml.melhorias_do_dia(date);
-- O e-mail da AVX (o 33).
DROP FUNCTION IF EXISTS ml.avx_email_guardar_segredo(text);
DROP FUNCTION IF EXISTS ml.avx_email_receber(text, text, text, text);
DROP FUNCTION IF EXISTS ml.avx_email_tipo(text, text, text, text);
DROP FUNCTION IF EXISTS ml.avx_emails_avisados(text, boolean);
DROP FUNCTION IF EXISTS ml.avx_emails_da_rodada(timestamptz);
DROP FUNCTION IF EXISTS ml.hmac_sha256(bytea, bytea);
-- O resumo do dia, o da semana e os números dos leads na sexta.
DROP FUNCTION IF EXISTS ml.resumos_a_mandar(timestamptz);
DROP FUNCTION IF EXISTS ml.resumo_nao_saiu(text, timestamptz, integer, timestamptz);
DROP FUNCTION IF EXISTS ml.resumo_do_dia(date);
DROP FUNCTION IF EXISTS ml.resumo_da_semana(date);
DROP FUNCTION IF EXISTS ml.frases_da_semana(date);
DROP FUNCTION IF EXISTS ml.como_chegou_do_dia(date);
DROP FUNCTION IF EXISTS ml.como_chegou_da_semana(date);
DROP FUNCTION IF EXISTS ml.chat_site_do_dia(date);
DROP FUNCTION IF EXISTS ml.funil_da_rxsync(date);
DROP FUNCTION IF EXISTS ml.respostas_vencidas(date);
DROP FUNCTION IF EXISTS ml.segurada_de_proposito(text);
DROP FUNCTION IF EXISTS ml.novidades_do_resumo();
DROP FUNCTION IF EXISTS ml.guardar_para_o_resumo(text, bigint, text);
DROP FUNCTION IF EXISTS ml.aviso_para_o_resumo(text, bigint, text);
DROP FUNCTION IF EXISTS ml.resumo_do_dia_ligado();
-- A pergunta diária do CRM (o 62).
DROP FUNCTION IF EXISTS ml.perguntas_do_dia(timestamptz);
-- O pedido de orçamento da AVX.
DROP FUNCTION IF EXISTS ml.api_evento_do_orcamento(ml.api_eventos);
DROP FUNCTION IF EXISTS ml.itens_do_pedido(jsonb);
-- As que só rodaram uma vez, no próprio SQL.
DROP FUNCTION IF EXISTS ml.abrir_agendas_pedidas();
DROP FUNCTION IF EXISTS ml.corrigir_marca_das_prospeccoes();

-- ---------- 2. Os touch points ----------
-- O registro do que o Jean ligou e desligou fica, também o das funções que saem: por isso, sem a referência à lista de hoje.
ALTER TABLE ml.touch_points_registro DROP CONSTRAINT IF EXISTS touch_points_registro_nome_fkey;
DELETE FROM ml.touch_points WHERE nome = 'geral.melhorias';
DELETE FROM ml.touch_points WHERE nome = 'geral.resumo_dia';
DELETE FROM ml.touch_points WHERE nome = 'geral.resumo_semana';
DELETE FROM ml.touch_points WHERE nome = 'rxsync.funil';
DELETE FROM ml.touch_points WHERE nome = 'avx.email';
DELETE FROM ml.touch_points WHERE nome = 'avx.orcamento_fornecedores';

-- ---------- 3. O que ainda esperava um resumo do dia ----------
-- O que pede uma decisão do Jean passa à fila, junto num aviso só, de dia; o que só informa fica onde está. Aqui, e não no 352, porque até o 30
-- novo subir o velho ainda guarda ali (DEC-616).
DO $do$
BEGIN
  IF to_regclass('ml.avisos_do_resumo') IS NULL THEN RETURN; END IF;
  EXECUTE $sql$
    WITH v AS (
      SELECT a.id, a.evento, a.missao_id, a.contato_id, a.criado_em, a.detalhe FROM ml.avisos_do_resumo a
      WHERE a.dito_em IS NULL AND (a.evento IN ('missao_parada', 'parecer_pronto', 'sem_receber', 'plano', 'parte_da_verba')
        OR (a.evento = 'analise' AND a.detalhe ~ '^analise [0-9]+ frente [0-9]+ [a-z]+ [a-z_]+ proposta\M')
        OR (a.evento = 'fim_dos_retornos' AND a.contato_id IS NOT NULL AND (a.detalhe = 'missao_encerrada' OR (a.detalhe LIKE 'preso %' AND a.detalhe <> 'preso retomada_desmentida'))))),
    posto AS (
      INSERT INTO ml.falhas_a_avisar (evento, detalhe, missao_id, chave, criado_em)
      SELECT v.evento, CASE WHEN v.evento <> 'fim_dos_retornos' THEN v.detalhe
          WHEN v.detalhe = 'missao_encerrada' THEN jsonb_build_object('contato', v.contato_id, 'missao_encerrada', true)::text
          ELSE jsonb_build_object('contato', v.contato_id, 'preso', substr(v.detalhe, 7))::text END, v.missao_id, v.evento, v.criado_em FROM v)
    UPDATE ml.avisos_do_resumo a SET dito_em = now() FROM v WHERE a.id = v.id
  $sql$;
END
$do$;

-- ---------- 4. As tabelas que só estas partes usavam: sai a vazia, fica a que tem linha ----------
DO $do$
DECLARE t text; v_tem boolean;
BEGIN
  FOREACH t IN ARRAY ARRAY['avx_emails', 'avx_email_config', 'pedidos_de_orcamento', 'melhorias', 'resumos', 'avisos_do_resumo', 'avisos_na_hora'] LOOP
    CONTINUE WHEN to_regclass('ml.' || t) IS NULL;
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM ml.%I)', t) INTO v_tem;
    IF v_tem THEN EXECUTE format('COMMENT ON TABLE ml.%I IS %L', t, 'Parada desde 28/12/2026 (DEC-615 e DEC-616): nada lê nem grava. Ficou porque tinha linha; quem decide apagar é o Jean.');
    ELSE EXECUTE format('DROP TABLE ml.%I', t); END IF;
  END LOOP;
END
$do$;
COMMENT ON TABLE ml.perguntas_crm IS 'As perguntas que ela já fez ao Jean sobre o CRM (DEC-185). A pergunta diária saiu (DEC-616): nenhuma nova entra; o comando 60 ainda as dá como respondidas, e a "Ler CRM" as mostra.';
