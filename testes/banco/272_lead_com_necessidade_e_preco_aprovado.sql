-- Dados inventados. Teste: o sql/272 (DEC-523; travas 42 e 156).
--   1. A necessidade concreta não vira perdido: o "sem interesse" da IA vira pergunta ao Jean, com o resumo, e a relação fica
--      em lead; a despedida pede outra resposta; o "não" claro continua valendo.
--   2. O preço do recado do Jean fica para aquele contato, também depois dos 60 dias, até a validade; nunca para outro.
--   3. O perdido dela volta a lead na chegada da mensagem, também com a conversa segurada; o do Jean fica, e ele é avisado.
BEGIN;
DO $t$
DECLARE
  v text; r jsonb; mi bigint; mf bigint; k bigint; k2 bigint; p bigint; m bigint; l bigint; h text[]; i integer; e text;
  PEDIDO text := E'Oi, Maria! Agenda paralela não funciona aqui. Vocês têm atendimento 100% humano para cobrir as férias da recepção (de 10/03/2027 a 28/03/2027) e qual o valor mensal para ~70 atendimentos/mês?\n\nSe não tiverem esse formato, podemos encerrar por aqui. Obrigada!';
BEGIN
  -- ---------- As regras de texto ----------
  v := ml.necessidade_concreta(PEDIDO);
  ASSERT v ~ 'cobrir as férias da recepção' AND v ~ 'de 10/03/2027 a 28/03/2027' AND v ~ '70 atendimentos/mês' AND v ~ ', o valor$', 'o resumo: ' || COALESCE(v, 'vazio');
  FOREACH v IN ARRAY ARRAY['Preciso de alguém para responder o WhatsApp à noite', 'Precisamos de cobertura por 3 semanas', 'Quanto custa para 200 mensagens por mês?',
      'Vocês conseguem atender 40 consultas por dia?', 'Queria uma secretária só para as férias', 'Não preciso de agenda, preciso de atendimento por 2 semanas'] LOOP
    ASSERT ml.necessidade_concreta(v) IS NOT NULL, 'a necessidade não foi vista: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não tenho interesse', 'Temos 200 pacientes por mês e a secretária dá conta', 'Não preciso de sistema', 'Obrigada', '', 'Já contratamos outra para cobrir as férias',
      'Não tenho interesse, já temos quem cubra as férias de 3 semanas', 'Estou de férias, volto em 10/01', 'Podemos encerrar por aqui', 'Não precisamos, obrigada. Temos 60 atendimentos por mês'] LOOP
    ASSERT ml.necessidade_concreta(v) IS NULL, 'contou como necessidade: ' || v || ' -> ' || ml.necessidade_concreta(v);
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Fica bem interessante, vou levar para a doutora', 'Esse valor é final?', 'Quanto custa?', 'Mudei de ideia, quero testar', 'Me manda o link', 'Tenho interesse sim', 'Qual o valor?', PEDIDO] LOOP
    ASSERT ml.mostra_interesse(v), 'o interesse não foi visto: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não achei muito interessante', 'Não me interessa', 'Obrigada!', 'Ok', 'Não gostei', 'Não quero testar', 'Achei o preço alto. Obrigada', 'Não tenho interesse, mas qual o valor?',
      'Olá! Seja bem-vindo à Clínica Inventada. Para saber valores, digite 1. Para falar com a recepção, digite 2.',
      'Olá, estamos fora do horário de atendimento. Retornaremos em breve.', ''] LOOP
    ASSERT NOT ml.mostra_interesse(v), 'contou como interesse: ' || v;
  END LOOP;
  ASSERT ml.despede_sem_oferecer(E'oi, atendimento humano a gente não tem, nem pra cobrir férias\n\nobrigada por explicar e se mudar alguma coisa me chama por aqui'), 'a despedida';
  ASSERT NOT ml.despede_sem_oferecer('Atendimento humano a gente não tem. A assistente cobre as férias. Quer que eu veja com a equipe?')
     AND NOT ml.despede_sem_oferecer('Pessoa a gente não tem, vou ver com a equipe e te falo, obrigada por explicar'), 'a oferta contou como despedida';
  ASSERT ml.validade_no_texto('Fica R$ 210, vale até 20/01', '2026-12-22') = '2027-01-20' AND ml.validade_no_texto('Condição válida até o dia 28/12/2026', '2026-12-22') = '2026-12-28'
     AND ml.validade_no_texto('De 10/03 até 28/03 fica R$ 210', '2026-12-22') IS NULL AND ml.validade_no_texto('vale até 45/20', '2026-12-22') IS NULL, 'a validade';

  -- ---------- A missão e os contatos ----------
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.missoes (papel, negocio, marca, objetivo, publico, em_nome_de, aprovar_antes, estado) VALUES ('prospeccao', 'rxsync', 'rxsync', 'clinicas do 272', 'clinicas', 'a RXSync', false, 'em_andamento') RETURNING id INTO mi;
  h := ARRAY(SELECT encode(sha256(('teste272-' || g)::bytea), 'hex') FROM generate_series(1, 6) g);

  -- 1. A IA marca "sem interesse" no pedido concreto.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada A', h[1], 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h[1], 'entrada', PEDIDO, 'recebida') RETURNING id INTO m;
  r := ml.revisar_resposta('Atendimento humano a gente não tem. Obrigada por explicar e se mudar alguma coisa me chama por aqui', k, '{}', false);
  ASSERT NOT (r->>'ok')::boolean AND r->'duras' ? 'encerra_com_necessidade', 'a despedida passou: ' || r::text;
  r := ml.revisar_resposta('Uma pessoa a gente não tem, a assistente virtual cobre esse período. Vou ver com a equipe e te falo', k, '{}', false);
  ASSERT NOT COALESCE(r->'duras' ? 'encerra_com_necessidade', false), 'a oferta foi segurada: ' || r::text;
  r := ml.gravar_resposta(m, k, 'Uma pessoa a gente não tem, a assistente cobre. Vou ver com a equipe', '', '', '', 'sem_interesse');
  ASSERT (r->>'ok')::boolean AND r->>'aviso' = 'precisa_do_jean', 'o aviso: ' || r::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'precisa_do_jean', 'o contato virou perdido';
  SELECT x.etapa INTO e FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k;
  ASSERT e = 'lead', 'a relação: ' || COALESCE(e, 'nenhuma');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = h[1]), 'entrou na lista do não';
  r := ml.aviso_de_negocio(r, k, m);
  ASSERT r->>'aviso' = 'pergunta_ao_jean' AND (r->>'detalhe')::jsonb->>'precisa' ~ '70 atendimentos/mês', 'a pergunta ao Jean: ' || r::text;

  -- O "não" claro continua valendo.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada B', h[2], 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id, pessoa_id INTO k2, p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[2], 'entrada', 'Não tenho interesse, obrigada', 'recebida') RETURNING id INTO m;
  r := ml.gravar_resposta(m, k2, 'Tudo bem, obrigada por responder', '', '', '', 'sem_interesse');
  ASSERT (SELECT etapa || ' ' || etapa_por || ' ' || retornos_parados FROM ml.relacoes WHERE pessoa_id = p) = 'perdido ela true', 'o não claro não encerrou';

  -- 3. Segurada, ela volta com interesse: lead na chegada, sem a IA; a cortesia não muda nada.
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[2], 'entrada', 'Obrigada, bom dia', 'recebida');
  ASSERT (SELECT etapa FROM ml.relacoes WHERE pessoa_id = p) = 'perdido', 'a cortesia trouxe de volta';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[2], 'entrada', 'Pensei melhor, esse valor é final, sem taxa?', 'recebida') RETURNING id INTO m;
  ASSERT (SELECT etapa || ' ' || retornos_parados || ' ' || aberta FROM ml.relacoes WHERE pessoa_id = p) = 'lead false true', 'não voltou a lead com a conversa segurada: '
    || (SELECT etapa || ' ' || retornos_parados || ' ' || aberta FROM ml.relacoes WHERE pessoa_id = p);
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k2) = 'interessado' AND NOT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = h[2]), 'o não de antes ficou';
  -- Solta: a IA responde só "respondeu", e o Jean ainda sabe que a pessoa voltou, uma vez.
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k2;
  r := ml.gravar_resposta(m, k2, 'Vou confirmar com a equipe. Posso te chamar ainda hoje?', '', '', '', 'respondeu');
  ASSERT r->>'aviso' = 'lead' AND (SELECT texto LIKE '%?%' FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), 'o aviso da volta, com a pergunta inteira: ' || r::text;
  ASSERT (ml.aviso_de_negocio(r, k2, m)->>'detalhe')::jsonb->>'voltou' = 'lead', 'o detalhe da volta';
  ASSERT ml.gravar_resposta(m, k2, 'Vou confirmar com a equipe', '', '', '', 'respondeu')->>'aviso' IS NULL, 'avisou duas vezes';

  -- O perdido do Jean fica; ele é avisado, uma vez por semana.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada C', h[3], 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id, pessoa_id INTO k2, p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[3], 'entrada', 'Oi', 'recebida');
  UPDATE ml.relacoes SET etapa = 'perdido', etapa_por = 'jean', motivo_perda = 'preco' WHERE pessoa_id = p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[3], 'entrada', 'Mudei de ideia, quero testar', 'recebida') RETURNING id INTO m;
  r := ml.gravar_resposta(m, k2, 'Que bom, te mando o link', '', '', '', 'interessado');
  ASSERT (SELECT etapa || ' ' || etapa_por || ' ' || motivo_perda FROM ml.relacoes WHERE pessoa_id = p) = 'perdido jean preco', 'mexeu no perdido do Jean';
  ASSERT r->>'aviso' = 'lead' AND (ml.aviso_de_negocio(r, k2, m)->>'detalhe')::jsonb->>'voltou' = 'do_jean', 'o Jean não foi avisado: ' || r::text;

  -- A IA que marca interessado depois do perdido dela também traz a lead, mesmo sem a frase conhecida e com o contato esperando o Jean.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada D', h[4], 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id, pessoa_id INTO k2, p;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[4], 'entrada', 'Oi', 'recebida');
  UPDATE ml.relacoes SET etapa = 'perdido', etapa_por = 'ela', motivo_perda = 'sem_interesse' WHERE pessoa_id = p;
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h[4], 'entrada', 'Bora então', 'recebida') RETURNING id INTO m;
  ASSERT (SELECT etapa FROM ml.relacoes WHERE pessoa_id = p) = 'perdido', 'a frase solta mudou';
  PERFORM ml.gravar_resposta(m, k2, 'Combinado, vou falar com a equipe', '', '', '', 'interessado');
  ASSERT (SELECT etapa FROM ml.relacoes WHERE pessoa_id = p) = 'lead' AND (SELECT estado FROM ml.contatos WHERE id = k2) = 'precisa_do_jean', 'a IA não trouxe de volta';

  -- 2. O preço do recado do Jean, para o contato A.
  ASSERT ml.conferir_venda('Fica R$ 210 o período todo', mi, k) @> ARRAY['preco_fora_da_tabela'], 'o valor já passava antes';
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (mi, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em) VALUES (k, h[1], l, 'saida', 'Do dia 10 até o dia 28 fica R$ 210 o período todo', 'na_fila', now() - interval '90 days') RETURNING id INTO m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em, parte_de) VALUES (k, h[1], l, 'saida', 'Sem taxa de ativação e sem fidelidade', 'na_fila', now() - interval '90 days', m);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.precos_aprovados WHERE contato_id = k), 'gravou antes de sair';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '90 days' WHERE lote_id = l;
  ASSERT (SELECT array_agg(valores::text) FROM ml.precos_aprovados WHERE contato_id = k) = ARRAY['{210}'], 'o preço não ficou gravado';
  r := ml.precos_para_a_ia(k);
  ASSERT jsonb_array_length(r) = 1 AND (r->0->>'vale')::boolean AND r->0->>'inclui' ~ 'Sem taxa', 'o que a IA lê: ' || r::text;
  ASSERT ml.combinados_com_o_contato(k)::text ~ 'R\$ 210', 'o preço de 90 dias saiu do combinado';
  ASSERT NOT ml.conferir_venda('Isso, fica R$ 210 o período todo', mi, k) @> ARRAY['preco_fora_da_tabela'], 'o preço aprovado não passa para ele';
  ASSERT ml.conferir_venda('Isso, fica R$ 210 o período todo', mi, k2) @> ARRAY['preco_fora_da_tabela'] AND ml.precos_para_a_ia(k2) = '[]'::jsonb, 'o preço vazou para outro contato';
  ASSERT ml.conferir_venda('Fica R$ 190 o período todo', mi, k) @> ARRAY['preco_fora_da_tabela'], 'outro valor passou';
  -- Venceu: não autoriza mais, e a IA sabe que venceu.
  UPDATE ml.precos_aprovados SET vale_ate = current_date - 2 WHERE contato_id = k;
  ASSERT ml.conferir_venda('Isso, fica R$ 210 o período todo', mi, k) @> ARRAY['preco_fora_da_tabela'] AND NOT (ml.precos_para_a_ia(k)->0->>'vale')::boolean, 'o vencido ainda vale';
  -- O preço da tabela, o recado só com a data e a resposta dela não gravam nada.
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (mi, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, enviada_em) VALUES
    (k2, h[4], l, 'saida', 'O Essencial é R$ 299 por mês', 'enviada', now()), (k2, h[4], l, 'saida', 'Te chamo dia 10 às 15h', 'enviada', now()),
    (k2, h[4], l, 'saida', 'Não fazemos por R$ 150', 'enviada', now()), (k2, h[4], NULL, 'saida', 'Fica R$ 150', 'enviada', now());
  ASSERT NOT EXISTS (SELECT 1 FROM ml.precos_aprovados WHERE contato_id = k2), 'gravou o que não é preço aprovado: ' || (SELECT string_agg(valores::text, ' ') FROM ml.precos_aprovados WHERE contato_id = k2);
  -- A mensagem apagada leva o preço junto.
  DELETE FROM ml.mensagens WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.precos_aprovados WHERE contato_id = k), 'o preço ficou sem a mensagem';

  -- O fornecedor do orçamento não muda em nada.
  INSERT INTO ml.missoes (papel, objetivo, publico, em_nome_de, aprovar_antes, estado) VALUES ('orcamento', 'madeira do 272', 'madeireiras', 'o Jean', false, 'em_andamento') RETURNING id INTO mf;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (mf, 'empresa', 'Madeireira Inventada', h[5], 'pesquisa', 't', 't', 'respondeu') RETURNING id INTO k2;
  ASSERT NOT ml.e_contato_de_venda(k2), 'o fornecedor contou como venda';
END
$t$;
ROLLBACK;
