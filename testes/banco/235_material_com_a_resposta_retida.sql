-- Teste: o material acompanha a resposta retida pelo compromisso e sai junto quando o Jean a solta; nunca com a fixa
-- do "é IA?" (DEC-479, trava 57). Na ordem do "Gravar a resposta" do 21 (DEC-477): a resposta na fila, os sinais e,
-- depois, o material. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; b jsonb; m bigint; k bigint; k2 bigint; resp bigint; resp2 bigint; mat bigint; x bigint; x2 bigint;
  h1 text := encode(sha256('i235a'::bytea), 'hex'); h2 text := encode(sha256('i235b'::bytea), 'hex');
  pdf text := encode('\x255044462d312e340a'::bytea || convert_to(repeat('x', 200), 'UTF8'), 'base64');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0973','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';
  mat := (ml.guardar_material('rxsync', 'a apresentação', pdf)->>'material_id')::bigint;
  ASSERT mat IS NOT NULL, 'o material não entrou na biblioteca';

  -- 1. O compromisso: os sinais retêm a resposta, e o material entra retido com ela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
    VALUES (k, h1, 'entrada', 'Pode me mandar a apresentação?', 'recebida', now() - interval '10 seconds');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Te mando a apresentação aqui', 'na_fila') RETURNING id INTO resp;
  r := ml.sinais_da_resposta(jsonb_build_object('ok', true, 'na_fila', resp), k, 'true', 'false');
  ASSERT r->>'detalhe' = 'compromisso' AND (SELECT estado FROM ml.mensagens WHERE id = resp) = 'retida', 'os sinais não retiveram: ' || r::text;
  x := ml.enfileirar_material(k, mat);
  ASSERT x IS NOT NULL, 'o material se perdeu com a resposta retida';
  ASSERT (SELECT estado = 'retida' AND motivo = 'compromisso' AND parte_de = resp AND tipo = 'material' FROM ml.mensagens WHERE id = x),
    'o material não ficou retido com a resposta';
  -- Retido, não sai nem conta como mandado; e não sai antes do "pode".
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND tipo = 'material' AND estado = 'na_fila') = 0, 'o material saiu sem o pode';
  -- 1b. Uma resposta nova sem mensagem nova da pessoa (o 05 ao retomar, o 22 ao reescrever), também retida pelo
  -- compromisso, leva o mesmo material: a cópia retida da anterior vira "substituída", e o "pode" à resposta antiga não
  -- solta outro material. Nunca dois iguais na fila.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Te mando a apresentação já já', 'na_fila') RETURNING id INTO resp2;
  PERFORM ml.sinais_da_resposta(jsonb_build_object('ok', true, 'na_fila', resp2), k, 'true', 'false');
  x2 := ml.enfileirar_material(k, mat);
  ASSERT x2 IS NOT NULL AND (SELECT estado = 'retida' AND parte_de = resp2 FROM ml.mensagens WHERE id = x2), 'o material não foi com a resposta nova';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = x), 'a cópia retida da anterior ficou';
  r := ml.soltar_mensagem(m, resp);
  ASSERT r->>'ok' = 'true' AND (r->>'soltas')::int = 1, 'a soltura da antiga levou material: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND tipo = 'material' AND material_id = mat AND estado IN ('na_fila', 'retida')) = 1,
    'dois materiais iguais na fila';
  -- A antiga sai sem o material; a nova continua retida com ele. Para o caso seguinte, a antiga já saiu.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = resp;
  resp := resp2; x := x2;
  -- 2. O Jean solta a resposta: o material sai junto, depois dela.
  r := ml.soltar_mensagem(m, resp);
  ASSERT r->>'ok' = 'true' AND (r->>'soltas')::int = 2, 'a soltura: ' || r::text;
  ASSERT (SELECT bool_and(estado = 'na_fila' AND liberada_pelo_jean) FROM ml.mensagens WHERE id IN (resp, x)), 'o material não saiu junto';
  ASSERT ml.parte_pode_sair(x) = 'esperar', 'o material saiu antes da resposta';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id IN (resp, x);
  ASSERT ml.materiais_da_conversa(k) = '[]'::jsonb, 'o material voltou à lista depois de mandado';

  -- 3. A conversa andou antes do "pode": a resposta e o material viram "substituída" juntos.
  mat := (ml.guardar_material('rxsync', 'a ficha', pdf)->>'material_id')::bigint;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
    VALUES (k2, h2, 'entrada', 'Manda a ficha', 'recebida', now() - interval '10 seconds');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Te mando a ficha', 'na_fila') RETURNING id INTO resp;
  PERFORM ml.sinais_da_resposta(jsonb_build_object('ok', true, 'na_fila', resp), k2, 'true', 'false');
  x := ml.enfileirar_material(k2, mat);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = x) = 'retida', 'o material da segunda conversa não ficou retido';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k2, h2, 'entrada', 'Esquece, já achei', 'recebida', now() + interval '1 second');
  ASSERT ml.soltar_mensagem(m, resp)->>'motivo' = 'conversa_andou', 'soltou com a conversa andando';
  ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'substituida') FROM ml.mensagens WHERE id IN (resp, x)), 'o material ficou para trás';

  -- 4. A fixa do "é IA?": a resposta vira a fixa, e o material nunca vai com ela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Sou eu mesma, te mando a ficha', 'na_fila') RETURNING id INTO resp;
  PERFORM ml.sinais_da_resposta(jsonb_build_object('ok', true, 'na_fila', resp), k2, 'false', 'true');
  ASSERT (SELECT tipo FROM ml.mensagens WHERE id = resp) = 'fixa', 'a fixa não entrou';
  ASSERT ml.enfileirar_material(k2, mat) IS NULL, 'o material foi com a fixa do é IA?';
  -- Nem a fixa com o compromisso marcado junto (a fixa vence, DEC-146).
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'teste' WHERE id = resp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Te mando a ficha amanhã', 'na_fila') RETURNING id INTO resp;
  PERFORM ml.sinais_da_resposta(jsonb_build_object('ok', true, 'na_fila', resp), k2, 'true', 'true');
  ASSERT (SELECT tipo = 'fixa' AND estado = 'na_fila' FROM ml.mensagens WHERE id = resp), 'a fixa com o compromisso';
  ASSERT ml.enfileirar_material(k2, mat) IS NULL, 'o material foi com a fixa e o compromisso';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND tipo = 'material' AND estado IN ('na_fila', 'retida')), 'sobrou material';
END
$t$;
ROLLBACK;
