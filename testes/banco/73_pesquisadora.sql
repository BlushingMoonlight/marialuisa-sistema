-- Teste: a Pesquisadora (sql/069; DEC-205, DEC-218, DEC-224, DEC-240, trava 68). O código decide quem vira lead (o
-- número comercial do Maps, o nicho com teste, fora do opt-out, da lista, dos 6 meses e da mesma empresa), a ficha só
-- guarda o fato com o link do lead e o trecho que o Maps publicou, o lote do Batch fecha e cobra pela metade, e o que
-- venceu sai. Empresas e números inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; v_ids bigint[]; l1 bigint; l2 bigint; lt bigint; f jsonb; d ml.diario; v_cambio numeric;
  h text[] := ARRAY[encode(sha256('p72a'::bytea), 'hex'), encode(sha256('p72b'::bytea), 'hex'), encode(sha256('p72c'::bytea), 'hex'),
                    encode(sha256('p72d'::bytea), 'hex'), encode(sha256('p72e'::bytea), 'hex')];
  n text[] := ARRAY['11 3456-' || '0721', '11 3456-' || '0722', '11 3456-' || '0723', '11 3456-' || '0724', '11 3456-' || '0725'];
  itens jsonb; hm jsonb := '{}'::jsonb;
BEGIN
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  ASSERT (SELECT versao FROM ml.testes_li WHERE nicho = 'clinicas') = '2026-12-v2', 'o teste das clínicas';
  FOR i IN 1..5 LOOP hm := hm || jsonb_build_object(ml.normalizar_numero(n[i]), h[i]); END LOOP;
  -- O 3 pediu para sair; o 4 está na lista dos que ela não responde; um número de fora já está no CRM (DEC-216).
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h[3]);
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h[4], '0724');
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (encode(sha256('p72g'::bytea), 'hex'), 'Pessoa Exemplo', 'pessoa', 'teste', 'teste', 'teste');
  itens := jsonb_build_array(
    jsonb_build_object('nome', 'Clínica Exemplo Um', 'telefone', n[1], 'place_id', 'lugarA1', 'site', 'https://exemplo-um.com.br'),
    jsonb_build_object('nome', 'Clínica Exemplo Dois', 'telefone', n[2], 'place_id', 'lugarA2'),
    jsonb_build_object('nome', 'Clínica Três', 'telefone', n[3], 'place_id', 'lugarA3'),
    jsonb_build_object('nome', 'Clínica Quatro', 'telefone', n[4], 'place_id', 'lugarA4'),
    jsonb_build_object('nome', 'Clínica Cinco', 'telefone', n[5], 'place_id', 'lugarA5', 'tem_whatsapp', false),
    jsonb_build_object('nome', 'Clínica Sem Número', 'place_id', 'lugarA6'),
    jsonb_build_object('nome', 'Clínica do CRM', 'telefone', '11 3456-' || '0728', 'place_id', 'lugarA8'),
    -- a mesma empresa do 1 (o mesmo site), com outro número
    jsonb_build_object('nome', 'Clínica Exemplo Um Filial', 'telefone', '11 3456-' || '0729', 'place_id', 'lugarA7', 'site', 'https://www.exemplo-um.com.br/contato'));
  hm := hm || jsonb_build_object(ml.normalizar_numero('11 3456-' || '0729'), encode(sha256('p72f'::bytea), 'hex'))
            || jsonb_build_object(ml.normalizar_numero('11 3456-' || '0728'), encode(sha256('p72g'::bytea), 'hex'));

  -- Nicho sem teste, ou de outro negócio: nada entra.
  r := ml.leads_da_busca('rxsync', 'padarias', 'Cidade Exemplo', itens, hm);
  ASSERT r->>'motivo' = 'nicho_sem_teste', 'nicho sem teste: ' || r::text;
  r := ml.leads_da_busca('avx', 'clinicas', 'Cidade Exemplo', itens, hm);
  ASSERT r->>'motivo' = 'nicho_sem_teste', 'clínicas não é da AVX: ' || r::text;

  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', itens, hm);
  ASSERT (r->>'ok')::boolean, r::text;
  ASSERT jsonb_array_length(r->'novos') = 2, 'só o 1 e o 2 entram: ' || r::text;
  ASSERT (r->'fora'->>'pediu_para_sair')::int = 1 AND (r->'fora'->>'nao_responder')::int = 1
     AND (r->'fora'->>'sem_whatsapp')::int = 1 AND (r->'fora'->>'sem_numero_comercial')::int = 1
     AND (r->'fora'->>'mesma_empresa')::int = 1 AND (r->'fora'->>'ja_no_crm')::int = 1, 'os motivos: ' || r::text;
  SELECT array_agg(x::bigint ORDER BY x::bigint) INTO v_ids FROM jsonb_array_elements_text(r->'novos') x;
  l1 := v_ids[1]; l2 := v_ids[2];
  -- O registro do art. 37.
  ASSERT (SELECT origem = 'google_maps' AND base_legal = 'legitimo_interesse' AND teste_versao = '2026-12-v2'
                 AND buscado_em IS NOT NULL AND numero = ml.normalizar_numero(n[1]) FROM ml.leads WHERE id = l1), 'o registro';
  -- A mesma busca de novo: ninguém entra duas vezes.
  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', itens, hm);
  ASSERT jsonb_array_length(r->'novos') = 0 AND (r->'fora'->>'ja_pesquisado')::int = 2
     AND (r->'fora'->>'mesma_empresa')::int = 1, 'repetido (e a filial de um lead já pesquisado): ' || r::text;

  -- A busca guardada 7 dias.
  PERFORM ml.guardar_busca_frente('clinicas', 'Cidade Exemplo', 'clínica', itens);
  ASSERT jsonb_array_length(ml.busca_da_frente('clinicas', 'Cidade Exemplo', 'clínica')) = 8, 'a busca guardada';
  UPDATE ml.buscas_frente SET buscada_em = now() - interval '8 days';
  ASSERT ml.busca_da_frente('clinicas', 'Cidade Exemplo', 'clínica') IS NULL, 'a busca de 8 dias vale';

  -- O que o Maps publicou: sem e-mail, telefone nem campo fora da lista; até 3 buscas.
  r := ml.guardar_dados_lead(l1, jsonb_build_array(
    jsonb_build_object('campo', 'descricao', 'texto', 'Clínica de dermatologia com agendamento online desde 2019.'),
    jsonb_build_object('campo', 'horario', 'texto', 'Segunda a sexta, das 8h às 18h. segunda: 08:00–18:00; terça: 08:00–18:00; quarta: 08:00–18:00'),
    jsonb_build_object('campo', 'endereco', 'texto', 'Rua Exemplo, 100 - Centro, Cidade Exemplo - SC, 88015-200'),
    jsonb_build_object('campo', 'descricao', 'texto', 'Fale com contato' || '@' || 'exemplo-um.com.br'),
    jsonb_build_object('campo', 'descricao', 'texto', 'Ligue 11 3456-' || '0721'),
    jsonb_build_object('campo', 'avaliacao', 'texto', 'Um paciente gostou muito.')));
  ASSERT (r->>'pedacos')::int = 3, 'os pedaços (o horário e o CEP ficam): ' || r::text;
  ASSERT (SELECT estado FROM ml.leads WHERE id = l1) = 'pronto', 'pronto';
  PERFORM ml.guardar_dados_lead(l2, '[]'::jsonb);
  ASSERT (SELECT estado FROM ml.leads WHERE id = l2) = 'sem_ficha', 'sem nada publicado';
  PERFORM ml.guardar_dados_lead(l2, '[]'::jsonb); PERFORM ml.guardar_dados_lead(l2, '[]'::jsonb);
  ASSERT ml.guardar_dados_lead(l2, '[]'::jsonb)->>'motivo' = 'tres_buscas', 'a quarta busca';

  ASSERT jsonb_array_length(ml.leads_para_pesquisar(ARRAY[l1, l2])) = 1, 'só o pronto vai à Pesquisadora';

  -- O lote do Batch: abre, fecha com a ficha e cobra pela metade.
  lt := ml.abrir_lote_pesquisa('msgbatch_teste72', 'claude-haiku-5-5', ARRAY[l1]);
  ASSERT (SELECT estado FROM ml.leads WHERE id = l1) = 'pesquisando', 'pesquisando';
  ASSERT jsonb_array_length(ml.lotes_abertos()) = 1, 'o lote aberto';
  r := ml.fechar_lote_pesquisa(lt, jsonb_build_array(jsonb_build_object('lead_id', l1, 'ok', true, 'entrada', 2000, 'saida', 400, 'cache', 0,
    'fatos', jsonb_build_array(
      jsonb_build_object('fato', 'Tem agendamento online', 'link', 'https://exemplo-um.com.br', 'trecho', 'agendamento online desde 2019'),
      jsonb_build_object('fato', 'Abre de segunda a sexta', 'link', 'https://www.google.com/maps/place/?q=place_id:lugarA1', 'trecho', 'segunda a sexta, das 8h'),
      -- inventado: o trecho não está no que o Maps publicou
      jsonb_build_object('fato', 'Tem três médicos', 'link', 'https://exemplo-um.com.br', 'trecho', 'três médicos'),
      -- inventado: o trecho é verdadeiro, o fato não
      jsonb_build_object('fato', 'Tem cinco médicos sócios', 'link', 'https://exemplo-um.com.br', 'trecho', 'agendamento online desde 2019'),
      -- link de fora
      jsonb_build_object('fato', 'Tem agendamento online', 'link', 'https://outro.com.br', 'trecho', 'agendamento online'),
      -- rede social
      jsonb_build_object('fato', 'Está no instagram', 'link', 'https://exemplo-um.com.br', 'trecho', 'Clínica de dermatologia'))),
    -- a mesma resposta repetida não cobra de novo
    jsonb_build_object('lead_id', l1, 'ok', true, 'entrada', 2000, 'saida', 'x', 'fatos', '[]'::jsonb),
    -- um lead que não é do lote é ignorado
    jsonb_build_object('lead_id', l2, 'ok', true, 'fatos', '[]'::jsonb)));
  ASSERT (r->>'fichas')::int = 1 AND (r->>'falhas')::int = 0, 'o fechamento: ' || r::text;
  f := (SELECT jsonb_build_object('fatos', x.fatos, 'registro', jsonb_build_object('teste_versao', l.teste_versao)) FROM ml.leads l JOIN ml.fichas x ON x.lead_id = l.id WHERE l.id = l1);
  ASSERT jsonb_array_length(f->'fatos') = 2, 'só os 2 fatos certos: ' || f::text;
  ASSERT f->'fatos'->0->>'data' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND f->'registro'->>'teste_versao' = '2026-12-v2', 'a data e o registro';
  ASSERT (SELECT estado FROM ml.leads WHERE id = l1) = 'com_ficha', 'com ficha';
  ASSERT (SELECT count(*) FROM ml.diario WHERE operacao = 'batch' AND papel = 'pesquisadora') = 1, 'cobrou duas vezes';
  SELECT * INTO d FROM ml.diario WHERE operacao = 'batch' AND papel = 'pesquisadora' ORDER BY id DESC LIMIT 1;
  ASSERT d.tokens_entrada = 2000 AND d.custo_usd = (2000 * (SELECT (precos->'claude-haiku-5-5'->>'entrada')::numeric FROM ml.ia_config WHERE id)
         + 400 * (SELECT (precos->'claude-haiku-5-5'->>'saida')::numeric FROM ml.ia_config WHERE id)) / 1000000 / 2,
         'a metade do preço: ' || row_to_json(d)::text;
  ASSERT ml.fechar_lote_pesquisa(lt, '[]'::jsonb)->>'motivo' = 'lote_fechado', 'o lote não fecha duas vezes';

  -- Mais de 10 fatos: fica com 10.
  PERFORM ml.gravar_ficha_lead(l1, (SELECT jsonb_agg(jsonb_build_object('fato', 'Fato ' || i, 'link', 'https://exemplo-um.com.br',
                                     'trecho', 'agendamento online desde')) FROM generate_series(1, 14) i), 'claude-haiku-5-5');
  ASSERT jsonb_array_length((SELECT x.fatos FROM ml.fichas x WHERE x.lead_id = l1 AND x.vence_em > now())) = 10, 'até 10 fatos';

  -- O lote que passou de 25 horas expira, e o lead volta a pronto; a próxima rodada da frente o retoma.
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, dados, estado)
  VALUES ('rxsync', 'clinicas', 'Cidade Exemplo', 'Clínica Retomada', ml.normalizar_numero('11 3456-' || '0727'),
          encode(sha256('p72h'::bytea), 'hex'), 'lugarA9', now(), '2026-12-v2', '[{"campo":"descricao","texto":"x"}]', 'pronto')
  RETURNING id INTO lt;
  PERFORM ml.abrir_lote_pesquisa('msgbatch_teste72c', 'claude-haiku-5-5', ARRAY[lt]);
  UPDATE ml.pesquisa_lotes SET enviado_em = now() - interval '26 hours' WHERE lote_externo = 'msgbatch_teste72c';
  PERFORM ml.lotes_abertos();
  ASSERT (SELECT estado FROM ml.leads WHERE id = lt) = 'pronto', 'o expirado uma vez volta a pronto';
  UPDATE ml.leads SET mudou_em = now() - interval '2 hours' WHERE id = lt;
  -- e um lead novo cuja leitura do lugar falhou é lido de novo
  UPDATE ml.leads SET estado = 'novo', buscas = 1, mudou_em = now() - interval '2 hours' WHERE id = l2;
  r := ml.leads_da_busca('rxsync', 'clinicas', 'Cidade Exemplo', '[]'::jsonb, '{}'::jsonb);
  ASSERT r->'prontos' @> to_jsonb(ARRAY[lt]) AND r->'lugares' @> jsonb_build_array(jsonb_build_object('lead_id', l2)), 'a retomada: ' || r::text;
  UPDATE ml.leads SET estado = 'pronto' WHERE id = l1;
  lt := ml.abrir_lote_pesquisa('msgbatch_teste72b', 'claude-haiku-5-5', ARRAY[l1]);
  UPDATE ml.pesquisa_lotes SET enviado_em = now() - interval '26 hours' WHERE id = lt;
  ASSERT jsonb_array_length(ml.lotes_abertos()) = 0, 'o lote expirou';
  ASSERT (SELECT estado FROM ml.leads WHERE id = l1) = 'falhou', 'o que já foi a um lote antes vira falhou';

  -- O que venceu sai.
  UPDATE ml.fichas SET vence_em = now() - interval '1 day' WHERE lead_id = l1;
  UPDATE ml.leads SET criado_em = now() - interval '91 days' WHERE id = l2;
  r := ml.limpar_leads();
  ASSERT (r->>'leads')::int = 1 AND (r->>'fichas')::int = 1 AND (r->>'buscas')::int = 1, 'a limpeza: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads WHERE id = l2), 'o lead de 91 dias saiu';
END
$t$;
ROLLBACK;
