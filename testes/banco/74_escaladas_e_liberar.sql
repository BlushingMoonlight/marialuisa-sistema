-- Teste: as escaladas e o "liberar contato" (sql/070; DEC-212, DEC-227, DEC-241; travas 59 e 69). O pedido sobre os dados
-- pessoais escala e pausa o contato; o contato pausado não recebe nada (nem o que estava na fila); o "liberar contato" tira
-- da pausa só aquele contato, com a orientação do Jean uma vez, também quando a IA falha e o 05 chama o 21 de novo.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; e1 bigint; e2 bigint; msg bigint; fila bigint;
  h1 text := encode(sha256('c73a'::bytea), 'hex'); h2 text := encode(sha256('c73b'::bytea), 'hex');
  h3 text := encode(sha256('c73c'::bytea), 'hex'); h4 text := encode(sha256('c73d'::bytea), 'hex');
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro','{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Um','numero','11 3456-' || '0981','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Dois','numero','11 3456-' || '0982','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Três','numero','11 3456-' || '0984','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Quatro','numero','11 3456-' || '0985','numero_hmac',h4,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);

  -- A mensagem comum segue para a Maria, sem orientação; o lembrete também.
  EXECUTE entra INTO msg USING k, h1, 'Quanto custa por mês?';
  ASSERT ml.orientacao_do_jean(msg, k, 'nova') = '{"caminho": "seguir", "orientacao": ""}', 'a mensagem comum: ' || ml.orientacao_do_jean(msg, k, 'nova')::text;
  ASSERT ml.orientacao_do_jean(NULL, k, 'lembrar')->>'caminho' = 'seguir', 'o lembrete';

  -- O pedido sobre os dados escala: o contato pausado, o aviso com o número e o tipo, o diário, e a frase sem o texto dele.
  EXECUTE entra INTO msg USING k, h1, 'Quero que apaguem os meus dados';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'na fila de teste', 'na_fila') RETURNING id INTO fila;
  r := ml.escalar_pedido_de_dados(k, msg);
  e1 := (r->>'escalada_id')::bigint;
  ASSERT r->>'evento' = 'escalada' AND r->>'detalhe' ~ ('^escalada ' || e1 || ' c-[0-9a-f]{8} \(lgpd\)$') AND (r->>'missao_id')::bigint = m, 'o aviso: ' || r::text;
  ASSERT (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o contato não ficou pausado';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'contato_pausado' FROM ml.mensagens WHERE id = fila), 'a fila do pausado não saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.diario WHERE operacao = 'reter' AND resultado = 'escalar' AND resumo = 'lgpd'), 'o diário';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE frase ILIKE '%apaguem%'), 'o texto do contato na escalada';
  -- Uma segunda escalada do mesmo contato vale a mesma.
  EXECUTE entra INTO msg USING k, h1, 'Apaguem, por favor';
  ASSERT (ml.escalar_pedido_de_dados(k, msg)->>'escalada_id')::bigint = e1, 'duas escaladas para o mesmo contato';

  -- O contato pausado não recebe nada, em nenhum modo; o que entra na fila fica descartado, e o que já saía e tenta de novo não sai.
  ASSERT ml.orientacao_do_jean(NULL, k, 'lembrar')->>'caminho' = 'parar', 'o lembrete ao pausado';
  ASSERT ml.orientacao_do_jean(msg, k, 'nova') = '{"caminho": "parar", "motivo": "contato_pausado"}', 'a mensagem nova do pausado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'resposta fixa de teste', 'na_fila') RETURNING id INTO fila;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'contato_pausado' FROM ml.mensagens WHERE id = fila), 'a fila aceitou o pausado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviando_em) VALUES (k3, h3, 'saida', 'saindo de teste', 'na_fila', now()) RETURNING id INTO fila;
  EXECUTE entra INTO msg USING k3, h3, 'Quero que apaguem os meus dados';
  PERFORM ml.escalar_pedido_de_dados(k3, msg);
  UPDATE ml.mensagens SET enviando_em = now() - interval '10 minutes', tentou_em = NULL WHERE id = fila;
  PERFORM ml.reservar_envio(fila);
  ASSERT (SELECT estado = 'descartada' AND motivo = 'contato_pausado' FROM ml.mensagens WHERE id = fila), 'a reserva mandou ao pausado';

  -- Liberar sem orientação: ela responde à mensagem da pessoa, que não volta a escalar.
  EXECUTE entra INTO msg USING k2, h2, 'De onde tiraram os meus dados?';
  e2 := (ml.escalar_pedido_de_dados(k2, msg)->>'escalada_id')::bigint;
  r := ml.liberar_contato(e2, '');
  ASSERT (r->>'ok')::boolean AND r->>'mensagem_id' = msg::text AND NOT (r->>'com_orientacao')::boolean, 'liberar sem orientação: ' || r::text;
  ASSERT ml.orientacao_do_jean(msg, k2, 'responder') = '{"caminho": "seguir", "orientacao": ""}', 'a liberada sem orientação';
  EXECUTE entra INTO msg USING k2, h2, 'E apaguem tudo';
  e2 := (ml.escalar_pedido_de_dados(k2, msg)->>'escalada_id')::bigint;
  ASSERT ml.frase_limpa('Ligar para 11 3456-' || '0983 ou fulano@exemplo.com.br', 200) = 'Ligar para [número] ou [e-mail]', 'a frase limpa';

  -- O "liberar contato" pelo WhatsApp espera o "pode" (trava 29); libera só aquele contato, com a orientação uma vez.
  r := ml.pedir_liberar_contato(e1, 'Peça desculpas e diga que não escreve mais.');
  ASSERT r->>'escalada_id' = e1::text AND r->>'tipo' = 'lgpd', 'o pedido de liberar: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'liberar_contato'), 'a ordem pendente';
  ASSERT jsonb_array_length(ml.escaladas_esperando()) = 3, 'as escaladas esperando: ' || ml.escaladas_esperando()::text;
  r := ml.liberar_contato(e1, 'Peça desculpas e diga que não escreve mais.');
  ASSERT (r->>'ok')::boolean AND (r->>'com_orientacao')::boolean, 'liberar: ' || r::text;
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'o contato continuou pausado';
  ASSERT (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'liberou o outro contato junto';
  ASSERT ml.liberar_contato(e1, '')->>'motivo' = 'ja_liberada', 'liberar duas vezes';
  ASSERT ml.liberar_contato(999999, '')->>'motivo' = 'nao_achei', 'a escalada que não existe';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'liberar_contato' AND feito), 'o comando anotado';
  msg := (r->>'mensagem_id')::bigint;
  r := ml.orientacao_do_jean(msg, k, 'responder');
  ASSERT r->>'caminho' = 'seguir' AND r->>'orientacao' LIKE 'Peça desculpas%', 'a orientação do Jean: ' || r::text;
  -- Se a IA falhar, o 05 chama o 21 de novo: a orientação continua lá.
  ASSERT ml.orientacao_do_jean(msg, k, 'responder')->>'orientacao' LIKE 'Peça desculpas%', 'a orientação foi gasta antes da resposta';
  -- O lembrete não a leva; a resposta que entra na fila a gasta.
  ASSERT ml.orientacao_do_jean(NULL, k, 'lembrar')->>'orientacao' = '', 'a orientação no lembrete';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'resposta de teste', 'na_fila');
  ASSERT ml.orientacao_do_jean(msg, k, 'responder')->>'orientacao' = '', 'a orientação foi duas vezes';
END
$t$;
ROLLBACK;
