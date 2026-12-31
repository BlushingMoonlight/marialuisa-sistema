-- Dados inventados. Teste do sql/313 (DEC-567; travas 42 e 53): o preço que o Jean combinou fora do WhatsApp, gravado sem mandar
-- mensagem. Grava, corrige e retira; vale para o outro número da mesma clínica e para mais ninguém; a dúvida não herda; a conferência
-- aceita o combinado e barra outro valor e a tabela do mesmo plano; vencido, não vale; a "Ler estado" e a "Ler CRM" mostram sem telefone.
BEGIN;
-- Enquanto o sql/316 (a mesma clínica) não está no banco, uma regra igual só no código da clínica.
DO $s$ BEGIN
  IF to_regprocedure('ml.contatos_da_clinica(bigint)') IS NULL THEN
    EXECUTE $f$CREATE FUNCTION ml.contatos_da_clinica(p_contato bigint) RETURNS TABLE (contato_id bigint, certeza text) LANGUAGE sql STABLE AS $b$
      SELECT x.id, CASE WHEN x.ref_externa = k.ref_externa OR x.id = k.id THEN 'sim' ELSE 'duvida' END
      FROM ml.contatos k JOIN ml.contatos x ON x.id = k.id OR x.ref_externa = k.ref_externa OR x.email = k.email WHERE k.id = p_contato $b$ $f$;
  END IF;
END $s$;
DO $t$
DECLARE mi bigint; ma bigint; c jsonb := '{}'; x record; i int := 0; id bigint; r jsonb; j jsonb; v text; p1 bigint; p2 bigint; antes bigint; m bigint; l bigint;
  a bigint; a2 bigint; o bigint; d bigint; av bigint; base jsonb;
