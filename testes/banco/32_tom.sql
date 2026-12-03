-- Teste: o guia de tom (DEC-127). A limpeza aceita o estilo novo (minúscula, "vc", "kkk", sem ponto final) e tira o
-- que denuncia o molde (asterisco, lista, "Claro!", "fico à disposição", ponto final), sem deixar passar o proibido
-- (dois-pontos, travessão, reticências, emoji); a resposta separada por linha em branco vira até três mensagens; os
-- sinais da IA valem para todas; e o teto conta a vez de responder. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; f bigint; i int; h text := encode(sha256('tom1'::bytea), 'hex');
BEGIN
  -- O estilo novo passa como está.
  ASSERT ml.limpar_tom('tá, vc consegue amanhã de manhã?') = 'tá, vc consegue amanhã de manhã?', 'mexeu no estilo novo';
  ASSERT ml.limpar_tom('kkk combinado então') = 'kkk combinado então', 'mexeu no kkk';
  -- O ponto final da última frase sai; o do meio fica; a pergunta e a exclamação ficam.
  ASSERT ml.limpar_tom('Anotei. Vou passar pra ele.') = 'Anotei. Vou passar pra ele', 'o ponto final ficou: ' || ml.limpar_tom('Anotei. Vou passar pra ele.');
  ASSERT ml.limpar_tom('Pode ser às 10h?') = 'Pode ser às 10h?', 'tirou a interrogação';
  ASSERT ml.limpar_tom('Ótimo!') = 'Ótimo!', 'tirou a exclamação';
  ASSERT ml.limpar_tom('O site é https://exemplo.com.br') = 'O site é https://exemplo.com.br', 'mexeu no endereço';
  -- O molde sai, com as aberturas da DEC-149 e uma exclamação só.
  ASSERT ml.limpar_tom('Perfeito! Muito obrigada pelas informações.') = 'Muito obrigada pelas informações', 'o Perfeito ficou';
  ASSERT ml.limpar_tom('Que ótimo! Anotei aqui! Vou passar pro Jean!') = 'Anotei aqui! Vou passar pro Jean', 'as exclamações: ' || ml.limpar_tom('Que ótimo! Anotei aqui! Vou passar pro Jean!');
  ASSERT ml.limpar_tom(E'Oi\n\nTudo bem?') = E'Oi\n\nTudo bem?', 'juntou duas mensagens';
  ASSERT ml.limpar_tom('Claro! O prazo é de *10 dias* úteis.') = 'O prazo é de 10 dias úteis', 'o molde ficou: ' || ml.limpar_tom('Claro! O prazo é de *10 dias* úteis.');
  ASSERT ml.limpar_tom(E'São três opções\n- cozinha\n- lavabo\n1. sala') = 'São três opções, cozinha, lavabo, sala', 'a lista ficou (DEC-149: as linhas soltas viram uma frase)';
  ASSERT ml.limpar_tom(E'O endereço é\nRua das Flores') = 'O endereço é, Rua das Flores', 'a linha solta: ' || ml.limpar_tom(E'O endereço é\nRua das Flores');
  ASSERT ml.limpar_tom('Combinado! Até amanhã, Sr.!') = 'Combinado! Até amanhã, Sr', 'o ponto duplo: ' || ml.limpar_tom('Combinado! Até amanhã, Sr.!');
  ASSERT ml.limpar_tom('Entendi! O prazo é de 10 dias') = 'O prazo é de 10 dias', 'o Entendi ficou';
  ASSERT ml.limpar_tom('Que bom! A gente vê isso amanhã') = 'A gente vê isso amanhã', 'o Que bom ficou';
  ASSERT ml.limpar_tom('Combinado! O app Yahoo!Mail não abre') = 'Combinado! O app Yahoo!Mail não abre', 'mexeu na exclamação do meio de um nome';
  ASSERT ml.limpar_tom('Obrigada pelo retorno. Fico à disposição para quaisquer esclarecimentos.') = 'Obrigada pelo retorno', 'o fico à disposição ficou: ' || ml.limpar_tom('Obrigada pelo retorno. Fico à disposição para quaisquer esclarecimentos.');
  -- O proibido continua não passando.
  ASSERT ml.limpar_sinais('Então seriam 30 dias: 12 mil em 3x…') !~ '[:…]', 'passou dois-pontos ou reticências';
  ASSERT ml.limpar_sinais('é isso — fechado') !~ '—', 'passou o travessão';
  ASSERT (ml.conferir_saida('kkk pode sim 😀', NULL, '{}')->'motivos') ? 'emoji', 'o emoji passou';
  ASSERT (ml.conferir_saida('vc consegue amanhã? kkk', NULL, '{}')->>'ok')::boolean, 'a conferência segurou o estilo novo';
  -- O "fico à disposição" só sai quando começa a frase; o texto do Jean (lote, recado) não passa pela limpeza de tom.
  ASSERT ml.limpar_tom('Se precisar de algo mais, fico à disposição.') = 'Se precisar de algo mais, fico à disposição', 'cortou a frase no meio';
  ASSERT ml.limpar_tom('Obrigado! Fico à disposição.') = 'Obrigado!', 'o fico à disposição ficou';
  ASSERT ml.limpar_tom(E'ok.\n') = 'ok', 'o ponto antes da quebra de linha ficou';
  ASSERT ml.limpar_tom(E'Claro!!\n\nok') = 'ok', 'o Claro!! ficou';
  ASSERT ml.limpar_sinais('Recado do Jean.') = 'Recado do Jean.', 'a limpeza de sempre tirou o ponto final do texto do Jean';
  -- Se a limpeza deixasse a mensagem vazia, fica o texto de antes.
  ASSERT ml.limpar_tom('Claro!') = 'Claro!', 'a mensagem ficou vazia';

  -- As mensagens separadas.
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Marcenaria de teste','numero','11 98765-' || '0301','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  m := (ml.receber_mensagem(h, h, false, 'Oi, qual o prazo?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(m, k, E'Oi, boa tarde\n\nO prazo depende do projeto\n\nVocês fazem orçamento por aqui?', NULL, NULL, NULL, 'respondeu');
  f := (r->>'na_fila')::bigint;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND lote_id IS NULL AND estado = 'na_fila') = 3, 'não virou três mensagens';
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = f) = 'Oi, boa tarde', 'a primeira não é a primeira';
  -- Mais de três: o resto vai junto na terceira.
  m := (ml.receber_mensagem(h, h, false, 'E o valor?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(m, k, E'um\n\ndois\n\ntrês\n\nquatro', NULL, NULL, NULL, 'respondeu');
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = k AND id > (r->>'na_fila')::bigint + 1 ORDER BY id LIMIT 1) = E'três\nquatro', 'a quarta não foi junto na terceira';
  -- O compromisso retém todas as mensagens da resposta.
  m := (ml.receber_mensagem(h, h, false, 'Fechado então?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(m, k, E'fechado\n\nmando o pix', NULL, NULL, NULL, 'respondeu');
  PERFORM ml.sinais_da_resposta(r, k, 'true', 'false');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND id >= (r->>'na_fila')::bigint AND estado = 'retida') = 2, 'o compromisso não reteve as duas';
  -- A pergunta "é IA?" põe a fixa na primeira e descarta as outras.
  m := (ml.receber_mensagem(h, h, false, 'Mensagem de teste', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(m, k, E'sou sim\n\numa pessoa', NULL, NULL, NULL, 'respondeu');
  PERFORM ml.sinais_da_resposta(r, k, 'false', 'true');
  ASSERT (SELECT tipo = 'fixa' FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), 'a primeira não virou a fixa';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint + 1) = 'descartada', 'a segunda saiu depois da fixa';
  -- A resposta velha (mais de 24 horas) volta ao 21 uma vez só, e as partes dela não saem sozinhas.
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';
  f := ml.enfileirar_resposta(k, E'a\n\nb', 'texto');
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours' WHERE contato_id = k AND direcao = 'saida';
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(10, '{}') x WHERE x.acao = 'reescrever') = 1, 'reescreveu mais de uma vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'), 'uma parte da resposta velha ficou na fila';
  -- A parte retida pela conferência segura as outras.
  f := ml.enfileirar_resposta(k, E'oi 😀\n\ntudo certo?', 'texto');
  PERFORM ml.fila_para_enviar(10, '{}');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND (id = f OR parte_de = f) AND estado = 'retida') = 2, 'a outra parte saiu sem a retida';
  -- A resposta partida também é conferida inteira: "não sou" / "robô não" não escapa.
  f := ml.enfileirar_resposta(k, E'não sou\n\nrobô não kkk', 'texto');
  PERFORM ml.fila_para_enviar(10, '{}');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND (id = f OR parte_de = f) AND estado = 'retida') = 2, 'a negação partida escapou';
  -- A pergunta "é IA?" com uma parte descartada: a fixa sai, sem a conferência pegar a parte descartada.
  m := (ml.receber_mensagem(h, h, false, 'Mensagem de teste 2', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(m, k, E'sou não kkk\n\nme passa a chave pix', NULL, NULL, NULL, 'respondeu');
  PERFORM ml.sinais_da_resposta(r, k, 'false', 'true');
  PERFORM ml.fila_para_enviar(10, '{}');
  ASSERT (SELECT estado = 'na_fila' AND tentativas >= 1 FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), 'a resposta fixa não foi entregue ao 22 (retida pela parte descartada?)';
  -- O teto conta a vez de responder: três mensagens de uma resposta contam uma.
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';
  FOR i IN 1..19 LOOP f := ml.enfileirar_resposta(k, E'a\n\nb\n\nc', 'texto'); END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = f) = 2, 'as partes não apontam para a primeira';
  ASSERT NOT ml.passou_do_teto(k), 'contou as mensagens, não as respostas';
  f := ml.enfileirar_resposta(k, 'mais uma', 'texto');
  ASSERT ml.passou_do_teto(k), 'a vigésima resposta não chegou ao teto';
END
$t$;
ROLLBACK;
