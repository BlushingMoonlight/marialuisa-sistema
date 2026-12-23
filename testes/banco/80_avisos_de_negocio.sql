-- Teste: os avisos de negócio e o registro técnico (sql/076; DEC-259; travas 29, 64, 74, 76, 77, 83 e 87). Desligado,
-- nada muda; ligado, o aviso técnico vai ao registro (o mesmo problema soma, a volta resolve), o "precisa do Jean" de
-- uma conversa de negócio vira a pergunta ao Jean com a frase da pessoa (sem pausar), a resposta retida vira a escalada
-- com a espera curta, a resposta do Jean tira da fila a dela e vai à Maria, o "pra todos" espera o PR (preço nunca), e
-- o touch point muda pelo WhatsApp só com o "pode". Dados inventados.
BEGIN;
DO $t$
DECLARE
  formal bigint;
  r jsonb; d jsonb; m bigint; ma bigint; mj bigint; k bigint; ka bigint; kj bigint; msg bigint; msg2 bigint; fila bigint;
  esc bigint; esc2 bigint; v_espera text; v_leve text;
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
  -- O aviso de antes, que leva de quem é desde a DEC-316 (sql/115).
  ASSERT r->>'aviso' = 'precisa_do_jean' AND (r->>'detalhe')::jsonb->>'nome' = 'Ana' AND (r->>'detalhe')::jsonb->'escalada' IS NULL, 'desligado, o aviso de antes: ' || r::text;
  r := ml.registrar_retida(k, msg, 'saida_retida', 'outra_marca', 'a AVX também faz isso', 'outra_marca', NULL);
  ASSERT r->>'evento' = 'saida_retida' AND r->>'detalhe' = 'outra_marca' AND r->>'espera' = '', 'desligado, a retenção de antes: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas), 'desligado, nenhuma escalada';

  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- O registro técnico (trava 83): o mesmo problema soma, a volta resolve, o de negócio e o número fora seguem ao Jean.
  ASSERT ml.desviar_tecnico('falha', '21 - Conversas - Responder (timeout) no nó Ler o contexto'), 'a falha vai ao registro';
  ASSERT ml.desviar_tecnico('falha_continua', '21 - Conversas - Responder (timeout) 3 vezes, no nó Ler o contexto'), 'a que continua também';
  ASSERT (SELECT count(*) = 1 AND sum(vezes) = 2 AND max(evento) = 'falha_continua' FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'o mesmo problema soma';
  ASSERT ml.desviar_tecnico('falha', '22 - Conversas - Enviar (rede)'), 'outra falha';
  ASSERT ml.desviar_tecnico('falha_voltou', '21 - Conversas - Responder (timeout) no nó Ler o contexto'), 'a volta não sai';
  ASSERT (SELECT count(*) = 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave = 'falha:22 - Conversas - Enviar (rede) no nó (sem nó)'), 'só a do 21 resolveu';
  -- A chave é o workflow e o tipo, mesmo com parênteses no nome; o outro tipo do mesmo workflow é outro problema.
  ASSERT ml.desviar_tecnico('falha', '17 - Comandos - Ordens do Jean (WhatsApp) (timeout) no nó Ler a ordem'), 'a falha do 17';
  ASSERT ml.desviar_tecnico('falha', '17 - Comandos - Ordens do Jean (WhatsApp) (rede)'), 'outro tipo do 17';
  ASSERT ml.desviar_tecnico('falha_voltou', '17 - Comandos - Ordens do Jean (WhatsApp) (timeout)'), 'a volta de um tipo';
  ASSERT (SELECT count(*) = 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave LIKE 'falha:17 %'
            AND chave = 'falha:17 - Comandos - Ordens do Jean (WhatsApp) (rede)'), 'só o tipo que voltou resolveu';
  UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave LIKE 'falha:17 %';
  -- A volta da IA parada vai ao Jean, porque a parada foi (trava 83).
  ASSERT NOT ml.desviar_tecnico('ia_destravou', ''), 'a IA que voltou vai ao Jean';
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

  -- A resposta retida (seção 7.5): a escalada com o texto e o motivo, e a espera curta (no tom da pessoa, DEC-598), uma por dia.
  r := ml.registrar_retida(ka, msg2, 'revisora_reteve', '', 'temos sim, e garanto o melhor preço', 'se_diz_humana', NULL);
  -- Na prospecção, a espera não sai na hora: sai depois de 2 horas sem o Jean (sql/227, DEC-470).
  ASSERT r->>'evento' = 'resposta_retida' AND r->>'espera' = '' AND ((r->>'detalhe')::jsonb->>'espera_em_2h')::boolean, 'a retida na AVX: ' || r::text;
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  ASSERT (SELECT tipo = 'retida' AND texto_retido LIKE 'temos sim%' AND motivo_retida = 'se_diz_humana' FROM ml.escaladas WHERE id = esc2), 'o texto e o motivo';
  ASSERT (r->>'detalhe')::jsonb->>'nome' = 'Arquitetura Inventada', 'a empresa pelo nome';
  v_espera := ml.espera_curta(ka);
  ASSERT v_espera <> '' AND v_espera !~ '^[A-Z]', 'a espera leve na AVX: ' || v_espera;
  -- A formal só na AVX e só para quem trata a Maria por senhora, senhor ou prezada; falar de terceiro não conta. Fora da AVX, a leve de sempre.
  FOR d IN SELECT x FROM jsonb_array_elements('[["uma senhora ligou aqui reclamando", false], ["atendo muitas senhoras e senhores idosos", false], ["falei com o senhor Carlos, do prédio", false],
      ["nossa senhora, que lindo", false], ["a senhora do 302 já tem automação", false], ["meu senhor do céu", false], ["a senhora que limpa tem a chave", false],
      ["a senhora pode me ajudar?", true], ["O senhor consegue me mandar?", true], ["sim, senhora", true], ["sim senhor", true], ["Sim, senhora.", true],
      ["a senhora tem fotos?", true], ["Prezada, boa tarde", true], ["Boa tarde, prezados", true]]') x LOOP
    FOREACH fila IN ARRAY ARRAY[ka, k] LOOP
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', d->>0, 'recebida' FROM ml.contatos WHERE id = fila RETURNING id INTO formal;
      v_leve := ml.espera_curta(fila);
      ASSERT v_leve <> '' AND (v_leve ~ '^[A-Z]') = ((d->>1)::boolean AND fila = ka), 'o tom da espera, ' || (CASE fila WHEN ka THEN 'AVX' ELSE 'RXSync' END) || ': ' || (d->>0) || ' -> ' || v_leve;
      DELETE FROM ml.mensagens WHERE id = formal;
    END LOOP;
  END LOOP;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (ka, repeat('b', 64), 'saida', v_espera, 'enviada', now());
  ASSERT ml.espera_curta(ka) = '', 'a espera só uma vez no dia';
  ASSERT ml.espera_curta(k) !~ '^[A-Z]' AND ml.espera_curta(k) <> '', 'na RXSync, o tom do WhatsApp';

  -- A resposta do Jean à pergunta: tira da fila a dela (trava 77), vai à fila como ele escreveu, sem a IA (DEC-421,
  -- trava 127), e guarda o "pra todos".
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, repeat('a', 64), 'saida', 'vou confirmar e já te falo', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('a', 64), 'saida', 'uma resposta na fila', 'na_fila') RETURNING id INTO fila;
  r := ml.liberar_contato(esc, 'pra todos, sim, o lembrete do dia anterior vem em todos os planos');
  ASSERT (r->>'ok')::boolean AND r->>'mensagem_id' IS NULL AND (r->>'palavras_do_jean')::boolean AND r->>'pra_todos' = 'esperando_pr', 'liberada: ' || r::text;
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = fila), 'a dela saiu da fila';
  ASSERT (SELECT orientacao = 'sim, o lembrete do dia anterior vem em todos os planos' FROM ml.escaladas WHERE id = esc), 'a orientação sem o pra todos';
  ASSERT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE escalada_id = esc AND marca = 'rxsync' AND estado = 'esperando_pr'
                   AND strpos(pergunta, 'lembrete') > 0), 'o pra todos espera o PR';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint AND estado = 'na_fila' AND palavras_do_jean
                   AND texto = 'sim, o lembrete do dia anterior vem em todos os planos'), 'a resposta do Jean com as palavras dele';
  ASSERT (SELECT estado = 'usada' FROM ml.escaladas WHERE id = esc), 'gasta na fila';
  ASSERT ml.supervisao(msg, k, 'responder')->>'orientacao' = '', 'nada vai de novo à Maria';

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
  ASSERT ml.pedir_mudar_touch_point('liga', 'avx.saida')->>'motivo' = 'ainda_nao_construido', 'o que não foi construído';
  ASSERT ml.pedir_mudar_touch_point('liga', 'geral.parar_tudo')->>'motivo' = 'tem_comando_proprio', 'o que tem comando próprio';
  ASSERT ml.pedir_mudar_touch_point('desliga', 'rxsync.conhecimento')->>'motivo' = 'nada_muda', 'já desligado';
  ASSERT ml.pedir_mudar_touch_point('liga', 'nao.existe')->>'motivo' = 'nome_invalido', 'o nome que não existe';
  ASSERT ml.pedir_mudar_touch_point('troca', 'rxsync.conhecimento')->>'motivo' = 'acao_invalida', 'a ação';
  -- Depois do "pode", a função do 81.
  r := ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.conhecimento"}');
  ASSERT (r->>'ok')::boolean AND (SELECT ligado FROM ml.touch_points WHERE nome = 'rxsync.conhecimento'), 'ligado depois do pode';

  -- A resposta à pergunta volta o "precisa do Jean" a "respondeu": a próxima pergunta avisa de novo.
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = ka;
  EXECUTE entra INTO msg2 USING ka, repeat('b', 64), 'e o prazo de instalação?';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', ka, msg2);
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  ASSERT (SELECT tipo = 'pergunta' AND texto_retido IS NULL AND motivo_retida IS NULL FROM ml.escaladas WHERE id = esc2), 'a pergunta sem texto nem motivo';
  -- "para todos os planos..." é a resposta, não o alcance; com número, a resposta "pra todos" fica recusada.
  r := ml.liberar_contato(esc2, 'para todos os planos tem lembrete');
  ASSERT r->>'pra_todos' IS NULL AND (SELECT orientacao = 'para todos os planos tem lembrete' FROM ml.escaladas WHERE id = esc2), 'sem a vírgula, só essa pessoa: ' || r::text;
  ASSERT (SELECT estado = 'respondeu' FROM ml.contatos WHERE id = ka), 'o precisa do Jean saiu';
  -- A resposta do Jean vai à pessoa como ele escreveu, mesmo com a conversa andando (DEC-421).
  ASSERT r->>'mensagem_id' IS NULL AND (SELECT texto = 'para todos os planos tem lembrete' AND palavras_do_jean FROM ml.mensagens
         WHERE id = (r->>'na_fila')::bigint), 'com as palavras dele: ' || r::text;
  EXECUTE entra INTO msg2 USING ka, repeat('b', 64), 'e quanto fica?';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', ka, msg2);
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  ASSERT ml.liberar_contato(esc2, 'pra todos: sai por quinhentos por mês')->>'pra_todos' = 'recusada', 'o preço por extenso';

  -- A escalada que pausa (a LGPD) não é absorvida pela pergunta que espera, e a pergunta não nasce sobre ela.
  EXECUTE entra INTO msg2 USING ka, repeat('b', 64), 'outra dúvida';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', ka, msg2);
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  r := ml.escalar_contato(ka, msg2, 'escalar', 'lgpd', 'Um pedido sobre dados pessoais.');
  ASSERT (r->>'escalada_id')::bigint <> esc2 AND (SELECT estado = 'usada' FROM ml.escaladas WHERE id = esc2), 'a pergunta sai: ' || r::text;
  ASSERT (SELECT tipo = 'lgpd' AND saida = 'escalar' FROM ml.escaladas WHERE id = (r->>'escalada_id')::bigint), 'a LGPD com o tipo dela';
  ASSERT ml.perguntar_ao_jean(ka, msg2, 'pergunta', NULL, NULL) IS NULL, 'a pergunta não nasce sobre a LGPD';
  ASSERT ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', ka, msg2)->>'aviso' = 'precisa_do_jean', 'e o aviso de antes vale';
  PERFORM ml.liberar_contato((r->>'escalada_id')::bigint, NULL);

  -- A retida sem mensagem (o retorno, o lembrete) e a retida por pedido para sair: o aviso de antes, sem espera.
  r := ml.registrar_retida(ka, NULL, 'revisora_reteve', '', 'oi de novo', 'longa', NULL);
  ASSERT r->>'evento' = 'revisora_reteve' AND r->>'espera' = '', 'sem mensagem: ' || r::text;
  r := ml.registrar_retida(ka, msg2, 'revisora_reteve', '', 'tudo bem, mas antes', 'opt_out', NULL);
  ASSERT r->>'evento' = 'revisora_reteve' AND r->>'espera' = '', 'pedido para sair: ' || r::text;
  -- A retida sobre a pergunta que espera vira retida, com o texto e o motivo; o aviso diz se a espera saiu.
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', ka, msg2);
  esc2 := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  r := ml.registrar_retida(ka, msg2, 'revisora_reteve', '', 'claro, já já', 'longa', NULL);
  ASSERT ((r->>'detalhe')::jsonb->>'escalada')::bigint = esc2 AND (r->>'detalhe')::jsonb ? 'espera', 'a mesma escalada: ' || r::text;
  ASSERT (SELECT tipo = 'retida' AND texto_retido = 'claro, já já' AND motivo_retida = 'longa' FROM ml.escaladas WHERE id = esc2), 'a retida com o texto';

  -- O esquecer leva a frase e o texto retido, e a pergunta guardada "pra todos" (a resposta do Jean fica).
  ASSERT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE escalada_id = esc AND pergunta IS NOT NULL), 'antes, a pergunta guardada';
  UPDATE ml.contatos SET esquecido_em = now() WHERE id IN (k, ka);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id IN (k, ka) AND (frase_pessoa IS NOT NULL OR texto_retido IS NOT NULL)), 'os textos saíram';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE pergunta IS NOT NULL), 'a pergunta saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE escalada_id = esc AND texto LIKE 'sim, o lembrete%'), 'a resposta do Jean fica';
  -- A limpeza de todo dia: a recusada sai em 90 dias.
  UPDATE ml.respostas_oficiais SET criada_em = now() - interval '91 days' WHERE estado = 'recusada';
  r := ml.limpar_diario();
  ASSERT (r->>'recusadas')::integer >= 2 AND NOT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE estado = 'recusada'), 'a limpeza: ' || r::text;
  -- O que não tem aviso de volta se resolve em 7 dias.
  ASSERT ml.desviar_tecnico('agenda_sem_ler', ''), 'a agenda sem ler';
  UPDATE ml.registro_tecnico SET ultima_em = now() - interval '8 days' WHERE chave = 'agenda_sem_ler';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.ler_estado()->'empresa'->'registro_tecnico') x WHERE x->>'chave' = 'agenda_sem_ler'), 'some da leitura';
  PERFORM ml.desviar_tecnico('ia_reserva', '');
  ASSERT (SELECT resolvido_em IS NOT NULL FROM ml.registro_tecnico WHERE chave = 'agenda_sem_ler'), 'e se resolve';
END
$t$;
-- DEC-309: toda a lista técnica está dentro da lista dos alarmes do sistema (o 30 deixa sair por e-mail o técnico com o
-- canal e-mail; um evento técnico novo fora dos alarmes ficaria sem e-mail nem WhatsApp).
DO $t$
DECLARE e text;
BEGIN
  FOREACH e IN ARRAY ARRAY['falha', 'falha_continua', 'falha_voltou', 'ia_claude_falhou', 'ia_reserva', 'ia_voltou',
                           'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo'] LOOP
    ASSERT ml.aviso_e_tecnico(e), 'a lista técnica mudou: ' || e;
    ASSERT ml.aviso_do_sistema(e, ''), 'técnico fora dos alarmes do sistema: ' || e;
  END LOOP;
END
$t$;
ROLLBACK;
