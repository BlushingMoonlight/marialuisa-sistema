-- Teste: o CRM desde o primeiro contato da prospecção, o ritmo que vale os minutos do Jean e o aviso da abertura que
-- ficou para a próxima janela (sql/061; DEC-228, DEC-229). A relação nasce "contatado" quando a abertura sai e vira
-- "conversando" quando a pessoa responde; o contatado não recebe retorno e chega ao fim, perdido sem resposta; quem
-- conversa recebe os 2 retornos; o não perde também o contatado e o conversando; a abertura segurada pelo intervalo
-- não espera 5 minutos a mais; a janela que acaba com aberturas na fila avisa o Jean uma vez por dia. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; rel bigint; rel2 bigint; f record; a1 bigint; a2 bigint; x ml.relacoes;
  h1 text := encode(sha256('c67a'::bytea), 'hex'); h2 text := encode(sha256('c67b'::bytea), 'hex');
  h3 text := encode(sha256('c67c'::bytea), 'hex');
  b jsonb;
  -- O começo de hoje no horário de Brasília: o que o teste conta como enviado hoje nunca cai no dia anterior, rode à hora
  -- que rodar (o limite do dia do ritmo conta pelo dia de Brasília).
  inicio_do_dia timestamptz := date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 3, "intervalo_min": 10}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Um','numero','11 3456-' || '0981','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Dois','numero','11 3456-' || '0982','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Três','numero','11 3456-' || '0983','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes rr JOIN ml.contatos c ON c.pessoa_id = rr.pessoa_id WHERE c.id IN (k, k2, k3)),
    'a relação nasceu antes de a abertura sair';

  -- A primeira abertura sai: a relação nasce no contatado, com o fim agendado e nenhum retorno.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar';
  ASSERT f.contato_id = k, 'a primeira abertura não saiu';
  a1 := f.mensagem_id;
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  SELECT rr.* INTO x FROM ml.relacoes rr JOIN ml.contatos c ON c.pessoa_id = rr.pessoa_id WHERE c.id = k;
  ASSERT x.etapa = 'contatado' AND x.aberta AND x.retorno_em IS NOT NULL AND x.missao_origem_id = m,
    'a relação do contatado: ' || row_to_json(x)::text;
  rel := x.id;
  ASSERT ml.retornos_maximos(rel) = 0, 'o contatado pode receber retorno';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND tipo = 'etapa' AND texto LIKE 'Etapa: contatado%'),
    'a linha do tempo do contatado';
  ASSERT x.retorno_em::date >= (now() + interval '5 days')::date, 'o fim do contatado antes de 5 dias úteis: ' || x.retorno_em;

  -- O intervalo do ritmo: a segunda abertura espera sem ganhar 5 minutos a mais; sai assim que os 10 minutos passam.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar'), 'saiu antes do intervalo';
  ASSERT (SELECT tentou_em FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida') IS NULL,
    'a abertura segurada pelo intervalo ficou para daqui a 5 minutos';
  UPDATE ml.mensagens SET enviada_em = now() - interval '10 minutes' WHERE id = a1;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar';
  ASSERT f.contato_id = k2, 'a segunda abertura não saiu aos 10 minutos';
  a2 := f.mensagem_id;
  PERFORM ml.marcar_enviada(a2, NULL, NULL);
  UPDATE ml.mensagens SET enviada_em = GREATEST(now() - interval '20 minutes', inicio_do_dia) WHERE id = a1;
  UPDATE ml.mensagens SET enviada_em = GREATEST(now() - interval '15 minutes', inicio_do_dia + interval '1 second') WHERE id = a2;

  -- A pessoa respondeu: conversando, com 1 retorno (DEC-364; eram 2).
  PERFORM ml.receber_mensagem(h1, h1, false, 'Oi, quem fala?', 'texto', '{}');
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.etapa = 'conversando' AND x.ultima_resposta_em IS NOT NULL AND x.aberta, 'o conversando: ' || row_to_json(x)::text;
  ASSERT ml.retornos_maximos(rel) = 1, 'o conversando sem o retorno (ou com mais de 1)';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto LIKE 'Etapa: conversando%'), 'a linha do tempo do conversando';
  -- Do conversando para o interessado, e o não depois perde.
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'interessado', 'o interessado não andou';
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k;
  ASSERT (SELECT etapa || ':' || motivo_perda FROM ml.relacoes WHERE id = rel) = 'perdido:sem_interesse', 'o não não perdeu';

  -- O contatado que diz não sem conversar: perdido também.
  rel2 := (SELECT rr.id FROM ml.relacoes rr JOIN ml.contatos c ON c.pessoa_id = rr.pessoa_id WHERE c.id = k2);
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel2) = 'contatado', 'a segunda relação';
  -- O fim do contatado: perdido, sem resposta à abertura, sem retorno nenhum.
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel2;
  ASSERT NOT ml.retorno_vale(rel2), 'o contatado ganhou um retorno';
  r := ml.fim_dos_retornos(rel2);
  ASSERT (r->>'ok')::boolean AND r->>'aviso' IS NULL, 'o fim do contatado: ' || r::text;
  ASSERT (SELECT etapa || ':' || motivo_perda || ':' || NOT aberta FROM ml.relacoes WHERE id = rel2) = 'perdido:sem_resposta:true',
    'o contatado não chegou ao fim';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel2 AND texto = 'Fim: perdido, sem resposta à abertura'), 'o fim na linha do tempo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND retorno), 'saiu retorno ao contatado';

  -- A janela de hoje acabou com a terceira na fila, antes do limite do dia: o Jean é avisado, uma vez.
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', jsonb_build_array(extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7 + 1),
                                                   'inicio', '00:00', 'fim', '23:59') WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'abertura_adiada';
  ASSERT f.motivo = '1' AND f.missao_id = m, 'o aviso da abertura adiada: ' || COALESCE(f.motivo, '(nada)');
  ASSERT (SELECT estado FROM ml.mensagens WHERE contato_id = k3 AND direcao = 'saida') = 'na_fila', 'a terceira saiu da fila';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'abertura_adiada'), 'avisou duas vezes no dia';
  -- No dia seguinte, avisa de novo; com o limite do dia cumprido, não é adiamento.
  UPDATE ml.missoes SET adiada_avisada_em = now() - interval '1 day' WHERE id = m;
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 2, "intervalo_min": 10}' WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'abertura_adiada'), 'avisou com o limite do dia cumprido';
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 3, "intervalo_min": 10}' WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'abertura_adiada'), 'não avisou no dia seguinte';
  -- Antes de a janela abrir no dia (nenhuma abertura saiu hoje), não é adiamento.
  UPDATE ml.missoes SET adiada_avisada_em = NULL WHERE id = m;
  UPDATE ml.mensagens SET enviada_em = enviada_em - interval '2 days' WHERE contato_id IN (k, k2) AND direcao = 'saida';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'abertura_adiada'), 'avisou antes de a janela abrir';

  -- Quem foi interessado pelo Jean e a cadência deu como perdido volta como interessado.
  UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', fim = 'sem_resposta', aberta = false
  WHERE id = rel2;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  SELECT pessoa_id, id, 'jean', 'jean_contou', 'O Jean contou: interessado' FROM ml.relacoes WHERE id = rel2;
  PERFORM ml.receber_mensagem(h2, h2, false, 'Oi, voltei', 'texto', '{}');
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel2) = 'interessado', 'o interessado do Jean voltou como conversando';
END
$t$;
ROLLBACK;

