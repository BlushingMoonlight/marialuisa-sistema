-- 385_saem_as_linhas_sem_uso.sql — Saem as linhas que a DEC-637 deixou no banco sem uso (DEC-639, travado; travas 71, 87 e 174).
-- O que é:
--   1. Os 6 touch points que saíram (rxsync.mensagem_pedido, avx.mensagem_pedido, rxsync.aviso_ia, avx.aviso_ia, avx.retomada e avx.saida), com o registro
--      de liga e desliga deles, e a coluna "aposentado", que só servia a eles.
--   2. As chaves dos usos "conhecimento" e "consulta", que nenhuma porta lê. Ficam as duas linhas "prova do github", que são a passagem da prova, e as
--      chaves dos eventos, com o mesmo resumo e o mesmo prazo.
-- Quem usa: ninguém. O 18 lê a lista dos touch points (ml.painel_touch_points), que sai igual.
-- Recomeço: os arquivos de antes criam o que este tira, e não rodam mais depois dele (o testar_banco.sh aplica cada grupo duas vezes).
-- Roda: depois dos workflows (o passo 7 da publicação, DEC-615), e depois do sql/383.
-- Apaga dado: SIM, com o ok do Jean de 31/12/2026 e só com o snapshot da VPS do dia. Se algo estiver em uso, ligado, ou se faltar a prova do GitHub de
-- uma marca, este arquivo para inteiro, diz onde, e nada muda.
-- Pode rodar de novo: sim (a segunda vez não acha mais nada para tirar).
-- Função recriada a partir da última versão: painel_touch_points (329).
-- Sai de propósito: painel_touch_points — a coluna "aposentado" saiu.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Antes: nada em uso ----------
DO $do$
DECLARE v_onde text[] := '{}'; n bigint; v_seis CONSTANT text[] := ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida'];
BEGIN
  IF to_regclass('ml.mensagens_pedidas') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM ml.mensagens_pedidas' INTO n;
    IF n > 0 THEN v_onde := v_onde || format('ml.mensagens_pedidas com %s linha(s)', n); END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'contatos' AND column_name = 'guardar_ate') THEN
    EXECUTE 'SELECT count(*) FROM ml.contatos WHERE guardar_ate IS NOT NULL' INTO n;
    IF n > 0 THEN v_onde := v_onde || format('ml.contatos.guardar_ate em %s contato(s)', n); END IF;
  END IF;
  SELECT count(*) INTO n FROM ml.origens_do_contato WHERE evento IN ('contato.importacao', 'mensagem.pedido', 'orcamento.pedido');
  IF n > 0 THEN v_onde := v_onde || format('ml.origens_do_contato com %s origem(ns) destes tipos', n); END IF;
  SELECT count(*) INTO n FROM ml.mensagens WHERE iniciativa = 'pedida';
  IF n > 0 THEN v_onde := v_onde || format('ml.mensagens com %s mensagem(ns) pedida(s)', n); END IF;
  SELECT count(*) INTO n FROM ml.api_eventos WHERE marca <> 'teste' AND tipo IN ('contato.importacao', 'mensagem.pedido', 'orcamento.pedido');
  IF n > 0 THEN v_onde := v_onde || format('ml.api_eventos com %s evento(s) destes tipos', n); END IF;
  SELECT count(*) INTO n FROM ml.touch_points WHERE nome = ANY (v_seis) AND ligado;
  IF n > 0 THEN v_onde := v_onde || format('%s touch point(s) dos seis ligado(s)', n); END IF;
  IF cardinality(v_onde) > 0 THEN RAISE EXCEPTION 'nada mudou: há uso do que este arquivo tira (%)', array_to_string(v_onde, '; '); END IF;
END
$do$;

DO $do$
BEGIN
  -- Sem a passagem das duas marcas valendo, tirar as chaves não pode: uma delas ficaria sem publicar.
  IF (SELECT count(DISTINCT c.marca) FROM ml.marcas_chaves c WHERE c.rotulo = 'prova do github' AND c.marca IN ('rxsync', 'avx')
        AND 'conhecimento' = ANY (c.pode) AND (c.vale_ate IS NULL OR c.vale_ate > now())) <> 2 THEN
    RAISE EXCEPTION 'nada mudou: falta a passagem da prova do GitHub (sql/364) de uma das marcas, ou ela está desligada';
  END IF;
END
$do$;

-- ---------- 2. Os seis touch points, com o registro deles, e a coluna que só servia a eles ----------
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

DELETE FROM ml.touch_points_registro WHERE nome = ANY (ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida']);
DELETE FROM ml.touch_points WHERE nome = 'rxsync.mensagem_pedido';
DELETE FROM ml.touch_points WHERE nome = 'avx.mensagem_pedido';
DELETE FROM ml.touch_points WHERE nome = 'rxsync.aviso_ia';
DELETE FROM ml.touch_points WHERE nome = 'avx.aviso_ia';
DELETE FROM ml.touch_points WHERE nome = 'avx.retomada';
DELETE FROM ml.touch_points WHERE nome = 'avx.saida';
ALTER TABLE ml.touch_points DROP COLUMN IF EXISTS aposentado;

-- ---------- 3. As chaves sem uso ----------
-- A chave que também pode mandar eventos só perde os outros usos; a que não pode, sai.
UPDATE ml.marcas_chaves SET pode = '{eventos}' WHERE 'eventos' = ANY (pode) AND pode <> '{eventos}';
DELETE FROM ml.marcas_chaves WHERE NOT 'eventos' = ANY (pode) AND rotulo <> 'prova do github';
ALTER TABLE ml.marcas_chaves DROP CONSTRAINT IF EXISTS marcas_chaves_pode_check;
ALTER TABLE ml.marcas_chaves ADD CONSTRAINT marcas_chaves_pode_check CHECK (cardinality(pode) > 0 AND pode <@ ARRAY['eventos', 'conhecimento']);
COMMENT ON TABLE ml.marcas_chaves IS 'As chaves dos eventos da API (seção 8.2 do plano, DEC-256): só o SHA-256 de cada uma. As linhas "prova do github" não são chave: são a passagem da prova da Action de cada marca (DEC-630).';
COMMENT ON COLUMN ml.marcas_chaves.pode IS 'O que a linha pode: eventos (a chave) ou conhecimento (só a passagem da prova do GitHub, DEC-637).';
