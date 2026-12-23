-- Teste: a situação da clínica antes de toda iniciativa da RXSync (sql/279, DEC-530, travas 132 e 162). Dados inventados.
-- A vez da retomada, o check-in e o retorno esperam a pergunta; o caso que a situação desmente para; o texto que afirma o
-- que a RXSync não confirma não sai; desconhecida ou velha, nenhuma afirmação sai; a resposta e o recado não mudam.
BEGIN;
\ir textos_publicados.psql
-- A resposta da RXSync em código (DEC-578), pelo apelido de cada caso.
CREATE FUNCTION pg_temp.em_codigo(r jsonb) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT (r - 'etapa') || CASE r->>'etapa'
    WHEN 'Em teste' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2099-01-01"}' WHEN 'Teste encerrado' THEN '{"relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2020-01-01"}'
    WHEN 'No ar' THEN '{"relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}' WHEN 'Em implantação' THEN '{"relacao": "lead", "etapa_codigo": "fechando"}'
    WHEN 'Aguardando dados' THEN '{"relacao": "lead", "etapa_codigo": "chegou"}' WHEN 'Suspensa' THEN '{"relacao": "cliente", "etapa_codigo": "suspensa"}' WHEN 'Congelada' THEN '{"relacao": "cliente", "etapa_codigo": "congelada"}'
    WHEN 'Cancelada' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}' WHEN 'Dados apagados' THEN '{"relacao": "lead", "etapa_codigo": "perdido"}'
    ELSE '{"relacao": "lead", "etapa_codigo": "codigo_novo"}' END::jsonb || (r - 'etapa') $f$;
