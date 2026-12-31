-- Teste: o lead.atualizado de volta à RXSync (sql/180, DEC-396, trava 113). Dados inventados. Desligado, nada entra na
-- fila. Ligado: só o lead do site da RXSync com o código gera evento (o cliente e a prospecção não); cada estado uma vez
-- (conversa_abriu, pediu_link pelo link oficial, respondeu, virou_teste pelo ficha.concluida, sem_interesse); o
-- envelope é exatamente o do contrato, sem texto; a resposta decide pela regra do sql/362 (DEC-629); o código
-- do lead sai quando termina; o esquecido sai da fila; a fila quebrada não quebra a mensagem.
BEGIN;
DO $t$
DECLARE
  r jsonb; e jsonb; mr bigint; k1 bigint; k2 bigint; k3 bigint; s bigint; m bigint;
  h1 text := encode(sha256('lead180a'::bytea), 'hex'); h2 text := encode(sha256('lead180b'::bytea), 'hex');
  h3 text := encode(sha256('lead180c'::bytea), 'hex');
  tel1 text := '5511934' || '180' || '001'; tel2 text := '5511934' || '180' || '002'; tel3 text := '5511934' || '180' || '003';
BEGIN
  mr := ml.missao_permanente('rxsync');
  -- O lead do site (o chat), o cliente (sem vez de entrada do site) e a prospecção (sem código).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Dona Inventada', tel1, h1, 'site', 'inventado', 'consentimento (teste)', 'contatado', true, 'CHAT-180', 'rxsync', 2)
  RETURNING id INTO k1;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado) VALUES (k1, 'rxsync', 'chat.iniciado', now(), now(), 'ativa');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Clinica Inventada', tel2, h2, 'site', 'inventado', 'contrato (teste)', 'contatado', true, 'CLI-180', 'rxsync', 2)
  RETURNING id INTO k2;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado) VALUES (k2, 'rxsync', 'cliente.golive', now(), now(), 'ativa');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Seu Inventado', tel3, h3, 'pesquisa', 'inventado', 'legítimo interesse (teste)', 'contatado', true, 'rxsync', 2)
  RETURNING id INTO k3;

  -- 1. Nasce construído e desligado (trava 87): nada entra na fila.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.lead'), 'o rxsync.lead não nasceu construído e desligado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k1, h1, 'saida', 'Oi, tudo bem?', 'enviada', now());
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio), 'desligado, entrou na fila';
  ASSERT ml.leads_a_enviar('rxsync', 20) = '{"avisos": [], "desistiu": 0}'::jsonb, 'desligado, mandou';
  DELETE FROM ml.mensagens WHERE contato_id = k1;

  -- 2. Ligado pelo comando 70 (o "pode" do Jean): a primeira mensagem dela abre a conversa, uma vez.
  ASSERT COALESCE((ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.lead"}')->>'ok')::boolean, false), 'o 70 não ligou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'saida', 'Oi, tudo bem?', 'na_fila') RETURNING id INTO m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio), 'na fila de envio já contou';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k1, h1, 'saida', 'Mais uma', 'enviada', now());
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE estado_lead = 'conversa_abriu') = 1, 'conversa_abriu não entrou uma vez';
  -- O cliente e a prospecção não geram nada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k2, h2, 'saida', 'Oi', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k3, h3, 'saida', 'Oi', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k3, h3, 'entrada', 'oi', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio WHERE contato_id IN (k2, k3)), 'o cliente ou a prospecção entraram';

  -- 3. A resposta do lead, uma vez; o link oficial que saiu é o pediu_link.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'quanto custa?', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'e o teste?', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  VALUES (k1, h1, 'saida', 'O link é https://rxsync.com.br/contratar.html', 'enviada', now());
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE estado_lead = 'respondeu') = 1, 'respondeu não entrou uma vez';
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE estado_lead = 'pediu_link') = 1, 'pediu_link não entrou';

  -- 4. O cadastro concluído (ficha.concluida) pelo HMAC do telefone vira o virou_teste; o "sem interesse" também.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado)
  VALUES ('rxsync', gen_random_uuid(), 'ficha.concluida', encode(sha256('c180'::bytea), 'hex'), h1, 'a_trabalhar');
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k1;
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE contato_id = k1) = 5, 'faltou um estado: ' || (SELECT string_agg(estado_lead, ',') FROM ml.leads_negocio);

  -- 5. O envelope: exatamente os campos do contrato, sem texto.
  r := ml.leads_a_enviar('rxsync', 20)->'avisos';
  ASSERT jsonb_array_length(r) = 5, 'a leitura: ' || r::text;
  e := r->0->'corpo';
  ASSERT (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(e) k) = ARRAY['dados', 'evento_id', 'ocorrido_em', 'ref_externa', 'tipo', 'versao'], 'campos: ' || e::text;
  ASSERT e->>'tipo' = 'lead.atualizado' AND (e->>'versao')::int = 1 AND e->>'ref_externa' = 'CHAT-180', 'envelope: ' || e::text;
  ASSERT e->'dados' = '{"estado": "conversa_abriu"}'::jsonb, 'dados: ' || e::text;
  ASSERT e->>'ocorrido_em' ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d-03:00$', 'hora: ' || e::text;
  ASSERT r::text !~ 'contratar|custa|Oi', 'o texto da conversa saiu';
  -- Na espera, não volta na mesma vez.
  ASSERT jsonb_array_length(ml.leads_a_enviar('rxsync', 20)->'avisos') = 0, 'voltou antes da espera';

  -- 6. As respostas pelo contrato (DEC-629): 202 e 200 com o recebido entregam; 404 e 409 com o erro são definitivos; o resto reenvia.
  s := (r->0->>'id')::bigint; ASSERT ml.lead_resultado(s, 202, '{"recebido": true}') = 'entregue', '202';
  ASSERT (SELECT ref_externa IS NULL AND terminada_em IS NOT NULL FROM ml.leads_negocio WHERE id = s), 'o código ficou depois de entregar';
  s := (r->1->>'id')::bigint; ASSERT ml.lead_resultado(s, 200, '{"recebido": true, "duplicado": true}') = 'entregue', '200 repetido';
  s := (r->2->>'id')::bigint; ASSERT ml.lead_resultado(s, 429, '{"erro": "limite"}') = 'reenvia', '429';
  ASSERT ml.lead_resultado(s, 503, '{"erro": "desligado"}') = 'reenvia', '503'; ASSERT ml.lead_resultado(s, 0, NULL) = 'reenvia', 'sem resposta';
  ASSERT ml.lead_resultado(s, 404, '{"erro": "lead_desconhecido"}') = 'erro', '404';
  s := (r->3->>'id')::bigint; ASSERT ml.lead_resultado(s, 409, '{"erro": "evento_id_repetido"}') = 'erro', '409';
  s := (r->4->>'id')::bigint; ASSERT ml.lead_resultado(s, 500, NULL) = 'reenvia', 'o 500 perdeu o estado';
  ASSERT (SELECT ref_externa = 'CHAT-180' FROM ml.leads_negocio WHERE id = s), 'o 500 tirou o código';
  ASSERT ml.lead_resultado(s, 202, '{"recebido": true}') = 'entregue', 'o 202 depois do 500';
  ASSERT ml.lead_resultado(s, 202, '{"recebido": true}') = 'nada', 'mudou depois de terminar';
  -- O mesmo estado não volta depois de terminar.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'oi de novo', 'recebida');
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE estado_lead = 'respondeu') = 1, 'respondeu de novo';

  -- 7. 7 dias sem entregar: desiste, conta e tira o código.
  DELETE FROM ml.leads_negocio;
  INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa, ocorrido_em) VALUES ('rxsync', k1, 'respondeu', 'CHAT-180', now() - interval '8 days');
  r := ml.leads_a_enviar('rxsync', 20);
  ASSERT (r->>'desistiu')::int = 1 AND jsonb_array_length(r->'avisos') = 0, 'desistência: ' || r::text;
  ASSERT (SELECT estado = 'desistiu' AND ref_externa IS NULL FROM ml.leads_negocio), 'a desistência guardou o código';

  -- 8. O esquecido sai da fila; o contato apagado leva a linha junto.
  DELETE FROM ml.leads_negocio;
  INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa) VALUES ('rxsync', k1, 'respondeu', 'CHAT-180');
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k1;
  PERFORM ml.leads_a_enviar('rxsync', 20);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio), 'o esquecido ficou na fila';

  -- 9. Desligado de novo: o pendente espera e nada sai.
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = k1;
  INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa) VALUES ('rxsync', k1, 'respondeu', 'CHAT-180');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.lead';
  ASSERT jsonb_array_length(ml.leads_a_enviar('rxsync', 20)->'avisos') = 0, 'desligado, mandou';
  ASSERT EXISTS (SELECT 1 FROM ml.leads_negocio WHERE estado = 'pendente'), 'desligado, perdeu o pendente';

  -- 10. A fila quebrada não quebra a mensagem (trava 113).
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.lead';
  DELETE FROM ml.leads_negocio;
  ALTER TABLE ml.leads_negocio ADD CONSTRAINT quebra_teste CHECK (false) NOT VALID;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k1, h1, 'saida', 'https://rxsync.com.br/contratar.html', 'enviada', now());
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND texto ~ 'contratar' AND id > m), 'a mensagem caiu com a fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio), 'a fila quebrada gravou';
  ALTER TABLE ml.leads_negocio DROP CONSTRAINT quebra_teste;

  -- 11. A RXSync trocou o link do teste (DEC-633): o novo conta na hora, e o parecido, não.
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos) SELECT marca, 'abc6330', arquivo, precos, respostas, textos, fatos || '{"link_teste": "https://novo.exemplo.com.br/comecar"}'
    FROM ml.conhecimento WHERE marca = 'rxsync' ORDER BY id DESC LIMIT 1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k1, h1, 'saida', 'Olha: https://novo.exemplo.com.br.golpe.com/comecar', 'enviada', now());
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio WHERE estado_lead = 'pediu_link'), 'o link parecido contou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k1, h1, 'saida', 'É por aqui: https://novo.exemplo.com.br/comecar', 'enviada', now());
  ASSERT (SELECT count(*) FROM ml.leads_negocio WHERE estado_lead = 'pediu_link') = 1, 'o link novo não contou';
END
$t$;
ROLLBACK;
