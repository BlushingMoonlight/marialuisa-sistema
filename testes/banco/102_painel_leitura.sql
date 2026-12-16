-- Teste: a leitura nova do painel (sql/097; DEC-288, DEC-289; travas 65 e 70). A meta de cada frente: a de partida da
-- cerca, a de uma frente e a de todas pelo "mudar verba e meta" (quem pôs e quando), a frente nova com a da cerca e a da
-- Diretora no plano aprovado; as passagens que o diário passou a gravar (o plano, a Pesquisadora, a busca, a Analista, o
-- lote do dia, a Revisora e a Supervisora), sem disparar de novo; a porta com o tipo de agora pela lista fixa, o teto,
-- as passagens dos 15 segundos juntas, os passos de cada hora, o gasto de cada dia e as frentes (com o nicho e a cidade
-- da cerca, DEC-447), sem o apelido nem o resumo. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; e jsonb; m bigint; f1 bigint; f2 bigint; f3 bigint; p bigint; a bigint; ld bigint; n0 bigint; n1 bigint; k bigint; lt bigint;
  xm jsonb;
  ab jsonb := '{"rxsync": ["Boa tarde! Quem cuida das mensagens da clínica fora do horário?"], "avx": ["Boa tarde! Vocês indicam automação aos clientes?"]}';
  cerca jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  cerca := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"},
                                           {"negocio": "rxsync", "nicho": "clinicas", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb, 'aberturas', ab);

  -- 1. A meta de partida: a da cerca, sem quem pôs.
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca))->>'ok')::boolean, 'ligar';
  f1 := (SELECT id FROM ml.frentes WHERE nicho = 'clinicas' AND cidade = 'Cidade Exemplo');
  f2 := (SELECT id FROM ml.frentes WHERE cidade = 'Vila Inventada');
  ASSERT (SELECT amostra_minima = 50 AND resultados_meta = 1 AND meta_por IS NULL AND meta_em = now() FROM ml.frentes WHERE id = f1),
    'a frente nova sem a meta da cerca';

  -- 2. O "mudar verba e meta" de uma frente: só a dela muda, com o Jean e a hora; a da cerca e a da outra ficam.
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "frente": "999999", "amostra_minima": 80}')->>'motivo' = 'frente_invalida', 'a frente que não existe';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', 'x', 'amostra_minima', 80))->>'motivo' = 'frente_invalida', 'a frente que não é número';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f1::text, 'verba_mes', 90))->>'motivo' = 'frente_sem_meta', 'a frente sem meta';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f1::text, 'amostra_minima', 10))->>'motivo' = 'meta_invalida', 'a amostra fora';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f1::text, 'resultados_meta', 21))->>'motivo' = 'meta_invalida', 'os resultados fora';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f1::text, 'resultados_meta', 0))->>'motivo' = 'meta_invalida', 'os resultados zero';
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f1::text, 'amostra_minima', '80', 'verba_mes', '90'));
  ASSERT (r->>'ok')::boolean AND (r->>'frentes')::int = 1, 'a meta de uma frente: ' || r::text;
  ASSERT (SELECT amostra_minima = 80 AND resultados_meta = 1 AND meta_por = 'jean' FROM ml.frentes WHERE id = f1), 'a frente não mudou';
  ASSERT (SELECT amostra_minima = 50 AND meta_por IS NULL FROM ml.frentes WHERE id = f2), 'a outra frente mudou';
  ASSERT (SELECT amostra_minima = 50 AND verba_mes_reais = 90 FROM ml.cerca), 'a cerca: a meta mudou ou a verba não';

  -- 3. Sem frente: a da cerca e a de todas as frentes da cerca.
  r := ml.bora_trabalhar('{"acao": "mudar_verba_meta", "resultados_meta": 2}');
  ASSERT (r->>'ok')::boolean AND (r->>'frentes')::int = 2, 'a meta de todas: ' || r::text;
  ASSERT (SELECT bool_and(resultados_meta = 2 AND meta_por = 'jean') FROM ml.frentes WHERE id IN (f1, f2)), 'nem todas mudaram';
  ASSERT (SELECT amostra_minima FROM ml.frentes WHERE id = f1) = 80, 'a amostra da frente voltou';
  ASSERT (SELECT resultados_meta = 2 FROM ml.cerca), 'a cerca não mudou';
  r := ml.bora_trabalhar('{"acao": "mudar_verba_meta", "teto_dia": 9}');
  ASSERT (r->>'ok')::boolean AND (r->>'frentes')::int = 0 AND (SELECT meta_por FROM ml.frentes WHERE id = f2) = 'jean', 'o teto mexeu na meta';

  -- 4. A frente nova começa com a meta da cerca de agora.
  cerca := jsonb_set(cerca, '{frentes}', (cerca->'frentes') || '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Outra Cidade Inventada"}]'::jsonb);
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca))->>'ok')::boolean, 'ligar de novo';
  f3 := (SELECT id FROM ml.frentes WHERE cidade = 'Outra Cidade Inventada');
  ASSERT (SELECT amostra_minima = 50 AND resultados_meta = 2 AND meta_por IS NULL FROM ml.frentes WHERE id = f3), 'a frente nova';
  ASSERT (SELECT amostra_minima = 80 AND meta_por = 'jean' FROM ml.frentes WHERE id = f1), 'ligar de novo apagou a meta da frente';
  -- A frente que saiu da cerca não muda de meta; a que volta começa com a da cerca de agora (DEC-289).
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f3::text, 'amostra_minima', 120));
  ASSERT (r->>'ok')::boolean AND (SELECT amostra_minima = 120 AND meta_por = 'jean' FROM ml.frentes WHERE id = f3), 'a meta da f3';
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes}', (cerca->'frentes') - 2)))->>'ok')::boolean, 'ligar sem a f3';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f3) = 'fora', 'a f3 não saiu';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'mudar_verba_meta', 'frente', f3::text, 'amostra_minima', 90))->>'motivo' = 'frente_invalida', 'mudou a meta da frente de fora';
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca))->>'ok')::boolean, 'ligar com a f3 de volta';
  ASSERT (SELECT estado <> 'fora' AND amostra_minima = 50 AND resultados_meta = 2 AND meta_por IS NULL FROM ml.frentes WHERE id = f3),
    'a frente que voltou ficou com a meta velha';

  -- 5. O plano da Diretora: as 4 passagens e a meta dela em cada frente.
  n0 := (SELECT COALESCE(max(id), 0) FROM ml.diario);
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (1, 'semana', 'um_por_um') RETURNING id INTO p;
  UPDATE ml.planos SET estado = 'proposta', feito_em = now(), meta = '{"amostra_minima": 60}' WHERE id = p;
  UPDATE ml.planos SET avisado_em = now() WHERE id = p;
  ASSERT (ml.decidir_plano(jsonb_build_object('acao', 'aprovar', 'plano', p))->>'ok')::boolean, 'aprovar';
  ASSERT (SELECT array_agg(de_quem || '>' || para_quem || ':' || operacao || ':' || resultado ORDER BY id) FROM ml.diario WHERE id > n0)
       = ARRAY['n8n>diretora:pedir:semana', 'diretora>n8n:entregar:proposta', 'n8n>jean:avisar:plano', 'jean>n8n:decidir:valendo'],
    'as passagens do plano: ' || (SELECT string_agg(de_quem || '>' || para_quem || ':' || operacao, ' ') FROM ml.diario WHERE id > n0);
  -- A meta da Diretora vale nas frentes sem a meta do Jean; a que o Jean pôs fica (DEC-305).
  ASSERT (SELECT bool_and(CASE WHEN meta_por = 'jean' THEN amostra_minima <> 60 ELSE amostra_minima = 60 AND meta_por = 'diretora' END)
          FROM ml.frentes WHERE estado <> 'fora') AND EXISTS (SELECT 1 FROM ml.frentes WHERE meta_por = 'diretora'), 'a meta da Diretora nas frentes';
  ASSERT (SELECT amostra_minima = 80 AND meta_por = 'jean' FROM ml.frentes WHERE id = f1), 'a meta da Diretora passou por cima da do Jean';
  ASSERT (SELECT resultados_meta FROM ml.frentes WHERE id = f1) = 2, 'a meta da Diretora mudou o que ela não propôs';
  ASSERT (SELECT amostra_minima FROM ml.cerca) = 60, 'a meta da Diretora na cerca';
  -- Da 5ª semana em diante, o plano vale sem o Jean: a Diretora entrega, e não há decisão dele; o veto depois, sim.
  n0 := (SELECT COALESCE(max(id), 0) FROM ml.diario);
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (5, 'semana', 'um_por_um') RETURNING id INTO n1;
  UPDATE ml.planos SET estado = 'substituido' WHERE estado = 'valendo';
  UPDATE ml.planos SET estado = 'valendo', feito_em = now(), decidido_em = now() WHERE id = n1;
  ASSERT (SELECT array_agg(de_quem || '>' || para_quem || ':' || operacao || ':' || resultado ORDER BY id) FROM ml.diario WHERE id > n0)
       = ARRAY['n8n>diretora:pedir:semana', 'diretora>n8n:entregar:valendo'], 'o plano da 5ª semana: '
         || (SELECT string_agg(de_quem || '>' || para_quem || ':' || operacao, ' ') FROM ml.diario WHERE id > n0);
  ASSERT (ml.decidir_plano(jsonb_build_object('acao', 'vetar', 'plano', n1))->>'ok')::boolean, 'vetar o que vale';
  ASSERT (SELECT resultado FROM ml.diario WHERE id > n0 AND operacao = 'decidir') = 'vetado', 'o veto do que vale não passou';
  -- O plano que falhou não é entrega.
  n0 := (SELECT COALESCE(max(id), 0) FROM ml.diario);
  INSERT INTO ml.planos (semana, motivo, caminho) VALUES (5, 'refazer', 'um_por_um') RETURNING id INTO n1;
  UPDATE ml.planos SET estado = 'falhou', feito_em = now() WHERE id = n1;
  ASSERT (SELECT array_agg(operacao ORDER BY id) FROM ml.diario WHERE id > n0) = ARRAY['pedir'], 'o plano que falhou entregou';
  ASSERT (SELECT meta_por FROM jsonb_to_recordset(ml.totais_das_frentes()) AS y(frente bigint, meta_por text) WHERE y.frente = f1) = 'jean',
    'a Diretora não vê a meta da frente';
  ASSERT (SELECT (x->>'amostra_minima')::int FROM jsonb_array_elements(ml.cerca_resumo()->'frentes') x WHERE (x->>'frente')::bigint = f1) = 80,
    'a Ler estado sem a meta da frente';

  -- 6. A Pesquisadora, a busca, a Analista, o lote do dia, a Revisora e a Supervisora.
  n0 := (SELECT COALESCE(max(id), 0) FROM ml.diario);
  INSERT INTO ml.pesquisa_lotes (lote_externo, modelo, leads) VALUES ('lote_teste_102', 'modelo-teste', '{}');
  INSERT INTO ml.buscas_frente (nicho, cidade, termo, itens) VALUES ('clinicas', 'Cidade Exemplo', 'clínica', '[]');
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  VALUES ('rxsync', 'clinicas', 'Cidade Exemplo', 'Clínica Inventada 102', '551134' || '560' || '102', encode(sha256('lead102'::bytea), 'hex'),
          'lugar-inventado-102', now(), 'v1', 'novo') RETURNING id INTO ld;
  UPDATE ml.leads SET mudou_em = now() WHERE id = ld;
  UPDATE ml.leads SET buscas = buscas + 1 WHERE id = ld;
  INSERT INTO ml.fichas (lead_id, fatos, modelo, vence_em) VALUES (ld, '[]', 'modelo-teste', now() + interval '90 days');
  INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES (f1, 'respostas_cairam', '{}') RETURNING id INTO a;
  UPDATE ml.analises SET estado = 'pedido', pedido_em = now() WHERE id = a;
  UPDATE ml.analises SET estado = 'sem_mudanca', feita_em = now() WHERE id = a;
  INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES (f2, 'saidas_subiram', '{}') RETURNING id INTO a;
  UPDATE ml.analises SET estado = 'pedido', pedido_em = now() WHERE id = a;
  UPDATE ml.analises SET estado = 'falhou', feita_em = now() WHERE id = a;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, da_empresa, frente_id)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', false, true, f1) RETURNING id INTO m;
  INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (current_date, f1);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = m, contatos = 3, resultado = 'ok' WHERE dia = current_date AND frente_id = f1;
  UPDATE ml.trabalho_dia SET contatos = 4 WHERE dia = current_date AND frente_id = f1;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, apelido, resultado, resumo)
  VALUES ('revisora', 'revisar', 'maria', 'revisora', 'c-0000b102', 'retida', 'motivo inventado');
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, resultado, empresa) VALUES ('supervisora', 'chat', 'supervisora', 'anthropic', 'ok', 'anthropic');
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, resultado, empresa) VALUES ('pesquisadora', 'chat', 'pesquisadora', 'anthropic', 'ok', 'anthropic');
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, resultado, empresa) VALUES ('maria', 'chat', 'maria', 'anthropic', 'ok', 'anthropic');
  -- O teste de uma troca de modelo (o 80) não é passagem.
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, resultado, empresa) VALUES ('supervisora', 'chat', 'supervisora', 'anthropic', 'teste_de_troca', 'anthropic');
  -- A ficha refeita e a busca guardada de novo (o upsert) também passam.
  INSERT INTO ml.fichas (lead_id, fatos, modelo, vence_em) VALUES (ld, '[]', 'modelo-teste', now() + interval '90 days')
  ON CONFLICT (lead_id) DO UPDATE SET feita_em = now();
  INSERT INTO ml.buscas_frente (nicho, cidade, termo, itens) VALUES ('clinicas', 'Cidade Exemplo', 'clínica', '[]')
  ON CONFLICT (nicho, cidade, termo) DO UPDATE SET itens = EXCLUDED.itens, buscada_em = now();
  ASSERT (SELECT array_agg(de_quem || '>' || para_quem || ':' || operacao ORDER BY id) FROM ml.diario
          WHERE id > n0 AND para_quem NOT IN ('anthropic') AND NOT (papel = 'revisora' AND operacao = 'revisar'))
       = ARRAY['n8n>pesquisadora:pedir', 'pesquisadora>internet:busca', 'internet>pesquisadora:busca',
               'pesquisadora>internet:busca', 'internet>pesquisadora:busca', 'pesquisadora>n8n:entregar',
               'n8n>analista:pedir', 'analista>n8n:entregar', 'n8n>analista:pedir', 'n8n>maria:pedir', 'revisora>n8n:entregar',
               'n8n>supervisora:pedir', 'n8n>pesquisadora:pedir', 'pesquisadora>n8n:entregar',
               'pesquisadora>internet:busca', 'internet>pesquisadora:busca'],
    'as passagens: ' || (SELECT string_agg(de_quem || '>' || para_quem || ':' || operacao, ' ' ORDER BY id) FROM ml.diario WHERE id > n0);
  ASSERT (SELECT resultado = 'retida' AND apelido = 'c-0000b102' AND resumo IS NULL FROM ml.diario
          WHERE id > n0 AND papel = 'revisora' AND operacao = 'entregar'), 'o veredito da Revisora';
  ASSERT (SELECT bool_and(apelido IS NULL AND resumo IS NULL) FROM ml.diario WHERE id > n0 AND operacao IN ('pedir', 'busca')
          AND para_quem <> 'supervisora'), 'a passagem sem contato levou apelido ou resumo';
  ASSERT (SELECT missao_id FROM ml.diario WHERE id > n0 AND para_quem = 'maria' AND operacao = 'pedir') = m, 'o lote sem a missão';
  -- Nenhuma passagem dispara outra: a Maria na IA não é passagem.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.diario WHERE id > n0 AND para_quem = 'maria' AND operacao = 'pedir' AND resultado <> 'lote'), 'a Maria na IA virou passagem';

  -- 7. A porta: o tipo de agora, as passagens dos 15 segundos, os passos por hora, o gasto por dia e as frentes.
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, apelido, resultado) VALUES
    ('maria', 'receber', 'contato', 'maria', 'c-0000b201', 'recebida'), ('maria', 'receber', 'contato', 'maria', 'c-0000b202', 'recebida');
  r := ml.painel_numeros();
  e := r->'empresa';
  ASSERT e->'papeis'->'pesquisadora'->>'agora' = 'buscando_na_internet', 'a Pesquisadora agora (a busca guardada de novo, depois da ficha): ' || (e->'papeis'->'pesquisadora')::text;
  ASSERT e->'papeis'->'maria'->>'agora' = 'lendo_uma_resposta', 'a Maria agora';
  ASSERT e->'papeis'->'supervisora'->>'agora' = 'decidindo_uma_excecao', 'a Supervisora agora';
  ASSERT e->'papeis'->'revisora'->>'agora' = 'esperando', 'a Revisora: o "revisar" e a entrega não estão na lista';
  ASSERT e->'papeis'->'diretora'->>'agora' = 'esperando', 'a Diretora sem chamada à IA';
  ASSERT jsonb_array_length(e->'papeis'->'maria'->'por_hora') = 24
         AND (e->'papeis'->'maria'->'por_hora'->>extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int)::int >= 3, 'os passos por hora';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(e->'passagens') x
                 WHERE x = '{"de": "contatos", "para": "maria", "operacao": "receber", "segundos": 0, "quantas": 2}'::jsonb),
    'os contatos juntos: ' || (e->'passagens')::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(e->'passagens') x WHERE x->>'para' IN ('anthropic', 'openai') OR x->>'de' IN ('anthropic', 'openai')),
    'a IA virou passagem';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(e->'passagens') x WHERE x->>'de' = 'jean' AND x->>'operacao' = 'decidir'), 'o Jean decidiu e não passou';
  ASSERT (SELECT bool_and(x ?& ARRAY['de', 'para', 'operacao', 'segundos', 'quantas'] AND (SELECT count(*) FROM jsonb_object_keys(x)) = 5)
          FROM jsonb_array_elements(e->'passagens') x), 'a passagem com campo a mais';
  ASSERT jsonb_array_length(r->'verba'->'por_dia') = extract(day FROM now() AT TIME ZONE 'America/Sao_Paulo')::int, 'o gasto por dia';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(r->'frentes')) = 3, 'as frentes';
  ASSERT (SELECT x = jsonb_build_object('frente', f1, 'negocio', 'rxsync', 'nicho', 'clinicas', 'cidade', 'Cidade Exemplo', 'estado', 'ativa', 'amostra_minima', 80, 'resultados_meta', 2,
                   'meta_por', 'jean', 'meta_em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'), 'contatos', 0, 'resultados', 0)
          FROM jsonb_array_elements(r->'frentes') x WHERE (x->>'frente')::bigint = f1), 'a frente: ' || (r->'frentes')::text;
  -- Nada que identifique alguém: o apelido, o resumo nem o resultado do diário (trava 70). O nicho e a cidade, da cerca do
  -- Jean, só nas frentes (DEC-447).
  ASSERT strpos((r - 'frentes')::text, 'c-0000') = 0 AND strpos((r - 'frentes')::text, 'clinicas') = 0 AND strpos((r - 'frentes')::text, 'Cidade') = 0
         AND strpos(r::text, 'c-0000') = 0 AND strpos(r::text, 'inventado') = 0 AND strpos(r::text, 'retida') = 0
         AND strpos((r - 'frentes')::text, 'Inventada') = 0 AND strpos(r::text, 'Clínica Inventada') = 0, 'a porta mostrou dado: ' || r::text;
  -- Todo tipo da porta é da lista fixa.
  ASSERT (SELECT bool_and(v->>'agora' IN ('escrevendo_o_plano', 'decidindo_uma_excecao', 'buscando_na_internet', 'montando_uma_ficha',
            'descartando_um_contato', 'lendo_uma_resposta', 'escrevendo_uma_mensagem', 'conferindo_uma_mensagem',
            'segurando_uma_mensagem', 'medindo_as_frentes', 'parado_no_teto', 'esperando')) FROM jsonb_each(e->'papeis') AS y(k, v)), 'um tipo fora da lista';

  -- Os passos não contam as passagens, e a busca conta uma vez (ida): 3 buscas, 1 chat da Pesquisadora.
  ASSERT (SELECT count(*) FROM ml.diario WHERE id > n0 AND papel = 'pesquisadora' AND ml.painel_conta_passo(operacao, de_quem)) = 4,
    'os passos da Pesquisadora';
  ASSERT (ml.totais_do_painel()->'funcoes'->'pesquisadora'->>'passos')::int
       = (SELECT count(*) FROM ml.diario g WHERE g.papel = 'pesquisadora' AND g.em >= (now() AT TIME ZONE 'America/Sao_Paulo')::date::timestamp AT TIME ZONE 'America/Sao_Paulo'
            AND g.operacao NOT IN ('pedir', 'entregar', 'avisar', 'decidir') AND NOT (g.operacao = 'busca' AND g.de_quem = 'internet')),
    'os totais contaram as passagens';
  -- Um abordado de hoje, da RXSync (a frente f1): o primeiro envio, do lote.
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Clínica Inventada Abordada', '55119' || '7100102', encode(sha256('painel102-abordado'::bytea), 'hex'),
          'pesquisa', 'teste', 'teste', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, lote_id)
  VALUES (k, encode(sha256('painel102-abordado'::bytea), 'hex'), 'saida', 'Boa tarde! Mensagem de teste.', 'enviada', now(), lt);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k, encode(sha256('painel102-abordado'::bytea), 'hex'), 'entrada', 'Resposta inventada.', 'recebida');

  -- 8. Os números do alto e de cada negócio (DEC-289).
  r := ml.painel_numeros();
  e := r->'empresa';
  ASSERT jsonb_array_length(e->'passos_5_minutos') = 12
         AND (SELECT sum(v::int) FROM jsonb_array_elements_text(e->'passos_5_minutos') v) = (e->>'passos_ultima_hora')::int
         AND (e->>'passos_ultima_hora')::int = (SELECT sum((v->>'ultima_hora')::int) FROM jsonb_each(e->'papeis') AS y(k, v)), 'os passos de 5 em 5 minutos';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(e->'ligacoes_hoje') l WHERE l->>'de' = 'jean' AND l->>'para' = 'n8n' AND (l->>'quantas')::int = 2),
    'o total de hoje da ligação do Jean: ' || (e->'ligacoes_hoje')::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(e->'ligacoes_hoje') l WHERE l->>'para' IN ('anthropic', 'openai')), 'a IA virou ligação';
  SELECT y INTO xm FROM jsonb_array_elements(r->'marcas') y WHERE y->>'marca' = 'rxsync';
  ASSERT jsonb_array_length(xm->'abordados_30_dias') = 30 AND (xm->'abordados_30_dias'->>29)::int = (xm->>'abordados_hoje')::int
         AND (xm->>'abordados_hoje')::int >= 1, 'os abordados de cada dia: ' || xm::text;
  ASSERT (xm->>'abordados_ontem')::int = (xm->'abordados_30_dias'->>28)::int AND jsonb_typeof(xm->'leads_30_anteriores') = 'number', 'ontem e os 30 anteriores';
  ASSERT (xm->'funil_30_dias'->>'abordados')::int >= 1 AND (xm->'funil_30_dias'->>'responderam')::int >= 1
         AND (xm->'funil_30_dias') ?& ARRAY['abordados', 'responderam', 'leads', 'resultados'], 'o funil: ' || (xm->'funil_30_dias')::text;
  ASSERT jsonb_typeof(r->'verba'->'gasto_hoje') = 'number', 'o gasto de hoje';
  ASSERT strpos(r::text, 'Abordada') = 0 AND strpos(r::text, 'inventada') = 0, 'a porta mostrou o contato';

  -- 9. O teto do dia (a ml.verba): todos parados enquanto está cortada, mesmo com o corte de mais de 2 minutos atrás.
  INSERT INTO ml.diario (em, papel, operacao, resultado, resumo, custo_reais) VALUES (now() - interval '10 minutes', 'n8n', 'teto', 'cortou', 'teto_do_dia', 2);
  UPDATE ml.verba SET cortada = 'dia', cortada_em = now() - interval '10 minutes', teto_dia_reais = 1;
  e := ml.painel_numeros()->'empresa';
  ASSERT (SELECT bool_and(v->>'agora' = 'parado_no_teto') FROM jsonb_each(e->'papeis') AS y(k, v)), 'o teto: ' || (e->'papeis')::text;
  -- O teto subiu (ou virou o dia): a conta não corta mais, e a TV não espera a volta do 05.
  UPDATE ml.verba SET teto_dia_reais = NULL;
  ASSERT ml.painel_numeros()->'empresa'->'papeis'->'maria'->>'agora' = 'lendo_uma_resposta', 'a marca velha do corte deixou parado';
  UPDATE ml.verba SET cortada = NULL, cortada_em = NULL;
  ASSERT ml.painel_numeros()->'empresa'->'papeis'->'maria'->>'agora' = 'lendo_uma_resposta', 'o teto voltou e ela continua parada';

  -- 10. A porta continua só do ml_painel pela ml.painel_pedido.
  ASSERT NOT has_function_privilege('public', 'ml.painel_numeros()', 'EXECUTE')
         AND NOT has_function_privilege('ml_leitura', 'ml.painel_numeros()', 'EXECUTE'), 'a porta aberta';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel')
         OR NOT has_function_privilege('ml_painel', 'ml.painel_numeros()', 'EXECUTE'), 'o ml_painel lê sem a porta';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges WHERE routine_name IN ('anotar_passagem', 'painel_tipo', 'painel_no', 'painel_conta_passo') AND grantee = 'PUBLIC'), 'o PUBLIC grava passagem';
END
$t$;
ROLLBACK;
