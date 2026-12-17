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
  r jsonb; p bigint; fa bigint; fr bigint; ma bigint; v text[]; x numeric; y numeric; d bigint;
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
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('avx', 'lojas de iluminacao inventadas', 1, 'Oi, tudo bem?');
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('lojas de iluminacao inventadas'), NULL) = 'avx', 'o negócio do roteiro da AVX';
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('lojas de iluminacao inventadas'), 'rxsync') IS NULL, 'o roteiro da AVX como RXSync';
  ASSERT ml.negocio_do_nicho(ml.chave_do_nicho('padarias inventadas'), NULL) IS NULL, 'o nicho sem roteiro';

  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes}', cerca->'frentes'
         || '[{"negocio": "avx", "nicho": "lojas de iluminacao inventadas", "cidade": "Vila Inventada"}]'::jsonb)));
  ASSERT (r->>'ok')::boolean AND (r->>'parte_avx')::int = 30 AND jsonb_array_length(r->'frentes') = 3, 'a cerca com a AVX: ' || r::text;
  ASSERT (SELECT negocio FROM ml.testes_li WHERE nicho = ml.chave_do_nicho('lojas de iluminacao inventadas')) = 'avx',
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

  -- A frente da AVX trabalha só com o avx.prospeccao ligado: a missão dela em andamento pausa ao desligar e volta ao
  -- ligar (o gatilho do touch point), e nada novo sai dela no meio (a ml.frente_trabalha segura a ml.reservar_envio).
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste da parte', 'escritórios', 'AVX', false, 'avx', 4, true, fa) RETURNING id INTO ma;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = ma) = 'em_andamento' AND ml.frente_trabalha(fa), 'a missão da AVX não andou ligada';
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "avx.prospeccao"}');
  ASSERT NOT ml.frente_trabalha(fa) AND ml.frente_trabalha(fr), 'desligado, a frente da AVX trabalha (ou a RXSync parou)';
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = ma), 'desligado, a missão da AVX continuou andando';
  -- Desligado, a RXSync volta a ter a verba inteira (nada parado de 30%).
  ASSERT (ml.verba_do_negocio('rxsync')->>'parte')::int = 100 AND (ml.verba_do_negocio('rxsync')->>'verba_mes')::numeric = 100, 'desligado, a RXSync sem a verba inteira';
  PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "avx.prospeccao"}');
  ASSERT (SELECT estado FROM ml.missoes WHERE id = ma) = 'em_andamento', 'ligado de novo, a missão da AVX não voltou';

  -- A sonda do revisor: R$ 9,50 de pesquisa da AVX (a busca e as fichas, com a frente no diário) contam só na parte da
  -- AVX, e a RXSync continua com a parte dela.
  x := (ml.gasto_do_negocio('avx')->>'hoje')::numeric;
  PERFORM ml.guardar_pagina_frente('arquitetura', 'Vila Inventada', 'arquitetos', 0, '{"chamadas": 1, "itens": []}');
  ASSERT (SELECT frente FROM ml.diario WHERE papel = 'pesquisadora' AND operacao = 'busca' ORDER BY id DESC LIMIT 1) = 'avx-arquitetura',
    'a busca da AVX sem a frente no diário';
  INSERT INTO ml.diario (papel, operacao, resultado, frente, custo_reais) VALUES ('pesquisadora', 'busca', 'ok', 'avx-arquitetura', 5.00),
    ('pesquisadora', 'batch', 'ok', 'avx-arquitetura', 4.50);
  ASSERT (ml.gasto_do_negocio('avx')->>'hoje')::numeric >= x + 9.50 AND (ml.gasto_do_negocio('rxsync')->>'hoje')::numeric = 0, 'o gasto da pesquisa por negócio';
  ASSERT ml.verba_do_negocio('avx')->>'acabou' = 'dia' AND ml.verba_do_negocio('rxsync')->>'acabou' IS NULL, 'a pesquisa da AVX comeu a parte da RXSync';
  ASSERT ml.frentes_do_dia()->>'motivo' IS DISTINCT FROM 'verba_da_cerca', 'a pesquisa da AVX parou a cerca inteira';
  -- A ficha do Batch leva a frente do lead.
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  VALUES ('avx', 'arquitetura', 'Vila Inventada', 'Escritório Inventado', ml.normalizar_numero('47 3456-' || '0461'), encode(sha256('avx461'::bytea), 'hex'), 'lugar-461', now(), 'teste', 'pesquisando')
  RETURNING id INTO d;
  INSERT INTO ml.pesquisa_lotes (lote_externo, modelo, leads) VALUES ('lote-461', 'claude-haiku-5-5', ARRAY[d]) RETURNING id INTO p;
  PERFORM ml.fechar_lote_pesquisa(p, jsonb_build_array(jsonb_build_object('lead_id', d, 'ok', false, 'entrada', 100, 'saida', 10)));
  ASSERT (SELECT frente FROM ml.diario WHERE papel = 'pesquisadora' AND operacao = 'batch' ORDER BY id DESC LIMIT 1) = 'avx-arquitetura',
    'a ficha do Batch sem a frente no diário';
  -- O passo da missão sem contato que respondeu conta na parte.
  x := (ml.gasto_do_negocio('avx')->>'hoje')::numeric;
  INSERT INTO ml.diario (papel, operacao, resultado, missao_id, custo_reais) VALUES ('supervisora', 'chat', 'ok', ma, 0.40);
  ASSERT (ml.gasto_do_negocio('avx')->>'hoje')::numeric = x + 0.40, 'o passo da missão sem contato fora da parte';

  -- O aviso: uma vez por dia, dizendo que a RXSync segue.
  v := ARRAY(SELECT ml.parte_da_verba_acabou());
  ASSERT v = ARRAY['avx dia rxsync'], 'o aviso da parte: ' || array_to_string(v, ',');
  -- O arredondamento das partes nunca passa do total.
  UPDATE ml.cerca SET verba_mes_reais = 33.33, teto_dia_reais = 3.33, parte_avx = 33 WHERE id;
  x := (ml.verba_do_negocio('avx')->>'verba_mes')::numeric + (ml.verba_do_negocio('rxsync')->>'verba_mes')::numeric;
  y := (ml.verba_do_negocio('avx')->>'teto_dia')::numeric + (ml.verba_do_negocio('rxsync')->>'teto_dia')::numeric;
  ASSERT x <= 33.33 AND y <= 3.33, 'as partes passaram do total: ' || x || ' e ' || y;
  UPDATE ml.cerca SET verba_mes_reais = 100, teto_dia_reais = 10, parte_avx = 30 WHERE id;
  ASSERT cardinality(ARRAY(SELECT ml.parte_da_verba_acabou())) = 0, 'o aviso da parte saiu duas vezes';

  -- A frente da AVX não trabalha mais hoje; a da RXSync, sim (sem o plano, nenhuma abre lote, mas a da AVX nem chega lá).
  r := ml.frentes_do_dia();
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'frentes') e WHERE (e->>'negocio') = 'avx'), 'a frente da AVX trabalhou sem parte: ' || r::text;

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

  -- Desligado de novo, a frente da AVX não trabalha.
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "avx.prospeccao"}');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.frentes_do_dia()->'frentes') e WHERE (e->>'negocio') = 'avx'), 'a AVX trabalhou desligada';
  RAISE NOTICE '221 ok';
END
$t$;
ROLLBACK;
