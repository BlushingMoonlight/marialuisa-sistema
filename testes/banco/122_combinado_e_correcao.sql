-- Teste: o combinado pelo Jean e a correção que espera o "pode" (sql/119, DEC-321 e DEC-322, travas 102 e 103). O caso
-- do incidente de 07/12/2026: o recado do Jean (a oferta) saiu, a pessoa aceitou, e a resposta que desdiz ("me
-- adiantei", "não envie as fotos por aqui") não sai sozinha: vai para um lote que espera o Jean. A primeira
-- resposta depois do recado e a reescrita da Revisora seguem sozinhas (DEC-345); o "pode" na própria mensagem aprova a
-- correção, e a resposta seguinte tira a correção que esperava (DEC-346). Também o retorno que
-- passa pela fila e o combinado aprovado e orientado pelo Jean. Dados inventados.
BEGIN;
DO $t$
DECLARE
  rx bigint; k bigint; k2 bigint; k3 bigint; l_of bigint; l_n bigint; l_r bigint; l_p bigint; v bigint; v2 bigint; r jsonb; r2 jsonb; c jsonb;
  h text := encode(sha256('correcao122-1'::bytea), 'hex'); h2 text := encode(sha256('correcao122-2'::bytea), 'hex');
  h3 text := encode(sha256('correcao122-3'::bytea), 'hex'); n int;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- 1. As frases de quem desdiz; "desculpa a demora" e a oferta não contam.
  ASSERT ml.desmente('Desculpa, eu me adiantei ao oferecer isso.'), 'me adiantei';
  ASSERT ml.desmente('Pode desconsiderar a mensagem anterior'), 'desconsiderar';
  ASSERT ml.desmente('Na verdade não fazemos esse lançamento'), 'na verdade não';
  ASSERT ml.desmente('Isso ainda não está confirmado'), 'não está confirmado';
  ASSERT ml.desmente('Por favor, não envie fotos da agenda por aqui'), 'não envie as fotos por aqui';
  ASSERT ml.desmente('Esquece o que eu te falei sobre o teste'), 'esquece o que falei';
  ASSERT ml.desmente('Me enganei, o valor é outro'), 'me enganei';
  ASSERT NOT ml.desmente('Desculpa a demora! Pode mandar sim'), 'desculpa a demora contou';
  ASSERT NOT ml.desmente('Pode mandar as fotos da agenda que a gente lança no sistema'), 'a oferta contou';
  ASSERT NOT ml.desmente('Que bom que fez sentido, vou te passar o link do teste'), 'a resposta comum contou';
  ASSERT NOT ml.desmente(NULL), 'o vazio contou';

  -- 2. O combinado (trava 102): o recado liberado do Jean entra; a resposta dela, o lote que espera e o recusado, não.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO rx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Clínica Inventada', '5548988' || '776655', h, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k, h, 'saida', 'Oi, tudo bem? Como vocês atendem o WhatsApp à noite?', 'texto', 'enviada', now() - interval '2 hours');
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l_of;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  VALUES (k, h, l_of, 'saida', 'Se quiser, a gente lança a sua agenda de papel a partir de fotos, sem custo', 'texto', 'enviada', now() - interval '1 hour');
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (rx, 'recado', false) RETURNING id INTO l_n;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  VALUES (k, h, l_n, 'saida', 'Texto que ainda espera o Jean', 'texto', 'na_fila');
  INSERT INTO ml.lotes (missao_id, tipo, liberado, recusado, decidido_em) VALUES (rx, 'recado', false, true, now()) RETURNING id INTO l_r;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, motivo)
  VALUES (k, h, l_r, 'saida', 'Texto que o Jean recusou', 'texto', 'descartada', 'lote_recusado');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'Que ótimo', 'texto', 'recebida');
  c := ml.combinados_com_o_contato(k);
  ASSERT jsonb_array_length(c) = 1 AND c->0->>'texto' LIKE 'Se quiser, a gente lança a sua agenda%', 'o combinado: ' || c::text;
  ASSERT ml.combinados_com_o_contato(NULL) = '[]'::jsonb, 'sem contato';

  -- 3. A correção (trava 103): a resposta em duas partes, com uma que desdiz, vai inteira para um lote que espera.
  v := ml.enfileirar_resposta(k, E'Desculpa, eu me adiantei ao oferecer isso. Não envie fotos da agenda por aqui\n\nNo teste, sua secretária pode lançar no painel', 'texto');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE id = v OR parte_de = v) = 2, 'a resposta não veio em duas partes';
  r := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k, 'false');
  -- O "pode" na própria mensagem aprova a correção (DEC-346): a ordem aprovar_lote espera, sem "aprovo o lote N".
  ASSERT r->>'aviso' = 'correcao' AND (r->>'missao_id')::bigint = rx AND r->>'detalhe' LIKE '%Se puder sair assim, me responda pode', 'o aviso: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'aprovar_lote' AND campos->>'lote_id' = r->>'lote_id' AND usada_em IS NULL AND NOT descartada),
    'a correção não espera o pode';
  ASSERT r->>'detalhe' LIKE 'A resposta para Clínica Inventada desdizia%', 'o detalhe: ' || r::text;
  ASSERT (SELECT bool_and(m.lote_id = (r->>'lote_id')::bigint AND m.estado = 'na_fila') FROM ml.mensagens m WHERE m.id = v OR m.parte_de = v), 'as duas partes não foram para o lote';
  ASSERT (SELECT NOT liberado AND NOT recusado AND tipo = 'recado' FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), 'o lote não espera o Jean';
  ASSERT EXISTS (SELECT 1 FROM ml.correcoes WHERE lote_id = (r->>'lote_id')::bigint AND contato_id = k), 'a correção não ficou anotada';
  -- A fila não manda: o lote não está liberado.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.contato_id = k AND f.acao = 'enviar'), 'a fila mandou a correção';
  ASSERT (SELECT bool_and(estado = 'na_fila') FROM ml.mensagens WHERE id = v OR parte_de = v), 'a fila mexeu na correção';
  -- A resposta seguinte da conversa tira a correção que esperava (DEC-346): as duas não saem, e o "pode" dela sai.
  PERFORM ml.tirar_respostas_na_fila(k);
  ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'substituida') FROM ml.mensagens WHERE id = v OR parte_de = v), 'a correção ficou com a resposta nova';
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), 'o lote da correção ainda espera';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'aprovar_lote' AND campos->>'lote_id' = r->>'lote_id' AND NOT descartada),
    'o pode da correção ficou esperando';

  -- 4. Depois de ela já ter respondido ao recado, a resposta comum passa; "desculpa a demora" passa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k, h, 'saida', 'Que bom que gostou!', 'texto', 'enviada', now() - interval '30 minutes');
  v2 := ml.enfileirar_resposta(k, 'Desculpa a demora! Pode mandar as fotos sim, a gente lança tudo', 'texto');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v2), k, 'false') = '{}'::jsonb, 'a resposta comum foi segurada';
  ASSERT (SELECT lote_id IS NULL AND estado = 'na_fila' FROM ml.mensagens WHERE id = v2), 'a resposta comum mudou';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v2;

  -- 5. O sinal da IA segura sem a frase; a correção nova toma o lugar da que esperava.
  v2 := ml.enfileirar_resposta(k, 'No teste, quem lança a agenda é a sua secretária, pelo painel', 'texto');
  r2 := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v2), k, 'true');
  ASSERT r2->>'aviso' = 'correcao' AND r2->>'lote_id' <> r->>'lote_id', 'o sinal da IA não segurou: ' || r2::text;
  ASSERT (SELECT recusado FROM ml.lotes WHERE id = (r->>'lote_id')::bigint), 'a correção velha ainda espera';
  ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'substituida') FROM ml.mensagens WHERE id = v OR parte_de = v), 'a correção velha ficou na fila';

  -- 6. O Jean aprova: o lote sai, e passa a valer como combinado.
  ASSERT (ml.aprovar_lote((r2->>'lote_id')::bigint, 'aprovar')->>'ok')::boolean, 'o Jean não aprovou';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = v2), 'a correção aprovada não saiu';
  ASSERT ml.combinados_com_o_contato(k)::text LIKE '%quem lança a agenda é a sua secretária%', 'a correção aprovada não virou combinado';

  -- 7. Quem ainda não recebeu nada dela: a resposta segue o caminho de sempre.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Outra Clínica Inventada', '5548988' || '776656', h2, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k2;
  v := ml.enfileirar_resposta(k2, 'Na verdade não atendemos aos sábados', 'texto');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k2, 'false') = '{}'::jsonb, 'segurou sem nada dito antes';


  -- 8. As frases novas do incidente (DEC-322): "acabei me adiantando", "não precisa enviar as fotos"; e a resposta neutra.
  ASSERT ml.desmente('Acabei me adiantando, desculpa'), 'acabei me adiantando';
  ASSERT ml.desmente('Não precisa enviar as fotos da agenda'), 'não precisa enviar as fotos';
  ASSERT ml.desmente('Peço desculpas pela confusão'), 'desculpas pela confusão';
  ASSERT ml.desmente('Na verdade quem lança é a sua secretária'), 'na verdade quem';
  ASSERT NOT ml.desmente('Pode me enviar as fotos quando quiser'), 'o pedido das fotos contou';
  ASSERT ml.resposta_neutra('Que ótimo! Obrigada') AND ml.resposta_neutra('Combinado, até mais') AND ml.resposta_neutra('Perfeito'), 'a neutra não passou';
  ASSERT NOT ml.resposta_neutra('No teste, sua secretária pode lançar a agenda no painel'), 'a das 10h24 ficou neutra';
  ASSERT NOT ml.resposta_neutra('Que ótimo! Vou te mandar o link do teste'), 'o que diz algo novo ficou neutro';

  -- 9. A primeira resposta depois do recado do Jean, sem frase de desculpa: segue sozinha (DEC-345; antes, a DEC-322
  -- segurava); a neutra também.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx, 'empresa', 'Terceira Clínica Inventada', '5548988' || '776657', h3, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k3, h3, 'saida', 'Oi, tudo bem? Como vocês organizam a agenda?', 'texto', 'enviada', now() - interval '3 hours');
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l_of;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  VALUES (k3, h3, l_of, 'saida', 'A gente lança a sua agenda de papel a partir de fotos, sem custo', 'texto', 'enviada', now() - interval '20 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k3, h3, 'entrada', 'Faz sentido sim', 'texto', 'recebida');
  v := ml.enfileirar_resposta(k3, 'Que ótimo! Obrigada', 'texto');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k3, 'false') = '{}'::jsonb, 'a neutra foi segurada';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;
  v := ml.enfileirar_resposta(k3, 'No teste, sua secretária pode lançar a agenda no painel', 'texto');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k3, 'false') = '{}'::jsonb, 'a primeira depois do recado foi segurada';
  ASSERT (SELECT lote_id IS NULL AND estado = 'na_fila' FROM ml.mensagens WHERE id = v), 'a primeira depois do recado mudou';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;

  -- 10. A reescrita da Revisora numa conversa com recado do Jean segue sozinha (DEC-345); sem recado, também.
  v := ml.enfileirar_resposta(k3, 'Posso te explicar como funciona o teste', 'texto');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k3, 'reescrita') = '{}'::jsonb, 'a reescrita com recado foi segurada';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;
  v := ml.enfileirar_resposta(k2, 'Posso te explicar como funciona o teste', 'texto');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k2, h2, 'saida', 'Oi, tudo bem?', 'texto', 'enviada', now() - interval '2 hours');
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k2, 'reescrita') = '{}'::jsonb, 'a reescrita sem recado foi segurada';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;

  -- 11. O retorno (e qualquer origem) passa pela mesma conferência na fila do 22, antes de sair.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno)
  VALUES (k2, h2, 'saida', 'Oi! Me adiantei naquela mensagem, desconsidere', 'texto', 'na_fila', true) RETURNING id INTO v;
  SELECT count(*) INTO n FROM ml.desmentidos_na_fila() f WHERE f.mensagem_id = v AND f.acao = 'correcao' AND f.motivo ~ '(\(o lote [0-9]+\)|me responda pode)$';
  ASSERT n = 1, 'a fila não segurou o retorno que desdiz';
  ASSERT (SELECT lote_id IS NOT NULL FROM ml.mensagens WHERE id = v), 'o retorno ficou fora do lote';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = v AND f.acao = 'enviar'), 'o retorno saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.desmentidos_na_fila()), 'a fila avisou duas vezes';

  -- 12. O combinado também traz a primeira mensagem aprovada pelo Jean e a orientação dele; a que saiu sem aprovar, não.
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'primeiro', true, now()) RETURNING id INTO l_p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  VALUES (k2, h2, l_p, 'saida', 'Abertura que o Jean aprovou', 'texto', 'enviada', now() - interval '90 minutes');
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (rx, 'primeiro', true) RETURNING id INTO l_p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em)
  VALUES (k2, h2, l_p, 'saida', 'Abertura sem aprovar antes', 'texto', 'enviada', now() - interval '80 minutes');
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado, orientacao, liberada_em)
  VALUES (k2, 'escalar', 'preco', 'liberada', 'Pode dizer que o teste é grátis por 14 dias', now() - interval '10 minutes');
  c := ml.combinados_com_o_contato(k2);
  ASSERT c::text LIKE '%Abertura que o Jean aprovou%' AND c::text NOT LIKE '%sem aprovar antes%', 'a aprovada: ' || c::text;
  ASSERT c::text LIKE '%Orientação do Jean a você%grátis por 14 dias%', 'a orientação: ' || c::text;
END
$t$;
ROLLBACK;
