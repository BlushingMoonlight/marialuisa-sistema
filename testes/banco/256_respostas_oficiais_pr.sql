-- Dados inventados. Teste do sql/256 (DEC-507; travas 29, 74, 79 e 87): o geral.respostas_oficiais nasce desligado e não
-- construído; nada vai a público sem o "pode" do Jean ao texto exato; o texto com o Jean, um repositório -sistema,
-- e-mail, telefone, o nome do contato ou preço fica segurado, só com o tipo; uma por vez, sem duas inclusões da mesma
-- marca no meio; a linha com tentativa nunca é apagada; o tirar espera o PR que inclui; e o que não bate volta ok falso.
BEGIN;
DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; e bigint; f bigint; v_mi bigint; v_k bigint; v_esc bigint; r record; j jsonb; n integer;
BEGIN
  -- 1. Nasce desligado e não construído (trava 87).
  ASSERT (SELECT NOT ligado AND NOT construido FROM ml.touch_points WHERE nome = 'geral.respostas_oficiais'), 'o touch point não nasceu desligado e não construído';
  INSERT INTO ml.respostas_oficiais (marca, pergunta, texto) VALUES ('rxsync', 'pergunta inventada da pessoa', 'Custa $& nada, inventado.') RETURNING id INTO a;
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('avx', 'Outra resposta inventada.') RETURNING id INTO b;
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('jean', 'Da secretária, sem arquivo.') RETURNING id INTO c;
  INSERT INTO ml.respostas_oficiais (marca, texto, estado, motivo) VALUES ('rxsync', 'Recusada inventada.', 'recusada', 'desconto') RETURNING id INTO d;

  -- 2. O que não vai a público: só o tipo, nunca o dado.
  ASSERT (SELECT segurada FROM ml.respostas_oficiais WHERE id = a) = 'preco', 'o "custa" passou';
  ASSERT ml.segurar_resposta_oficial('Fala com o JEAN, ele vê.', NULL) = 'jean', 'o Jean passou';
  ASSERT ml.segurar_resposta_oficial('Está no exemplo-sistema.', NULL) = 'sistema', 'o -sistema passou';
  ASSERT ml.segurar_resposta_oficial('Escreve para fulano@exemplo.com.', NULL) = 'contato', 'o e-mail passou';
  ASSERT ml.segurar_resposta_oficial('Liga no [número].', NULL) = 'contato', 'a marca do telefone passou';
  ASSERT ml.segurar_resposta_oficial('Liga no (48) 90000-0000.', NULL) = 'contato', 'o telefone passou';
  ASSERT ml.segurar_resposta_oficial('Sim <!-- nada -->', NULL) = 'sinais', 'o comentário passou';
  ASSERT ml.segurar_resposta_oficial('Sim, a agenda continua a mesma.', NULL) IS NULL, 'segurou um texto comum';
  INSERT INTO ml.missoes (apelido, papel, negocio, objetivo, publico, em_nome_de, aprovar_antes, estado) VALUES ('inventada-256', 'prospeccao', 'avx', 'teste', 'teste', 'a AVX', false, 'em_andamento') RETURNING id INTO v_mi;
  INSERT INTO ml.contatos (missao_id, numero, numero_hmac, origem, origem_detalhe, base_legal, tipo, nome) VALUES (v_mi, '5548900002560', repeat('d', 62) || '56', 'pesquisa', 'inventada', 'inventada', 'pessoa', 'Clínica da Zuléica Inventada') RETURNING id INTO v_k;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (v_k, 'perguntar', 'pergunta') RETURNING id INTO v_esc;
  ASSERT ml.segurar_resposta_oficial('A zuleica já sabe disso.', v_esc) = 'nome', 'o nome do contato passou';
  ASSERT ml.segurar_resposta_oficial('A clínica já sabe disso.', v_esc) IS NULL, 'a palavra genérica do nome segurou';
  INSERT INTO ml.respostas_oficiais (marca, escalada_id, texto) VALUES ('avx', v_esc, 'Sim, Zuléica, dá certo.') RETURNING id INTO e;
  ASSERT (SELECT segurada FROM ml.respostas_oficiais WHERE id = e) = 'nome', 'a do contato não nasceu segurada';
  ASSERT ml.resposta_oficial_da_escalada(v_esc) IS NULL, 'desligado, o 73 avisou';
  -- Com o contato fora do cadastro, a entrada continua segurada até o Jean trocar o texto.
  UPDATE ml.respostas_oficiais SET escalada_id = NULL WHERE id = e;
  ASSERT ml.pedir_publicar_resposta_oficial(e, NULL)->>'segurada' = 'nome', 'sem o contato, o texto velho passou';
  UPDATE ml.respostas_oficiais SET escalada_id = v_esc WHERE id = e;
  j := ml.pedir_publicar_resposta_oficial(e, 'Dá certo, Zuleica.');
  ASSERT j->>'segurada' = 'nome' AND j::text !~* 'zul', 'o aviso repetiu o dado, ou passou: ' || j::text;

  -- 3. Ligado: sem o "pode" nada sai; o texto do "pode" é o que vai.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.respostas_oficiais';
  UPDATE ml.respostas_oficiais SET aprovada_em = now() WHERE id = b;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'não construído, o 99 pegou algo';
  UPDATE ml.touch_points SET construido = true WHERE nome = 'geral.respostas_oficiais';
  UPDATE ml.respostas_oficiais SET aprovada_em = NULL WHERE id = b;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'sem o pode, o 99 pegou algo';
  ASSERT ml.resposta_oficial_da_escalada(v_esc) = jsonb_build_object('id', e, 'segurada', 'nome'), 'o 73 não avisa o motivo';
  j := ml.pedir_publicar_resposta_oficial(b, NULL);
  ASSERT (j->>'ok')::boolean AND j->>'texto' = 'Outra resposta inventada.', 'o pedido não mostrou o texto: ' || j::text;
  ASSERT (SELECT campos->>'texto' FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1) = 'Outra resposta inventada.', 'a ordem não leva o texto exato';
  ASSERT (SELECT aprovada_em IS NULL FROM ml.respostas_oficiais WHERE id = b), 'aprovou antes do pode';
  ASSERT ml.publicar_resposta_oficial(b, 'Fala com o Jean.')->>'segurada' = 'jean', 'o pode aceitou o texto que não pode';
  ASSERT (ml.publicar_resposta_oficial(b, 'Outra resposta inventada.')->>'ok')::boolean, 'o pode não aprovou';
  j := ml.pedir_publicar_resposta_oficial(a, E'Sim,\n  a agenda ($& e $`) continua: a mesma.');
  ASSERT j->>'texto' = 'Sim, a agenda ($& e $`) continua: a mesma.', 'o texto novo mudou: ' || j::text;
  ASSERT (ml.publicar_resposta_oficial(a, j->>'texto')->>'ok')::boolean, 'o pode da reescrita não valeu';
  ASSERT (SELECT segurada IS NULL FROM ml.respostas_oficiais WHERE id = a), 'a reescrita não ficou';
  ASSERT ml.pedir_publicar_resposta_oficial(c, NULL)->>'motivo' = 'sem_arquivo', 'a da secretária tem arquivo';
  ASSERT ml.pedir_publicar_resposta_oficial(d, 'Outro texto.')->>'motivo' = 'recusada', 'a recusada foi';
  UPDATE ml.estado_geral SET parado = true WHERE id;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'com o parar tudo, o 99 pegou algo';
  UPDATE ml.estado_geral SET parado = false WHERE id;

  -- 4. Uma por vez; a inclusão no meio segura a outra da mesma marca (furo 1).
  INSERT INTO ml.respostas_oficiais (marca, texto, aprovada_em) VALUES ('rxsync', 'Mais uma inventada.', now()) RETURNING id INTO f;
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = a AND r.acao = 'incluir' AND r.repo = 'rxsync-sistema' AND r.texto = 'Sim, a agenda ($& e $`) continua: a mesma.' AND r.maior_r = 0, 'a primeira não veio certa';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = b AND r.repo = 'avxautomacao', 'a segunda não é a da AVX: a da RXSync tinha de esperar';
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'pegou a da mesma marca com uma no meio, ou a mesma antes de 25 minutos';
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'incluir', 12, 'X-1')->>'ok')::boolean, 'aceitou um id fora do R-NNN';
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'incluir', NULL, 'R-042')->>'ok')::boolean, 'aceitou sem o PR';
  ASSERT (ml.resposta_oficial_aberta(a, 'incluir', 12, 'R-042')->>'ok')::boolean, 'não guardou o PR';
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'incluir', 13, 'R-043')->>'ok')::boolean, 'guardou outro PR por cima';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir();
  ASSERT r.id = f AND r.maior_r = 42, 'com o PR guardado, a seguinte não veio com o maior id já dado';

  -- 5. A tentada não muda de texto nem se apaga (furo 3), e a que parou pode tentar de novo.
  ASSERT ml.pedir_publicar_resposta_oficial(f, 'Outro texto.')->>'motivo' = 'ja_tentada', 'mudou o texto depois da tentativa';
  UPDATE ml.respostas_oficiais SET tentativas = 3, tentada_em = now() - interval '1 hour' WHERE id = f;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'a de 3 tentativas foi pega de novo';
  j := ml.pedir_publicar_resposta_oficial(f, NULL); ASSERT (j->>'ok')::boolean, 'a que parou não tenta de novo';
  ASSERT (ml.publicar_resposta_oficial(f, j->>'texto')->>'ok')::boolean, 'o novo pode não valeu';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir(); ASSERT r.id = f, 'o novo pode não voltou a tentar';
  ASSERT (ml.pedir_tirar_resposta_oficial(f)->>'tentada')::boolean, 'o pedido não diz que já tentou';
  j := ml.tirar_resposta_oficial(f);
  ASSERT j->>'como' = 'pr' AND EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE id = f AND tirar = 'esperando_pr'), 'a tentada foi apagada';
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'o tirar passou na frente da rodada que ainda corre';
  UPDATE ml.respostas_oficiais SET tentada_em = now() - interval '1 hour' WHERE id = f;
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir(); ASSERT r.id = f AND r.acao = 'tirar' AND r.texto IS NULL, 'a tentada não virou o tirar';

  -- 6. O tirar espera o PR que inclui, sem contar tentativa nem segurar a fila.
  ASSERT (ml.resposta_oficial_aberta(f, 'esperar', 14, NULL)->>'ok')::boolean, 'não guardou a espera';
  ASSERT (SELECT tirar = 'esperando_inclusao' AND pr_numero = 14 AND tentativas = 0 AND estado = 'pr_aberto' FROM ml.respostas_oficiais WHERE id = f), 'a espera não ficou';
  UPDATE ml.respostas_oficiais SET tentada_em = now() - interval '1 hour' WHERE id = f;
  j := ml.tirar_resposta_oficial(a); ASSERT j->>'como' = 'pr' AND (j->>'pr')::int = 12, 'a do PR não virou o pedido';
  ASSERT ml.tirar_resposta_oficial(a)->>'motivo' = 'ja_pedida', 'pediu duas vezes';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir(); ASSERT r.id = a AND r.acao = 'tirar', 'a que espera segurou a fila';
  SELECT * INTO r FROM ml.resposta_oficial_a_abrir(); ASSERT r.id = f, 'a que espera não voltou';
  ASSERT (ml.resposta_oficial_aberta(f, 'sem_entrada', NULL, NULL)->>'ok')::boolean AND (ml.resposta_oficial_aberta(a, 'tirar', 20, NULL)->>'ok')::boolean, 'não guardou o fim';
  ASSERT NOT (ml.resposta_oficial_aberta(a, 'tirar', 21, NULL)->>'ok')::boolean AND NOT (ml.resposta_oficial_aberta(999999, 'nao_achada', NULL, NULL)->>'ok')::boolean, 'o que não bate voltou ok';
  UPDATE ml.respostas_oficiais SET tentada_em = NULL, tentativas = 0 WHERE id = b;
  ASSERT ml.tirar_resposta_oficial(b)->>'como' = 'apagada', 'a nunca tentada não se apaga';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.respostas_oficiais WHERE id = b), 'a nunca tentada não saiu do banco';
  ASSERT ml.pedir_tirar_resposta_oficial(d)->>'motivo' = 'recusada', 'deixou tirar a recusada';

  -- 7. A conferência na hora de sair do banco: o contato ganhou um nome depois do "pode".
  ASSERT (ml.publicar_resposta_oficial(e, 'Sim, Valdomira explica.')->>'ok')::boolean, 'não aprovou a reescrita';
  UPDATE ml.contatos SET nome = 'Valdomira Inventada' WHERE id = v_k;
  SELECT count(*) INTO n FROM ml.resposta_oficial_a_abrir(); ASSERT n = 0, 'o nome saiu do banco';
  ASSERT (SELECT segurada = 'nome' AND aprovada_em IS NULL FROM ml.respostas_oficiais WHERE id = e), 'não voltou ao Jean';

  -- O caminho do 73, inteiro: o "pra todos" de verdade volta com o número e o motivo, no mesmo comando que gravou.
  UPDATE ml.escaladas SET estado = 'esperando' WHERE id = v_esc;
  SELECT x.r || jsonb_strip_nulls(jsonb_build_object('oficial', ml.resposta_oficial_da_escalada((x.r->>'escalada_id')::bigint))) INTO j
  FROM (SELECT ml.liberar_contato(v_esc, 'pra todos, o Jean confirma isso') AS r) x;
  ASSERT j->>'pra_todos' = 'esperando_pr' AND j->'oficial'->>'segurada' = 'jean' AND (j->'oficial'->>'id')::bigint > e, 'o 73 não devolveu a resposta nova: ' || j::text;

  -- 8. A lista, sem a frase da pessoa, e as portas fechadas ao PUBLIC.
  j := ml.respostas_oficiais_do_jean();
  ASSERT (j->>'ligado')::boolean AND j::text NOT LIKE '%pergunta inventada%', 'a lista: ' || j::text;
  ASSERT NOT has_function_privilege('public', 'ml.resposta_oficial_a_abrir()', 'EXECUTE') AND NOT has_function_privilege('public', 'ml.publicar_resposta_oficial(bigint, text)', 'EXECUTE')
    AND NOT has_function_privilege('ml_leitura', 'ml.resposta_oficial_aberta(bigint, text, integer, text)', 'EXECUTE'), 'uma porta abriu';
END
$t$;
ROLLBACK;
