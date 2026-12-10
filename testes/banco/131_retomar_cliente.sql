-- Teste: retomar uma cliente que já existe (DEC-342, trava 51). Sem o retomar_cliente, quem conversou com ela no
-- negócio nos 6 meses fica de fora (no_crm_recente); com ele, a prospecção abre para essa pessoa, com a mesma pessoa e
-- a mesma relação do CRM (sem duplicar) e a conversa anterior no contexto do 21. Continuam recusados o bloqueado, o
-- "não responder", o "não tenho interesse" dos 6 meses e quem já está numa missão aberta; o retomar_cliente só vale na
-- prospecção nova, com um contato só. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; m2 bigint; k bigint; k2 bigint; p bigint; rel bigint; b jsonb; ctx jsonb;
  h1 text := encode(sha256('ret1'::bytea), 'hex'); h2 text := encode(sha256('ret2'::bytea), 'hex');
  h3 text := encode(sha256('ret3'::bytea), 'hex'); h4 text := encode(sha256('ret4'::bytea), 'hex');
  h5 text := encode(sha256('ret5'::bytea), 'hex');
  c1 jsonb; c2 jsonb; c3 jsonb; c4 jsonb; c5 jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual', repeat('a', 40)), ('vendas', 'vendas', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  c1 := jsonb_build_object('tipo','empresa','nome','Clínica 1','numero','11 3456-' || '0931','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste');
  c2 := jsonb_build_object('tipo','empresa','nome','Clínica 2','numero','11 3456-' || '0932','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste');
  c3 := jsonb_build_object('tipo','empresa','nome','Clínica 3','numero','11 3456-' || '0933','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste');
  c4 := jsonb_build_object('tipo','empresa','nome','Clínica 4','numero','11 3456-' || '0934','numero_hmac',h4,'origem','pesquisa','origem_detalhe','teste','base_legal','teste');
  c5 := jsonb_build_object('tipo','empresa','nome','Clínica 5','numero','11 3456-' || '0935','numero_hmac',h5,'origem','pesquisa','origem_detalhe','teste','base_legal','teste');
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de clínicas','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 5, "intervalo_min": 0}'::jsonb);

  -- A primeira prospecção: as cinco clínicas recebem a abertura; a 1 conversa, se interessa e depois some (o teste que
  -- ela cancelou); a 2 é bloqueada; a 3 entra no "não responder"; a 4 diz que não tem interesse.
  r := ml.comando_criar_missao(b, jsonb_build_array(c1, c2, c3, c4, c5), 'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a primeira prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '20 days', criada_em = now() - interval '20 days'
  WHERE contato_id IN (SELECT id FROM ml.contatos WHERE missao_id = m) AND direcao = 'saida';
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  p := (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k, h1, 'entrada', 'Quero testar por uns dias', 'texto', 'recebida', now() - interval '19 days');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  rel := (SELECT id FROM ml.relacoes WHERE pessoa_id = p AND tipo = ml.tipo_do_negocio('exemplo'));
  ASSERT rel IS NOT NULL, 'a relação da clínica 1 não nasceu';
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h2);
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h3, '0933');
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (h4, 'exemplo', now() + interval '6 months');
  PERFORM ml.encerrar_missao(m, 'encerrar', false, '{}');
  UPDATE ml.contatos SET ativo = false WHERE missao_id = m;
  ASSERT ml.no_crm_recente(h1, 'exemplo'), 'a clínica 1 não está no CRM recente';

  -- Sem o retomar_cliente, a trava 51 barra a volta dela (o caso que travou o Jean).
  r := ml.comando_criar_missao(b, jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas' @> '[{"posicao": 0, "motivo": "no_crm_recente"}]', 'a trava 51 não barrou: ' || r::text;

  -- O retomar_cliente só vale como true ou false, na prospecção nova e com um contato só.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": "sim"}', jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT r->>'motivo' = 'retomar_invalido', 'o retomar_cliente em texto passou: ' || r::text;
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c1, c5), 'Oi de novo, teste.');
  ASSERT r->>'motivo' = 'retomar_invalido', 'o retomar_cliente com dois contatos passou: ' || r::text;
  r := ml.comando_criar_missao('{"objetivo":"Orçamento","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"retomar_cliente":true,"janela":{"dias":[1,2,3,4,5,6,7]}}',
         jsonb_build_array(c1), 'Oi, orçamento de teste.');
  ASSERT r->>'motivo' = 'retomar_invalido', 'o retomar_cliente no orçamento passou: ' || r::text;
  -- O false é o caso de sempre: a trava 51 barra.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": false}', jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT r->'recusas' @> '[{"posicao": 0, "motivo": "no_crm_recente"}]', 'o false liberou: ' || r::text;

  -- Continuam recusados, mesmo com o retomar_cliente: o bloqueado, o "não responder" e o "não tenho interesse".
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c2), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r::text LIKE '%bloqueado%', 'o bloqueado entrou: ' || r::text;
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c3), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r::text LIKE '%nao_responder%', 'o "não responder" entrou: ' || r::text;
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c4), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas' @> '[{"posicao": 0, "motivo": "sem_interesse_recente"}]', 'o sem interesse entrou: ' || r::text;
  -- Pelo caminho da busca (pular_recusados), também.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true, "pular_recusados": true}', jsonb_build_array(c4), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas' @> '[{"posicao": 0, "motivo": "sem_interesse_recente"}]', 'o sem interesse entrou pela busca: ' || r::text;
  -- Pelo caminho da busca, os outros três também; e quem ficou de fora não vira missão.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true, "pular_recusados": true}', jsonb_build_array(c2), 'Oi de novo, teste.');
  ASSERT r->'recusas' @> '[{"posicao": 0, "motivo": "bloqueado"}]', 'o bloqueado entrou pela busca: ' || r::text;
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true, "pular_recusados": true}', jsonb_build_array(c3), 'Oi de novo, teste.');
  ASSERT r->'recusas' @> '[{"posicao": 0, "motivo": "nao_responder"}]', 'o "não responder" entrou pela busca: ' || r::text;
  -- Só quem já existe no CRM, e nunca na rodada nova.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}',
         jsonb_build_array(c5 || jsonb_build_object('numero', '11 3456-' || '0937', 'numero_hmac', encode(sha256('ret7'::bytea), 'hex'))), 'Oi, teste.');
  ASSERT r->>'motivo' = 'retomar_sem_cliente', 'o número novo passou como retomada: ' || r::text;
  r := ml.comando_criar_missao(jsonb_build_object('origem', m::text, 'tipo_lote', 'retomada', 'retomar_cliente', true),
         jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi de novo, teste.');
  ASSERT r->>'motivo' = 'retomar_invalido', 'o retomar_cliente na rodada nova passou: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.missoes WHERE retomar_cliente) = 0, 'uma recusa abriu missão';

  -- Com o retomar_cliente, a clínica 1 volta: a mesma pessoa, a mesma relação (agora no contato novo, na mesma etapa) e
  -- a linha do tempo com o pedido do Jean.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT (r->>'ok')::boolean, 'a retomada não abriu: ' || r::text;
  m2 := (r->>'missao_id')::bigint;
  ASSERT (SELECT retomar_cliente FROM ml.missoes WHERE id = m2), 'a missão não ficou marcada como retomada';
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m2);
  ASSERT (SELECT pessoa_id FROM ml.contatos WHERE id = k2) = p, 'a retomada criou outra pessoa';
  ASSERT (SELECT count(*) FROM ml.pessoas WHERE numero_hmac = h1) = 1, 'a pessoa duplicou';
  ASSERT (SELECT count(*) FROM ml.relacoes WHERE pessoa_id = p) = 1, 'a relação duplicou';
  ASSERT (SELECT etapa = 'interessado' FROM ml.relacoes WHERE id = rel), 'a retomada mudou a etapa';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE pessoa_id = p AND relacao_id IS NULL AND quem = 'jean' AND tipo = 'jean_contou' AND missao_id = m2),
    'a linha do tempo não anotou o pedido do Jean';
  -- A conversa anda, e a relação passa ao contato novo (a mesma relação).
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k2;
  ASSERT (SELECT contato_id = k2 AND etapa = 'lead' FROM ml.relacoes WHERE id = rel), 'a relação não passou ao contato novo';
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k2;
  -- A conversa anterior vai ao 21 (o "antes"), e a outra prospecção, sem retomada, continua sem ele.
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k2;
  ctx := ml.contexto_da_resposta(NULL, k2);
  ASSERT (ctx->>'ok')::boolean, 'o contexto da retomada falhou: ' || ctx::text;
  ASSERT jsonb_array_length(ctx->'antes') = 1 AND ctx->'antes'->0->'mensagens' @> '[{"de": "contato", "texto": "Quero testar por uns dias"}]',
    'a conversa anterior não foi ao 21: ' || COALESCE(ctx->>'antes', 'vazio');
  r := ml.comando_criar_missao(b, jsonb_build_array(c5 || jsonb_build_object('numero', '11 3456-' || '0936', 'numero_hmac', encode(sha256('ret6'::bytea), 'hex'))),
         'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção comum não abriu: ' || r::text;
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k;
  ASSERT ml.contexto_da_resposta(NULL, k)->'antes' = 'null'::jsonb, 'a prospecção comum ganhou o "antes"';

  -- Já numa missão aberta: a retomada de novo é recusada.
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true}', jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT NOT (r->>'ok')::boolean AND r::text LIKE '%ja_em_missao_ativa%', 'entrou duas vezes: ' || r::text;
  r := ml.comando_criar_missao(b || '{"retomar_cliente": true, "pular_recusados": true}', jsonb_build_array(c1), 'Oi de novo, teste.');
  ASSERT r->'recusas' @> '[{"posicao": 0, "motivo": "ja_em_missao_ativa"}]', 'entrou duas vezes pela busca: ' || r::text;
END
$t$;
ROLLBACK;
