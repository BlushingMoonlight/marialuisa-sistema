-- Teste do sql/393 (DEC-654; travas 75, 104 e 108): a vez de quem pediu o contato pelo site não se perde quando a IA falha nem com a conversa segurada; a que foi
-- escrita, ou que a IA preferiu não escrever, não volta; no fim do prazo o Jean sabe do lead que venceu; e a pessoa nunca recebe duas por causa da volta. Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint; v bigint; mp bigint := ml.missao_permanente('avx');
BEGIN
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Pessoa Inventada', '55119876' || p, encode(sha256(('e393' || p)::bytea), 'hex'), 'site', 'teste', 'teste', true, 'avx', 3) RETURNING id INTO k;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, detalhe)
  VALUES (k, 'avx', 'formulario.enviado', now() - interval '1 minute', now() - interval '1 minute', now() - interval '1 minute', 'ativa', '{"pedido": true}') RETURNING id INTO v;
  RETURN v;
END $f$;
CREATE FUNCTION pg_temp.escolhe(v bigint) RETURNS boolean LANGUAGE sql AS $f$ SELECT COALESCE(bool_or(f.retomada_id = v AND f.acao = 'contato'), false) FROM ml.retomadas_a_fazer(50) f $f$;
-- O now() não anda dentro da transação: o que já aconteceu vai para trás.
CREATE FUNCTION pg_temp.anda(v bigint, p interval) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.retomadas SET ultima_vez_em = ultima_vez_em - p, proximo_em = proximo_em - p, acabou_em = acabou_em - p WHERE id = v $f$;
DO $t$
DECLARE v bigint; b bigint; k bigint; r jsonb; e text;
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.ficha');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  ASSERT ml.vezes_do_caso('avx', 'formulario.enviado') = 1, 'a ficha da AVX tem uma vez só';

  -- 1. A IA falhou: o 21 não chegou à ml.gravar_retomada. Antes de 1 hora, nada; depois, a vez volta, uma vez por rodada.
  v := pg_temp.novo('0001');
  ASSERT pg_temp.escolhe(v), '1: não escolheu';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = v), '1: a vez não contou';
  PERFORM pg_temp.anda(v, '50 minutes'); ASSERT NOT pg_temp.escolhe(v), '1: voltou com o 21 ainda escrevendo';
  PERFORM pg_temp.anda(v, '20 minutes'); ASSERT pg_temp.escolhe(v), '1: a vez se perdeu com a IA fora do ar';
  -- Falhou de novo: espera 1 hora a mais.
  PERFORM pg_temp.anda(v, '70 minutes'); ASSERT NOT pg_temp.escolhe(v), '1: insistiu sem esperar';
  ASSERT (SELECT estado = 'ativa' AND passo = 0 FROM ml.retomadas WHERE id = v), '1: não ficou esperando';
  PERFORM pg_temp.anda(v, '61 minutes'); ASSERT pg_temp.escolhe(v), '1: não tentou a 3ª';
  -- A IA voltou: o texto entra na fila, e a vez acaba de verdade.
  r := ml.gravar_retomada(v, 'Oi, aqui é a Maria, da AVX. Recebi o seu pedido.', 'respondeu');
  ASSERT (r->>'ok')::boolean AND r->>'na_fila' IS NOT NULL, '1: não gravou: ' || r::text;
  PERFORM pg_temp.anda(v, '3 hours'); ASSERT NOT pg_temp.escolhe(v), '1: escreveu duas vezes';
  ASSERT (SELECT estado = 'fim' FROM ml.retomadas WHERE id = v), '1: a vez não acabou';

  -- 2. A IA achou melhor não escrever: a vez conta e não volta (DEC-260).
  v := pg_temp.novo('0002'); ASSERT pg_temp.escolhe(v), '2: não escolheu';
  ASSERT (ml.gravar_retomada(v, '', 'respondeu')->>'ok')::boolean, '2: não gravou';
  PERFORM pg_temp.anda(v, '3 hours'); ASSERT NOT pg_temp.escolhe(v), '2: a vez voltou sem motivo';

  -- 3. A conversa segurada: a vez espera, sem ser gasta, e sai quando ela é solta.
  v := pg_temp.novo('0003'); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v;
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
  ASSERT NOT pg_temp.escolhe(v), '3: escreveu com a conversa segurada';
  ASSERT (SELECT passo = 0 AND estado = 'ativa' FROM ml.retomadas WHERE id = v), '3: gastou a vez com a conversa segurada';
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k; ASSERT pg_temp.escolhe(v), '3: não saiu depois de solta';

  -- 4. A IA fora até o fim do prazo: a vez acaba por prazo, e o Jean sabe do lead que venceu.
  v := pg_temp.novo('0004'); ASSERT pg_temp.escolhe(v), '4: não escolheu';
  UPDATE ml.retomadas SET evento_em = now() - interval '30 days' WHERE id = v; PERFORM pg_temp.anda(v, '2 hours');
  ASSERT NOT pg_temp.escolhe(v), '4: escreveu fora do prazo';
  ASSERT (SELECT estado = 'fim' AND motivo = 'prazo' AND detalhe ? 'vencido_avisado' FROM ml.retomadas WHERE id = v), '4: o lead venceu em silêncio';

  -- 5. A pessoa escreveu no meio: a vez para, como sempre.
  v := pg_temp.novo('0005'); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; ASSERT pg_temp.escolhe(v), '5: não escolheu';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT k, c.numero_hmac, 'entrada', 'Oi', 'texto', 'recebida' FROM ml.contatos c WHERE c.id = k;
  PERFORM pg_temp.anda(v, '2 hours'); ASSERT NOT pg_temp.escolhe(v), '5: escreveu por cima da pessoa';
  ASSERT (SELECT motivo = 'respondeu' FROM ml.retomadas WHERE id = v), '5: o motivo';

  -- 6. A ficha mandada de novo depois da falha: a vez nova escreve, e a antiga não volta (a pessoa receberia duas mensagens).
  v := pg_temp.novo('0006'); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; ASSERT pg_temp.escolhe(v), '6: não escolheu';
  PERFORM pg_temp.anda(v, '20 minutes');
  b := ml.abrir_retomada(k, 'formulario.enviado', now()); ASSERT b IS NOT NULL AND b <> v, '6: a 2ª ficha não abriu a vez dela';
  UPDATE ml.retomadas SET estado = 'ativa', detalhe = COALESCE(detalhe, '{}') || '{"pedido": true}' WHERE id = b; ASSERT pg_temp.escolhe(b), '6: a nova não saiu';
  r := ml.gravar_retomada(b, 'Oi, aqui é a Maria, da AVX. Recebi o seu pedido.', 'respondeu'); ASSERT (r->>'ok')::boolean, '6: a nova não gravou: ' || r::text;
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id = k AND direcao = 'saida';
  PERFORM pg_temp.anda(v, '50 minutes'); ASSERT NOT pg_temp.escolhe(v), '6: a antiga voltou, e a pessoa receberia duas';
  ASSERT (SELECT estado = 'fim' AND NOT detalhe ? 'escrevendo' FROM ml.retomadas WHERE id = v), '6: a antiga ficou devendo';
  -- A mensagem que já saiu de outro jeito depois da vez também segura a volta; a descartada, não.
  FOREACH e IN ARRAY ARRAY['enviada', 'descartada'] LOOP
    v := pg_temp.novo(CASE e WHEN 'enviada' THEN '0061' ELSE '0062' END); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; ASSERT pg_temp.escolhe(v), '6: não escolheu a ' || e;
    PERFORM pg_temp.anda(v, '70 minutes');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) SELECT k, c.numero_hmac, 'saida', 'Oi', 'texto', e FROM ml.contatos c WHERE c.id = k;
    ASSERT pg_temp.escolhe(v) = (e = 'descartada'), '6: a volta com a mensagem ' || e;
  END LOOP;

  -- 7. O 21 atrasado, na vez que não é pedido: uma mensagem por escolha.
  v := pg_temp.novo('0007'); SELECT contato_id INTO k FROM ml.retomadas WHERE id = v; UPDATE ml.retomadas SET detalhe = '{}' WHERE id = v;
  ASSERT pg_temp.escolhe(v), '7: não escolheu'; PERFORM pg_temp.anda(v, '70 minutes'); ASSERT pg_temp.escolhe(v), '7: não voltou';
  r := ml.gravar_retomada(v, 'O texto do 21 antigo.', 'respondeu'); ASSERT (r->>'ok')::boolean, '7: o antigo não gravou: ' || r::text;
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id = k AND direcao = 'saida';
  r := ml.gravar_retomada(v, 'O texto do 21 novo.', 'respondeu'); ASSERT r->>'motivo' = 'ja_saiu', '7: gravou duas vezes: ' || r::text;
  -- A vez que voltou e ainda espera: o 21 antigo não grava, e quem escreve é a próxima escolha.
  v := pg_temp.novo('0071'); UPDATE ml.retomadas SET detalhe = '{"voltas": 1}', passo = 1, ultima_vez_em = now() - interval '24 hours' WHERE id = v;
  r := ml.gravar_retomada(v, 'O texto do 21 antigo.', 'respondeu'); ASSERT r->>'motivo' = 'ja_saiu', '7: o antigo gravou antes da nova escolha: ' || r::text;
END
$t$;
ROLLBACK;
