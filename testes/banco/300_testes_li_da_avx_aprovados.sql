-- Dados inventados. Teste: a versão aprovada dos testes de legítimo interesse da AVX (sql/300, DEC-553). Com a prospecção
-- pausada (a cerca pausada pelo Jean, a missão da AVX pausada, a abertura na fila e um retorno marcado), o SQL muda só as
-- três linhas da ml.testes_li: nenhuma outra tabela do esquema muda, a abertura continua presa, e rodar de novo não muda nada.
BEGIN;
-- O estado de antes do sql/300.
UPDATE ml.testes_li SET versao = NULL, arquivo = NULL, aprovado_em = NULL WHERE nicho IN ('escritorios_de_design_de_interiores', 'construtoras_e_incorporadoras');
UPDATE ml.testes_li SET versao = '2026-12-v2', aprovado_em = NULL WHERE nicho = 'escritorios_de_arquitetura';

-- O retrato de cada tabela do esquema: uma soma de todas as linhas.
CREATE FUNCTION pg_temp.retrato() RETURNS TABLE (tabela text, soma text) LANGUAGE plpgsql AS $f$
DECLARE x record;
BEGIN
  FOR x IN SELECT c.relname FROM pg_class c WHERE c.relnamespace = 'ml'::regnamespace AND c.relkind = 'r' ORDER BY 1 LOOP
    tabela := x.relname;
    EXECUTE format('SELECT md5(COALESCE(string_agg(t::text, E''\n'' ORDER BY t::text), '''')) FROM ml.%I t', x.relname) INTO soma;
    RETURN NEXT;
  END LOOP;
END $f$;

DO $t$
DECLARE r jsonb; m bigint; h text := encode(sha256('p300a'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste da AVX.', repeat('a', 40));
  -- O pior caso: os touch points da AVX ligados, e só a pausa segurando.
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.tudo', 'avx.prospeccao');
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('avx', 'construtoras_e_incorporadoras', 'Cidade Exemplo'),
    ('avx', 'escritorios_de_design_de_interiores', 'Cidade Exemplo');
  r := ml.comando_criar_missao(jsonb_build_object('papel', 'prospeccao', 'negocio', 'avx', 'objetivo', 'Prospecção de teste', 'publico', 'escritórios',
         'em_nome_de', 'a AVX', 'aprovar_antes', false, 'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "Construtoras e incorporadoras"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo', 'empresa', 'nome', 'Construtora Exemplo', 'numero', '47 3456-' || '0300', 'numero_hmac', h,
         'origem', 'pesquisa', 'origem_detalhe', 'teste', 'base_legal', 'teste')), 'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a missão de teste não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.lotes SET liberado = true WHERE missao_id = m;
  WITH p AS (INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
    VALUES (encode(sha256('p300b'::bytea), 'hex'), 'Construtora Inventada', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id)
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, retorno_em) SELECT id, 'venda_avx', 'contatado', '2027-01-11 09:00-03' FROM p;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean' WHERE id;
  PERFORM set_config('teste.missao', m::text, true);
  PERFORM set_config('teste.msg', (SELECT x.id::text FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
    WHERE k.missao_id = m AND x.direcao = 'saida' AND x.estado = 'na_fila' LIMIT 1), true);
  ASSERT current_setting('teste.msg') <> '', 'o teste precisa da abertura na fila';
  ASSERT EXISTS (SELECT 1 FROM ml.relacoes WHERE retorno_em = '2027-01-11 09:00-03'), 'o teste precisa do retorno marcado';
  ASSERT EXISTS (SELECT 1 FROM ml.cerca WHERE estado = 'pausada' AND pausada_por = 'jean'), 'o teste precisa da cerca pausada';
END
$t$;

CREATE TEMP TABLE antes AS SELECT * FROM pg_temp.retrato();
CREATE TEMP TABLE li_antes AS SELECT * FROM ml.testes_li;
\i sql/300_testes_li_da_avx_aprovados.sql
CREATE TEMP TABLE depois AS SELECT * FROM pg_temp.retrato();
\i sql/300_testes_li_da_avx_aprovados.sql

DO $t$
DECLARE v text; r jsonb;
BEGIN
  -- 1. A versão, o documento e a data da aprovação.
  ASSERT (SELECT versao = '2026-12-v1' AND arquivo = 'docs/juridico/legitimo-interesse-design-de-interiores.md' AND aprovado_em = '2026-12-22'
          FROM ml.testes_li WHERE nicho = 'escritorios_de_design_de_interiores'), 'design de interiores';
  ASSERT (SELECT versao = '2026-12-v1' AND arquivo = 'docs/juridico/legitimo-interesse-construtoras.md' AND aprovado_em = '2026-12-22'
          FROM ml.testes_li WHERE nicho = 'construtoras_e_incorporadoras'), 'construtoras';
  ASSERT (SELECT versao = '2026-12-v3' AND arquivo = 'docs/juridico/legitimo-interesse-arquitetura.md' AND aprovado_em = '2026-12-17'
          FROM ml.testes_li WHERE nicho = 'escritorios_de_arquitetura'), 'arquitetura';

  -- 2. Só a ml.testes_li mudou, nenhuma outra tabela do esquema (a cerca, as frentes, as missões, os lotes, as mensagens,
  --    os retornos, os touch points e o resto), e nela só essas três linhas, sem tocar no nicho, no negócio nem na busca.
  ASSERT (SELECT count(*) FROM antes) > 50, 'o retrato não leu o esquema';
  SELECT string_agg(COALESCE(a.tabela, d.tabela), ', ') INTO v FROM antes a FULL JOIN depois d USING (tabela) WHERE a.soma IS DISTINCT FROM d.soma;
  ASSERT v = 'testes_li', 'mudou também: ' || COALESCE(v, 'nada');
  ASSERT (SELECT count(*) FROM li_antes a FULL JOIN ml.testes_li d USING (nicho) WHERE a IS DISTINCT FROM d) = 3, 'outra linha da lista mudou';
  ASSERT NOT EXISTS (SELECT 1 FROM li_antes a JOIN ml.testes_li d USING (nicho)
    WHERE (a.negocio, a.termo, a.roteiro_nicho) IS DISTINCT FROM (d.negocio, d.termo, d.roteiro_nicho)), 'a busca do nicho mudou';

  -- 3. Rodar de novo não muda nada.
  ASSERT NOT EXISTS (SELECT 1 FROM depois d FULL JOIN pg_temp.retrato() n USING (tabela) WHERE d.soma IS DISTINCT FROM n.soma), 'de novo, mudou';

  -- 4. Nada solta: a cerca continua sem trabalho, nenhuma frente trabalha, e a abertura da missão pausada não sai.
  ASSERT ml.frentes_do_dia()->>'motivo' = 'cerca_nao_ligada', 'a cerca voltou a trabalhar';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes f WHERE ml.frente_trabalha(f.id)), 'uma frente voltou a trabalhar';
  r := ml.liberar_envio(current_setting('teste.msg')::bigint);
  ASSERT NOT (r->>'liberar')::boolean AND r->>'motivo' = 'missao_pausada', 'a abertura: ' || r::text;
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = current_setting('teste.msg')::bigint), 'a abertura saiu da fila';
  ASSERT (SELECT estado = 'pausada' FROM ml.missoes WHERE id = current_setting('teste.missao')::bigint), 'a missão foi retomada';
END
$t$;
ROLLBACK;
