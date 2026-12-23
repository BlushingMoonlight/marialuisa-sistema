-- Dados inventados. Teste: a mensagem que o 21 deixou no meio volta à IA uma vez, a de mais de 24 horas vai ao aviso do Jean, e quem ela calou de
-- propósito, quem já tem resposta e quem espera o Jean ficam como estavam (DEC-583, trava 159); sql/327.
BEGIN;
CREATE TEMP TABLE pf (nome text PRIMARY KEY, k bigint, m bigint, h text);
-- Uma pessoa que escreveu há 20 minutos, pela entrada de verdade do 20.
CREATE FUNCTION pg_temp.escreve(p_nome text, p_texto text DEFAULT 'Vocês atendem sábado?', p_ha interval DEFAULT '20 minutes') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE h2 text := encode(sha256(convert_to('parou327-' || p_nome, 'UTF8')), 'hex'); r jsonb; v_m bigint; v_k bigint;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pf WHERE nome = p_nome) THEN
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
    VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa Inventada', '55489887' || lpad((SELECT count(*) + 1 FROM pf)::text, 5, '0'), h2, 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO v_k;
    INSERT INTO pf VALUES (p_nome, v_k, NULL, h2);
  END IF;
  r := ml.receber_e_atender(h2, h2, false, p_texto, 'texto', ARRAY[]::text[], NULL, 'Pessoa Inventada');
  ASSERT r->>'acao' = 'ia', p_nome || ': a mensagem não foi à IA: ' || r::text;
  v_m := (r->>'mensagem_id')::bigint; UPDATE pf SET m = v_m WHERE nome = p_nome;
  ASSERT (SELECT pendente_desde IS NOT NULL FROM ml.mensagens WHERE id = v_m), p_nome || ': sem a marca';
  UPDATE ml.mensagens SET criada_em = now() - p_ha, pendente_desde = now() - p_ha WHERE id = v_m;
  RETURN v_m;
