-- Teste: a busca da frente lê as páginas seguintes e se renova (sql/121, DEC-325; o bug D de 07/12/2026). A frente
-- esgota a primeira página (todos já pesquisados), pede a seguinte e acha lead novo nela; quando as páginas acabam,
-- espera o dia e renova; a busca vencida também renova; cada chamada à SerpAPI entra no diário com o custo, na verba
-- da cerca; sem verba, para. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; p jsonb; pag1 jsonb := '[]'::jsonb; pag2 jsonb := '[]'::jsonb; hm jsonb := '{}'::jsonb; i integer; num text;
  ab jsonb := '{"rxsync": ["Oi! Quem cuida das mensagens da clínica fora do horário?"]}';
  v_ll text := '@-27.5,-48.5,13z';
  custo_antes numeric;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  -- A cerca ligada, com a verba (a mesma do teste 112).
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object('regiao', 'Brasil',
         'verba_mes', 40, 'teto_dia', 3, 'aberturas', ab)));
  ASSERT (r->>'ok')::boolean, 'ligar: ' || r::text;
  ASSERT (ml.verba_da_busca()->>'ok')::boolean, 'a verba da cerca deixa buscar';

  -- Duas páginas inventadas de 3 empresas cada; o HMAC de teste de cada número.
  FOR i IN 1..6 LOOP
    num := '5548988' || lpad((776600 + i)::text, 6, '0');
    hm := hm || jsonb_build_object(num, encode(sha256(('pagina124-' || i)::bytea), 'hex'));
    IF i <= 3 THEN
      pag1 := pag1 || jsonb_build_array(jsonb_build_object('nome', 'Clínica Inventada ' || i, 'telefone', num,
                'place_id', 'lugar124-' || i, 'tem_whatsapp', true));
    ELSE
      pag2 := pag2 || jsonb_build_array(jsonb_build_object('nome', 'Clínica Inventada ' || i, 'telefone', num,
                'place_id', 'lugar124-' || i, 'tem_whatsapp', true));
    END IF;
  END LOOP;

  -- 1. A primeira página: guardada com o mapa e o começo da seguinte; a chamada entra no diário com o custo.
  custo_antes := (ml.gasto_da_empresa()->>'mes')::numeric;
  r := ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 0,
         jsonb_build_object('ok', true, 'itens', pag1, 'chamadas', 1, 'proxima', jsonb_build_object('ll', v_ll, 'start', 20)));
  ASSERT (r->>'ok')::boolean AND jsonb_array_length(r->'itens') = 3, 'a primeira página: ' || r::text;
  ASSERT (SELECT proximo_start = 20 AND buscas_frente.ll = v_ll AND paginas = 1 FROM ml.buscas_frente
          WHERE nicho = 'clinicas'), 'o mapa da busca';
  ASSERT (SELECT count(*) = 1 AND sum(custo_reais) > 0 FROM ml.diario WHERE papel = 'pesquisadora' AND operacao = 'busca'
          AND modelo = 'serpapi-maps'), 'a chamada sem custo no diário';
  ASSERT (ml.gasto_da_empresa()->>'mes')::numeric >= custo_antes, 'o custo fora da verba da empresa';

  -- 2. A frente esgota a primeira página: os 3 viram lead; na rodada seguinte, ninguém novo.
  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', ml.busca_da_frente('clinicas', 'Cidade Exemplo', 'clínica'), hm);
  ASSERT jsonb_array_length(r->'novos') = 3, 'os 3 da primeira página: ' || r::text;
  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', ml.busca_da_frente('clinicas', 'Cidade Exemplo', 'clínica'), hm);
  ASSERT jsonb_array_length(r->'novos') = 0, 'a busca guardada rendeu de novo';

  -- 3. Sem lead novo: a página seguinte (o bug D: antes, a frente parava aqui até a busca vencer).
  p := ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica');
  ASSERT p->>'acao' = 'pagina' AND (p->>'start')::int = 20 AND p->>'ll' = v_ll, 'a página seguinte: ' || p::text;
  -- Uma chamada por vez: se já buscou nesta rodada, para.
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica', true)->>'motivo' = 'uma_busca_por_vez', 'duas chamadas na rodada';
  -- A página seguinte, com uma empresa repetida da primeira: junta só os lugares novos, e eles viram lead.
  r := ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 20,
         jsonb_build_object('ok', true, 'itens', pag2 || jsonb_build_array(pag1->0), 'chamadas', 1));
  ASSERT (r->>'ok')::boolean AND jsonb_array_length(r->'itens') = 3, 'a página seguinte sem o repetido: ' || r::text;
  ASSERT (SELECT jsonb_array_length(itens) = 6 AND proximo_start IS NULL AND paginas = 2 FROM ml.buscas_frente
          WHERE nicho = 'clinicas'), 'a busca com as duas páginas';
  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', r->'itens', hm);
  ASSERT jsonb_array_length(r->'novos') = 3, 'a frente continua na página seguinte: ' || r::text;
  -- Fora de ordem, não grava.
  ASSERT ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 40,
           jsonb_build_object('ok', true, 'itens', pag2, 'chamadas', 1))->>'motivo' = 'pagina_fora_de_ordem', 'a página fora de ordem';
  -- A próxima com o start que volta, ou com o mapa de outro formato, não vale.
  ASSERT ml.proxima_valida(jsonb_build_object('ll', v_ll, 'start', 20), 20) IS NULL
     AND ml.proxima_valida(jsonb_build_object('ll', 'x', 'start', 40), 20) IS NULL
     AND ml.proxima_valida(jsonb_build_object('ll', v_ll, 'start', 120), 100) IS NULL
     AND ml.proxima_valida(jsonb_build_object('ll', v_ll, 'start', 40), 20)->>'start' = '40', 'a próxima conferida';

  -- 4. As páginas acabaram: no mesmo dia, para (esgotada); depois de um dia, renova da primeira página.
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica')->>'motivo' = 'busca_esgotada', 'renovou no mesmo dia';
  UPDATE ml.buscas_frente SET buscada_em = now() - interval '25 hours' WHERE nicho = 'clinicas';
  p := ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica');
  ASSERT p->>'acao' = 'renovar' AND (p->>'start')::int = 0, 'a renovação: ' || p::text;
  r := ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 0,
         jsonb_build_object('ok', true, 'itens', pag1, 'chamadas', 1, 'proxima', jsonb_build_object('ll', v_ll, 'start', 20)));
  ASSERT (SELECT jsonb_array_length(itens) = 3 AND proximo_start = 20 AND paginas = 1 AND buscada_em > now() - interval '1 minute'
          FROM ml.buscas_frente WHERE nicho = 'clinicas'), 'a busca renovada recomeça';

  -- 5. A busca vencida (7 dias) renova mesmo com página seguinte; a guardada pela sondagem (sem o mapa) renova na hora.
  UPDATE ml.buscas_frente SET buscada_em = now() - interval '8 days' WHERE nicho = 'clinicas';
  ASSERT ml.busca_da_frente('clinicas', 'Cidade Exemplo', 'clínica') IS NULL, 'a busca vencida vale';
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica')->>'acao' = 'renovar', 'a vencida não renova';
  PERFORM ml.guardar_busca_frente('clinicas', 'Cidade Exemplo', 'clínica', pag1);
  ASSERT (SELECT buscas_frente.ll IS NULL AND proximo_start IS NULL AND NOT paginada FROM ml.buscas_frente WHERE nicho = 'clinicas'), 'a sondagem com o mapa';
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica')->>'acao' = 'renovar', 'a busca da sondagem não renova';

  -- A primeira página sem página seguinte (menos de 20 empresas): esgotada no mesmo dia, sem renovar a cada rodada.
  PERFORM ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 0, jsonb_build_object('ok', true, 'itens', pag1, 'chamadas', 1));
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica')->>'motivo' = 'busca_esgotada', 'a página única renovou na hora';

  -- 6. A busca que falhou não apaga a guardada (o custo da chamada, sim, se houve).
  r := ml.guardar_pagina_frente('clinicas', 'Cidade Exemplo', 'clínica', 0, '{"ok": false, "motivo": "busca_falhou", "itens": [], "chamadas": 0}');
  ASSERT r->>'motivo' = 'busca_falhou' AND (SELECT jsonb_array_length(itens) = 3 FROM ml.buscas_frente WHERE nicho = 'clinicas'),
    'a busca que falhou apagou a guardada';

  -- 7. Sem verba da cerca, não busca: nem a página seguinte, nem a renovação.
  UPDATE ml.cerca SET teto_dia_reais = 0.01 WHERE id;
  ASSERT NOT (ml.verba_da_busca()->>'ok')::boolean, 'a verba acabou e deixa buscar';
  UPDATE ml.buscas_frente SET buscada_em = now() - interval '25 hours' WHERE nicho = 'clinicas';  -- renovaria, se houvesse verba
  ASSERT ml.proxima_da_busca('clinicas', 'Cidade Exemplo', 'clínica')->>'motivo' = 'verba_da_cerca', 'buscou sem verba';
  RAISE NOTICE 'ok 124: a busca da frente lê as páginas seguintes e se renova, dentro da verba';
END
$t$;
ROLLBACK;
