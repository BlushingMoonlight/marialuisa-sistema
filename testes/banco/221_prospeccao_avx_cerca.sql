-- Teste (dados inventados): a cerca e a verba da prospecção da AVX (sql/222; DEC-461; travas 60, 108, 126, 138 e 139).
-- O avx.prospeccao nasce construído e desligado, sem comando próprio; desligado, a cerca recusa a frente da AVX
-- (avx_prospeccao_desligada, no lugar do avx_so_site); ligado, ela entra, com o nicho da lista ou de um roteiro da AVX;
-- a parte da AVX na verba (30 ao nascer) só muda pelo Jean, de 0 a 100; a RXSync fica com tudo sem a AVX na cerca e com
-- o resto com ela; o gasto de cada parte é o das missões das frentes dela, e a parte acabada para só aquele negócio, com
-- um aviso por dia; a Diretora não abre frente nem manda medir cidade da AVX e não move verba entre os negócios; o
-- relatório traz o gasto de cada negócio.
BEGIN;
DO $t$
DECLARE
  r jsonb; p bigint; fa bigint; fr bigint; ma bigint; v text[];
  cerca jsonb;
  linha jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste.', repeat('a', 40));

  -- O touch point: construído, desligado, sem comando próprio; o 81 liga e desliga.
  ASSERT (SELECT construido AND NOT ligado AND comando IS NULL FROM ml.touch_points WHERE nome = 'avx.prospeccao'),
    'o avx.prospeccao não nasceu construído e desligado';
  ASSERT NOT ml.touch_point_ligado('avx.prospeccao'), 'o avx.prospeccao ligado ao nascer';
  ASSERT (SELECT parte_avx FROM ml.cerca) = 30, 'a parte da AVX ao nascer';

  cerca := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"},
                                           {"negocio": "avx", "nicho": "arquitetura", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb);

  -- Desligado, a frente da AVX não entra (trava 138); o avx_so_site saiu.
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca))->>'motivo' = 'avx_prospeccao_desligada',
    'a frente da AVX entrou com o avx.prospeccao desligado';
  ASSERT (SELECT estado FROM ml.cerca) = 'sem_cerca', 'a recusa gravou a cerca';
  -- O "parar tudo" e o avx.tudo desligado também seguram (o touch point_ligado de sempre).
  r := ml.mudar_touch_point('{"acao": "ligar", "nome": "avx.prospeccao"}');
  ASSERT (r->>'ok')::boolean, 'o 81 não ligou o avx.prospeccao: ' || r::text;
  ASSERT ml.touch_point_ligado('avx.prospeccao'), 'ligado e não vale';

  -- A parte da AVX fora de 0 a 100 é recusada.
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"parte_avx": 101}'))->>'motivo' = 'parte_invalida', 'a parte 101';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"parte_avx": "metade"}'))->>'motivo' = 'parte_invalida', 'a parte em texto';
  -- O negócio errado do nicho continua recusado.
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes,1,negocio}', '"rxsync"')))->>'motivo' = 'negocio_do_nicho', 'o nicho da AVX como RXSync';

  -- O nicho novo de um roteiro da AVX entra na lista com o negócio do roteiro (DEC-461).
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('avx', 'construtoras e incorporadoras', 1, 'Oi, tudo bem?');
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('construtoras e incorporadoras'), NULL) = 'avx', 'o negócio do roteiro da AVX';
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('construtoras e incorporadoras'), 'rxsync') IS NULL, 'o roteiro da AVX como RXSync';
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('padarias inventadas'), NULL) IS NULL, 'o nicho sem roteiro';

  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes}', cerca->'frentes'
         || '[{"negocio": "avx", "nicho": "construtoras e incorporadoras", "cidade": "Vila Inventada"}]'::jsonb)));
  ASSERT (r->>'ok')::boolean AND (r->>'parte_avx')::int = 30 AND jsonb_array_length(r->'frentes') = 3, 'a cerca com a AVX: ' || r::text;
  ASSERT (SELECT negocio FROM ml.testes_li WHERE nicho = ml.chave_do_nicho('construtoras e incorporadoras')) = 'avx',
    'o nicho novo entrou sem o negócio do roteiro';
  ASSERT (SELECT aberturas ? 'avx' AND aberturas ? 'rxsync' FROM ml.cerca), 'os dois negócios na cerca';
  UPDATE ml.cerca SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id;  -- o teste não depende da hora (DEC-302)
  SELECT id INTO fa FROM ml.frentes WHERE negocio = 'avx' AND nicho = 'arquitetura';
  SELECT id INTO fr FROM ml.frentes WHERE negocio = 'rxsync' AND nicho = 'clinicas';

  -- A parte de cada negócio: 30 e 70 da verba e do teto do dia (trava 139).
  r := ml.verba_do_negocio('avx');
  ASSERT (r->>'parte')::int = 30 AND (r->>'verba_mes')::numeric = 30 AND (r->>'teto_dia')::numeric = 3 AND r->>'acabou' IS NULL, 'a parte da AVX: ' || r::text;
  r := ml.verba_do_negocio('rxsync');
  ASSERT (r->>'parte')::int = 70 AND (r->>'verba_mes')::numeric = 70 AND (r->>'teto_dia')::numeric = 7, 'a parte da RXSync: ' || r::text;

  -- O gasto da missão de uma frente da AVX conta só na parte da AVX.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('pausada', 'Teste da parte', 'escritórios', 'AVX', false, 'avx', 4, true, fa) RETURNING id INTO ma;
  INSERT INTO ml.diario (papel, operacao, resultado, missao_id, custo_reais) VALUES ('maria', 'chat', 'ok', ma, 3.10);
  ASSERT (ml.gasto_do_negocio('avx')->>'hoje')::numeric = 3.10 AND (ml.gasto_do_negocio('rxsync')->>'hoje')::numeric = 0, 'o gasto por negócio';
  ASSERT ml.verba_do_negocio('avx')->>'acabou' = 'dia' AND ml.verba_do_negocio('rxsync')->>'acabou' IS NULL, 'a parte do dia da AVX acabou e a da RXSync não';

  -- O aviso: uma vez por dia, dizendo que a RXSync segue.
  v := ARRAY(SELECT ml.parte_da_verba_acabou());
  ASSERT v = ARRAY['avx dia rxsync'], 'o aviso da parte: ' || array_to_string(v, ',');
  ASSERT cardinality(ARRAY(SELECT ml.parte_da_verba_acabou())) = 0, 'o aviso da parte saiu duas vezes';

  -- A frente da AVX não trabalha mais hoje; a da RXSync, sim (sem o plano, nenhuma abre lote, mas a da AVX nem chega lá).
  r := ml.frentes_do_dia();
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'frentes') x WHERE (x->>'negocio') = 'avx'), 'a frente da AVX trabalhou sem parte: ' || r::text;

  -- Só o Jean muda a divisão (o "mudar verba e meta"): 0 para a AVX e a parte dela acaba no mês.
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "parte_avx": "200"}')->>'motivo' = 'parte_invalida', 'a parte 200';
  r := ml.bora_trabalhar('{"acao": "mudar_verba_meta", "parte_avx": "0"}');
  ASSERT (r->>'ok')::boolean AND (r->>'parte_avx')::int = 0, 'mudar a parte: ' || r::text;
  ASSERT ml.verba_do_negocio('avx')->>'acabou' = 'mes' AND (ml.verba_do_negocio('rxsync')->>'parte')::int = 100, 'a parte 0';
  PERFORM ml.bora_trabalhar('{"acao": "mudar_verba_meta", "parte_avx": "30"}');

  -- Sem a AVX na cerca, a RXSync fica com tudo, como antes.
  UPDATE ml.cerca SET aberturas = '{"rxsync": []}' WHERE id;
  ASSERT (ml.verba_do_negocio('rxsync')->>'parte')::int = 100, 'a RXSync sozinha sem a verba inteira';
  UPDATE ml.cerca SET aberturas = '{"rxsync": [], "avx": []}' WHERE id;

  -- A Diretora (trava 138): nenhuma sondagem da AVX; e a verba da semana de cada negócio dentro da parte dele (139).
  UPDATE ml.cerca SET regiao = 'SC' WHERE id;
  linha := jsonb_build_object('decisao', 'manter', 'contatos_dia', 5, 'verba_semana', 5, 'hipotese', 'Seguir medindo.',
    'variavel', '', 'barra', 'Uma reunião a cada 50.', 'rever_em', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 7, 'YYYY-MM-DD'));
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
  r := ml.gravar_plano(p, jsonb_build_object(
    'frentes', (SELECT jsonb_agg(linha || jsonb_build_object('frente', f.id)) FROM ml.frentes f WHERE f.estado = 'ativa'),
    'sondar', '[{"nicho": "arquitetura", "cidade": "Cidade Exemplo", "uf": "SC", "motivo": "Muitos escritórios."}]'::jsonb,
    'previsao', 'Seguir.', 'nao_sei', 'Pouca amostra.'), true);
  ASSERT r->>'motivo' = 'avx_so_pelo_jean', 'a Diretora mandou medir cidade da AVX: ' || r::text;
  -- A AVX tem 30 por mês: 7 dias de 30 dão 7,00 por semana; 2 frentes da AVX com 5 cada passam da parte.
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
  r := ml.gravar_plano(p, jsonb_build_object(
    'frentes', (SELECT jsonb_agg(linha || jsonb_build_object('frente', f.id)) FROM ml.frentes f WHERE f.estado = 'ativa'),
    'previsao', 'Seguir.', 'nao_sei', 'Pouca amostra.'), true);
  ASSERT r->>'motivo' = 'verba_fora_da_parte', 'a verba da AVX acima da parte dela: ' || r::text;
  -- Dentro das partes, vale.
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
  r := ml.gravar_plano(p, jsonb_build_object(
    'frentes', (SELECT jsonb_agg(linha || jsonb_build_object('frente', f.id, 'verba_semana', CASE f.negocio WHEN 'avx' THEN 3 ELSE 10 END))
                FROM ml.frentes f WHERE f.estado = 'ativa'),
    'previsao', 'Seguir.', 'nao_sei', 'Pouca amostra.'), true);
  ASSERT (r->>'ok')::boolean, 'o plano dentro das partes: ' || r::text;

  -- Desligado de novo, a frente da AVX não trabalha nem avisa.
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "avx.prospeccao"}');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.frentes_do_dia()->'frentes') x WHERE (x->>'negocio') = 'avx'), 'a AVX trabalhou desligada';
  RAISE NOTICE '221 ok';
END
$t$;
ROLLBACK;
