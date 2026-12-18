-- Teste: o aviso da correção diz quando do outro lado pode ser um robô (DEC-480, trava 129, trava 103). Na ordem do
-- "Gravar a resposta" do 21 (DEC-477): o desmentido, a marca do robô e, no fim, a ml.correcao_com_robo. A resposta a
-- uma resposta automática de ausência e a um robô em sequência leva a frase dos outros avisos; a resposta a uma pessoa,
-- não. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; c jsonb; b jsonb; m bigint; k bigint; k2 bigint; k3 bigint; resp bigint;
  h1 text := encode(sha256('i236a'::bytea), 'hex'); h2 text := encode(sha256('i236b'::bytea), 'hex');
  h3 text := encode(sha256('i236c'::bytea), 'hex');
  robo text := 'Pode ser um robô do outro lado.';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0961','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0963','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Teste','numero','47 3456-' || '0965','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '2 minutes' WHERE contato_id IN (k, k2, k3) AND direcao = 'saida';

  -- 1. A resposta automática de ausência (trava 129), logo depois da abertura: a resposta que desdiz vai ao lote, e o
  -- aviso diz que pode ser um robô.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
    VALUES (k, h1, 'entrada', 'Olá! No momento não estamos disponíveis. Retornaremos o seu contato assim que possível.', 'recebida', now() - interval '1 minute');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Na verdade não é bem isso que eu disse antes', 'na_fila') RETURNING id INTO resp;
  c := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k, 'true');
  ASSERT c->>'aviso' = 'correcao' AND c ? 'detalhe_robo' AND position(robo IN c->>'detalhe') = 0, 'o desmentido: ' || c::text;
  PERFORM ml.marcar_so_robo(k, false);
  ASSERT (SELECT estado = 'na_fila' AND lote_id IS NOT NULL FROM ml.mensagens WHERE id = resp), 'a resposta no lote saiu dele';
  r := ml.correcao_com_robo(c, k, true, false);
  ASSERT position(robo IN r->>'detalhe') > 0 AND (r->>'robo')::boolean AND NOT r ? 'detalhe_robo', 'a ausência sem o robô: ' || r::text;
  -- O resto do aviso fica igual: o "pode" no fim, para o 30 reconhecer.
  ASSERT r->>'detalhe' ~ '(me responda pode|\(o lote [0-9]+\))$' AND r->>'lote_id' = c->>'lote_id', 'o fim do aviso mudou: ' || r::text;
  -- Com o sinal de pessoa da IA, a mensagem não conta como automática.
  ASSERT position(robo IN ml.correcao_com_robo(c, k, true, true)->>'detalhe') = 0, 'o robô com o sinal de pessoa';

  -- 2. O robô em sequência (DEC-373): a segunda seguida.
  UPDATE ml.contatos SET so_robo_em = now() - interval '1 hour', robo_seguidas = 1, robo_ultima_entrada = NULL WHERE id = k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
    VALUES (k2, h2, 'entrada', 'Digite 1 para agendar, 2 para falar com a recepção.', 'recebida', now() - interval '30 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Corrigindo o que eu disse antes', 'na_fila') RETURNING id INTO resp;
  c := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k2, 'true');
  PERFORM ml.marcar_so_robo(k2, false);
  r := ml.correcao_com_robo(c, k2, true, false);
  ASSERT position(robo IN r->>'detalhe') > 0, 'o robô seguido sem o robô: ' || r::text;

  -- 3. Uma pessoa: a IA não viu robô, e o aviso fica como sempre, sem a chave a mais.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
    VALUES (k3, h3, 'entrada', 'Mas você não tinha dito outra coisa?', 'recebida', now() - interval '30 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k3, h3, 'saida', 'Corrigindo o que eu disse antes', 'na_fila') RETURNING id INTO resp;
  c := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', resp), k3, 'true');
  r := ml.correcao_com_robo(c, k3, false, false);
  ASSERT r->>'detalhe' = c->>'detalhe' AND NOT r ? 'detalhe_robo' AND NOT r ? 'robo', 'a pessoa: ' || r::text;
  -- O primeiro robô que não é automático nem seguido também não (a resposta dela sai como sempre, DEC-370).
  r := ml.correcao_com_robo(c, k3, true, false);
  ASSERT position(robo IN r->>'detalhe') = 0, 'o primeiro robô contou como seguido';
  -- Sem aviso, nada muda.
  ASSERT ml.correcao_com_robo('{}'::jsonb, k3, true, false) = '{}'::jsonb AND ml.correcao_com_robo(NULL, k3, true, false) IS NULL, 'sem aviso';
END
$t$;
ROLLBACK;