-- Com 50 aberturas ou mais esperando o intervalo, a resposta a quem escreveu ainda sai (DEC-229): a abertura segurada
-- pelo intervalo não ganha o tentou_em, e o que sai na hora vem antes na fila.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; f record; arr jsonb := '[]'; i int; resp bigint; h text;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  FOR i IN 1..60 LOOP
    arr := arr || jsonb_build_array(jsonb_build_object('tipo', 'empresa', 'nome', 'Clínica Vale ' || i,
      'numero', '11 3456-' || lpad((1000 + i)::text, 4, '0'), 'numero_hmac', encode(sha256(('c67v' || i)::bytea), 'hex'),
      'origem', 'pesquisa', 'origem_detalhe', 'teste', 'base_legal', 'teste'));
  END LOOP;
  r := ml.comando_criar_missao(jsonb_build_object('papel', 'prospeccao', 'negocio', 'exemplo', 'objetivo', 'Prospecção de teste',
         'publico', 'clínicas', 'em_nome_de', 'a Empresa Exemplo', 'aprovar_antes', false,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb, 'roteiro', '{"nicho": "clínicas"}'::jsonb,
         'ritmo_prospeccao', '{"por_dia": 30, "intervalo_min": 10}'::jsonb), arr, 'Boa tarde! Quem responde o WhatsApp da clínica?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  k := f.contato_id;
  h := (SELECT numero_hmac FROM ml.contatos WHERE id = k);
  PERFORM ml.receber_mensagem(h, h, false, 'Oi, quem fala?', 'texto', '{}');
  resp := ml.enfileirar_resposta(k, 'Aqui é a assistente da Empresa Exemplo, tudo bem?', 'texto');
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = resp OR parte_de = resp;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) y WHERE y.acao = 'enviar';
  ASSERT f.mensagem_id = resp, 'a resposta ficou presa atrás das aberturas: ' || COALESCE(f.mensagem_id::text, '(nada)');
END
$t$;
ROLLBACK;