-- A prova do dia já deu certo (o 309 a testa): aqui, só as perguntas de verdade.
INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (97, 'prova_do_estado', jsonb_build_object('estado', 'boa', 'em', now() + interval '1 day')::text)
ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor;
DO $t$
DECLARE
  mp bigint; k bigint; k2 bigint; ka bigint; r bigint; m bigint; l bigint; v jsonb; x record; q text; pe bigint; rel bigint; todo jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE marca = 'rxsync';
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.estado', 'rxsync.textos_fixos');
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
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2099-01-01", "whatsapp_conectado": true, "instrucao": "mande"}') = 'guardada', 'não guardou';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' AND estado_rxsync = 'ja_tem' FROM ml.retomadas WHERE id = r), 'o cadastro parado seguiu com a clínica em teste';
  DELETE FROM ml.retomadas WHERE id = r;

  -- 4. Cada situação e cada caso: para só o que ela desmente.
  FOR x IN SELECT * FROM (VALUES
      ('Aguardando dados', 'ficha.iniciada', NULL, 0, false), ('No ar', 'ficha.iniciada', NULL, 0, true), ('Cancelada', 'ficha.iniciada', NULL, 0, true),
      ('Em teste', 'formulario.enviado', NULL, 0, false), ('Em teste', 'formulario.enviado', NULL, 1, true), ('Aguardando dados', 'mini_teste.concluido', NULL, 1, false),
      ('Aguardando dados', 'onboarding.parado', 'aguardando_dados', 0, false), ('Em implantação', 'onboarding.parado', 'aguardando_dados', 0, false),
      ('Em implantação', 'onboarding.parado', 'em_implantacao', 0, false), ('Em teste', 'onboarding.parado', NULL, 0, false),
      ('Em teste', 'teste.acabando', NULL, 0, false), ('Teste encerrado', 'teste.acabando', NULL, 0, false), ('No ar', 'teste.acabando', NULL, 0, true),
      ('No ar', 'cliente.golive', NULL, 1, false), ('Em teste', 'cliente.golive', NULL, 0, false), ('Suspensa', 'cliente.golive', NULL, 1, true), ('Cancelada', 'cliente.golive', NULL, 1, true),
      ('Cancelada', 'cliente.cancelamento', NULL, 0, false), ('Cancelada', 'ficha.concluida', NULL, 0, true), ('Outra coisa', 'ficha.iniciada', NULL, 0, false)
    ) t(etapa, gatilho, det, feitos, para) LOOP
    UPDATE ml.situacoes_rxsync SET consultada_em = NULL, situacao = NULL WHERE contato_id = k;
    PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, pg_temp.em_codigo(jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-971', 'etapa', x.etapa, 'whatsapp_conectado', false)));
    ASSERT ml.caso_desmentido(x.gatilho, jsonb_build_object('etapa', x.det), x.feitos, k) = x.para, format('%s com %s (%s feitas)', x.gatilho, x.etapa, x.feitos);
  END LOOP;
  -- O teste que passou da data está vencido, mesmo com a etapa "Em teste".
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "lead", "etapa_codigo": "teste", "teste_fim": "2020-01-01"}');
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
  -- Sem saber a situação, a mensagem boa passa: o produto, a condição, o paciente, o que não precisa e a pergunta.
  FOREACH q IN ARRAY ARRAY['Vocês não precisam contratar ninguém', 'Não precisa assinar nada para testar', 'Quando um paciente cancelou em cima da hora, ela oferece o horário a outro',
      'A assistente deixa tudo funcionando fora do horário', 'O teste termina em 7 dias sem cobrança', 'O teste acaba sozinho, sem cobrança', 'Você não precisa terminar o cadastro agora',
      'Se o WhatsApp caiu, é só conectar de novo', 'Seu teste já acabou?', 'Você já contratou alguém para a recepção?', 'Está tudo funcionando por aí?', 'Um paciente cancelou a consulta e ninguém viu',
      'Muita clínica ainda não contratou ninguém para isso', 'A assistente fica no ar 24 horas', 'Você cancela quando quiser', 'O cadastro leva 5 minutos', 'Vocês não assinam contrato de fidelidade',
      'Não falta nada no cadastro, é só chamar', 'Vi que você fez o teste no site, me conta como foi?', 'Você faz o cadastro e conecta o WhatsApp em minutos', 'Depois do cadastro é só conectar o WhatsApp', 'Como foi o mini teste?', 'Quando seu teste terminar, você decide'] LOOP
    ASSERT NOT ml.texto_desdiz_a_situacao(q, k), 'derrubou a mensagem boa: ' || q;
  END LOOP;
  FOREACH q IN ARRAY ARRAY['Você ainda não contratou', 'Vi que você cancelou', 'Vi que cancelou', 'Notei que ainda não assinou o plano', 'Seu cadastro ainda não foi concluído', 'Você começou o cadastro e não concluiu', 'Notei que ficou faltando terminar o cadastro',
      'Ainda falta conectar o WhatsApp da clínica', 'Vi que você começou o cadastro no nosso site e não chegou a terminar', 'O cadastro de vocês está em aberto', 'Você deixou o cadastro no meio',
      'A clínica está sem conexão', 'O WhatsApp ainda não está conectado', 'Seu teste vai até 28/12', 'Você não terminou o cadastro, posso ajudar?', 'Vi que seu teste acabou, posso ajudar?',
      'Se puder ver hoje, seu teste acaba amanhã', 'O seu cadastro ficou pela metade', 'Você parou no meio do cadastro', 'O teste já está acabando', 'O WhatsApp de vocês está fora do ar', 'Vi que a clínica não conectou o WhatsApp',
      'Que bom que vocês já estão no ar', 'Sua conta foi cancelada', E'Oi, tudo bem?\nSeu teste venceu'] LOOP
    ASSERT ml.texto_desdiz_a_situacao(q, k), 'afirmou sem saber: ' || q;
  END LOOP;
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
  PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "whatsapp_conectado": true}');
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
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'tem_conta' WHERE contato_id = k;
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel AND f.acao = 'retorno'), 'o retorno de quem só tem a conta não saiu';
  -- O teste que começou para os retornos da venda, como o cliente (DEC-603).
  UPDATE ml.situacoes_rxsync SET situacao = 'em_teste' WHERE contato_id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno a quem está em teste saiu'; ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = rel), 'o retorno a quem está em teste seguiu';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 hour', retornos_parados = false WHERE id = rel;
  UPDATE ml.situacoes_rxsync SET situacao = 'no_ar' WHERE contato_id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel), 'o retorno a quem já é cliente saiu';
  ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = rel), 'o retorno a quem já é cliente seguiu';
  -- O retorno que caiu pelo texto não conta como feito, e fica para depois.
  UPDATE ml.relacoes SET retornos_parados = false, retorno_em = now() - interval '1 hour' WHERE id = rel;
  m := ml.enfileirar_resposta(k, 'Vi que seu teste acabou', 'texto'); UPDATE ml.mensagens SET retorno = true WHERE id = m;
  ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', 'o retorno contraditório saiu';
  ASSERT (SELECT retornos_feitos = 0 AND NOT retornos_parados AND retorno_em > now() + interval '20 hours' FROM ml.relacoes WHERE id = rel), 'o retorno contraditório gastou a vez';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto LIKE 'O retorno não saiu%'), 'sem a nota na linha do tempo';
  -- A vez da retomada que caiu pelo texto também volta, também a última.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, passo, ultima_vez_em, estado, motivo, acabou_em)
  VALUES (k, 'rxsync', 'cliente.golive', now() - interval '3 days', now(), now(), 1, now(), 'fim', 'tres_contatos', now()) RETURNING id INTO r;
  UPDATE ml.situacoes_rxsync SET whatsapp = false WHERE contato_id = k;
  m := ml.enfileirar_resposta(k, 'Oi! Vi que sua assistente está funcionando', 'texto'); PERFORM ml.marcar_iniciativa(m, 'retomada');
  ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', 'afirmou que funciona sem o WhatsApp';
  ASSERT (SELECT passo = 0 AND estado = 'ativa' AND motivo IS NULL AND proximo_em > now() FROM ml.retomadas WHERE id = r), 'a vez não voltou';
  DELETE FROM ml.retomadas WHERE id = r;

  -- 9b. Duas quedas em menos de 45 minutos: a situação de antes da segunda não a encerra, e a resposta nova grava por cima.
  UPDATE ml.contatos SET estado = 'a_contatar' WHERE id = k;
  FOREACH q IN ARRAY ARRAY['whatsapp.caiu', 'cobranca.atrasada'] LOOP
    DELETE FROM ml.retomadas WHERE contato_id = k;
    UPDATE ml.situacoes_rxsync SET pedida_em = now() - interval '31 minutes', consultada_em = now() - interval '30 minutes', situacao = 'no_ar', whatsapp = true, em_dia = true WHERE contato_id = k;
    -- A primeira, já resolvida quando a RXSync respondeu.
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, estado_rxsync, motivo, acabou_em)
    VALUES (k, 'rxsync', q, now() - interval '40 minutes', now(), now(), 'parada', 'ja_voltou', 'resolvido', now() - interval '30 minutes');
    ASSERT ml.situacao_pronta(k), q || ': a situação de depois da primeira não vale';
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (k, 'rxsync', q, now() - interval '5 minutes', now(), now(), 'ativa') RETURNING id INTO r;
    UPDATE ml.retomadas SET proximo_em = now() WHERE id = r;
    ASSERT NOT ml.situacao_pronta(k) AND NOT ml.caso_desmentido(q, '{}', 0, k), q || ': a situação velha valeu para o caso novo';
    PERFORM ml.parar_pela_situacao();
    ASSERT (SELECT estado = 'ativa' FROM ml.retomadas WHERE id = r), q || ': a situação velha encerrou o caso novo';
    PERFORM ml.pedir_situacao(k);
    ASSERT (SELECT consultada_em IS NULL AND pedida_em = now() FROM ml.situacoes_rxsync WHERE contato_id = k), q || ': não perguntou de novo';
    -- A resposta nova pela porta do caso grava por cima, mesmo com uma já guardada.
    UPDATE ml.situacoes_rxsync SET consultada_em = now() - interval '1 minute', situacao = 'no_ar', whatsapp = true, em_dia = true WHERE contato_id = k;
    UPDATE ml.retomadas SET estado_rxsync = 'esperando' WHERE id = r;
    ASSERT ml.rxsync_resposta(r::text, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "whatsapp_conectado": false, "cobranca": "atrasada"}') = 'seguir', q || ': a resposta nova não seguiu';
    ASSERT (SELECT NOT whatsapp AND NOT em_dia AND consultada_em = now() FROM ml.situacoes_rxsync WHERE contato_id = k), q || ': a guardada venceu a nova';
    PERFORM ml.parar_pela_situacao();
    ASSERT (SELECT estado = 'ativa' AND motivo IS NULL FROM ml.retomadas WHERE id = r), q || ': encerrou com a clínica fora do ar';
    -- E a resposta de que voltou, agora sim, encerra.
    UPDATE ml.retomadas SET estado_rxsync = NULL WHERE id = r;
    PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01", "whatsapp_conectado": true, "cobranca": "em_dia"}');
    PERFORM ml.parar_pela_situacao();
    ASSERT (SELECT estado = 'parada' AND motivo = 'resolvido' FROM ml.retomadas WHERE id = r), q || ': a que voltou não encerrou';
  END LOOP;
  DELETE FROM ml.retomadas WHERE contato_id = k;

  -- 10. O código da clínica que chegou depois vale mais que o do lead; a resposta do código antigo não serve.
  PERFORM ml.pedir_situacao(k2);
  UPDATE ml.contatos SET ref_clinica = 'CLI-ENSAIO-973' WHERE id = k2;
  ASSERT ml.codigo_na_rxsync(k2) = 'CLI-ENSAIO-973', 'o código da clínica';
  ASSERT ml.rxsync_resposta('s' || k2, 'teste-ensaio-972', 200, '{"tipo": "lead", "ref": "teste-ensaio-972", "relacao": "lead", "etapa_codigo": "conversa", "tem_conta": false}') = 'ignorado', 'a resposta do código antigo valeu';
  -- A resposta certa que não diz a situação (o lead com o cadastro no meio) é desconhecida, sem erro; a de outro código é erro.
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-ENSAIO-971", "relacao": "lead", "etapa_codigo": "codigo_novo"}') = 'erro', 'o código novo passou sem aviso';
  UPDATE ml.situacoes_rxsync SET consultada_em = NULL WHERE contato_id = k;
  ASSERT ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, '{"tipo": "clinica", "ref": "CLI-OUTRA", "relacao": "cliente", "etapa_codigo": "em_dia", "no_ar_desde": "2026-01-01"}') = 'erro', 'a resposta de outra clínica valeu';
  -- O 404: desconhecida, sem segurar mais.
  ASSERT ml.rxsync_resposta('s' || k2, 'CLI-ENSAIO-973', 404, '{"erro": "desconhecido"}') = 'sem_resposta', 'o 404 decidiu errado';
  ASSERT ml.situacao_pronta(k2) AND ml.situacao_para_a_ia(k2)->>'situacao' = 'desconhecida', 'o 404';

  -- 11. Os textos aprovados (sql/280, DEC-531) com esta conferência.
  UPDATE ml.contatos SET estado = 'a_contatar' WHERE id = k;
  DELETE FROM ml.mensagens WHERE contato_id = k; DELETE FROM ml.origens_do_contato WHERE contato_id = k;
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';
  FOR x IN SELECT * FROM (VALUES
      ('ficha.iniciada', '{}'::jsonb, 'cadastro_parado', '{"etapa": "Aguardando dados"}'::jsonb),
      ('onboarding.parado', '{"etapa": "conectar_whatsapp"}', 'conta_sem_whatsapp', '{"etapa": "Em teste", "whatsapp_conectado": false}'),
      ('teste.acabando', jsonb_build_object('termina_em', to_char(now() + interval '2 days', 'YYYY-MM-DD')), 'teste_acabando', '{"etapa": "Em teste", "whatsapp_conectado": true, "cobranca": "sem_cobranca"}')) c(gatilho, det, momento, corpo) LOOP
    DELETE FROM ml.retomadas WHERE contato_id = k; DELETE FROM ml.mensagens WHERE contato_id = k; DELETE FROM ml.situacoes_rxsync WHERE contato_id = k;
    PERFORM set_config('ml.ref_da_clinica', 'CLI-ENSAIO-971', true);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k, 'rxsync', x.gatilho, now() - interval '3 hours', now() - interval '1 hour', now(), x.det) RETURNING id INTO r;
    ASSERT (SELECT texto_fixo = x.momento AND proximo_em = 'infinity' FROM ml.retomadas WHERE id = r), x.momento || ': a vez não é do texto aprovado';
    PERFORM ml.textos_fixos_a_enfileirar();
    IF x.momento <> 'cadastro_parado' THEN
      ASSERT ml.rxsync_a_consultar() @> jsonb_build_array(jsonb_build_object('id', r::text)), x.momento || ': não perguntou';
      ASSERT ml.rxsync_resposta(r::text, 'CLI-ENSAIO-971', 200, pg_temp.em_codigo(x.corpo || '{"tipo": "clinica", "ref": "CLI-ENSAIO-971"}')) = 'seguir', x.momento || ': a confirmação';
      PERFORM ml.textos_fixos_a_enfileirar();
      -- A confirmação do texto vale mesmo sem a situação do contato.
      DELETE FROM ml.situacoes_rxsync WHERE contato_id = k;
    END IF;
    SELECT texto_fixo_mensagem INTO m FROM ml.retomadas WHERE id = r;
    ASSERT m IS NOT NULL, x.momento || ': o texto não foi à fila';
    IF x.momento = 'cadastro_parado' THEN
      ASSERT ml.liberar_envio(m)->>'motivo' = 'conferindo_situacao', 'o cadastro parado não esperou a pergunta';
      PERFORM ml.rxsync_resposta('s' || k, 'CLI-ENSAIO-971', 200, pg_temp.em_codigo(x.corpo || '{"tipo": "clinica", "ref": "CLI-ENSAIO-971"}'));
    END IF;
    ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, x.momento || ': o texto confirmado caiu: ' || (SELECT estado || ' ' || COALESCE(motivo, '') || ' ' || texto FROM ml.mensagens WHERE id = m);
    -- Sem a confirmação valendo e sem resposta: o texto não sai, e a vez espera no caminho dela, nunca no da IA.
    UPDATE ml.retomadas SET texto_fixo_perguntado_em = CASE WHEN texto_fixo_perguntado_em IS NOT NULL THEN now() - interval '46 minutes' END WHERE id = r;
    DELETE FROM ml.situacoes_rxsync WHERE contato_id = k;
    INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em) VALUES (k, now() - interval '16 minutes');
    ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', x.momento || ': afirmou sem a confirmação';
    ASSERT (SELECT estado = 'ativa' AND passo = 0 AND proximo_em = 'infinity' AND texto_fixo = x.momento AND texto_fixo_mensagem IS NULL AND texto_fixo_em = now() + interval '1 hour'
                   AND texto_fixo_perguntado_em IS NULL AND estado_rxsync IS NULL FROM ml.retomadas WHERE id = r), x.momento || ': a vez voltou errada';
    PERFORM ml.textos_fixos_a_enfileirar();
    ASSERT (SELECT texto_fixo_mensagem IS NULL FROM ml.retomadas WHERE id = r), x.momento || ': repetiu antes da hora';
    UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'aguardando_dados', whatsapp = false WHERE contato_id = k;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = r AND f.acao = 'contato'), x.momento || ': foi ao caminho da IA';
  END LOOP;
  -- O WhatsApp que conectou depois da confirmação: o texto da conta não sai.
  DELETE FROM ml.retomadas WHERE contato_id = k; DELETE FROM ml.mensagens WHERE contato_id = k;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe) VALUES (k, 'rxsync', 'onboarding.parado', now() - interval '3 hours', now(), now(), '{"etapa": "conectar_whatsapp"}') RETURNING id INTO r;
  m := ml.enfileirar_resposta(k, 'Falta conectar o WhatsApp da clínica', 'texto'); PERFORM ml.marcar_iniciativa(m, 'retomada');
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'tres_contatos', passo = 1, ultima_vez_em = now(), acabou_em = now(), texto_fixo_mensagem = m, estado_rxsync = 'seguir', texto_fixo_perguntado_em = now() WHERE id = r;
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = 'em_teste', whatsapp = true WHERE contato_id = k;
  ASSERT ml.liberar_envio(m)->>'motivo' = 'situacao_desmente', 'disse que falta conectar o que já conectou';
  ASSERT (SELECT estado = 'fim' FROM ml.retomadas WHERE id = r), 'o caso resolvido voltou';
END
$t$;
ROLLBACK;
