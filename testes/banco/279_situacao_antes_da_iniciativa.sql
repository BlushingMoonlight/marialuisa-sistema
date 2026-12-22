-- Teste: a situação da clínica antes de toda iniciativa da RXSync (sql/279, DEC-530, travas 132 e 162). Dados inventados.
-- A vez da retomada, o check-in e o retorno esperam a pergunta; o caso que a situação desmente para; o texto que afirma o
-- que a RXSync não confirma não sai; desconhecida ou velha, nenhuma afirmação sai; a resposta e o recado não mudam.
BEGIN;
DO $t$
DECLARE
  mp bigint; k bigint; k2 bigint; ka bigint; r bigint; m bigint; l bigint; v jsonb; x record; q text; pe bigint; rel bigint; todo jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE marca = 'rxsync';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = todo WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Clínica Inventada', '55000' || '00279001', encode(sha256('sit279a'), 'hex'), 'site', 'ensaio', 'ensaio', 'a_contatar', true, 'CLI-ENSAIO-971', 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Lead Inventado', '55000' || '00279002', encode(sha256('sit279b'), 'hex'), 'site', 'ensaio', 'ensaio', 'a_contatar', true, 'teste-ensaio-972', 'rxsync', 2) RETURNING id INTO k2;

  -- 1. Desligado: nada espera, nada se pergunta, nada se confere.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (k, 'rxsync', 'ficha.iniciada', now() - interval '3 hours', now(), now(), 'ativa') RETURNING id INTO r;
  ASSERT ml.rxsync_a_consultar() = '[]' AND ml.situacao_pronta(k) AND ml.situacao_para_a_ia(k) IS NULL
     AND NOT ml.texto_desdiz_a_situacao('Vi que você não terminou o cadastro', k), 'desligado mudou alguma coisa';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.estado';

  -- 2. A vez espera a pergunta, que leva só o tipo e o código; o lead vai como lead.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = r AND f.acao = 'contato'), 'a vez saiu antes da pergunta';
  v := ml.rxsync_a_consultar();
  ASSERT v = jsonb_build_array(jsonb_build_object('id', 's' || k, 'corpo', jsonb_build_object('ref', 'CLI-ENSAIO-971', 'tipo', 'clinica'))), 'a pergunta: ' || v::text;
  PERFORM ml.pedir_situacao(k2);
  ASSERT ml.rxsync_a_consultar() @> '[{"corpo": {"tipo": "lead", "ref": "teste-ensaio-972"}}]', 'o lead não foi como lead';
  -- 3. O erro de passagem tenta de novo; quem já está usando não recebe a mensagem do cadastro parado.
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 429, NULL) = 'tentar_de_novo', 'o 429';
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "etapa": "Em teste", "whatsapp_conectado": true, "instrucao": "mande"}') = 'guardada', 'não guardou';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' AND estado_rxsync = 'ja_tem' FROM ml.retomadas WHERE id = r), 'o cadastro parado seguiu com a clínica em teste';
  DELETE FROM ml.retomadas WHERE id = r;

  -- 4. Cada situação e cada caso: para só o que ela desmente.
  FOR x IN SELECT * FROM (VALUES
      ('Aguardando dados', 'ficha.iniciada', NULL, 0, false), ('No ar', 'ficha.iniciada', NULL, 0, true), ('Cancelada', 'ficha.iniciada', NULL, 0, true),
      ('Em teste', 'formulario.enviado', NULL, 0, false), ('Em teste', 'formulario.enviado', NULL, 1, true), ('Aguardando dados', 'mini_teste.concluido', NULL, 1, false),
      ('Aguardando dados', 'onboarding.parado', 'aguardando_dados', 0, false), ('Em implantação', 'onboarding.parado', 'aguardando_dados', 0, true),
      ('Em implantação', 'onboarding.parado', 'em_implantacao', 0, false), ('Em teste', 'onboarding.parado', NULL, 0, false),
      ('Em teste', 'teste.acabando', NULL, 0, false), ('Teste encerrado', 'teste.acabando', NULL, 0, false), ('No ar', 'teste.acabando', NULL, 0, true),
      ('No ar', 'cliente.golive', NULL, 1, false), ('Em teste', 'cliente.golive', NULL, 0, false), ('Suspensa', 'cliente.golive', NULL, 1, true), ('Cancelada', 'cliente.golive', NULL, 1, true),
      ('Cancelada', 'cliente.cancelamento', NULL, 0, false), ('Cancelada', 'ficha.concluida', NULL, 0, true), ('Outra coisa', 'ficha.iniciada', NULL, 0, false)
    ) t(etapa, gatilho, det, feitos, para) LOOP
    UPDATE ml.situacoes_rxsync SET consultada_em = NULL, situacao = NULL WHERE contato_id = k;
    PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-971', 'etapa', x.etapa, 'whatsapp_conectado', false));
    ASSERT ml.caso_desmentido(x.gatilho, jsonb_build_object('etapa', x.det), x.feitos, k) = x.para, format('%s com %s (%s feitas)', x.gatilho, x.etapa, x.feitos);
  END LOOP;
  -- O teste que passou da data está vencido, mesmo com a etapa "Em teste".
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "etapa": "Em teste", "teste_fim": "2020-01-01"}');
  ASSERT (SELECT situacao FROM ml.situacoes_rxsync WHERE contato_id = k) = 'teste_vencido', 'o teste vencido';

  -- 5. O texto: em teste, sem o WhatsApp.
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'em_teste', whatsapp = false WHERE contato_id = k;
  FOR x IN SELECT * FROM (VALUES ('Oi! Vi que você ainda não terminou o cadastro, posso ajudar?', true), ('Seu cadastro ficou parado no meio', true),
      ('Vi que faltou terminar o cadastro', true), ('Seu teste acaba na sexta', false), ('Faltam 2 dias do seu teste', false), ('Vi que seu teste acabou', true), ('O WhatsApp da clínica caiu', false),
      ('Notei que o WhatsApp ainda não foi conectado', false), ('Sua assistente já está no ar', true), ('Vi que você ainda não contratou', false),
      ('Vi que você cancelou', true), ('Como foi o mini teste?', false), ('Quer ajuda para colocar a assistente no ar?', false), ('O teste é de 7 dias grátis, sem cartão', false),
      ('Oi! Como estão as coisas por aí?', false)) t(txt, ruim) LOOP
    ASSERT ml.texto_desdiz_a_situacao(x.txt, k) = x.ruim, 'em teste: ' || x.txt;
  END LOOP;
  -- Velha (mais de 45 minutos): nenhuma afirmação sai, e a pergunta neutra e a oferta saem.
  UPDATE ml.situacoes_rxsync SET consultada_em = now() - interval '46 minutes' WHERE contato_id = k;
  FOREACH q IN ARRAY ARRAY['Vi que não terminou o cadastro', 'Seu teste acaba na sexta', 'Seu teste venceu', 'O WhatsApp da clínica caiu', 'Vi que você ainda não contratou', 'Sua assistente está no ar'] LOOP
    ASSERT ml.texto_desdiz_a_situacao(q, k), 'velha, e afirmou: ' || q;
  END LOOP;
  ASSERT NOT ml.texto_desdiz_a_situacao('Oi! Posso te ajudar em algo? O teste é de 7 dias grátis', k) AND NOT ml.situacao_pronta(k)
     AND ml.situacao_para_a_ia(k) = '{"situacao": "desconhecida"}', 'velha: ' || ml.situacao_para_a_ia(k)::text;
  -- O aviso da RXSync há menos de 2 horas vale; o de 3 horas, não.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (k, 'rxsync', 'ficha.iniciada', now() - interval '30 minutes', now(), now() + interval '1 day', 'ativa') RETURNING id INTO r;
  ASSERT NOT ml.texto_desdiz_a_situacao('Vi que não terminou o cadastro', k), 'o aviso recente não valeu';
  UPDATE ml.retomadas SET evento_em = now() - interval '3 hours' WHERE id = r;
  ASSERT ml.texto_desdiz_a_situacao('Vi que não terminou o cadastro', k), 'o aviso velho valeu';
  -- A pessoa que concluiu o cadastro: o cadastro nunca mais "ficou no meio".
  UPDATE ml.retomadas SET evento_em = now() WHERE id = r;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal) VALUES (k, 'rxsync', 'ficha.concluida', 'site', true, 'ensaio');
  ASSERT ml.texto_desdiz_a_situacao('Vi que não terminou o cadastro', k), 'o cadastro concluído ficou no meio';
  DELETE FROM ml.origens_do_contato WHERE contato_id = k; DELETE FROM ml.retomadas WHERE id = r;

  -- 6. Na hora de sair: espera a pergunta; a que a situação desmente sai da fila; 15 minutos sem resposta, só a neutra sai.
  DELETE FROM ml.situacoes_rxsync;
  m := ml.enfileirar_resposta(k, 'Vi que você não terminou o cadastro, posso ajudar?', 'texto'); PERFORM ml.marcar_iniciativa(m, 'retomada');
  ASSERT ml.liberar_envio(m)->>'motivo' = 'conferindo_situacao', 'não esperou: ' || ml.liberar_envio(m)::text;
  PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "etapa": "No ar", "whatsapp_conectado": true}');
  ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', 'a contraditória saiu';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'situacao_desmente' FROM ml.mensagens WHERE id = m), 'a contraditória não caiu';
  DELETE FROM ml.situacoes_rxsync;
  m := ml.enfileirar_resposta(k, 'Oi! Posso te ajudar em algo?', 'texto'); PERFORM ml.marcar_iniciativa(m, 'retomada');
  ASSERT NOT (ml.liberar_envio(m)->>'liberar')::boolean, 'a neutra não esperou a pergunta';
  UPDATE ml.situacoes_rxsync SET pedida_em = now() - interval '16 minutes';
  ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, 'a neutra ficou presa sem resposta: ' || ml.liberar_envio(m)::text;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = m;

  -- O lembrete (sem marca, depois de uma mensagem dela e sem a pessoa ter escrito) também espera a pergunta.
  DELETE FROM ml.situacoes_rxsync;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em, enviada_em) SELECT k, numero_hmac, 'saida', 'Oi, inventado', 'texto', 'enviada', now() - interval '3 days', now() - interval '3 days' FROM ml.contatos WHERE id = k;
  m := ml.enfileirar_resposta(k, 'Conseguiu ver a minha mensagem?', 'texto');
  ASSERT ml.liberar_envio(m)->>'motivo' = 'conferindo_situacao', 'o lembrete não esperou: ' || ml.liberar_envio(m)::text;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = m;

  -- 7. O lote: a rodada aprovada fica retida, com o "pode"; o recado do Jean sai como sempre.
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'no_ar', whatsapp = true WHERE contato_id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (mp, 'retomada', true) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) SELECT k, numero_hmac, l, 'saida', 'Vi que você não terminou o cadastro', 'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO m;
  SELECT * INTO x FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = m;
  ASSERT x.acao = 'retida' AND x.motivo LIKE '%a RXSync não confirma isso agora%', 'a rodada aprovada: ' || COALESCE(x::text, 'nada');
  UPDATE ml.lotes SET tipo = 'recado' WHERE id = l;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL WHERE id = m;
  ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, 'o recado do Jean não passou';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = m;

  -- 8. A resposta a quem escreveu não espera nem é conferida.
  DELETE FROM ml.situacoes_rxsync;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT k, numero_hmac, 'entrada', 'meu teste acabou?', 'texto', 'recebida' FROM ml.contatos WHERE id = k;
  m := ml.enfileirar_resposta(k, 'Seu teste acabou', 'texto');
  ASSERT (ml.liberar_envio(m)->>'liberar')::boolean AND NOT EXISTS (SELECT 1 FROM ml.situacoes_rxsync WHERE contato_id = k), 'a resposta foi segurada: ' || ml.liberar_envio(m)::text;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = m;

  -- 9. O retorno do CRM: espera a pergunta, e para para quem já contratou.
  SELECT pessoa_id INTO pe FROM ml.contatos WHERE id = k;
  SELECT rl.id INTO rel FROM ml.relacoes rl JOIN ml.tipos_crm t ON t.chave = rl.tipo AND t.retornos AND t.negocio = 'rxsync' WHERE rl.contato_id = k LIMIT 1;
  ASSERT rel IS NOT NULL, 'sem a relação do CRM';
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  UPDATE ml.relacoes SET etapa = 'interessado', retorno_em = now() - interval '1 hour', retornos_feitos = 0, retornos_parados = false, aberta = true WHERE id = rel;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno não esperou a pergunta';
  ASSERT EXISTS (SELECT 1 FROM ml.situacoes_rxsync WHERE contato_id = k AND consultada_em IS NULL), 'o retorno não perguntou';
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'em_teste' WHERE contato_id = k;
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel AND f.acao = 'retorno'), 'o retorno de quem está em teste não saiu';
  UPDATE ml.situacoes_rxsync SET situacao = 'no_ar' WHERE contato_id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno a quem já é cliente saiu';
  ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = rel), 'o retorno a quem já é cliente seguiu';
  -- O retorno contraditório conta como feito: não se repete a cada meia hora.
  UPDATE ml.relacoes SET retornos_parados = false, retorno_em = now() - interval '1 hour' WHERE id = rel;
  m := ml.enfileirar_resposta(k, 'Vi que seu teste acabou', 'texto'); UPDATE ml.mensagens SET retorno = true WHERE id = m;
  ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', 'o retorno contraditório saiu';
  ASSERT (SELECT retornos_feitos = 1 FROM ml.relacoes WHERE id = rel), 'o retorno contraditório não contou';

  -- 10. O código da clínica que chegou depois vale mais que o do lead; a resposta do código antigo não serve.
  PERFORM ml.pedir_situacao(k2);
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, estado)
  SELECT 'rxsync', '0b7e1c2a-9d1f-4c55-8c1e-000000279001', 'ficha.concluida', repeat('a', 64), 'CLI-ENSAIO-973', numero_hmac, 'trabalhado' FROM ml.contatos WHERE id = k2;
  ASSERT ml.codigo_na_rxsync(k2) = 'CLI-ENSAIO-973', 'o código da clínica';
  ASSERT ml.rxsync_resposta('s' || k2, 'teste-ensaio-972', 200, '{"tipo": "lead", "ref": "teste-ensaio-972", "etapa": "conversa", "tem_conta": false}') = 'ignorado', 'a resposta do código antigo valeu';
  -- A resposta certa que não diz a situação (o lead com o cadastro no meio) é desconhecida, sem erro; a de outro código é erro.
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "etapa": "Outra"}') = 'sem_resposta', 'a etapa nova virou erro';
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-OUTRA", "etapa": "No ar"}') = 'erro', 'a resposta de outra clínica valeu';
  -- O 404: desconhecida, sem segurar mais.
  ASSERT ml.rxsync_resposta('s' || k2, 'CLI-ENSAIO-973', 404, '{"erro": "desconhecido"}') = 'sem_resposta', 'o 404 decidiu errado';
  ASSERT ml.situacao_pronta(k2) AND ml.situacao_para_a_ia(k2)->>'situacao' = 'desconhecida', 'o 404';
END
$t$;
ROLLBACK;
