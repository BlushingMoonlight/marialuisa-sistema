-- Teste: quem volta depois da missão (DEC-178, trava 47). O contato de um orçamento encerrado, com quem ela conversou,
-- volta a escrever: não cai na secretária; a IA responde uma vez, com a marca, e a resposta sai com a missão encerrada;
-- depois, a cortesia fica sem resposta e sem aviso, e o que é novo vai à IA, que só passa ao Jean (aviso
-- depois_da_missao, sem preço nem estado); o fechar é a resposta fixa e avisa; nada de recado nem ficha. Quem nunca
-- conversou com ela (o lote recusado), quem pediu para sair e o contato esquecido não entram aqui. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; g jsonb; m bigint; s bigint; k bigint; e bigint; f bigint;
  h text := encode(sha256('depois1'::bytea), 'hex'); hb text := encode(sha256('depois2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)), ('secretaria', 'manual', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  -- A secretária ligada: quem volta de uma missão não cai nela.
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  r := ml.criar_missao('{"objetivo":"Orçamento de madeira","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Madeireira de teste','numero','11 3456-' || '0901','numero_hmac',h,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
                          jsonb_build_object('tipo','empresa','nome','Outra madeireira','numero','11 3456-' || '0902','numero_hmac',hb,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h);
  -- A conversa da missão: a abertura dela saiu, ele respondeu com um preço.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, criada_em)
  VALUES (k, h, 'saida', 'Oi, tudo bem? Vocês têm pinus autoclavado?', 'texto', 'enviada', now() - interval '2 days', now() - interval '2 days');
  e := (ml.receber_mensagem(h, h, false, 'Fica 1.500 o lote', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.encerrar_missao(m, 'encerrar', false, '{}');
  ASSERT NOT (SELECT ativo FROM ml.contatos WHERE id = k), 'o contato continuou ativo';
  ASSERT ml.contato_depois_da_missao(h) = k, 'não achou quem voltou';
  ASSERT ml.contato_depois_da_missao(hb) IS NULL, 'achou quem nunca recebeu nada dela';

  -- Volta a escrever: a IA responde, fora da secretária.
  r := ml.receber_e_atender(h, h, false, 'Oi, e aí, vão querer a madeira?', 'texto', '{}', '11 3456-' || '0901', 'Madeireira');
  ASSERT r->>'acao' = 'ia' AND (r->>'contato_id')::bigint = k AND (r->>'depois_da_missao')::boolean, 'não foi à IA de quem voltou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE missao_id = s AND numero_hmac = h), 'caiu na secretária';
  e := (r->>'mensagem_id')::bigint;
  ASSERT (SELECT depois_da_missao FROM ml.mensagens WHERE id = e), 'a mensagem sem a marca';
  r := ml.contexto_da_resposta(e, NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'depois_da_missao')::boolean AND NOT (r->>'ja_respondeu_depois')::boolean, 'o contexto: ' || r::text;
  ASSERT r->>'papel' = 'orcamento' AND r->'conversa' @> '[{"texto": "Fica 1.500 o lote"}]', 'o contexto sem a conversa da missão';
  -- A resposta: na fila, com a marca, sem preço nem estado; sem recado nem ficha.
  g := ml.gravar_resposta(e, k, 'Obrigada pelo retorno, por enquanto a gente segurou a compra', '1400', NULL, NULL, 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'aviso' IS NULL, 'a resposta não entrou: ' || g::text;
  f := (g->>'na_fila')::bigint;
  ASSERT (SELECT depois_da_missao FROM ml.mensagens WHERE id = f), 'a resposta sem a marca';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.campos_extraidos WHERE contato_id = k AND preco = 1400), 'gravou preço depois da missão';
  ASSERT ml.gravar_recado(k, 'Fulano', 'Quer vender', 'false') IS NULL, 'gravou recado depois da missão';
  ASSERT ml.gravar_ficha(k, 'lead', 'dor', 'orçamento', 'quem', 'objeções', 'próximo') IS NULL, 'gravou ficha depois da missão';
  -- Ela sai com a missão encerrada.
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = f;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.mensagem_id = f AND x.acao = 'enviar'), 'a resposta não saiu da fila';
  ASSERT ml.reservar_envio(f), 'a resposta não foi reservada';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), enviando_em = NULL WHERE id = f;

  -- Depois: a cortesia fica sem resposta e sem aviso.
  r := ml.receber_e_atender(h, h, false, 'Blz, obrigado 👍', 'texto', '{}', '11 3456-' || '0901', 'Madeireira');
  ASSERT r->>'acao' = 'nada' AND r->>'aviso' IS NULL, 'respondeu à cortesia: ' || r::text;
  r := ml.receber_e_atender(h, h, false, '👍', 'texto', '{}', '11 3456-' || '0901', 'Madeireira');
  ASSERT r->>'acao' = 'nada', 'respondeu ao joinha: ' || r::text;
  -- O que é novo vai à IA, que só passa ao Jean: o aviso depois_da_missao, e o estado na missão não muda.
  r := ml.receber_e_atender(h, h, false, 'Consigo fazer por 1.200 se fechar essa semana', 'texto', '{}', '11 3456-' || '0901', 'Madeireira');
  ASSERT r->>'acao' = 'ia', 'o novo não foi à IA: ' || r::text;
  ASSERT (ml.contexto_da_resposta((r->>'mensagem_id')::bigint, NULL)->>'ja_respondeu_depois')::boolean, 'não sabe que já respondeu';
  g := ml.gravar_resposta((r->>'mensagem_id')::bigint, k, 'Vou passar pro Jean', '1200', NULL, NULL, 'precisa_do_jean');
  ASSERT g->>'aviso' = 'depois_da_missao' AND (g->>'missao_id')::bigint = m, 'sem o aviso ao Jean: ' || g::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) <> 'precisa_do_jean', 'mudou o estado na missão que acabou';
  -- O fechar é a resposta fixa, com a marca, e avisa.
  r := ml.receber_e_atender(h, h, false, 'Quero fechar o pedido, qual a chave pix?', 'texto', '{}', '11 3456-' || '0901', 'Madeireira');
  ASSERT r->>'acao' = 'fixa' AND r->>'aviso' = 'quer_fechar', 'o fechar: ' || r::text;
  ASSERT (SELECT bool_and(depois_da_missao) FROM ml.mensagens WHERE contato_id = k AND tipo = 'fixa'), 'a fixa sem a marca';
  -- A cortesia que se parece com algo novo não é cortesia.
  ASSERT ml.so_cortesia('Ok, obrigado, precisando estamos aí') AND ml.so_cortesia('Bom dia!') AND ml.so_cortesia('🙏'), 'a cortesia não foi reconhecida';
  ASSERT NOT ml.so_cortesia('Ok, mas e o frete?') AND NOT ml.so_cortesia('Tenho por 900') AND NOT ml.so_cortesia('Chegou madeira nova'), 'o novo virou cortesia';

  -- Quem pediu para sair e o contato esquecido não voltam por aqui.
  PERFORM ml.registrar_saida(h);
  ASSERT ml.contato_depois_da_missao(h) IS NULL, 'quem saiu voltou';
  DELETE FROM ml.bloqueios WHERE numero_hmac = h;
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k;
  ASSERT ml.contato_depois_da_missao(h) IS NULL, 'o esquecido voltou';
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = k;
  -- Depois dos 6 meses de guarda da missão, não.
  UPDATE ml.missoes SET encerrada_em = now() - interval '7 months' WHERE id = m;
  ASSERT ml.contato_depois_da_missao(h) IS NULL, 'voltou depois dos 6 meses';
  -- Quem nunca conversou com ela (sem nada enviado) segue para a secretária, como antes.
  r := ml.receber_e_atender(hb, hb, false, 'Oi, quero falar com o Jean', 'texto', '{}', '11 3456-' || '0902', 'Outra');
  ASSERT r->>'acao' = 'ia' AND (r->>'contato_id')::bigint = (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = hb), 'quem nunca conversou não foi à secretária: ' || r::text;
END
$t$;
ROLLBACK;
