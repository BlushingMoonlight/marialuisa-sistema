-- Teste: os avisos de negócio e o registro técnico (sql/076; DEC-259; travas 29, 64, 74, 76, 77, 83 e 87). Desligado,
-- nada muda; ligado, o aviso técnico vai ao registro (o mesmo problema soma, a volta resolve), o "precisa do Jean" de
-- uma conversa de negócio vira a pergunta ao Jean com a frase da pessoa (sem pausar), a resposta retida vira a escalada
-- com a espera curta, a resposta do Jean tira da fila a dela e vai à Maria, o "pra todos" espera o PR (preço nunca), e
-- o touch point muda pelo WhatsApp só com o "pode". Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; d jsonb; m bigint; ma bigint; mj bigint; k bigint; ka bigint; kj bigint; msg bigint; msg2 bigint; fila bigint;
  esc bigint; esc2 bigint; v_espera text;
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO ma;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', true) RETURNING id INTO mj;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'pessoa', 'Ana Inventada da Silva', '5511934560' || '981', repeat('a', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (ma, 'empresa', 'Arquitetura Inventada', '5511934560' || '982', repeat('b', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (mj, 'empresa', 'Madeireira Inventada', '5511934560' || '983', repeat('c', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO kj;
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'a assistente manda lembrete no dia anterior? meu e-mail é ana@exemplo.com';
  EXECUTE entra INTO msg2 USING ka, repeat('b', 64), 'vocês atendem cobertura com piscina?';

  -- Construído e desligado: nada muda.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'geral.avisos_de_negocio'), 'construído e desligado';
  ASSERT NOT ml.desviar_tecnico('falha', '21 - Conversas - Responder (timeout)'), 'desligado, a falha vai ao Jean como antes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico), 'desligado, nada no registro';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', k, msg);
  ASSERT r->>'aviso' = 'precisa_do_jean' AND r->'detalhe' IS NULL, 'desligado, o aviso de antes: ' || r::text;
  r := ml.registrar_retida(k, msg, 'saida_retida', 'outra_marca', 'a AVX também faz isso', 'outra_marca');
  ASSERT r->>'evento' = 'saida_retida' AND r->>'detalhe' = 'outra_marca' AND r->>'espera' = '', 'desligado, a retenção de antes: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas), 'desligado, nenhuma escalada';

  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- O registro técnico (trava 83): o mesmo problema soma, a volta resolve, o de negócio e o número fora seguem ao Jean.
  ASSERT ml.desviar_tecnico('falha', '21 - Conversas - Responder (timeout) no nó Ler o contexto'), 'a falha vai ao registro';
  ASSERT ml.desviar_tecnico('falha_continua', '21 - Conversas - Responder (timeout) 3 vezes'), 'a que continua também';
  ASSERT (SELECT count(*) = 1 AND sum(vezes) = 2 AND max(evento) = 'falha_continua' FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'o mesmo problema soma';
  ASSERT ml.desviar_tecnico('falha', '22 - Conversas - Enviar (rede)'), 'outra falha';
  ASSERT ml.desviar_tecnico('falha_voltou', '21 - Conversas - Responder (timeout)'), 'a volta não sai';
  ASSERT (SELECT count(*) = 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave = 'falha:22 - Conversas - Enviar'), 'só a do 21 resolveu';
  ASSERT ml.desviar_tecnico('ia_reserva', ''), 'a IA na reserva';
  ASSERT NOT ml.desviar_tecnico('numero_caiu', ''), 'o número fora vai ao Jean';
  ASSERT NOT ml.desviar_tecnico('envio_incerto', ''), 'o envio incerto vai ao Jean';
  ASSERT NOT ml.desviar_tecnico('teto_do_dia', ''), 'o teto do dia vai ao Jean';
  ASSERT NOT ml.desviar_tecnico('lead', ''), 'o lead vai ao Jean';
  ASSERT jsonb_array_length(ml.ler_estado()->'empresa'->'registro_tecnico') = 2, 'a Ler estado mostra os abertos';

  -- A pergunta ao Jean (trava 76): sem pausar, com a frase limpa, a marca, o primeiro nome e o final do número.
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', k, msg);
  ASSERT r->>'aviso' = 'pergunta_ao_jean' AND (r->>'ok')::boolean, 'a pergunta: ' || r::text;
  d := (r->>'detalhe')::jsonb;
  esc := (d->>'escalada')::bigint;
  ASSERT d->>'marca' = 'RXSync' AND d->>'nome' = 'Ana' AND d->>'final' = '0981', 'de quem é: ' || d::text;
  ASSERT strpos(d->>'frase', 'lembrete no dia anterior') > 0 AND strpos(d->>'frase', '@') = 0, 'a frase sem o e-mail: ' || d::text;
  ASSERT (SELECT saida = 'perguntar' AND tipo = 'pergunta' AND estado = 'esperando' FROM ml.escaladas WHERE id = esc), 'a escalada sem pausa';
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'o contato não pausa';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', k, msg);
  ASSERT ((r->>'detalhe')::jsonb->>'escalada')::bigint = esc AND (SELECT count(*) = 1 FROM ml.escaladas WHERE contato_id = k), 'uma por contato';
  -- Outro aviso e o papel 1 não mudam.
  ASSERT ml.aviso_de_negocio('{"ok": true, "aviso": "lead"}', k, msg)->>'aviso' = 'lead', 'o lead fica';
  ASSERT ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', kj, NULL)->>'aviso' = 'precisa_do_jean', 'no orçamento do Jean, como antes';

  -- A resposta retida (seção 7.5): a escalada com o texto e o motivo, e a espera curta (formal na AVX), uma por dia.
  r := ml.registrar_retida(ka, msg2, 'revisora_reteve', '', 'temos sim, e garanto o melhor preço', 'se_diz_humana');
  ASSERT r->>'evento' = 'resposta_retida' AND r->>'espera' ~ '^[A-Z]', 'a retida na AVX: ' || r::text;
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  ASSERT (SELECT tipo = 'retida' AND texto_retido LIKE 'temos sim%' AND motivo_retida = 'se_diz_humana' FROM ml.escaladas WHERE id = esc2), 'o texto e o motivo';
  ASSERT (r->>'detalhe')::jsonb->>'nome' = 'Arquitetura Inventada', 'a empresa pelo nome';
  v_espera := r->>'espera';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (ka, repeat('b', 64), 'saida', v_espera, 'enviada', now());
  ASSERT ml.espera_curta(ka) = '', 'a espera só uma vez no dia';
  ASSERT ml.espera_curta(k) !~ '^[A-Z]' AND ml.espera_curta(k) <> '', 'na RXSync, o tom do WhatsApp';

  -- A resposta do Jean à pergunta: tira da fila a dela (trava 77), responde à mensagem da escalada e guarda o "pra todos".
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, repeat('a', 64), 'saida', 'vou confirmar e já te falo', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('a', 64), 'saida', 'uma resposta na fila', 'na_fila') RETURNING id INTO fila;
  r := ml.liberar_contato(esc, 'pra todos, sim, o lembrete do dia anterior vem em todos os planos');
  ASSERT (r->>'ok')::boolean AND (r->>'mensagem_id')::bigint = msg AND r->>'pra_todos' = 'esperando_pr', 'liberada: ' || r::text;
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = fila), 'a dela saiu da fila';
  ASSERT (SELECT orientacao = 'sim, o lembrete do dia anterior vem em todos os planos' FROM ml.escaladas WHERE id = esc), 'a orientação sem o pra todos';
  ASSERT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE escalada_id = esc AND marca = 'rxsync' AND estado = 'esperando_pr'
                   AND strpos(pergunta, 'lembrete') > 0), 'o pra todos espera o PR';
  -- Fora das missões da empresa, a orientação do Jean vai à Maria uma vez.
  r := ml.supervisao(msg, k, 'responder');
  ASSERT r->>'caminho' = 'seguir' AND r->>'de' = 'jean' AND strpos(r->>'orientacao', 'todos os planos') > 0, 'a orientação: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('a', 64), 'saida', 'sim, vem em todos', 'na_fila');
  ASSERT (SELECT estado = 'usada' FROM ml.escaladas WHERE id = esc), 'gasta na fila';
  ASSERT ml.supervisao(msg, k, 'responder')->>'orientacao' = '', 'uma vez só';

  -- Preço, desconto e exceção nunca viram resposta oficial (trava 74).
  r := ml.liberar_contato(esc2, 'pra todos, a visita custa R$ 500');
  ASSERT (r->>'ok')::boolean AND r->>'pra_todos' = 'recusada' AND r->>'motivo_recusa' = 'preco', 'o preço: ' || r::text;
  ASSERT (SELECT count(*) = 2 FROM jsonb_array_elements(ml.ler_estado()->'empresa'->'respostas_pra_todos')), 'a Ler estado mostra as duas';

  -- O touch point pelo WhatsApp (trava 29): confere sem mudar e espera o "pode".
  r := ml.pedir_mudar_touch_point('liga', 'rxsync.conhecimento');
  ASSERT (r->>'ok')::boolean AND r->>'acao' = 'ligar', 'o pedido: ' || r::text;
  ASSERT (SELECT NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.conhecimento'), 'nada muda antes do pode';
  ASSERT ml.ordem_esperando()->>'comando' = 'mudar_touch_point', 'a ordem espera o pode';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points_registro WHERE nome = 'rxsync.conhecimento'), 'o ensaio não deixou rastro';
  ASSERT ml.pedir_mudar_touch_point('liga', 'rxsync.ficha')->>'motivo' = 'ainda_nao_construido', 'o que não foi construído';
  ASSERT ml.pedir_mudar_touch_point('liga', 'geral.parar_tudo')->>'motivo' = 'tem_comando_proprio', 'o que tem comando próprio';
  ASSERT ml.pedir_mudar_touch_point('desliga', 'rxsync.conhecimento')->>'motivo' = 'nada_muda', 'já desligado';
  ASSERT ml.pedir_mudar_touch_point('liga', 'nao.existe')->>'motivo' = 'nome_invalido', 'o nome que não existe';
  ASSERT ml.pedir_mudar_touch_point('troca', 'rxsync.conhecimento')->>'motivo' = 'acao_invalida', 'a ação';
  -- Depois do "pode", a função do 81.
  r := ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.conhecimento"}');
  ASSERT (r->>'ok')::boolean AND (SELECT ligado FROM ml.touch_points WHERE nome = 'rxsync.conhecimento'), 'ligado depois do pode';
END
$t$;
ROLLBACK;
