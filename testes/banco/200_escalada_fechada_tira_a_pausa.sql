-- Teste: a missão encerrada que fecha a escalada tira a pausa do contato (DEC-432, trava 130), fora a permanente, sem
-- mexer na conversa segurada nem na escalada de outra missão; e a limpeza do sql/200 fecha as escaladas antigas abertas
-- de missão já encerrada e tira a pausa delas, sem fechar a que nasceu depois do fim. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('pausa200a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('pausa200b', 'UTF8')), 'hex');
  h3 text := encode(sha256(convert_to('pausa200c', 'UTF8')), 'hex');
  r jsonb; m bigint; m2 bigint; k1 bigint; k2 bigint; k3 bigint; e1 bigint; e2 bigint; e3 bigint; msg bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Pausa Exemplo','numero','11 3456-74' || '01','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrano Pausa Exemplo','numero','11 3456-74' || '02','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE missao_id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_contato(k1, msg, 'escalar', 'hostil', 'Frase inventada.')->>'escalada_id')::bigint;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e2 := (ml.escalar_contato(k2, msg, 'perguntar', 'preco', 'Frase inventada.')->>'escalada_id')::bigint;
  ASSERT (SELECT bool_and(pausado_em IS NOT NULL) FROM ml.contatos WHERE id IN (k1, k2)), 'a escalada não pausou';
  -- A conversa do segundo também está segurada pelo Projeto: a marca dela fica.
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k2;

  -- Outra missão, com uma escalada esperando, que não muda.
  r := ml.criar_missao(jsonb_build_object('objetivo','o2','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Ciclana Pausa Exemplo','numero','11 3456-74' || '03','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m2 := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m2;
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k3, h3, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e3 := (ml.escalar_contato(k3, msg, 'escalar', 'lgpd', 'Frase inventada.')->>'escalada_id')::bigint;

  -- 1. Encerrar a missão fecha as escaladas dela e tira a pausa dos contatos (DEC-432); a segurada fica segurada.
  PERFORM ml.encerrar_missao(m, 'encerrar', false, NULL);
  ASSERT (SELECT bool_and(estado = 'fechada' AND fechada_por = 'missao_encerrada') FROM ml.escaladas WHERE id IN (e1, e2)), 'não fechou';
  ASSERT (SELECT bool_and(pausado_em IS NULL AND pausa IS NULL) FROM ml.contatos WHERE id IN (k1, k2)), 'a pausa ficou';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'tirou a conversa segurada pelo Projeto';
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando' AND (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k3),
         'mexeu na escalada ou na pausa de outra missão';
  -- O "libera a escalada N" diz que ela responde uma vez (o contato não está mais pausado).
  r := ml.pedir_liberar_contato(e1, NULL);
  ASSERT r->>'motivo' = 'fechada' AND NOT (r->>'pausado')::boolean AND NOT (r->>'segurada')::boolean, 'o libera da fechada: ' || r::text;
  -- A conversa segurada pelo Projeto não recebe resposta: o "libera" diz isso, nunca "eu respondo uma vez".
  r := ml.pedir_liberar_contato(e2, NULL);
  ASSERT r->>'motivo' = 'fechada' AND (r->>'segurada')::boolean, 'o libera da fechada com a conversa segurada: ' || r::text;

  -- 2. A permanente encerrada não fecha nem tira a pausa (ela reabre com o lead novo, DEC-365).
  UPDATE ml.missoes SET permanente = true WHERE id = m2;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = m2;
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando' AND (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k3),
         'a permanente fechou ou tirou a pausa';

  -- 3. A limpeza (a parte 2 do sql/200): uma escalada antiga aberta numa missão que já estava encerrada (o caso do
  -- #252, de antes do gatilho) fecha, e o contato sai da pausa; a da permanente fica.
  UPDATE ml.missoes SET permanente = false WHERE id = m2;   -- sem disparar o gatilho: o estado não muda
  ALTER TABLE ml.missoes DISABLE TRIGGER fechar_escaladas_da_missao;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m2;
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m2;
  ALTER TABLE ml.missoes ENABLE TRIGGER fechar_escaladas_da_missao;
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando', 'o caso antigo não ficou aberto para o teste';

  -- 4. A escalada que nasceu depois do fim (a pessoa voltou a escrever e pediu os dados, LGPD) a limpeza não fecha:
  -- o gatilho nunca fecharia, e ela fica esperando o Jean, com o contato pausado.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_contato(k1, msg, 'escalar', 'lgpd', 'Frase inventada.')->>'escalada_id')::bigint;
  UPDATE ml.escaladas SET criada_em = now() + interval '1 minute' WHERE id = e1;   -- na mesma transação, now() não anda
  PERFORM set_config('teste200.e_depois', e1::text, true);
END
$t$;
-- A limpeza é a do sql/200, rodada de novo (ele pode rodar de novo).
\i sql/200_escalada_fechada_tira_a_pausa.sql
DO $t$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas e JOIN ml.contatos c ON c.id = e.contato_id JOIN ml.missoes mi ON mi.id = c.missao_id
                     WHERE mi.estado = 'encerrada' AND NOT mi.permanente AND e.estado IN ('esperando', 'liberada')
                       AND e.criada_em <= mi.encerrada_em),
         'a limpeza deixou escalada aberta de missão encerrada';
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = current_setting('teste200.e_depois')::bigint) = 'esperando',
         'a limpeza fechou a escalada que nasceu depois do fim da missão';
  ASSERT (SELECT k.pausado_em IS NOT NULL FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id
          WHERE e.id = current_setting('teste200.e_depois')::bigint), 'a limpeza tirou a pausa da escalada que nasceu depois do fim';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                     WHERE mi.estado = 'encerrada' AND NOT mi.permanente AND k.pausado_em IS NOT NULL
                       AND EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.fechada_por = 'missao_encerrada')
                       AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando')),
         'a limpeza deixou contato pausado com a escalada fechada';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE nome = 'Ciclana Pausa Exemplo' AND pausado_em IS NULL) = 1, 'a limpeza não tirou a pausa do caso antigo';
END
$t$;
ROLLBACK;
