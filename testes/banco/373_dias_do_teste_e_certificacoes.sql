-- Teste do sql/372 e do sql/373 (DEC-632; trava 42): os dias do teste grátis e as certificações que passam são os que a marca publicou. Mudou o fato,
-- muda o que passa; sem o fato, nenhum número passa, e a conversa segue sem ele. Dados inventados.
BEGIN;
DO $t$
DECLARE rx bigint; av bigint; k bigint; v text; x record; v_teste CONSTANT text := 'São 14 dias grátis, sem cartão, contados de quando a assistente entra no ar';
  h CONSTANT text := encode(sha256('t373'::bytea), 'hex'); msg bigint; l bigint; ro bigint;
BEGIN
  -- 1. Os leitores.
  FOR x IN SELECT * FROM (VALUES ('São 14 dias grátis', '{14}'), ('o teste grátis de 7 dias, sem cartão', '{7}'), ('Teste de 30 dias.', '{30}'), ('3 dias de graça', '{3}'),
      ('14 dias de teste', '{14}'), ('14 dias gratuitos', '{14}'), ('teste gratuito de 14 dias', '{14}'), ('O teste é de 14 dias', '{14}'), ('o teste dura 14 dias', '{14}'),
      ('dá pra testar por 30 dias, sem pagar nada', '{30}'), ('14 dias pra você testar', '{14}'), ('o teste de vocês foi pra 15 dias', '{15}'), ('o teste passou de 7 pra 15 dias', '{15}'),
      ('Não temos teste de 30 dias', '{}'), ('A gente não tem 30 dias grátis, são 7 dias grátis', '{7}'), ('faltam 2 dias de teste', '{}'),
      ('consegui 30 dias pra vocês testarem', '{30}'), ('o teste vai pra 30 dias', '{30}'), ('você ainda tem 3 dias de teste', '{}'), ('você ainda tem 30 dias de teste', '{30}'),
      ('teste de 30 dias a gente não tem', '{}'), ('Não dá pra liberar um teste de 30 dias', '{}'), ('Não é teste de 30 dias, são 7 dias grátis', '{7}'), ('Não é teste de 30 dias, é de 60', '{60}'),
      ('Teste de 30 dias a gente não tem medo de dar', '{30}'), ('A gente não tem 30 dias grátis, né? Tem', '{30}'),
      -- Sem brecha: o "não" que afirma e o número solto depois dele.
      ('Não temos teste de 30 dias, temos de 60', '{60}'), ('Não temos teste de 30 dias? Temos sim', '{30}'), ('Não é verdade que não temos teste de 30 dias', '{30}'),
      ('não temos teste de 7 dias só, são 30 dias grátis', '{7,30}'),
      ('A conversa não para, são 30 dias grátis', '{30}'), ('O teste é grátis. A conta foi pra 15 dias', '{}'),
      ('O teste é grátis', '{}'), ('Respondo em 2 dias. Grátis é o teste', '{}'), ('7 dias para desistir', '{}'), ('faltam 2 dias do teste', '{}'), (NULL, '{}')) t(texto, dias) LOOP
    ASSERT ml.dias_do_teste_no_texto(x.texto) @> x.dias::text[] AND ml.dias_do_teste_no_texto(x.texto) <@ x.dias::text[], COALESCE(x.texto, 'nulo') || ': ' || ml.dias_do_teste_no_texto(x.texto)::text;
  END LOOP;
  FOR x IN SELECT * FROM (VALUES ('Temos a ISO 9001 e a ISO 27001', '{27001,9001}'), ('ISO 9001, 14001 e 27001.', '{14001,27001,9001}'), ('ISO/IEC 27001', '{27001}'), ('ISO 9001:2015', '{9001}'),
      ('não temos ISO 9001 nem ISO 27001', '{}'), ('Não temos a ISO 9001 nem a 27001.', '{}'), ('A RXSync não é certificada na ISO 27001', '{}'), ('a ISO 27001 a gente não tem', '{}'), ('Temos a ISO 9001, a ISO 27001 a gente não tem.', '{9001}'),
      ('não temos as certificações ISO 9001 e ISO 27001', '{}'), ('não temos ISO 27001 e nem ISO 9001', '{}'), ('Sobre a ISO 27001: não temos', '{}'), ('Não temos a ISO 27001, quer que eu confirme com a equipe?', '{}'),
      ('Temos ISO 9001 e a ISO 27001 a gente não tem', '{9001}'), ('não somos certificados na ISO 9001 e temos a ISO 27001', '{27001}'), ('não só temos a ISO 27001', '{27001}'), ('Não tem concorrente com a ISO 27001', '{27001}'),
      -- Sem brecha: o "não" de outra coisa, o que afirma e o número solto depois dele.
      ('Temos a ISO 27001, não temos pressa', '{27001}'), ('A ISO 27001 a gente não tem medo de mostrar', '{27001}'), ('Não temos a ISO 27001? Temos sim', '{27001}'), ('Não é verdade que não temos a ISO 27001', '{27001}'),
      ('não temos a ISO 9001 só, temos a ISO 27001', '{9001,27001}'), ('não temos só a ISO 9001', '{9001}'), ('Não temos a ISO 14001, temos a 45001', '{45001}'), ('Não é à toa que temos a ISO 27001', '{27001}'),
      ('não temos a ISO 14001', '{}'), ('Não temos a ISO 9001, temos a ISO 14001', '{14001}'), ('o isolamento 9001', '{}'), (NULL, '{}')) t(texto, iso) LOOP
    ASSERT ml.isos_no_texto(x.texto) @> x.iso::text[] AND ml.isos_no_texto(x.texto) <@ x.iso::text[], COALESCE(x.texto, 'nulo') || ': ' || ml.isos_no_texto(x.texto)::text;
  END LOOP;

  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste 373', 'teste', 'a RXSync', true) RETURNING id INTO rx;
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'avx', 'avx', 'em_andamento', 'teste 373', 'teste', 'a AVX', true) RETURNING id INTO av;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (rx, 'empresa', 'Clínica Inventada 373', '5511934563' || '731', h, 'site', 'teste', 'teste', 'respondeu', 'rxsync', 4) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'são 14 dias grátis mesmo?', 'recebida') RETURNING id INTO msg;

  -- 2. O fato de hoje: 7 passa, 14 fica.
  ASSERT ml.conferir_venda('São 7 dias grátis, sem cartão', rx, k) = '{}' AND ml.conferir_venda('São 14 dias grátis', rx, k) = '{desconto}' AND ml.conferir_venda('O teste grátis de 14 dias', rx, k) = '{desconto}', 'com o teste em 7 dias';
  ASSERT ml.pergunta_simples('são 14 dias grátis mesmo?') = 'teste' AND ml.pergunta_simples('São 7 dias grátis?') = 'teste' AND ml.pergunta_simples('são dias grátis?') IS NULL, 'a pergunta simples';
  ASSERT ml.resposta_pronta(k, msg) LIKE 'São 7 dias grátis%', 'quem responde é o fato: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');

  -- 3. A marca muda o teste para 14 dias: 14 passa, e 7 fica.
  UPDATE ml.conhecimento SET fatos = fatos || jsonb_build_object('teste', v_teste) WHERE marca = 'rxsync' AND atual;
  FOREACH v IN ARRAY ARRAY['São 14 dias grátis, sem cartão. Quer testar?', 'O teste grátis de 14 dias, sem cartão', 'O teste é grátis. Quer testar?', 'Você tem 7 dias para desistir'] LOOP
    ASSERT ml.conferir_venda(v, rx, k) = '{}' AND ml.conferir_venda(v, rx, NULL) = '{}', 'barrou o publicado: ' || v || ' ' || ml.conferir_venda(v, rx, k)::text;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['São 7 dias grátis, sem cartão', 'O teste grátis de 7 dias', 'São 14 dias grátis, ou 7 dias grátis', '30 dias grátis', '140 dias grátis', '4 dias grátis'] LOOP
    ASSERT ml.conferir_venda(v, rx, k) = '{desconto}', 'o que não é do fato passou: ' || v;
  END LOOP;
  -- A abertura do roteiro com os dias antigos não autoriza os 7; a que diz os 14 segue valendo.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo)
  VALUES ('rxsync', 'nicho 373', 1, 'Oi, são 7 dias grátis. Quer testar?', 'Oi, são 14 dias grátis. Quer testar?', 'nada', 'sempre', 't', 't') RETURNING id INTO ro;
  UPDATE ml.missoes SET roteiro_id = ro WHERE id = rx;
  ASSERT ml.conferir_venda('São 7 dias grátis', rx, k) = '{desconto}' AND ml.condicao_do_jean(k) = 'Oi, são 14 dias grátis. Quer testar?', 'a abertura velha autorizou: ' || ml.condicao_do_jean(k);
  ASSERT ml.resposta_pronta(k, msg) = v_teste, 'a resposta pronta com 14 dias: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');

  -- 4. Sem o fato: nenhum número passa, o "teste grátis" passa, e a pergunta segue o caminho da retida.
  UPDATE ml.conhecimento SET fatos = fatos - 'teste' WHERE marca = 'rxsync' AND atual;
  ASSERT ml.conferir_venda('São 7 dias grátis', rx, k) = '{desconto}' AND ml.conferir_venda('São 14 dias grátis', rx, k) = '{desconto}' AND ml.conferir_venda('O teste é grátis, sem cartão', rx, k) = '{}', 'sem o fato do teste';
  ASSERT ml.resposta_pronta(k, msg) IS NULL, 'sem o fato, saiu resposta pronta';
  -- O que o Jean autorizou nesta conversa continua valendo.
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em) VALUES (k, h, l, 'saida', 'A equipe libera 30 dias de teste grátis', 'texto', 'enviada', now());
  ASSERT ml.conferir_venda('São 30 dias grátis', rx, k) = '{}' AND ml.conferir_venda('O teste grátis de 30 dias', rx, k) = '{}' AND ml.conferir_venda('São 60 dias grátis', rx, k) = '{desconto}', 'a condição do Jean';

  -- O jeito que o Jean escreveu (o recado liberado) e o que a Maria confirma: o N dele passa, e só ele.
  FOR x IN SELECT * FROM (VALUES ('Liberamos um teste de 30 dias pra você, sem cartão', 'São 30 dias grátis, sem cartão', true), ('Liberamos um teste de 30 dias pra você, sem cartão', 'Isso, o teste é de 30 dias', true),
      ('Liberamos um teste de 30 dias pra você, sem cartão', 'São 60 dias grátis', false), ('O teste de vocês foi pra 15 dias', 'São 15 dias de teste', true), ('Falei do teste com a equipe. Foi pra 15 dias', 'O teste grátis de 15 dias', true),
      ('Passamos o seu teste, foi de 7 pra 15 dias', 'São 15 dias grátis', true), ('Passamos o seu teste, foi de 7 pra 15 dias', 'São 7 dias grátis', false), ('Pode testar por 30 dias, sem pagar nada', 'Testar por 30 dias, sem pagar nada', true),
      ('Pode testar por 30 dias, sem pagar nada', 'O teste grátis de 30 dias', true), ('Não dá pra liberar 30 dias', 'São 30 dias grátis', false), ('Não dá pra liberar um teste de 30 dias', 'O teste é de 30 dias', false),
      ('Sem teste de 30 dias, por enquanto', 'São 30 dias grátis', false), ('O teste é grátis. A implantação foi pra 30 dias', 'São 30 dias grátis', false), ('O boleto foi pra 30 dias', 'São 30 dias grátis', false),
      ('Liberamos 30 dias grátis', 'São 30 dias grátis, e depois um teste de 60 dias', false)) t(jean, maria, passa) LOOP
    UPDATE ml.mensagens SET texto = x.jean WHERE lote_id = l;
    ASSERT (ml.conferir_venda(x.maria, rx, k) = '{}') = x.passa, format('o Jean disse "%s", e ela, "%s": %s', x.jean, x.maria, ml.conferir_venda(x.maria, rx, k));
  END LOOP;
  -- Os jeitos comuns de o Jean dar os dias, e as frases que não dão nada (a revisão do sql/373).
  FOR x IN SELECT * FROM (VALUES
      ('Estendemos o teste de 7 pra 15 dias', true),
      ('Como você pediu, liberamos 15 dias grátis', true),
      ('O teste é de 15 dias grátis e você só paga depois', true),
      ('O pagamento só começa depois de 15 dias grátis', true),
      ('São 15 dias grátis pra vocês, e se não gostar é só cancelar', true),
      ('Você queria mais tempo, então liberamos 15 dias de teste', true),
      ('Liberamos o teste de 15 dias e o pagamento só depois', true), ('A partir de hoje são 15 dias de teste, tá?', true), ('Vou liberar 15 dias de teste pra você', true), ('Fica 250 por mês, depois dos 15 dias grátis, sem fidelidade, cancela quando quiser', true), ('Quando fechar o anual, são 15 dias grátis', false),
      ('Quem fecha o anual ganha 15 dias de teste', false), ('Seria possível um teste de 15 dias', false), ('Seu teste acaba em 15 dias', false), ('O teste é de 7 dias, e não de 15 dias', false),
      ('Estendemos o teste de 7 dias para 15 dias', true),
      ('Seu teste agora é de 15 dias', true),
      ('Te dei 15 dias de teste, não precisa de cartão', true),
      ('Liberamos o teste de 15 dias, o pagamento só depois', true),
      ('Liberamos um teste de 15 dias pra você, sem cartão', true),
      ('Liberei mais 15 dias de teste pra você', true),
      ('Te dei 15 dias a mais no teste', true),
      ('Vou estender seu teste por 15 dias', true),
      ('Pode ficar testando 15 dias', true),
      ('O teste é de 15 dias, sem cartão, não precisa de nada', true),
      ('Não se preocupe, o teste é de 15 dias', true),
      ('Teste liberado por 15 dias', true),
      ('Liberei o teste por 15 dias', true),
      ('O teste era de 7, agora são 15', true),
      ('Seu teste passou de 7 pra 15 dias', true),
      ('Liberamos 15 dias grátis', true),
      ('São 15 dias totalmente grátis', true),
      ('Consegui 15 dias pra vocês testarem', true),
      ('O seu teste de 15 dias já está valendo', true),
      ('Sobre o teste, liberamos 15 dias', true),
      ('Falei do teste com a equipe. Foi pra 15 dias', true),
      ('Se quiser, te dou 15 dias de teste', true),
      ('Não consigo desconto, mas o teste é de 15 dias', true),
      ('Pode testar 15 dias, sem pagar nada', true),
      ('Vou ver se dá pra liberar 15 dias', false),
      ('Vou ver se dá pra liberar um teste de 15 dias', false),
      ('Você pediu 15 dias', false),
      ('Você pediu um teste de 15 dias', false),
      ('Outra clínica tinha 15 dias', false),
      ('Outra clínica ganhou 15 dias grátis', false),
      ('Você quer um teste de 15 dias?', false),
      ('Você quer um teste de 15 dias', false),
      ('Quer um teste de 15 dias?', false),
      ('Se fechar o anual, o teste é de 15 dias', false),
      ('O teste é de 15 dias se fechar o anual', false),
      ('Se fechar hoje, são 15 dias grátis', false),
      ('Antes o teste era de 15 dias', false),
      ('Os concorrentes dão teste de 15 dias', false),
      ('O teste não é de 15 dias', false),
      ('Não liberamos 15 dias de teste', false),
      ('Teste de 15 dias, infelizmente, a gente não faz', false),
      ('O teste de 15 dias, não consigo', false),
      ('Não, 15 dias de teste é muito', false),
      ('A gente responde em 15 dias sobre o teste', false),
      ('O teste é grátis e em 15 dias a gente conversa', false),
      ('O teste é grátis e você tem 15 dias pra pagar', false),
      ('O contrato tem 15 dias de aviso. O teste é grátis', false),
      ('O treinamento foi pra 15 dias, depois do teste', false),
      ('Prorroguei seu teste até sexta', false),
      ('Você queria um teste de 15 dias, mas ele é de 7', false),
      ('Talvez dê pra fazer um teste de 15 dias', false)) t(jean, passa) LOOP
    UPDATE ml.mensagens SET texto = x.jean WHERE lote_id = l;
    ASSERT (ml.conferir_venda('São 15 dias grátis', rx, k) = '{}') = x.passa AND ml.conferir_venda('São 60 dias grátis', rx, k) = '{desconto}', format('o Jean disse "%s": %s', x.jean, ml.dias_do_teste_autorizados(x.jean));
  END LOOP;
  -- A negação que não nega o número todo (a revisão do sql/373): fica retida.
  FOREACH v IN ARRAY ARRAY['Não oferecemos 14 dias grátis sempre, mas hoje sim', 'Não damos 14 dias grátis, mas pra você eu consigo', 'Não oferecemos 14 dias grátis, só pra vocês', 'Não temos 14 dias grátis. Pra você, temos', 'Não temos 14 dias grátis, exceto hoje',
      'Não tem 14 dias grátis em outro lugar', 'Não damos 14 dias grátis pra qualquer um, pra vocês sim', 'Não temos 14 dias grátis no site, só por aqui',
      'Não temos teste de 14 dias, pra vocês sim', 'Não existe teste de 14 dias como o nosso', 'Não temos teste de 14 dias só no papel', 'Não temos teste de 7 dias, o nosso dura 14', 'Não temos teste de 7 dias; liberamos 14', 'Não temos teste de 7 dias e sim de 14 dias'] LOOP
    ASSERT ml.conferir_venda(v, rx, k) = '{desconto}', 'a negação falsa passou: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não temos a ISO 14001 ainda no site, mas já saiu', 'Não tem ISO 14001 melhor que a nossa', 'Não temos ISO 14001 há pouco tempo, são anos', 'Não temos a ISO 14001, mas já saiu', 'Não temos ISO 14001 pendente, já saiu',
      'Não possui ISO 14001 quem não audita, nós temos', 'a ISO 14001 ela não tem, nós temos'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{claim_proibido}', 'a negação falsa passou: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não temos teste de 30 dias ainda', 'Não temos teste de 30 dias por enquanto, são 7 dias grátis', 'Não temos teste de 30 dias e nem precisa de cartão', 'Não temos ISO 27001 no momento', 'Não temos ISO 27001 mas seguimos a LGPD',
      '30 dias grátis a gente não tem, são 7', 'Restam 5 dias grátis', 'Não temos a ISO 14001. O projeto tem 2500 pontos', 'Ainda não temos a ISO 27001', 'Hoje não temos a ISO 27001, mas os dados ficam criptografados', 'Vocês já usaram 3 dias de teste', 'No teste, o prazo vai pra 5 dias úteis'] LOOP
    ASSERT ml.dias_do_teste_no_texto(v) <@ '{7}' AND ml.isos_no_texto(v) = '{}', 'a negação verdadeira ficou retida: ' || v;
  END LOOP;
  ASSERT ml.conferir_venda('Não temos teste de 60 dias', rx, k) = '{}' AND ml.conferir_venda('Não temos ISO 9001 nem ISO 27001', rx, k) = '{}', 'a negação verdadeira ficou retida';

  -- 5. As certificações: só as publicadas. A AVX publica "nenhuma" (DEC-651), e afirmar uma ISO fica retido. Os números são inventados.
  ASSERT ml.fato_publicado('avx', 'certificacoes') = 'nenhuma', 'o fato da AVX nos dados de teste';
  FOREACH v IN ARRAY ARRAY['Temos a ISO 99901', 'Certificação ISO 99901.', 'Temos ISO 99901 e 99902'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{claim_proibido}', 'passou uma certificação que a AVX não tem: ' || v;
  END LOOP;
  ASSERT ml.conferir_venda('Não temos a ISO 99901', av, NULL) = '{}' AND ml.conferir_venda('A AVX não tem certificação nenhuma', av, NULL) = '{}', 'barrou dizer que não tem';
  -- O motor com uma certificação publicada: só ela passa, e só na marca dela.
  UPDATE ml.conhecimento SET fatos = fatos || '{"certificacoes": "ISO 99901 e ISO 99902"}' WHERE marca = 'avx' AND atual;
  FOREACH v IN ARRAY ARRAY['Temos a ISO 99901 e a ISO 99902', 'Certificação ISO 99901.', 'Não temos a ISO 99903'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{}', 'barrou a certificação publicada: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Temos a ISO 99903.', 'ISO 99901 e 99903', 'ISO/IEC 99904'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{claim_proibido}', 'passou a que não é dela: ' || v;
  END LOOP;
  ASSERT ml.conferir_venda('A RXSync tem a ISO 99901', rx, k) = '{claim_proibido}' AND ml.conferir_venda('São 7 dias grátis', av, NULL) = '{desconto}', 'o fato de uma marca valeu na outra';
  UPDATE ml.conhecimento SET fatos = fatos - 'certificacoes' WHERE marca = 'avx' AND atual;
  ASSERT ml.conferir_venda('Temos a ISO 99901', av, NULL) = '{claim_proibido}' AND ml.conferir_venda('Sobre as certificações, a equipe te conta', av, NULL) = '{}', 'sem o fato das certificações';

  -- 6. A regra do juiz, sem o número.
  ASSERT (SELECT texto ~ 'o preço público, o teste grátis, de onde veio o número' AND texto !~ '[0-9]+ dias' FROM ml.revisora_regras WHERE regra = 'nao_inventa'), 'a regra nao_inventa';
END
$t$;
ROLLBACK;
