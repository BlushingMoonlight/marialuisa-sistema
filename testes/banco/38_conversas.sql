-- Teste: a revisão ampla, as conversas (DEC-145). A mensagem da missão pausada é guardada e volta; a que recebeu a
-- fixa não tira a vez da anterior; a resposta velha volta ao 21 uma vez por contato; o lembrete não envelhece; o
-- "parar tudo" segura na hora de mandar; a parte 2 espera a 1; o agradecimento sai com a missão pausada e não vai a
-- quem saiu; a limpeza da secretária não cai pelos campos. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; k2 bigint; e1 bigint; e2 bigint; s1 bigint; s2 bigint; n int;
  h text := encode(sha256('conv1'::bytea), 'hex'); h2 text := encode(sha256('conv2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa um','numero','11 98765-' || '0801','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste'),
                          jsonb_build_object('tipo','pessoa','nome','Pessoa dois','numero','11 98765-' || '0802','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id IN (k, k2) AND direcao = 'saida';
  UPDATE ml.contatos SET estado = 'contatado' WHERE id IN (k, k2);

  -- 1. A palavra fixa nos 9 segundos: a primeira, normal, continua sendo respondida.
  e1 := (ml.receber_mensagem(h, h, false, 'Qual o prazo de vocês?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.receber_mensagem(h, h, false, 'você é um robô?', 'texto', '{}');
  ASSERT r->>'acao' = 'fixa', 'a fixa não disparou: ' || r::text;
  ASSERT ml.tratada_pela_fixa((r->>'mensagem_id')::bigint), 'a da fixa não ficou marcada';
  ASSERT ml.quem_responde(e1)->>'responder' = 'true', 'a primeira perdeu a vez para a da fixa: ' || ml.quem_responde(e1)::text;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  ASSERT ml.contexto_da_resposta(e1, NULL)->>'ok' IS DISTINCT FROM 'false', 'o contexto recusou a primeira: ' || ml.contexto_da_resposta(e1, NULL)::text;
  -- De ponta a ponta: a resposta da IA à primeira é gravada.
  ASSERT ml.gravar_resposta(e1, k, 'São uns 30 dias', NULL, NULL, NULL, 'respondeu')->>'ok' IS DISTINCT FROM 'false', 'a gravar_resposta recusou a primeira';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND texto = 'São uns 30 dias'), 'a resposta à primeira não entrou na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND direcao = 'saida';

  -- 2. A missão pausada guarda a mensagem; o 05 a devolve depois do retomar.
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  r := ml.receber_e_atender(h2, h2, false, 'Oi, ainda querem?', 'texto', '{}', '11 98765-' || '0802', 'Dois');
  e2 := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'entrada');
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = e2) = 'sem_resposta_ia', 'a da missão pausada não ficou guardada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e2), 'devolveu com a missão pausada';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = e2) = 'sem_resposta_ia', 'a pausa limpou a guardada';
  PERFORM ml.encerrar_missao(m, 'retomar', false, NULL);
  ASSERT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e2), 'o retomar não devolveu a guardada';
  -- Até 3 vezes.
  PERFORM ml.retomar_sem_resposta_ia(); PERFORM ml.retomar_sem_resposta_ia();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() x WHERE x.mensagem_id = e2), 'voltou mais de 3 vezes';

  -- 3. Duas respostas velhas do mesmo contato: uma só volta ao 21.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) VALUES
    (k2, h2, 'saida', 'Resposta um', 'texto', 'na_fila', now() - interval '25 hours'),
    (k2, h2, 'saida', 'Resposta dois', 'texto', 'na_fila', now() - interval '25 hours');
  n := (SELECT count(*) FROM ml.fila_para_enviar(10, '{}') f WHERE f.acao = 'reescrever' AND f.contato_id = k2);
  ASSERT n = 1, 'voltaram ' || n || ' respostas velhas ao 21';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND estado = 'na_fila'), 'sobrou resposta velha na fila';

  -- 4. O lembrete (sem mensagem do contato antes) não envelhece: espera e sai.
  r := ml.criar_missao('{"objetivo":"Outro orçamento","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa três','numero','11 98765-' || '0803','numero_hmac',encode(sha256('conv3'::bytea), 'hex'),'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  s1 := (SELECT id FROM ml.contatos WHERE numero_hmac = encode(sha256('conv3'::bytea), 'hex'));
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '3 days' WHERE contato_id = s1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (s1, encode(sha256('conv3'::bytea), 'hex'), 'saida', 'Oi, conseguiu ver?', 'texto', 'na_fila', now() - interval '46 hours') RETURNING id INTO s2;
  PERFORM ml.fila_para_enviar(10, '{}');
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = s2) = 'na_fila', 'o lembrete envelheceu: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = s2);

  -- 5. O "parar tudo" ligado depois da fila segura na hora de mandar; a parte 2 espera a 1.
  PERFORM ml.parar_tudo(true);
  ASSERT NOT ml.reservar_envio(s2), 'mandou com o parar tudo ligado';
  PERFORM ml.parar_tudo(false);
  UPDATE ml.mensagens SET enviando_em = NULL WHERE id = s2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (s1, encode(sha256('conv3'::bytea), 'hex'), 'saida', 'Parte um', 'texto', 'retida') RETURNING id INTO e1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de) VALUES (s1, encode(sha256('conv3'::bytea), 'hex'), 'saida', 'Parte dois', 'texto', 'na_fila', e1) RETURNING id INTO e2;
  ASSERT NOT ml.reservar_envio(e2), 'a parte dois saiu sem a um';
  ASSERT (SELECT estado = 'retida' AND motivo = 'parte_retida' FROM ml.mensagens WHERE id = e2), 'a parte dois ficou presa em vez de retida';

  -- O lembrete depois de o contato escrever não sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (s1, encode(sha256('conv3'::bytea), 'hex'), 'entrada', 'oi', 'texto', 'recebida', now());
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE contato_id = s1 AND direcao = 'saida';
  PERFORM ml.fila_para_enviar(10, '{}');
  ASSERT (SELECT estado = 'descartada' AND motivo = 'lembrete_velho' FROM ml.mensagens WHERE id = s2), 'o lembrete saiu depois de o contato escrever';
  -- 6. O agradecimento do esquecer: não vai a quem saiu; sai com a missão pausada.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (encode(sha256('conv3'::bytea), 'hex'));
  ASSERT ml.pedir_esquecer(jsonb_build_object('contato_id', s1, 'agradecer', true, 'mensagem', 'Obrigada'))->>'motivo' = 'agradecer_saiu', 'aceitou agradecer a quem saiu';
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  r := ml.esquecer(jsonb_build_object('contato_id', k, 'final', (SELECT right(regexp_replace(numero, '\D', '', 'g'), 4) FROM ml.contatos WHERE id = k),
                                      'agradecer', true, 'mensagem', 'Obrigada pela atenção'));
  ASSERT r->>'ok' = 'true', 'não esqueceu: ' || r::text;
  e1 := (SELECT id FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila');
  ASSERT (ml.liberar_envio(e1)->>'liberar')::boolean, 'o agradecimento não sai com a missão pausada: ' || ml.liberar_envio(e1)::text;
END
$t$;
ROLLBACK;

-- 7. A limpeza da secretária com o que a IA anotou: não cai mais pela chave estrangeira.
BEGIN;
DO $t$
DECLARE r jsonb; s bigint; k bigint; h text := encode(sha256('conv9'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (s, 'pessoa', 'Quem escreveu', '5511987650' || '909', h, 'procurou_o_jean', 'teste', 'teste', 'respondeu', false) RETURNING id INTO k;
  INSERT INTO ml.campos_extraidos (contato_id, condicoes) VALUES (k, 'pagamento em 30 dias');
  PERFORM ml.limpeza_diaria();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'o contato da secretária ficou';
END
$t$;
ROLLBACK;
