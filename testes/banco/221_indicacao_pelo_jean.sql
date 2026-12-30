-- Dados inventados. Teste: a indicação de quem decide pela ordem do Jean (DEC-465, trava 55), com o DDD conferido. Numa prospecção que já
-- existe, o "criar missão" com o tipo_lote indicacao acha quem indicou pela conversa (em qualquer data, também depois dos
-- 7 dias do caminho automático), põe a pessoa indicada na mesma missão com a primeira mensagem num lote que espera o ok
-- do Jean e registra que a indicação foi informada por ele; recusa o número fora da conversa, a missão que não é de
-- prospecção, o número bloqueado ou na lista dos que ela não responde e a segunda indicação do mesmo contato.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; novo bigint; lote bigint; x record; b jsonb;
  h1 text := encode(sha256('i220a'::bytea), 'hex'); h2 text := encode(sha256('i220b'::bytea), 'hex');
  hi text := encode(sha256('i220ind'::bytea), 'hex'); hb text := encode(sha256('i220bloq'::bytea), 'hex');
  hn text := encode(sha256('i220nr'::bytea), 'hex');
  ind jsonb := '{"tipo_lote": "indicacao"}';
  msg text := E'Oi, Fulana, tudo bem?\nA recepção da Clínica Exemplo me passou seu contato.';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0973','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  ind := ind || jsonb_build_object('origem', m::text);
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '15 days' WHERE contato_id IN (k, k2) AND direcao = 'saida';
  -- A empresa passou o número há 14 dias: o caminho automático (7 dias) já não pegaria.
  PERFORM ml.receber_mensagem(h1, h1, false, 'Propostas são com a Fulana, 47 99876-' || '0972', 'texto', '{}');
  UPDATE ml.mensagens SET criada_em = now() - interval '14 days' WHERE contato_id = k AND direcao = 'entrada';
  ASSERT NOT ml.numero_na_conversa(k, '5547' || '99876' || '0972'), 'o teste precisa da conversa antiga';

  -- O número que a empresa não escreveu em nenhuma conversa da missão: recusa.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Fulana','numero','47 99876-' || '0979',
         'numero_hmac', encode(sha256('i220fora'::bytea), 'hex'), 'origem_detalhe','comercial')), msg);
  ASSERT r->>'motivo' = 'numero_fora_da_conversa' AND NOT (r->>'ok')::boolean, 'o número de fora: ' || r::text;
  -- O DDD errado (a empresa escreveu o 47, o Jean mandou o 48): não entra, para não mandar a outra pessoa.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Fulana','numero','48 99876-' || '0972',
         'numero_hmac', encode(sha256('i220ddd'::bytea), 'hex'), 'origem_detalhe','comercial')), msg);
  ASSERT r->>'motivo' = 'numero_fora_da_conversa', 'o DDD errado: ' || r::text;
  -- Sem a chave do servidor (o HMAC), não entra.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Fulana','numero','47 99876-' || '0972','numero_hmac','x')), msg);
  ASSERT r->>'motivo' = 'numero_invalido', 'sem HMAC: ' || r::text;
  -- Duas pessoas numa ordem só: recusa.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','A'), jsonb_build_object('nome','B')), msg);
  ASSERT r->>'motivo' = 'um_contato_so', 'duas pessoas: ' || r::text;

  -- A indicação válida.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Fulana','numero','47 99876-' || '0972',
         'numero_hmac', hi, 'origem_detalhe','propostas comerciais','via','whatsapp')), msg);
  ASSERT (r->>'ok')::boolean AND (r->>'aprovar_antes')::boolean AND (r->>'missao_id')::bigint = m
     AND (r->>'de_contato')::bigint = k AND r->>'lote_id' IS NOT NULL, 'a indicação válida: ' || r::text;
  ASSERT r->>'detalhe' LIKE 'Clínica Exemplo indicou Fulana (propostas comerciais) como quem decide, no número (47) 99876-0972.%', 'o detalhe: ' || (r->>'detalhe');
  ASSERT r->>'numero' = '(47) 99876-0972', 'o número inteiro: ' || r::text;
  lote := (r->>'lote_id')::bigint;
  SELECT * INTO x FROM ml.contatos WHERE numero_hmac = hi;
  novo := x.id;
  ASSERT x.missao_id = m AND x.ativo AND x.origem = 'indicacao_empresa' AND x.origem_detalhe LIKE '%informada pelo Jean', 'o contato novo: ' || row_to_json(x)::text;
  ASSERT EXISTS (SELECT 1 FROM ml.indicacoes WHERE de_contato = k AND contato_id = novo AND lote_id = lote AND motivo IS NULL), 'a indicação não ficou registrada';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE tipo = 'indicacao' AND pessoa_id = x.pessoa_id), 'a linha do tempo da indicada';
  ASSERT (SELECT p.empresa_id FROM ml.pessoas p WHERE p.id = x.pessoa_id)
       = (SELECT p.empresa_id FROM ml.pessoas p JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.id = k), 'a mesma empresa no CRM';
  ASSERT (SELECT NOT liberado FROM ml.lotes WHERE id = lote), 'o lote saiu liberado';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = novo AND f.acao = 'enviar'), 'saiu sem o ok do Jean';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'criar_missao' AND missao_id = m AND feito), 'o comando não ficou anotado';
  -- O ok do Jean (o comando 11): sai.
  PERFORM ml.aprovar_lote(lote, 'aprovar');
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) f WHERE f.contato_id = novo AND f.acao = 'enviar'
                   AND f.texto LIKE 'Oi, Fulana%'), 'não saiu depois do ok';

  -- A segunda indicação do mesmo contato: recusa.
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Outra','numero','47 99876-' || '0972',
         'numero_hmac', encode(sha256('i220c'::bytea), 'hex'), 'origem_detalhe','')), 'Oi, Outra');
  ASSERT r->>'motivo' = 'ja_indicou', 'a segunda indicação: ' || r::text;

  -- O número bloqueado e o da lista dos que ela não responde: recusa, nada entra.
  PERFORM ml.receber_mensagem(h2, h2, false, 'Fale com o Beltrano, 47 99876-' || '0974, ou a Sicrana, 47 99876-' || '0975', 'texto', '{}');
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (hb) ON CONFLICT DO NOTHING;
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Beltrano','numero','47 99876-' || '0974','numero_hmac',hb)), 'Oi, Beltrano');
  ASSERT r->>'motivo' = 'bloqueado' AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hb), 'o bloqueado: ' || r::text;
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (hn, '0975') ON CONFLICT DO NOTHING;
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Sicrana','numero','47 99876-' || '0975','numero_hmac',hn)), 'Oi, Sicrana');
  ASSERT r->>'motivo' = 'nao_responder' AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hn), 'a da lista: ' || r::text;

  -- Sem o DDD na conversa, os últimos dígitos bastam (a missão é a mesma, o Jean traz o DDD).
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  PERFORM ml.receber_mensagem(h2, h2, false, 'Ou o Fulano, 99876-' || '0976', 'texto', '{}');
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Fulano','numero','47 99876-' || '0976',
         'numero_hmac', encode(sha256('i220semddd'::bytea), 'hex'))), 'Oi, Fulano');
  ASSERT (r->>'ok')::boolean AND (r->>'de_contato')::bigint = k2, 'sem o DDD na conversa: ' || r::text;
  -- O contato que não está numa prospecção em andamento: recusa.
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  UPDATE ml.missoes SET papel = 'orcamento' WHERE id = m;
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','Sicrana','numero','47 99876-' || '0975',
         'numero_hmac', encode(sha256('i220s'::bytea), 'hex'))), 'Oi, Sicrana');
  ASSERT r->>'motivo' = 'contato_fora_da_prospeccao', 'fora da prospecção: ' || r::text;
  UPDATE ml.missoes SET papel = 'prospeccao' WHERE id = m;
  DELETE FROM ml.indicacoes WHERE de_contato = k2;
  r := ml.comando_criar_missao(ind, jsonb_build_array(jsonb_build_object('nome','','numero','47 99876-' || '0975',
         'numero_hmac', encode(sha256('i220sn'::bytea), 'hex'))), 'Oi');
  ASSERT r->>'motivo' = 'sem_nome', 'sem nome: ' || r::text;
  ASSERT ml.indicacao_do_jean('{"tipo_lote": "indicacao", "origem": "abc"}', '[]', 'Oi')->>'motivo' = 'origem_invalida', 'a origem inválida';
END
$t$;
ROLLBACK;
