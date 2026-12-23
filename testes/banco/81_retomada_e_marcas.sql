-- Teste: a retomada, a pessoa única por marca, a missão permanente, a reunião por marca e o histórico da secretária só
-- da marca dela (sql/077; DEC-260; travas 73, 75, 82 e 87). Desligada, nada muda; ligada, o evento entra no contato da
-- marca, abre a retomada, avisa o Jean e faz até 3 contatos em 5 dias, e para na resposta, na ficha concluída, no
-- "pare" e no prazo; a data que não existe é recusada; quem só existe numa missão encerrada ganha um contato na
-- permanente; a permanente segue a limpeza da secretária. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; mj bigint; mp bigint; k bigint; k2 bigint; kj bigint; ret bigint; x record; n integer;
  chave_rx text := encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex');
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx', 'UTF8')), 'hex');
  tel text := '5511934560' || '981';
  tel2 text := '5511934560' || '982';
  h text := repeat('c', 64);
  h2 text := repeat('d', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  -- Desde o sql/093 (DEC-283), as entradas do RXSync e a retomada nascem ligadas; o teste começa com elas desligadas.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada');
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES
    ('rxsync', chave_rx, '{eventos}', 'rxsync eventos'), ('avx', chave_avx, '{eventos}', 'avx eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  ev := jsonb_build_object('versao', 1, 'evento_id', '0b7e1c2a-9d1f-4c55-8c1e-000000000101', 'tipo', 'ficha.iniciada',
          'ocorrido_em', agora, 'ref_externa', 'CLI-101',
          'pessoa', jsonb_build_object('nome', 'Pessoa Inventada da Silva', 'telefone', tel),
          'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/ficha/', 'utm_source', 'busca'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));

  -- 1. Desligada (o padrão): fica só o id, nenhuma missão nem contato.
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  ASSERT r->'codigo' = '202', 'recebido: ' || r::text;
  ASSERT (SELECT estado = 'guardado' AND corpo IS NULL AND telefone_hmac IS NULL FROM ml.api_eventos WHERE ref_externa IS NULL AND marca = 'rxsync'), 'desligada guarda só o id';
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes WHERE permanente) AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE origem = 'site'), 'desligada criou algo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas), 'desligada abriu retomada';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'desligada fez algo';

  -- 2. Ligada (o tudo da marca, as entradas e a retomada, DEC-276): o evento é guardado inteiro.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.retomada', 'rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste');
  -- O cadastro parado: 2 vezes (DEC-433, que substituiu a DEC-351); a demonstração e o mini teste, 2 vezes com a retomada (a resposta e uma retomada, DEC-364).
  ASSERT ml.vezes_do_caso('rxsync', 'ficha.iniciada') = 2 AND ml.vezes_do_caso('rxsync', 'formulario.enviado') = 2, 'as vezes de cada entrada';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000102"}', 400, h);
  ASSERT (SELECT estado = 'a_trabalhar' AND corpo IS NOT NULL FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000102'), 'ligada guarda inteiro';
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000102') = 'retomada_aberta', 'o motivo';
  ASSERT (SELECT corpo IS NULL AND telefone_hmac IS NULL FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000102'), 'o corpo sai depois';
  -- A missão permanente: uma por marca, papel 2, sem lote, sem "encerro?".
  SELECT id INTO mp FROM ml.missoes WHERE permanente AND marca = 'rxsync';
  ASSERT (SELECT papel = 'prospeccao' AND papel_negocio = 2 AND NOT aprovar_antes AND estado = 'em_andamento' AND apelido = 'o atendimento da RXSync'
          FROM ml.missoes WHERE id = mp), 'a missão permanente';
  ASSERT ml.missao_permanente('rxsync') = mp AND ml.missao_permanente('jean') IS NULL, 'uma por marca';
  UPDATE ml.missoes SET criada_em = now() - interval '30 days' WHERE id = mp;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_paradas() p WHERE p.missao_id = mp), 'a permanente perguntou encerro';
  -- O contato: origem site, a base legal do consentimento, a origem registrada; o cadastro parado esperando meia hora (DEC-433).
  SELECT id INTO k FROM ml.contatos WHERE origem = 'site' AND marca = 'rxsync';
  ASSERT (SELECT missao_id = mp AND papel_negocio = 2 AND numero = tel AND numero_hmac = h AND ativo AND ref_externa = 'CLI-101'
          AND base_legal LIKE 'consentimento: a caixa do WhatsApp no site da RXSync (texto v1)%' AND nome = 'Pessoa Inventada da Silva'
          FROM ml.contatos WHERE id = k), 'o contato novo';
  ASSERT (SELECT evento = 'ficha.iniciada' AND canal = 'ficha' AND pagina = '/ficha/' AND utm = 'busca' AND consentimento
          FROM ml.origens_do_contato WHERE contato_id = k), 'a origem';
  SELECT id INTO ret FROM ml.retomadas WHERE contato_id = k;
  ASSERT (SELECT estado = 'esperando' AND gatilho = 'ficha.iniciada' AND comeca_em > now() + interval '29 minutes'
          AND proximo_em = comeca_em FROM ml.retomadas WHERE id = ret), 'espera meia hora';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'avisou ou saiu antes da meia hora';

  -- 3. A mesma pessoa de novo (o formulário): a mesma pessoa, uma origem a mais, a mesma retomada (trava 73).
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000103", "tipo": "formulario.enviado", "consentimento": {"whatsapp": false}}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h AND marca = 'rxsync') = 1, 'a mesma pessoa virou duas';
  ASSERT (SELECT count(*) FROM ml.origens_do_contato WHERE contato_id = k) = 2, 'a origem a mais';
  ASSERT (SELECT base_legal LIKE 'legítimo interesse%' FROM ml.origens_do_contato WHERE contato_id = k AND evento = 'formulario.enviado'), 'sem a caixa, legítimo interesse';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE contato_id = k) = 1, 'duas retomadas';

  -- 4. O começo: o aviso ao Jean (o primeiro nome e o final do número, nunca o número) e, na janela, o 1º contato.
  UPDATE ml.retomadas SET comeca_em = now() - interval '1 minute', proximo_em = now() - interval '1 minute' WHERE id = ret;
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  SELECT array_agg(f.acao ORDER BY f.acao) AS acoes, min(f.detalhe) AS det INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.acoes = ARRAY['aviso', 'contato'], 'o começo: ' || x.acoes::text;
  ASSERT (x.det::jsonb)->>'nome' = 'Pessoa' AND (x.det::jsonb)->>'final' = '0981' AND (x.det::jsonb)->>'marca' = 'RXSync', 'o aviso: ' || x.det;
  ASSERT position(tel in x.det) = 0, 'o número inteiro no aviso';
  -- Duas vezes (DEC-433): o 1º contato conta, e a vez segue para a 2ª.
  ASSERT (SELECT estado = 'ativa' AND passo = 1 AND avisada_em IS NOT NULL FROM ml.retomadas WHERE id = ret), 'o 1º contato contou';
  -- As entradas do RXSync usam o manual de vendas, sem o de prospecção (a pessoa pediu o contato, DEC-276).
  INSERT INTO ml.manuais (papel, texto, commit_origem) SELECT 'vendas', 'MANUAL INVENTADO', repeat('a', 40) WHERE NOT EXISTS (SELECT 1 FROM ml.manuais WHERE papel = 'vendas');
  r := ml.contexto_da_retomada(ret);
  ASSERT (r->>'ok')::boolean AND r->>'papel' = 'prospeccao' AND r->>'negocio' = 'rxsync' AND (r->>'contato_id')::bigint = k, 'o contexto: ' || r::text;
  ASSERT (r->'retomada'->>'numero')::int = 1 AND NOT (r->'retomada'->>'ultimo')::boolean AND r->'retomada'->>'gatilho' = 'ficha.iniciada'
         AND r->'retomada'->>'marca' = 'RXSync', 'a retomada no contexto: ' || r::text;
  -- O texto vai à fila e sai pelas travas de sempre (o 22); vazio conta como feito.
  r := ml.gravar_retomada(ret, 'Oi, tudo bem? Vi que você começou a ficha da RXSync.', NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NOT NULL, 'gravar: ' || r::text;
  ASSERT ml.gravar_retomada(ret, 'de novo', NULL)->>'motivo' = 'nao_vale', 'duas na fila';
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, '{}') f WHERE f.acao = 'enviar' AND f.contato_id = k) = 1, 'não saiu pelo 22';
  PERFORM ml.marcar_enviada((r->>'na_fila')::bigint, NULL, NULL);
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'contatado', 'o contato não ficou contatado';
  -- A 2ª só 24 horas depois da 1ª (DEC-433; o teste 201 segue até ela e até o fim): agora, nada.
  ASSERT (SELECT proximo_em > now() + interval '23 hours' FROM ml.retomadas WHERE id = ret), 'a 2ª não ficou para 24 horas';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'o cadastro parado escreveu de novo antes de 24 horas';
  -- A demonstração, com 2 vezes (a resposta e uma retomada, DEC-364): o começo e o 1º contato na hora (DEC-350); com
  -- algo dele na fila e fora da janela, espera; o 2º, a retomada só.
  DELETE FROM ml.retomadas;
  DELETE FROM ml.mensagens WHERE contato_id = k;
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) WHERE acao = 'contato') = 1, 'a demonstração não saiu na hora';
  ASSERT (SELECT estado = 'ativa' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'o 1º da demonstração';
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute' WHERE id = ret;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'saida', 'oi', 'na_fila');
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'saiu com algo na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  -- Fora da janela, espera.
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', '[]'::jsonb, 'inicio', '09:00', 'fim', '10:00') WHERE id = mp;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'saiu fora da janela';
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  -- O 2º, a retomada só, é o último, e ela acaba (DEC-364; eram 3).
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) WHERE acao = 'contato') = 1, 'o 2º';
  ASSERT (SELECT estado = 'fim' AND passo = 2 FROM ml.retomadas WHERE id = ret), 'não acabou nos 2';
  ASSERT (ml.contexto_da_retomada(ret)->'retomada'->>'ultimo')::boolean AND ml.contexto_da_retomada(ret)->'retomada'->>'gatilho' = 'formulario.enviado', 'o último';
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute' WHERE id = ret;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'uma segunda retomada';
  -- A pessoa respondeu: a vez já não vale.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'oi', 'recebida');
  ASSERT ml.contexto_da_retomada(ret)->>'motivo' = 'nao_vale', 'escreveu depois da resposta';
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'um 3º contato';

  -- 5. O que para: a resposta, a ficha concluída, o "pare", o prazo e o touch point desligado.
  -- As mensagens das vezes de cima saem antes: com elas, a pessoa já conversa e a vez nova não abre (DEC-315).
  DELETE FROM ml.retomadas;
  DELETE FROM ml.mensagens WHERE contato_id = k;
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'oi', 'recebida');
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'respondeu' FROM ml.retomadas WHERE id = ret), 'a resposta para';
  DELETE FROM ml.mensagens WHERE contato_id = k;
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  -- Só com a retomada (a ficha desligada), a ficha concluída para e não abre as boas-vindas (DEC-276).
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.ficha';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000104", "tipo": "ficha.concluida"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000104') = 'retomada_parada', 'a ficha concluída';
  ASSERT (SELECT estado = 'parada' AND motivo = 'concluiu' FROM ml.retomadas WHERE id = ret), 'a ficha concluída para';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE gatilho = 'ficha.concluida'), 'boas-vindas com a ficha desligada';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.ficha';
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  UPDATE ml.retomadas SET evento_em = now() - interval '6 days' WHERE id = ret;
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'fim' AND motivo = 'prazo' FROM ml.retomadas WHERE id = ret), 'o prazo';
  ASSERT ml.abrir_retomada(k, 'formulario.enviado', now() - interval '6 days') IS NULL, 'o evento velho abriu';
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.retomada', 'rxsync.demonstracao');
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'desligada' FROM ml.retomadas WHERE id = ret), 'desligar para';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.retomada', 'rxsync.demonstracao');
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'saiu' FROM ml.retomadas WHERE id = ret), 'o pare para';
  -- O "pare" vale para todas as marcas (trava 1): o evento de quem saiu não entra.
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000105", "tipo": "formulario.enviado"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000105') = 'saiu', 'quem saiu entrou';
  -- O "parar tudo": nem aviso nem contato.
  UPDATE ml.contatos SET estado = 'a_contatar' WHERE id = k;
  ret := ml.abrir_retomada(k, 'formulario.enviado', now());
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5)) = 0, 'o parar tudo';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  DELETE FROM ml.retomadas;

  -- 6. O lead da prospecção da marca que deixa o telefone: o mesmo contato, passa ao papel 2.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Clínica Inventada', tel2, h2, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k2;
  ASSERT (SELECT papel_negocio FROM ml.contatos WHERE id = k2) = 4, 'o lead começa no 4';
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '0b7e1c2a-9d1f-4c55-8c1e-000000000106', 'tipo', 'formulario.enviado',
          'ref_externa', 'CLI-106', 'pessoa', jsonb_build_object('nome', 'Outra Inventada', 'telefone', tel2)), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h2) = 1, 'o lead virou outra pessoa';
  ASSERT (SELECT papel_negocio = 2 AND missao_id = m AND ref_externa = 'CLI-106' FROM ml.contatos WHERE id = k2), 'o lead passou ao 2';
  ASSERT EXISTS (SELECT 1 FROM ml.passagens_de_papel WHERE contato_id = k2 AND de = 4 AND para = 2), 'a passagem anotada';
  -- O lead já está numa missão do Jean da marca: a vez não abre, e o aviso do lead conta ao Jean (DEC-315).
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k2), 'a retomada do lead da missão do Jean';
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000106') = 'ja_em_conversa', 'o lead da missão do Jean';

  -- 7. O mesmo número noutra marca (a AVX): um contato separado, que espera (um número, uma conversa ativa).
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.retomada', 'avx.ficha');  -- o formulário da AVX liga pelo avx.ficha (DEC-267)
  r := ml.api_receber_evento(chave_avx, ev || jsonb_build_object('evento_id', '0b7e1c2a-9d1f-4c55-8c1e-000000000107', 'tipo', 'formulario.enviado',
          'ref_externa', NULL, 'pessoa', jsonb_build_object('nome', 'Outra Inventada', 'telefone', tel2)), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h2) = 2, 'a outra marca';
  ASSERT (SELECT NOT ativo AND papel_negocio = 3 AND origem = 'site' FROM ml.contatos WHERE numero_hmac = h2 AND marca = 'avx'), 'a da AVX espera';
  UPDATE ml.retomadas SET comeca_em = now() - interval '1 minute', proximo_em = now() - interval '1 minute';
  -- O teste roda a qualquer hora: as missões sem a janela do dia (DEC-263).
  UPDATE ml.missoes SET janela = NULL;
  SELECT count(*) FILTER (WHERE f.acao = 'contato') AS c, count(*) FILTER (WHERE f.acao = 'aviso' AND (f.detalhe::jsonb)->>'espera' = 'true') AS a
  INTO x FROM ml.retomadas_a_fazer(5) f;
  -- Só a vez da AVX: a do RXSync não abriu (o lead está na missão do Jean, DEC-315).
  ASSERT x.c = 0 AND x.a = 1, 'a da AVX não espera: ' || x.c || ' ' || x.a;

  -- 8. O histórico da secretária só da marca dela (trava 82).
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'encerrada', 'teste', 'teste', 'Jean', true) RETURNING id INTO mj;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (mj, 'empresa', 'Fornecedor Inventado', tel2, h2, 'pesquisa', 'teste', 'teste', false) RETURNING id INTO kj;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kj, h2, 'entrada', 'orçamento inventado', 'recebida'),
    (k2, h2, 'entrada', 'sobre a RXSync', 'recebida');
  r := ml.historico_do_numero(h2, NULL);
  ASSERT jsonb_array_length(r) = 1 AND r->0->>'papel' = 'orcamento', 'a secretária viu outra marca: ' || r::text;
  ASSERT position('RXSync' in r::text) = 0, 'a conversa da RXSync no histórico do Jean';
  r := ml.historico_do_numero(h2, (SELECT id FROM ml.contatos WHERE numero_hmac = h2 AND marca = 'avx'));
  ASSERT jsonb_array_length(r) = 0, 'a AVX viu as outras: ' || r::text;
