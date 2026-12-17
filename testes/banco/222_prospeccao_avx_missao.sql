-- Dados inventados. Teste: a missão de prospecção da AVX (DEC-462, trava 140). Os três nichos da AVX estão na lista,
-- com o negócio avx; com o avx.prospeccao desligado, o "criar missão" recusa a prospecção nova da AVX
-- (avx_prospeccao_desligada); ligado, recusa o nicho que não é da AVX (nicho_fora_da_avx) e abre a missão no nicho da
-- AVX; o nicho da AVX numa prospecção de outro negócio é recusado (negocio_do_nicho); desligado de novo, a rodada nova
-- da missão da AVX é recusada, e o recado do Jean passa; a prospecção da RXSync segue igual.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; b jsonb; msg bigint; lt bigint;
  h1 text := encode(sha256('p222a'::bytea), 'hex'); h2 text := encode(sha256('p222b'::bytea), 'hex');
  h3 text := encode(sha256('p222c'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste da AVX.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste da RXSync.', repeat('a', 40));

  -- Os três nichos da AVX na lista, com o negócio avx e o termo da busca.
  ASSERT (SELECT count(*) FROM ml.testes_li WHERE negocio = 'avx' AND termo IS NOT NULL
            AND nicho IN ('escritorios_de_arquitetura', 'escritorios_de_design_de_interiores', 'construtoras_e_incorporadoras')) = 3,
    'faltam os nichos da AVX';
  ASSERT ml.chave_do_nicho('Escritórios de design de interiores') = 'escritorios_de_design_de_interiores', 'a chave do nicho';

  b := jsonb_build_object('papel','prospeccao','negocio','avx','objetivo','Prospecção de teste','publico','escritórios',
         'em_nome_de','a AVX','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "Escritórios de arquitetura"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);

  -- Desligado (como nasce, trava 87): a prospecção nova da AVX não abre.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.prospeccao';
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0221','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT r->>'motivo' = 'avx_prospeccao_desligada', 'desligado: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes WHERE negocio = 'avx' AND papel = 'prospeccao' AND criada_em >= now()), 'abriu desligado';

  -- Ligado (o touch point da parte 1, construído e sem o comando antigo; criado aqui se não existir).
  INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
  VALUES ('avx.prospeccao', 'avx', 'a prospecção da AVX', true, true, 44)
  ON CONFLICT (nome) DO UPDATE SET ligado = true, construido = true, comando = NULL;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.tudo';
  ASSERT ml.touch_point_ligado('avx.prospeccao'), 'o teste precisa do avx.prospeccao ligado';

  -- Um nicho que não é da AVX: recusado.
  r := ml.comando_criar_missao(b || jsonb_build_object('roteiro', '{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0221','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT r->>'motivo' = 'nicho_fora_da_avx', 'nicho de fora: ' || r::text;
  r := ml.comando_criar_missao(b || jsonb_build_object('roteiro', '{"nicho": "lojas de móveis"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0221','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT r->>'motivo' = 'nicho_fora_da_avx', 'nicho que não está na lista: ' || r::text;

  -- O nicho antigo `arquitetura` (sql/069) é o mesmo de escritorios_de_arquitetura: sem abordagem nova.
  r := ml.comando_criar_missao(b || jsonb_build_object('roteiro', '{"nicho": "arquitetura"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0221','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT r->>'motivo' = 'nicho_fora_da_avx', 'o nicho antigo arquitetura: ' || r::text;

  -- O nicho da AVX: abre, com o negócio avx.
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','47 3456-' || '0221','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a missão da AVX não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT negocio = 'avx' AND papel = 'prospeccao' FROM ml.missoes WHERE id = m), 'a missão não é da AVX';
  -- A marca da AVX e o papel 4, na missão e no contato (o gatilho do sql/074 deixava jean e 1).
  ASSERT (SELECT marca = 'avx' AND papel_negocio = 4 FROM ml.missoes WHERE id = m), 'a marca e o papel da missão da AVX';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = m AND (marca IS DISTINCT FROM 'avx' OR papel_negocio IS DISTINCT FROM 4)),
    'a marca e o papel do contato da AVX';
  -- Na AVX, o "pode dizer" leva a equipe, nunca o nome do Jean (trava 101, DEC-333).
  ASSERT (SELECT NOT EXISTS (SELECT 1 FROM unnest(COALESCE(pode_dizer, '{}')) x WHERE x ILIKE '%jean%')
            AND 'a equipe da AVX, que cuida pessoalmente de cada projeto' = ANY (pode_dizer) FROM ml.missoes WHERE id = m),
    'o pode dizer da AVX: ' || (SELECT pode_dizer::text FROM ml.missoes WHERE id = m);

  -- O nicho da AVX numa prospecção da RXSync: recusado.
  r := ml.comando_criar_missao(b || jsonb_build_object('negocio', 'rxsync', 'roteiro', '{"nicho": "construtoras e incorporadoras"}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Construtora Exemplo','numero','47 3456-' || '0223','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT r->>'motivo' = 'negocio_do_nicho', 'o nicho da AVX na RXSync: ' || r::text;

  -- A RXSync, no nicho dela, não muda.
  ASSERT ml.prospeccao_avx_recusa(b || jsonb_build_object('negocio', 'rxsync', 'roteiro', '{"nicho": "clínicas"}'::jsonb)) IS NULL, 'a RXSync foi recusada';
  r := ml.comando_criar_missao(b || jsonb_build_object('negocio', 'rxsync', 'roteiro', '{"nicho": "clínicas"}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0225','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção da RXSync não abriu: ' || r::text;
  -- A RXSync como antes: a frase do Jean, que o sql/118 troca pela equipe da RXSync (trava 101).
  ASSERT (SELECT 'a equipe da RXSync, que cuida pessoalmente da implantação' = ANY (pode_dizer) FROM ml.missoes WHERE id = (r->>'missao_id')::bigint),
    'o pode dizer da RXSync mudou';
  ASSERT (SELECT marca = 'rxsync' AND papel_negocio = 4 FROM ml.missoes WHERE id = (r->>'missao_id')::bigint), 'a marca e o papel da missão da RXSync';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint AND (marca IS DISTINCT FROM 'rxsync' OR papel_negocio IS DISTINCT FROM 4)),
    'a marca e o papel do contato da RXSync';

  -- A abertura da AVX na fila: com o avx.prospeccao desligado, fica na fila; ligado, essa trava não segura.
  SELECT x.id, x.lote_id INTO msg, lt FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE k.missao_id = m AND x.direcao = 'saida' AND x.estado = 'na_fila' LIMIT 1;
  ASSERT msg IS NOT NULL, 'o teste precisa da abertura da AVX na fila';
  UPDATE ml.lotes SET liberado = true WHERE id = lt;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.prospeccao';
  r := ml.liberar_envio(msg);
  ASSERT r->>'motivo' = 'avx_prospeccao_desligada', 'a abertura saiu desligada: ' || r::text;
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = msg), 'a abertura saiu da fila';
  -- A ordem do Jean (o recado) segue, mesmo desligado.
  UPDATE ml.lotes SET tipo = 'recado' WHERE id = lt;
  r := ml.liberar_envio(msg);
  ASSERT r->>'motivo' IS DISTINCT FROM 'avx_prospeccao_desligada', 'o recado ficou preso: ' || r::text;
  UPDATE ml.lotes SET tipo = 'primeiro' WHERE id = lt;
  UPDATE ml.mensagens SET estado = 'na_fila' WHERE id = msg;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.prospeccao';
  r := ml.liberar_envio(msg);
  ASSERT r->>'motivo' IS DISTINCT FROM 'avx_prospeccao_desligada', 'ligado, a abertura ficou presa: ' || r::text;
  UPDATE ml.mensagens SET estado = 'na_fila' WHERE id = msg;
  ASSERT ml.prospeccao_avx_recusa('{"papel": "orcamento"}') IS NULL, 'o orçamento foi recusado';

  -- Desligado de novo: a rodada nova e a indicação na missão da AVX não saem; o recado do Jean passa.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.prospeccao';
  r := ml.comando_criar_missao(jsonb_build_object('origem', m::text, 'tipo_lote', 'retomada'),
       jsonb_build_array(jsonb_build_object('contato_id', (SELECT id FROM ml.contatos WHERE missao_id = m LIMIT 1))), 'Oi, de novo.');
  ASSERT r->>'motivo' = 'avx_prospeccao_desligada', 'a rodada nova desligada: ' || r::text;
  ASSERT ml.prospeccao_avx_recusa(jsonb_build_object('origem', m::text, 'tipo_lote', 'indicacao')) = 'avx_prospeccao_desligada', 'a indicação desligada';
  ASSERT ml.prospeccao_avx_recusa(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado')) IS NULL, 'o recado do Jean foi recusado';
  -- O "parar tudo" e o avx.tudo desligado também seguram (a ml.touch_point_ligado).
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.prospeccao';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.tudo';
  ASSERT ml.prospeccao_avx_recusa(b) = 'avx_prospeccao_desligada', 'o avx.tudo desligado não segurou';
END
$t$;
ROLLBACK;