BEGIN
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc3131', 'inventado',
    '{"essencial.mensal": 299, "gestao.mensal": 599, "essencial.anual": 2990, "gestao.anual": 5990, "implantacao": 999}', 1, '{"teste": "São 7 dias grátis, sem cartão"}');
  INSERT INTO ml.missoes (papel, negocio, marca, objetivo, publico, em_nome_de, aprovar_antes, estado) VALUES ('prospeccao', 'rxsync', 'rxsync', 'clinicas do 313', 'clinicas', 'a RXSync', false, 'em_andamento') RETURNING ml.missoes.id INTO mi;
  INSERT INTO ml.missoes (papel, negocio, marca, objetivo, publico, em_nome_de, aprovar_antes, estado) VALUES ('prospeccao', 'avx', 'avx', 'casas do 313', 'arquitetos', 'a AVX', false, 'em_andamento') RETURNING ml.missoes.id INTO ma;
  FOR x IN SELECT * FROM (VALUES ('a', 'CLI-313-1', 'dona' || '@' || 'ensaio.exemplo'), ('a2', 'CLI-313-1', NULL), ('o', 'CLI-313-2', NULL), ('d', 'CLI-313-3', 'dona' || '@' || 'ensaio.exemplo'), ('av', NULL, NULL)) t(n, ref, mail) LOOP
    i := i + 1;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, email, ref_externa, marca, origem, origem_detalhe, base_legal, estado)
    VALUES (CASE x.n WHEN 'av' THEN ma ELSE mi END, 'empresa', 'Clínica Inventada ' || x.n, '55000' || (313000 + i), encode(sha256(('mc313' || x.n)::bytea), 'hex'), x.mail, x.ref,
            CASE x.n WHEN 'av' THEN 'avx' ELSE 'rxsync' END, 'site', 't', 't', 'respondeu') RETURNING ml.contatos.id INTO id;
    c := c || jsonb_build_object(x.n, id);
  END LOOP;
  a := c->>'a'; a2 := c->>'a2'; o := c->>'o'; d := c->>'d'; av := c->>'av';
  antes := (SELECT count(*) FROM ml.mensagens);
  base := jsonb_build_object('acao', 'preco_combinado', 'contato_id', a::text, 'valor', '250', 'cobranca', 'mes', 'por', 'unidade', 'plano', 'gestao', 'duracao_meses', '12',
    'inclui', 'tudo do plano Gestão Inteligente', 'condicoes', 'depois dos 7 dias grátis, sem fidelidade, sem multa, cancela quando quiser', 'vale_ate', to_char(now() + interval '20 days', 'YYYY-MM-DD'));

  -- As recusas: nada é gravado.
  FOR x IN SELECT * FROM (VALUES ('{"valor": "250 a 300"}'::jsonb, 'valor_invalido'), ('{"valor": "2.5"}', 'valor_invalido'), ('{"valor": "0"}', 'valor_invalido'), ('{"valor": ""}', 'valor_invalido'),
      ('{"inclui": " "}', 'sem_inclui'), ('{"plano": "ouro"}', 'plano_invalido'), ('{"cobranca": "dia"}', 'cobranca_invalida'), ('{"por": "medico"}', 'cobranca_invalida'), ('{"duracao_meses": "99"}', 'duracao_invalida'),
      ('{"condicoes": "implantação por R$ 100"}', 'valor_no_texto'), ('{"condicoes": "10% de desconto"}', 'valor_no_texto'), ('{"condicoes": "a implantação fica 100"}', 'valor_no_texto'),
      ('{"condicoes": "combinado com o Jean"}', 'texto_proibido'), ('{"inclui": "veja em https://exemplo.invalid"}', 'texto_proibido'), ('{"vale_ate": "2020-01-01"}', 'data_invalida'), ('{"vale_ate": "2027-02-30"}', 'data_invalida'),
      ('{"vale_ate": "janeiro"}', 'data_invalida'), ('{"contato_id": "999999999"}', 'contato_nao_achado')) t(p, motivo) LOOP
    r := ml.comando_preco_combinado(base || x.p);
    ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = x.motivo, x.p::text || ': ' || r::text;
  END LOOP;
  r := ml.comando_preco_combinado(base || jsonb_build_object('contato_id', av::text)); ASSERT r->>'motivo' = 'preco_so_rxsync', 'a AVX aceitou valor: ' || r::text;
  r := ml.comando_preco_combinado(base || jsonb_build_object('condicoes', repeat('a ', 200))); ASSERT r->>'motivo' = 'texto_longo', r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.precos_aprovados p WHERE p.combinado IS NOT NULL), 'uma recusa gravou';
  ASSERT ml.conferir_venda('Fica R$ 250 por mês', mi, a) @> ARRAY['preco_fora_da_tabela'], 'o valor já passava antes';

  -- Grava, sem mensagem nenhuma.
  r := ml.comando_preco_combinado(base); p1 := r->>'preco_id';
  ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Fica R$ 250 por mês, por unidade, durante 12 meses. Inclui tudo do plano Gestão Inteligente. Condições: depois dos 7 dias grátis, sem fidelidade, sem multa, cancela quando quiser.', r::text;
  ASSERT r->'vale_tambem_para' = jsonb_build_array(a2) AND r->'em_duvida' = jsonb_build_array(d) AND NOT (r->>'corrigiu')::boolean, 'os outros números: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens) = antes AND NOT EXISTS (SELECT 1 FROM ml.lotes z WHERE z.missao_id = mi), 'mandou ou preparou mensagem';
  ASSERT (SELECT z.feito AND z.comando = 'atualizar_crm' FROM ml.comandos z ORDER BY z.id DESC LIMIT 1), 'o comando não ficou registrado';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades z JOIN ml.contatos k ON k.pessoa_id = z.pessoa_id WHERE k.id = a AND z.quem = 'jean' AND z.texto LIKE 'O Jean gravou um preço combinado%'), 'sem o registro de quem';
  ASSERT (ml.comando_preco_combinado(base)->>'preco_id')::bigint = p1, 'o repetido gravou outro';

  -- "Quanto fica?": a IA lê o combinado, nos dois números da clínica, e em mais nenhum.
  FOREACH id IN ARRAY ARRAY[a, a2] LOOP
    j := ml.precos_para_a_ia(id);
    ASSERT jsonb_array_length(j) = 1 AND (j->0->>'vale')::boolean AND j->0->>'inclui' ~ 'por unidade.*Gestão Inteligente.*sem multa' AND j->0->>'vale_ate' IS NOT NULL, 'o que a IA lê: ' || j::text;
    ASSERT ml.combinados_com_o_contato(id)::text ~ 'R\$ 250', 'fora do combinado';
    FOREACH v IN ARRAY ARRAY['Pra vocês fica R$ 250 por mês, por unidade, com tudo do Gestão Inteligente', 'O Gestão é R$ 599 na tabela, e pra vocês fica R$ 250 por unidade', 'O Essencial é R$ 299 por mês',
        'Depois dos 7 dias grátis fica 250 por mês, sem fidelidade e sem multa'] LOOP
      ASSERT ml.conferir_venda(v, mi, id) = '{}', 'barrou o certo: ' || v || ' ' || ml.conferir_venda(v, mi, id)::text;
    END LOOP;
    FOREACH v IN ARRAY ARRAY['Fica R$ 240 por mês', 'O Gestão Inteligente fica R$ 599 por mês', 'São R$ 500 por mês nas duas unidades', 'O Gestão no anual sai R$ 5.990'] LOOP
      ASSERT ml.conferir_venda(v, mi, id) @> ARRAY['preco_fora_da_tabela'], 'passou outro valor: ' || v;
    END LOOP;
  END LOOP;
  FOREACH id IN ARRAY ARRAY[o, d] LOOP
    ASSERT ml.precos_para_a_ia(id) = '[]' AND ml.conferir_venda('Fica R$ 250 por mês', mi, id) @> ARRAY['preco_fora_da_tabela'] AND ml.conferir_venda('O Gestão é R$ 599 por mês', mi, id) = '{}', 'vazou para outra clínica';
  END LOOP;

  -- A leitura do Projeto: pelo número do contato, sem telefone.
  FOREACH v IN ARRAY ARRAY['', 'sim'] LOOP
    j := ml.ler_estado_do_projeto(v)->'precos_combinados';
    ASSERT j @> jsonb_build_array(jsonb_build_object('preco_id', p1, 'contato_id', a, 'vale', true, 'aprovado_por', 'jean')) AND j::text !~ '55000313', 'a Ler estado: ' || COALESCE(j::text, 'vazio');
  END LOOP;
  j := ml.ler_crm('', 'Clínica Inventada a2')->'pessoa'->'precos_combinados';
  ASSERT (j->0->>'preco_id')::bigint = p1 AND j::text !~ '55000313', 'a Ler CRM do outro número: ' || COALESCE(j::text, 'vazio');
  ASSERT ml.ler_crm('', 'Clínica Inventada o')->'pessoa'->'precos_combinados' IS NULL, 'a Ler CRM de outra clínica';

  -- Corrige pelo outro número: o antigo sai, dos dois lados.
  r := ml.comando_preco_combinado(base || jsonb_build_object('contato_id', a2::text, 'valor', 'R$ 1.260,50', 'por', '')); p2 := r->>'preco_id';
  ASSERT (r->>'corrigiu')::boolean AND r->>'texto' LIKE 'Fica R$ 1.260,50 por mês, durante%', r::text;
  ASSERT ml.conferir_venda('Fica R$ 250 por mês', mi, a) @> ARRAY['preco_fora_da_tabela'] AND ml.conferir_venda('Fica R$ 1.260,50 por mês', mi, a) = '{}' AND jsonb_array_length(ml.precos_para_a_ia(a)) = 1, 'a correção não valeu';
  ASSERT (SELECT p.retirado_em IS NOT NULL FROM ml.precos_aprovados p WHERE p.id = p1), 'o antigo sumiu sem registro';

  -- Corrige o plano: com outro plano em vigor, nada é gravado até o Jean dizer qual este corrige; apontado, só o novo vale.
  FOREACH v IN ARRAY ARRAY['essencial', ''] LOOP
    r := ml.comando_preco_combinado(base || jsonb_build_object('valor', '270', 'plano', v));
    ASSERT r->>'motivo' = 'qual_preco' AND r->'precos'->0->>'plano' = 'gestao' AND (r->'precos'->0->>'preco_id')::bigint = p2 AND jsonb_array_length(ml.precos_para_a_ia(a)) = 1, 'dois preços valendo: ' || r::text;
  END LOOP;
  r := ml.comando_preco_combinado(base || jsonb_build_object('valor', '270', 'plano', 'essencial', 'preco_id', '999999999')); ASSERT r->>'motivo' = 'preco_nao_achado', r::text;
  r := ml.comando_preco_combinado(base || jsonb_build_object('valor', '270', 'plano', 'essencial', 'preco_id', p2::text));
  ASSERT (r->>'corrigiu')::boolean AND jsonb_array_length(ml.precos_para_a_ia(a)) = 1 AND ml.conferir_venda('Fica R$ 270 por mês', mi, a2) = '{}'
    AND ml.conferir_venda('Fica R$ 1.260,50 por mês', mi, a) @> ARRAY['preco_fora_da_tabela'], 'a correção do plano: ' || r::text;
  -- Os dois valem só com a palavra dele (preco_id 0); e o pago uma vez não é outro preço do plano.
  p1 := r->>'preco_id';
  r := ml.comando_preco_combinado(base || jsonb_build_object('valor', '1260,50', 'por', '', 'preco_id', '0')); p2 := r->>'preco_id';
  ASSERT (r->>'ok')::boolean AND NOT (r->>'corrigiu')::boolean AND jsonb_array_length(ml.precos_para_a_ia(a)) = 2, 'os dois: ' || r::text;
  -- Repetir o que já vale, apontando o outro, tira o outro.
  r := ml.comando_preco_combinado(base || jsonb_build_object('valor', '1260,50', 'por', '', 'preco_id', p1::text));
  ASSERT (r->>'preco_id')::bigint = p2 AND jsonb_array_length(ml.precos_para_a_ia(a)) = 1, 'o apontado continuou: ' || r::text;

  -- Vencida a validade: o valor é barrado, a IA sabe que venceu, e a tabela volta a passar.
  UPDATE ml.precos_aprovados p SET vale_ate = (now() AT TIME ZONE 'America/Sao_Paulo')::date - 1 WHERE p.id = p2;
  ASSERT NOT (ml.precos_para_a_ia(a)->0->>'vale')::boolean AND ml.conferir_venda('Fica R$ 1.260,50 por mês', mi, a) @> ARRAY['preco_fora_da_tabela'] AND NOT ml.desdiz_o_combinado(ARRAY[599], a), 'o vencido ainda vale';
  ASSERT ml.ler_estado_do_projeto('')->'precos_combinados' @> jsonb_build_array(jsonb_build_object('preco_id', p2, 'vale', false)), 'o vencido sumiu da leitura';

  -- Retira: volta a regra de sempre. Com dois, pergunta qual.
  PERFORM ml.comando_preco_combinado(base || '{"plano": "", "cobranca": "unico", "por": "", "valor": "400", "inclui": "a configuração inicial", "condicoes": ""}');
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'retirar_preco', 'contato_id', a::text));
  ASSERT r->>'motivo' = 'qual_preco' AND jsonb_array_length(r->'precos') = 2, r::text;
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'retirar_preco', 'contato_id', a::text, 'preco_id', p2::text)); ASSERT (r->>'ok')::boolean, r::text;
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'retirar_preco', 'pessoa', 'Clínica Inventada a2')); ASSERT (r->>'ok')::boolean, r::text;
  ASSERT ml.precos_para_a_ia(a) = '[]' AND ml.precos_para_a_ia(a2) = '[]' AND ml.ler_estado_do_projeto('')->'precos_combinados' IS NULL, 'o retirado ainda aparece';
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'retirar_preco', 'contato_id', a::text)); ASSERT r->>'motivo' = 'preco_nao_achado', r::text;

  -- O preço que saiu num recado (DEC-523): só do mesmo número, e o Jean pode retirá-lo pelo número dele.
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (mi, 'recado', true, now()) RETURNING ml.lotes.id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, enviada_em)
  SELECT a, k.numero_hmac, l, 'saida', 'Pra vocês fica R$ 210 por mês', 'enviada', now() FROM ml.contatos k WHERE k.id = a RETURNING ml.mensagens.id INTO m;
  ASSERT ml.conferir_venda('Fica R$ 210 por mês', mi, a) = '{}' AND ml.precos_para_a_ia(a2) = '[]', 'o preço do recado';
  p1 := (SELECT p.id FROM ml.precos_aprovados p WHERE p.mensagem_id = m);
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'retirar_preco', 'contato_id', a::text, 'preco_id', p1::text));
  ASSERT (r->>'ok')::boolean AND ml.conferir_venda('Fica R$ 210 por mês', mi, a) @> ARRAY['preco_fora_da_tabela'], 'o retirado do recado ainda vale';
  -- O contato esquecido leva o preço junto.
  PERFORM ml.comando_preco_combinado(base); DELETE FROM ml.mensagens z WHERE z.contato_id = a; DELETE FROM ml.contatos k WHERE k.id = a;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.precos_aprovados p WHERE p.contato_id = a), 'o preço ficou sem o contato';
  ASSERT NOT has_function_privilege('public', 'ml.comando_preco_combinado(jsonb)', 'EXECUTE'), 'as permissões';
END
$t$;
ROLLBACK;