END
$t$;
ROLLBACK;

-- A reunião por marca (seção 7.11): a faixa da marca vale só para ela; a geral, para quem não tem; os dois horários
-- livres em dias diferentes, só nos papéis 2 e 3.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; mp bigint; k bigint; kp bigint; amanha date := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1;
BEGIN
  -- Desde o sql/093 (DEC-283), as entradas do RXSync e a retomada nascem ligadas; o teste começa com elas desligadas.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada');
  DELETE FROM ml.reuniao_faixas;
  r := ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": [{"dia": 1, "inicio": "09:00", "fim": "12:00"}, {"dia": 2, "inicio": "09:00", "fim": "12:00"}, {"dia": 3, "inicio": "09:00", "fim": "12:00"}, {"dia": 4, "inicio": "09:00", "fim": "12:00"}, {"dia": 5, "inicio": "09:00", "fim": "12:00"}, {"dia": 6, "inicio": "09:00", "fim": "12:00"}, {"dia": 7, "inicio": "09:00", "fim": "12:00"}]}');
  ASSERT (r->>'ok')::boolean, 'a geral: ' || r::text;
  r := ml.mudar_agenda_reuniao('{"acao": "faixa", "marca": "avx", "faixas": [{"dia": 1, "inicio": "14:00", "fim": "18:00"}, {"dia": 2, "inicio": "14:00", "fim": "18:00"}, {"dia": 3, "inicio": "14:00", "fim": "18:00"}, {"dia": 4, "inicio": "14:00", "fim": "18:00"}, {"dia": 5, "inicio": "14:00", "fim": "18:00"}, {"dia": 6, "inicio": "14:00", "fim": "18:00"}, {"dia": 7, "inicio": "14:00", "fim": "18:00"}]}');
  ASSERT (r->>'ok')::boolean AND r->>'marca' = 'avx', 'a da AVX: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.reuniao_faixas WHERE marca IS NULL) = 7 AND (SELECT count(*) FROM ml.reuniao_faixas WHERE marca = 'avx') = 7, 'a da AVX trocou a geral';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "marca": "jean", "faixas": []}')->>'motivo' = 'marca_invalida', 'a marca do Jean';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "nao_posso", "marca": "avx", "dia": "2099-01-01"}')->>'motivo' = 'marca_invalida', 'a exceção por marca';
  ASSERT ml.mudar_agenda_reuniao('{"acao": "faixa", "faixas": []}')->>'motivo' = 'faixa_invalida', 'a geral vazia';
  ASSERT ml.cabe_na_faixa(amanha, '15:00', '15:30', 'avx') AND NOT ml.cabe_na_faixa(amanha, '10:00', '10:30', 'avx'), 'a AVX usa a sua';
  ASSERT ml.cabe_na_faixa(amanha, '10:00', '10:30', 'rxsync') AND NOT ml.cabe_na_faixa(amanha, '15:00', '15:30', 'rxsync'), 'a RXSync usa a geral';
  ASSERT ml.cabe_na_faixa(amanha, '10:00', '10:30', NULL) AND ml.cabe_na_faixa(amanha, '10:00', '10:30', NULL), 'a de três argumentos';
  -- Os dois horários: papel 3, dias diferentes, na faixa da AVX.
  mp := ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (mp, 'pessoa', 'Pessoa Inventada', '5511934560' || '983', repeat('e', 64), 'site', 'teste', 'teste') RETURNING id INTO kp;
  -- Com a ficha da AVX desligada, nenhum horário: a conversa fica como antes. Na AVX, os horários vêm com a ficha (DEC-331).
  ASSERT ml.horarios_para_oferecer(kp) = '[]'::jsonb, 'os horários sem a ficha';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.ficha');
  r := ml.horarios_para_oferecer(kp);
  ASSERT jsonb_array_length(r) = 2, 'os dois horários: ' || r::text;
  ASSERT left(r->0->>'quando', 10) <> left(r->1->>'quando', 10), 'no mesmo dia: ' || r::text;
  ASSERT substr(r->0->>'quando', 12, 2)::int BETWEEN 14 AND 17 AND substr(r->1->>'quando', 12, 2)::int BETWEEN 14 AND 17, 'fora da faixa da AVX: ' || r::text;
  ASSERT ml.horario_livre(kp, ((amanha + time '10:00') AT TIME ZONE 'America/Sao_Paulo')) = 'fora', 'a geral valeu para a AVX';
  -- O lead da prospecção (papel 4) não recebe os horários.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (m, 'empresa', 'Arquitetura Inventada', '5511934560' || '984', repeat('f', 64), 'pesquisa', 'teste', 'teste') RETURNING id INTO k;
  ASSERT ml.horarios_para_oferecer(k) = '[]'::jsonb, 'o papel 4 recebeu os horários';
  -- Tirar a faixa da marca: volta a geral.
  ASSERT (ml.mudar_agenda_reuniao('{"acao": "faixa", "marca": "avx", "faixas": []}')->>'ok')::boolean, 'tirar a da AVX';
  ASSERT ml.cabe_na_faixa(amanha, '10:00', '10:30', 'avx'), 'a AVX voltou à geral';
