-- Dados inventados. Teste do sql/256 (DEC-507; travas 74, 79 e 87): o geral.respostas_oficiais nasce desligado e não
-- construído, e desligado o 99 não pega nada; ligado, pega uma por vez, só da RXSync e da AVX, com o repositório fixo,
-- até 3 tentativas; guarda o PR; o "tira a resposta oficial N" espera o "pode"; antes do PR, apaga; depois, vira o
-- pedido do PR de tirar, que vem antes das inclusões; a lista do Jean não leva a frase da pessoa.
BEGIN;
DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; r record; j jsonb; n integer;
BEGIN
  -- 1. Nasce desligado e não construído (trava 87): nada sai.
  ASSERT (SELECT NOT ligado AND NOT construido FROM ml.touch_points WHERE nome = 'geral.respostas_oficiais'), 'o touch point não nasceu desligado e não construído';
  INSERT INTO ml.respostas_oficiais (marca, pergunta, texto) VALUES ('rxsync', 'pergunta inventada da pessoa', 'Resposta inventada do Jean, para todos.') RETURNING id INTO a;
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('avx', 'Outra resposta inventada.') RETURNING id INTO b;
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('jean', 'Da secretária, não vai a repositório nenhum.') RETURNING id INTO c;
  INSERT INTO ml.respostas_oficiais (marca, texto, estado, motivo) VALUES ('rxsync', 'Recusada inventada.', 'recusada', 'desconto') RETURNING id INTO d;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir();
  ASSERT n = 0, 'desligado, o 99 pegou algo';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.respostas_oficiais';
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir();
  ASSERT n = 0, 'ligado mas não construído, o 99 pegou algo';
  UPDATE ml.touch_points SET construido = true WHERE nome = 'geral.respostas_oficiais';
  -- O "parar tudo" segura também.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir();
  ASSERT n = 0, 'com o parar tudo, o 99 pegou algo';
  UPDATE ml.estado_geral SET parado = false WHERE id;

  -- 2. Ligado: uma por vez, a mais antiga, com o repositório fixo; a mesma não volta antes de 25 minutos.
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = a AND r.acao = 'incluir' AND r.repo = 'rxsync-sistema' AND r.texto = 'Resposta inventada do Jean, para todos.', 'a primeira não veio certa';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = b AND r.repo = 'avxautomacao', 'a segunda não é a da AVX';
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir();
  ASSERT n = 0, 'a da marca jean ou a recusada foi pega, ou a mesma voltou antes de 25 minutos';
  -- Três tentativas e para.
  UPDATE ml.respostas_oficiais SET tentada_em = now() - interval '1 hour', tentativas = 3 WHERE id = b;
  UPDATE ml.respostas_oficiais SET tentada_em = now() - interval '1 hour' WHERE id = a;
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = a, 'a de 3 tentativas foi pega de novo';

  -- 3. O PR guardado.
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'incluir', 12, 'X-1')->>'ok')::boolean, 'aceitou um id fora do R-NNN';
  ASSERT (ml.resposta_oficial_aberta(a, 'incluir', 12, 'R-042')->>'ok')::boolean, 'não guardou o PR';
  ASSERT (SELECT estado = 'pr_aberto' AND pr_numero = 12 AND r_id = 'R-042' AND tentativas = 0 FROM ml.respostas_oficiais WHERE id = a), 'o PR não ficou na resposta';
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'incluir', 13, 'R-043')->>'ok')::boolean, 'guardou outro PR por cima';

  -- 4. A lista do Jean: sem a frase da pessoa.
  j := ml.respostas_oficiais_do_jean();
  ASSERT (j->>'ligado')::boolean AND (j->>'total')::int = 4, 'a lista não diz o estado: ' || j::text;
  ASSERT j::text NOT LIKE '%pergunta inventada%', 'a frase da pessoa foi à lista';

  -- 5. Tirar: espera o "pode"; a recusada não; antes do PR, apaga; com o PR, vira o pedido, que vem antes das inclusões.
  j := ml.pedir_tirar_resposta_oficial(a);
  ASSERT (j->>'ok')::boolean AND (SELECT comando FROM ml.ordens_pendentes WHERE usada_em IS NULL AND NOT descartada ORDER BY id DESC LIMIT 1) = 'tirar_resposta_oficial', 'o tirar não esperou o pode: ' || j::text;
  ASSERT ml.pedir_tirar_resposta_oficial(d)->>'motivo' = 'recusada', 'deixou pedir para tirar a recusada';
  ASSERT ml.pedir_tirar_resposta_oficial(999999)->>'motivo' = 'nao_achei', 'achou uma que não existe';
  UPDATE ml.respostas_oficiais SET tentativas = 0, tentada_em = NULL WHERE id = b;
  j := ml.tirar_resposta_oficial(b);
  ASSERT j->>'como' = 'apagada' AND NOT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE id = b), 'a de antes do PR não saiu do banco';
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('rxsync', 'Mais uma inventada.') RETURNING id INTO c;
  j := ml.tirar_resposta_oficial(a);
  ASSERT j->>'como' = 'pr' AND j->>'r_id' = 'R-042', 'a do PR não virou o pedido: ' || j::text;
  ASSERT ml.tirar_resposta_oficial(a)->>'motivo' = 'ja_pedida', 'pediu duas vezes';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = a AND r.acao = 'tirar' AND r.r_id = 'R-042' AND r.pr_numero = 12, 'o tirar não veio antes da inclusão';
  ASSERT (ml.resposta_oficial_aberta(a, 'tirar', 20, NULL)->>'ok')::boolean, 'não guardou o PR de tirar';
  ASSERT (SELECT tirar = 'pr_aberto' AND pr_tirar_numero = 20 FROM ml.respostas_oficiais WHERE id = a), 'o PR de tirar não ficou';
  -- A entrada que não estava na main.
  UPDATE ml.respostas_oficiais SET estado = 'pr_aberto', r_id = 'R-050', pr_numero = 30, tirar = 'esperando_pr' WHERE id = c;
  ASSERT (ml.resposta_oficial_aberta(c, 'tirar_sem_entrada', NULL, NULL)->>'ok')::boolean, 'não guardou o sem entrada';
  ASSERT (SELECT tirar FROM ml.respostas_oficiais WHERE id = c) = 'sem_entrada', 'o sem entrada não ficou';

  -- 6. As portas fechadas ao PUBLIC.
  ASSERT NOT has_function_privilege('public', 'ml.resposta_oficial_a_abrir()', 'EXECUTE'), 'a leitura do 99 abriu ao PUBLIC';
  ASSERT NOT has_function_privilege('public', 'ml.tirar_resposta_oficial(bigint)', 'EXECUTE'), 'o tirar abriu ao PUBLIC';
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.resposta_oficial_aberta(bigint, text, integer, text)', 'EXECUTE'), 'o ml_leitura grava o PR';
END
$t$;
ROLLBACK;