END $f$;
CREATE FUNCTION pg_temp.st(p_nome text) RETURNS text LANGUAGE sql AS $f$ SELECT x.estado || CASE WHEN x.pendente_desde IS NULL THEN '' ELSE ' espera' END FROM pf JOIN ml.mensagens x ON x.id = pf.m WHERE nome = p_nome $f$;
CREATE FUNCTION pg_temp.k(p_nome text) RETURNS bigint LANGUAGE sql AS $f$ SELECT k FROM pf WHERE nome = p_nome $f$;
CREATE FUNCTION pg_temp.m(p_nome text) RETURNS bigint LANGUAGE sql AS $f$ SELECT m FROM pf WHERE nome = p_nome $f$;
DO $t$
DECLARE v text; n integer; r jsonb; a1 bigint;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  -- 1. O achado: a pergunta de 20 minutos que o 21 deixou no meio. Antes de 15 minutos, nada; depois, volta uma vez.
  PERFORM pg_temp.escreve('nova', 'Vocês atendem sábado?', '14 minutes'); ASSERT ml.recuperar_paradas() = 0, 'voltou cedo';
  a1 := pg_temp.escreve('nova', 'E domingo?', '16 minutes');
  ASSERT ml.recuperar_paradas() = 1 AND pg_temp.st('nova') = 'sem_resposta_ia espera', 'a que parou não voltou: ' || pg_temp.st('nova');
  ASSERT (SELECT count(*) = 1 AND min(q.mensagem_id) = a1 FROM ml.retomar_sem_resposta_ia() q WHERE q.contato_id = pg_temp.k('nova')), 'o 05 não a mandou ao 21';
  ASSERT ml.recuperar_paradas() = 0, 'voltou duas vezes';
  -- O 21 responde: a marca sai dela e da de antes; a execução velha que acordar depois é recusada.
  r := ml.gravar_resposta(a1, pg_temp.k('nova'), 'Sim, das 8h ao meio-dia.', '', '', '', 'respondeu'); ASSERT (r->>'ok')::boolean, 'a resposta não entrou: ' || r::text;
  ASSERT ml.mensagem_tratada(a1) = 2 AND pg_temp.st('nova') = 'recebida', 'a marca ficou';
  r := ml.gravar_resposta(a1, pg_temp.k('nova'), 'Sim, atendemos.', '', '', '', 'respondeu'); ASSERT r->>'motivo' = 'ja_respondida', 'duas respostas: ' || r::text;
  ASSERT (ml.quem_responde(a1)->>'responder')::boolean = false, 'a execução velha ainda responderia';
  UPDATE ml.mensagens SET pendente_desde = now() - interval '1 hour' WHERE id = a1; ASSERT ml.recuperar_paradas() = 0, 'a respondida voltou';

  -- 2. A de mais de 24 horas: ela não responde, e o Jean recebe, uma vez.
  PERFORM pg_temp.escreve('velha', 'Quanto custa?', '26 hours');
  ASSERT ml.recuperar_paradas() = 0 AND pg_temp.st('velha') = 'recebida', 'a velha voltou à IA';
  ASSERT (SELECT count(*) FROM ml.perguntas_ao_jean WHERE mensagem_id = pg_temp.m('velha') AND motivo = 'velha') = 1, 'o Jean não soube da velha';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() q WHERE q.contato_id = pg_temp.k('velha')), 'o 05 pegou a velha';
  ASSERT ml.recuperar_paradas() = 0 AND (SELECT count(*) FROM ml.perguntas_ao_jean WHERE mensagem_id = pg_temp.m('velha')) = 1;

  -- 3. Quem fica como está.
  FOREACH v IN ARRAY ARRAY['tratada', 'automatica', 'saiu', 'inativo', 'pausado', 'segurado', 'lista', 'bloqueio', 'recado', 'retida', 'escalada', 'nova_depois', 'encerrada'] LOOP PERFORM pg_temp.escreve(v); END LOOP;
  PERFORM ml.mensagem_tratada(pg_temp.m('tratada'));                                                        -- ela decidiu calar (a despedida, a Supervisora)
  UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = pg_temp.m('automatica');                       -- a resposta automática da empresa
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = pg_temp.k('saiu');
  UPDATE ml.contatos SET ativo = false WHERE id = pg_temp.k('inativo');
  UPDATE ml.contatos SET pausado_em = now() WHERE id = pg_temp.k('pausado');
  UPDATE ml.contatos SET segurada_em = now() WHERE id = pg_temp.k('segurado');
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) SELECT h, '0007' FROM pf WHERE nome = 'lista';
  INSERT INTO ml.bloqueios (numero_hmac) SELECT h FROM pf WHERE nome = 'bloqueio';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) SELECT k, h, 'saida', 'Oi, aqui é da equipe.', 'enviada', now() FROM pf WHERE nome = 'recado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo) SELECT k, h, 'saida', 'Custa isso.', 'retida', 'saida_retida' FROM pf WHERE nome = 'retida';
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado) SELECT k, m, 'escalar', 'pergunta', 'esperando' FROM pf WHERE nome = 'escalada';
  a1 := pg_temp.m('nova_depois'); PERFORM pg_temp.escreve('nova_depois', 'Alô?', '1 minute');               -- a mais nova ainda está com o 21
  ASSERT ml.recuperar_paradas() = 1, 'só a "encerrada", ainda em andamento, devia voltar';
  ASSERT pg_temp.st('encerrada') = 'sem_resposta_ia espera' AND (SELECT estado FROM ml.mensagens WHERE id = a1) = 'recebida';
  FOREACH v IN ARRAY ARRAY['tratada', 'automatica', 'saiu', 'inativo', 'pausado', 'segurado', 'lista', 'bloqueio', 'recado', 'retida', 'escalada', 'nova_depois'] LOOP
    ASSERT pg_temp.st(v) LIKE 'recebida%', v || ' voltou à IA'; END LOOP;
  -- A conversa solta volta a contar; a missão pausada guarda até a volta (e aí segue a regra das 24 horas).
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = pg_temp.k('segurado');
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = ml.missao_permanente('rxsync'); ASSERT ml.recuperar_paradas() = 0, 'respondeu com a missão pausada';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync'); ASSERT ml.recuperar_paradas() = 1 AND pg_temp.st('segurado') = 'sem_resposta_ia espera', 'a solta ficou para trás';
  -- As que já estavam no banco, sem a marca, nunca entram.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT k, h, 'entrada', 'Antiga', 'recebida', now() - interval '3 hours' FROM pf WHERE nome = 'tratada';
  ASSERT ml.recuperar_paradas() = 0, 'a de antes desta regra entrou';
END
$t$;
ROLLBACK;
