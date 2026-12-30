-- Dados inventados. Teste: a mesma pessoa pelo 17 e pelo 93 (sql/212 e sql/213, DEC-452, trava 133): só o número do
-- Jean decide (nunca o número dela, o dono_hmac, nem o de um contato); o "o número que termina em NNNN é o fulano" acha
-- a marca pelo final e o nome e a empresa pela frase, e pergunta quando não é uma pessoa só ou uma marca só; a ficha do
-- site só vira sugestão com o mesmo e-mail ou o mesmo nome com a mesma empresa, uma vez, e nunca junta sozinha;
-- desligado, nada; o touch point fica construído e desligado.
BEGIN;
DO $t$
DECLARE
  r jsonb; prx bigint; pavx bigint; ka bigint; kn bigint; kb bigint; kc bigint; ks bigint; ks2 bigint; ks3 bigint; s bigint;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('mesma212-' || i, 'UTF8')), 'hex') FROM generate_series(1, 9) i);
  hj text := encode(sha256(convert_to('jean212', 'UTF8')), 'hex');
  hm text := encode(sha256(convert_to('maria212', 'UTF8')), 'hex');
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, dono_hmac = hm WHERE id;
  -- O sql/213: construído e desligado (trava 87).
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'geral.mesma_pessoa'), 'o touch point não ficou construído e desligado';
  prx := ml.missao_permanente('rxsync');
  pavx := ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Lia Inventada da Rocha', '5548988212001', h[1], 'site', 'teste', 'teste') RETURNING id INTO ka;
  INSERT INTO ml.empresas (nome) VALUES ('Clínica Inventada Sol') ON CONFLICT DO NOTHING;
  UPDATE ml.pessoas SET empresa_id = (SELECT id FROM ml.empresas WHERE nome = 'Clínica Inventada Sol' LIMIT 1) WHERE id = (SELECT pessoa_id FROM ml.contatos WHERE id = ka);
  UPDATE ml.contatos SET email = 'lia.inventada@exemplo.invalid' WHERE id = ka;
  -- O número novo, que escreveu primeiro.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Lia', '5548988212002', h[2], 'site', 'teste', 'teste') RETURNING id INTO kn;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kn, h[2], 'entrada', 'Oi, mudei de número', 'recebida');

  -- 1. Desligado: nada.
  ASSERT (ml.mesma_pessoa_jean_conta_frase(hj, '2002', 'a Lia da Clínica Inventada Sol', ''))->>'motivo' = 'desligado', 'desligado contou';
  ASSERT (ml.mesma_pessoa_do_site())->'avisos' = '[]'::jsonb, 'desligado olhou o site';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_site_vistos), 'desligado marcou visto';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.mesma_pessoa';

  -- 2. Só o número do Jean: nunca o dela (o dono_hmac), nem o de um contato, nem o vazio.
  ASSERT ml.mesma_pessoa_quem_e_jean(hj) IS NULL, 'o Jean não passou';
  ASSERT ml.mesma_pessoa_quem_e_jean(hm) IS NOT NULL, 'o número dela passou como o Jean';
  ASSERT ml.mesma_pessoa_quem_e_jean(h[2]) IS NOT NULL, 'o número de um contato passou como o Jean';
  ASSERT ml.mesma_pessoa_quem_e_jean(NULL) IS NOT NULL AND ml.mesma_pessoa_quem_e_jean('abc') IS NOT NULL, 'o vazio passou';
  ASSERT (ml.mesma_pessoa_jean_conta_frase(h[2], '2002', 'a Lia da Clínica Inventada Sol', ''))->>'motivo' IN ('so_o_jean', 'jean_e_contato'), 'um contato contou';

  -- 3. A frase: só o primeiro nome sem a empresa não acha uma pessoa só; com a empresa, junta.
  ASSERT (ml.mesma_pessoa_jean_conta_frase(hj, '2002', 'a Lia', ''))->>'motivo' = 'pessoa_nao_e_uma_so', 'juntou só pelo primeiro nome';
  ASSERT (ml.mesma_pessoa_jean_conta_frase(hj, '9999', 'a Lia da Clínica Inventada Sol', ''))->>'motivo' = 'numero_nao_e_um_so', 'achou um final que não existe';
  -- O mesmo final em duas marcas: pergunta qual, e com a marca dita segue.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (pavx, 'pessoa', 'Outro', '5548988219002', h[9], 'site', 'teste', 'teste') RETURNING id INTO kb;
  ASSERT NOT ((ml.mesma_pessoa_jean_conta_frase(hj, '9002', 'a Lia da Clínica Inventada Sol', ''))->>'ok')::boolean, 'juntou pelo final de outra marca';
  UPDATE ml.contatos SET numero = '5548988212002' WHERE id = kb;
  ASSERT (ml.mesma_pessoa_jean_conta_frase(hj, '2002', 'a Lia da Clínica Inventada Sol', ''))->>'motivo' = 'qual_marca', 'não perguntou a marca';
  -- O nome com "da" no meio ("Lia Inventada da Rocha") também é lido inteiro.
  r := ml.mesma_pessoa_jean_conta_frase(hj, '2002', 'a Lia Inventada da Rocha', 'rxsync');
  ASSERT (r->>'ok')::boolean AND r ? 'juncao' AND r->>'marca' = 'rxsync', 'o Jean contou e não juntou: ' || r::text;
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = ka) = h[2], 'o contato não passou ao número novo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kn), 'a pessoa nova continuou';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kb AND marca = 'avx'), 'mexeu na outra marca';
  -- Desfazer pelo Jean.
  r := ml.mesma_pessoa_desfazer(hj, (r->>'juncao')::bigint);
  ASSERT (r->>'ok')::boolean, 'o Jean não desfez: ' || r::text;
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = ka) = h[1], 'o contato não voltou ao número de antes';

  -- 4. A ficha do site: o contato novo com o mesmo e-mail e outro nome vira só a sugestão, uma vez.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, email)
  VALUES (prx, 'pessoa', 'L. Rocha', '5548988212003', h[3], 'site', 'teste', 'teste', 'lia.inventada@exemplo.invalid') RETURNING id INTO ks;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (ks, 'rxsync', 'formulario.enviado', false, 'teste');
  -- O mesmo nome sozinho, sem a empresa nem o e-mail: calado (Q-168).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Lia Inventada da Rocha', '5548988212004', h[4], 'site', 'teste', 'teste') RETURNING id INTO ks2;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (ks2, 'rxsync', 'formulario.enviado', false, 'teste');
  -- Ninguém: calado, sem o "não achou uma só".
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Ninguém Inventado', '5548988212005', h[5], 'site', 'teste', 'teste') RETURNING id INTO ks3;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (ks3, 'rxsync', 'formulario.enviado', false, 'teste');
  r := ml.mesma_pessoa_do_site();
  ASSERT jsonb_array_length(r->'avisos') = 1, 'a ficha do site não virou uma sugestão só: ' || r::text;
  ASSERT r->'avisos'->0->>'evento' = 'mesma_pessoa' AND r->'avisos'->0->'detalhe'->>'origem' = 'site'
     AND r->'avisos'->0->'detalhe'->>'final_novo' = '2003', 'o aviso do site veio errado: ' || r::text;
  ASSERT NOT (r::text ~ '5548988212'), 'o aviso levou o número inteiro';
  s := (SELECT id FROM ml.mesma_pessoa_sugestoes WHERE numero_novo_hmac = h[3] AND estado = 'aberta' AND origem = 'site');
  ASSERT s IS NOT NULL, 'a sugestão do site não ficou aberta';
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = ka) = h[1] AND EXISTS (SELECT 1 FROM ml.contatos WHERE id = ks), 'o site juntou sozinho';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes WHERE numero_novo_hmac IN (h[4], h[5])), 'o nome sozinho ou ninguém virou sugestão';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_avisos_do_dia WHERE numero_hmac IN (h[4], h[5])), 'o site avisou sem sugestão';
  ASSERT (ml.mesma_pessoa_do_site())->'avisos' = '[]'::jsonb, 'o site olhou o mesmo contato duas vezes';
  -- E o Jean responde pelo número da sugestão.
  ASSERT (ml.mesma_pessoa_responder(hm, s, 'nao_e'))->>'motivo' = 'so_o_jean', 'o número dela respondeu';
  ASSERT (ml.mesma_pessoa_responder(hj, s, 'nao_e'))->>'resposta' = 'nao_e', 'o Jean não recusou';

  -- 5. O número do Jean na forma única, como no 16 e no 20: os jeitos de escrever dão o mesmo número (e o mesmo HMAC).
  ASSERT (SELECT count(DISTINCT ml.normalizar_numero(f)) = 1 AND min(ml.normalizar_numero(f)) = '5547999990000'
          FROM unnest(ARRAY['5547999990000', '47999990000', '(47) 99999-0000', '047 99999-0000', '4799990000', '+55 47 9999-0000']) f),
    'os jeitos de escrever o número do Jean deram números diferentes';

  -- 6. Nunca o Jean (sql/214): a procura e a junção pelo Jean excluem o número dele; o número dela continua fora.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Teo Inventado Brandão', '5548988212006', h[6], 'site', 'teste', 'teste') RETURNING id INTO kc;
  ASSERT EXISTS (SELECT 1 FROM ml.mesma_pessoa_procurar('rxsync', h[7], '{"nome": "Teo Inventado Brandão"}', NULL)), 'a procura sem o Jean não achou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_procurar('rxsync', h[7], '{"nome": "Teo Inventado Brandão"}', h[6])), 'a procura achou o número do Jean';
  UPDATE ml.estado_geral SET dono_hmac = h[6] WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_procurar('rxsync', h[7], '{"nome": "Teo Inventado Brandão"}')), 'a procura achou o número dela';
  UPDATE ml.estado_geral SET dono_hmac = hm WHERE id;
  ASSERT (ml.mesma_pessoa_juntar('rxsync', ks2, (SELECT pessoa_id FROM ml.contatos WHERE id = kc), h[6]))->>'motivo' = 'numero_do_jean', 'juntou o número do Jean';
  -- O número do Jean que também é contato (ele testou o site): a resposta clara, e nada se junta, recusa ou desfaz.
  ASSERT ml.mesma_pessoa_quem_e_jean(h[6]) = 'jean_e_contato' AND ml.mesma_pessoa_quem_e_jean(hm) = 'so_o_jean'
     AND ml.mesma_pessoa_quem_e_jean(NULL) = 'so_o_jean' AND ml.mesma_pessoa_quem_e_jean(hj) IS NULL, 'o motivo de quem é o Jean veio errado';
  ASSERT (ml.mesma_pessoa_jean_conta_frase(h[6], '2003', 'a Lia da Clínica Inventada Sol', ''))->>'motivo' = 'jean_e_contato', 'o Jean contato contou';
  ASSERT (ml.mesma_pessoa_responder(h[6], s, 'nao_e'))->>'motivo' = 'jean_e_contato', 'o Jean contato respondeu';
  ASSERT (ml.mesma_pessoa_desfazer(h[6], 1))->>'motivo' = 'jean_e_contato', 'o Jean contato desfez';
  ASSERT (ml.mesma_pessoa_jean_conta(h[6], 'rxsync', '2003', '{"nome": "Lia"}'))->>'motivo' = 'jean_e_contato', 'o Jean contato contou pela de antes';
END
$t$;
ROLLBACK;
