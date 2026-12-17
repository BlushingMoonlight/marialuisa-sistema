-- Teste: a resposta que o Jean libera numa escalada sai inteira para o contato (DEC-457, trava 127, sql/217): o e-mail e
-- o telefone do próprio contato passam, o de outra pessoa vira marcador, a orientação para a IA fica sem eles e o
-- corte nunca quebra uma palavra. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('inteira217a', 'UTF8')), 'hex');
  r jsonb; m bigint; k1 bigint; e bigint; msg bigint; v text; longa text;
BEGIN
  -- 1. O corte sem quebrar palavra.
  ASSERT ml.cortar_sem_quebrar('Oi, tudo bem', 50) = 'Oi, tudo bem', 'o curto mudou';
  ASSERT ml.cortar_sem_quebrar('assim que tiver retorno eu aviso', 17) = 'assim que tiver', 'cortou no meio da palavra: '
         || COALESCE(ml.cortar_sem_quebrar('assim que tiver retorno eu aviso', 17), 'nada');
  ASSERT ml.cortar_sem_quebrar('Pode entrar amanhã. Assim que tiver retorno eu aviso', 40) = 'Pode entrar amanhã. Assim que tiver',
         'a palavra: ' || ml.cortar_sem_quebrar('Pode entrar amanhã. Assim que tiver retorno eu aviso', 40);
  ASSERT ml.cortar_sem_quebrar('Pode entrar amanhã cedo pelo link. Assim que tiver', 45) = 'Pode entrar amanhã cedo pelo link.',
         'a frase: ' || ml.cortar_sem_quebrar('Pode entrar amanhã cedo pelo link. Assim que tiver', 45);
  -- O texto que chega já cortado no limite (o 17 e o 73 cortam em 500): a última palavra sai.
  ASSERT ml.cortar_sem_quebrar('assim que tiver r', 17, true) = 'assim que tiver', 'o que veio cortado: '
         || ml.cortar_sem_quebrar('assim que tiver r', 17, true);
  ASSERT ml.cortar_sem_quebrar('palavra', 4) = 'pala', 'sem espaço, não há onde cortar';
  -- A ml.frase_limpa não muda.
  ASSERT ml.frase_limpa('Ligar para 11 3456-' || '0983 ou fulano@exemplo.com.br', 200) = 'Ligar para [número] ou [e-mail]', 'a frase limpa mudou';
  -- 2. A frase do Jean, sem o contato, é a limpeza de sempre, sem cortar palavra.
  ASSERT ml.frase_do_jean('Ligar para 11 3456-' || '0983 ou fulano@exemplo.com.br', 200) = 'Ligar para [número] ou [e-mail]', 'sem o contato';
  longa := repeat('palavra ', 70);   -- 560 letras
  v := ml.frase_do_jean(longa, 500);
  ASSERT length(v) <= 500 AND v ~ '(^| )palavra$', 'a longa cortou no meio: ' || right(v, 20);
  v := ml.frase_do_jean(left(longa, 500 - 3), 500);   -- 497, sem chegar ao limite: inteira
  ASSERT v = btrim(left(longa, 497)), 'a que cabe mudou';

  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Ciclana Inteira Exemplo','numero','11 93456-72' || '71','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true, email = 'ciclana@exemplo.com.br' WHERE id = k1;

  -- 3. Com o contato: o e-mail e o telefone dele passam; os de outra pessoa viram marcador.
  v := ml.frase_do_jean('Entre com Ciclana@exemplo.com.br, e o suporte é suporte@exemplo.com.br.', 500, k1);
  ASSERT v = 'Entre com Ciclana@exemplo.com.br, e o suporte é [e-mail]', 'o e-mail: ' || v;
  v := ml.frase_do_jean('Ligo no (11) 93456-72' || '71 ou no 11 93456-99' || '99', 500, k1);
  ASSERT v = 'Ligo no (11) 93456-72' || '71 ou no [número]', 'o telefone: ' || v;
  v := ml.frase_do_jean('Ou +55 11 93456-72' || '71', 500, k1);
  ASSERT v = 'Ou +55 11 93456-72' || '71', 'o telefone com o 55: ' || v;
  -- Os negativos: o mesmo final noutro DDD (o fixo do 19), o CPF, o número de fora sem o "+" e dois números colados.
  v := ml.frase_do_jean('O fixo (19) 3456-72' || '71', 500, k1);
  ASSERT v = 'O fixo ([número]', 'o final igual noutro DDD passou: ' || v;
  v := ml.frase_do_jean('CPF 123.456.' || '789-09', 500, k1);
  ASSERT v = 'CPF [número]', 'o CPF passou: ' || v;
  v := ml.frase_do_jean('Ligue 1 415 555 ' || '0100', 500, k1);
  ASSERT v = 'Ligue [número]', 'o número de fora passou: ' || v;
  v := ml.frase_do_jean('Os dois 11 93456-72' || '71 11 93456-99' || '99', 500, k1);
  ASSERT v = 'Os dois [número]', 'os dois colados passaram: ' || v;
  -- O e-mail de outra pessoa que só contém o dela não passa.
  v := ml.frase_do_jean('o outro: xciclana@exemplo.com.br', 500, k1);
  ASSERT v = 'o outro: [e-mail]', 'o e-mail parecido passou: ' || v;

  -- O contato de grupo (o identificador, não um telefone) nunca passa telefone.
  UPDATE ml.contatos SET numero = '1203630000' || '0093456727' || '1@g.us' WHERE id = k1;
  v := ml.frase_do_jean('No 11 93456-72' || '71 ou 120363000000934567271', 500, k1);
  ASSERT v = 'No [número] ou [número]', 'o grupo passou telefone: ' || v;
  UPDATE ml.contatos SET numero = ml.normalizar_numero('11 93456-72' || '71') WHERE id = k1;

  -- 4. O "libera a escalada N, <resposta>": pelo 17 (a ordem pendente guarda o e-mail dela) e pelo 73 (a fila).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'pergunta inventada', 'recebida', now() - interval '10 minutes') RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k1, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  UPDATE ml.contatos SET pausado_em = now() WHERE id = k1;
  r := ml.pedir_liberar_contato(e, 'Pode entrar com o e-mail ciclana@exemplo.com.br, e o outro@exemplo.com.br não serve');
  ASSERT r->>'orientacao' = 'Pode entrar com o e-mail ciclana@exemplo.com.br, e o [e-mail] não serve', 'a ordem pendente: ' || r::text;
  r := ml.liberar_contato(e, 'Pode entrar com o e-mail ciclana@exemplo.com.br, e o outro@exemplo.com.br não serve');
  ASSERT (r->>'ok')::boolean AND (r->>'palavras_do_jean')::boolean, 'o liberar: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'saida' AND estado = 'na_fila' AND palavras_do_jean
                   AND texto = 'Pode entrar com o e-mail ciclana@exemplo.com.br, e o [e-mail] não serve'),
         'a resposta não foi à fila com o e-mail dela';
  -- O que fica para a IA (a orientação da escalada) continua sem o e-mail (trava 81).
  ASSERT (SELECT orientacao FROM ml.escaladas WHERE id = e) = 'Pode entrar com o e-mail [e-mail] e o [e-mail] não serve',
         'a orientação para a IA levou o e-mail: ' || (SELECT orientacao FROM ml.escaladas WHERE id = e);

  -- 5. A resposta longa, já cortada pelo n8n em 500, sai sem a palavra cortada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'outra pergunta inventada', 'recebida', now()) RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k1, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  longa := left(repeat('Assim que tiver retorno eu aviso. ', 20), 500);
  r := ml.liberar_contato(e, longa);
  ASSERT (r->>'palavras_do_jean')::boolean, 'a longa: ' || r::text;
  SELECT texto INTO v FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint;
  ASSERT v ~ 'aviso\.$' AND length(v) < 500, 'a longa cortou no meio: ' || right(v, 30);
  RAISE NOTICE 'sql/217: a resposta liberada sai inteira, com o e-mail e o telefone do próprio contato: ok';
END
$t$;
ROLLBACK;