END
$t$;
ROLLBACK;

-- O que a revisão pegou: a data que não existe, a passagem com a retomada desligada, o contato de missão encerrada, a
-- volta do contato que esperava e a limpeza da missão permanente.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; mp bigint; k bigint; ka bigint; kb bigint; x jsonb;
  chave_rx text := encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex');
  tel text := '5511934560' || '985';
  h text := repeat('a', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  -- Desde o sql/093 (DEC-283), as entradas do RXSync e a retomada nascem ligadas; o teste começa com elas desligadas.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada');
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.retomada', 'rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste');
  ev := jsonb_build_object('versao', 1, 'evento_id', '0b7e1c2a-9d1f-4c55-8c1e-000000000201', 'tipo', 'formulario.enviado',
          'ocorrido_em', '2026-02-30T10:00:00Z', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada', 'telefone', tel));
  -- 1. A data que não existe é recusada no receptor, e a fila nunca trava.
  r := ml.api_receber_evento(chave_rx, ev, 300, h);
  ASSERT r->'codigo' = '400' AND r->'corpo'->>'campo' = 'ocorrido_em', 'a data impossível: ' || r::text;
  -- 2. O lead de uma missão encerrada: um contato novo na permanente; o antigo fica como estava.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, encerrada_em)
  VALUES ('prospeccao', 'rxsync', 'encerrada', 'teste', 'teste', 'RXSync', true, now() - interval '60 days') RETURNING id INTO m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Clínica Inventada', tel, h, 'pesquisa', 'teste', 'teste', false) RETURNING id INTO ka;
  -- Com a retomada desligada, nada muda no contato antigo (nem a passagem de papel).
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.retomada', 'rxsync.demonstracao');
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, corpo, estado)
  VALUES ('rxsync', '0b7e1c2a-9d1f-4c55-8c1e-000000000202', 'formulario.enviado', repeat('1', 64), h,
          ev || jsonb_build_object('ocorrido_em', agora), 'a_trabalhar');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT papel_negocio FROM ml.contatos WHERE id = ka) = 4 AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato), 'desligada mexeu no contato';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.retomada', 'rxsync.demonstracao');
  -- Um evento guardado com uma data que não existe (de antes da conferência) não trava a fila.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, corpo, estado)
  VALUES ('rxsync', '0b7e1c2a-9d1f-4c55-8c1e-000000000203', 'formulario.enviado', repeat('2', 64), h, ev, 'a_trabalhar');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos WHERE estado = 'a_trabalhar'), 'a fila travou';
  SELECT k2.id INTO kb FROM ml.contatos k2 JOIN ml.missoes mi ON mi.id = k2.missao_id WHERE k2.numero_hmac = h AND mi.permanente;
  ASSERT kb IS NOT NULL AND (SELECT papel_negocio FROM ml.contatos WHERE id = ka) = 4, 'o lead encerrado não ganhou o contato novo';
  ASSERT (SELECT ativo FROM ml.contatos WHERE id = kb), 'o contato novo espera à toa';
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kb), 'sem a retomada';
  -- 3. O contato da permanente que esperava volta a ficar ativo quando o número fica livre.
  UPDATE ml.contatos SET ativo = false WHERE id = kb;
  UPDATE ml.missoes SET janela = NULL WHERE permanente;
  PERFORM * FROM ml.retomadas_a_fazer(5);
  ASSERT (SELECT ativo FROM ml.contatos WHERE id = kb), 'o que esperava não voltou';
  -- 4. A limpeza: a retomada aberta segura; sem ela e sem nada há 7 dias, fica inativo; há 6 meses, sai por inteiro.
  x := ml.limpar_permanente();
  ASSERT (SELECT ativo FROM ml.contatos WHERE id = kb), 'a retomada aberta não segurou';
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'prazo', acabou_em = now() WHERE contato_id = kb;
  UPDATE ml.origens_do_contato SET em = now() - interval '8 days' WHERE contato_id = kb;
  x := ml.limpar_permanente();
  ASSERT NOT (SELECT ativo FROM ml.contatos WHERE id = kb) AND (x->>'inativos')::int = 1, 'não ficou inativo: ' || x::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kb, h, 'entrada', 'texto inventado', 'recebida', now() - interval '7 months');
  UPDATE ml.origens_do_contato SET em = now() - interval '7 months' WHERE contato_id = kb;
  x := ml.limpar_permanente();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kb) AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato WHERE contato_id = kb)
     AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kb), 'a pessoa ficou: ' || x::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id IS NULL AND texto IS NULL AND numero_hmac = h), 'a mensagem ficou com o texto';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = ka), 'a limpeza levou o contato da missão encerrada';
END
$t$;
ROLLBACK;
