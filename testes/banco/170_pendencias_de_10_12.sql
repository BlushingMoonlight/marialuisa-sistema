-- Teste: as pendências dos revisores de 10/12 (sql/170 a 172, DEC-385 a DEC-387). Dados inventados.
-- 1. A marca do robô sai também na relação de outro contato com o mesmo número e sem ficha; a junção das fichas leva a
--    data do robô, e a relação juntada volta quando uma pessoa responde.
-- 2. O "parar retornos" do Jean é uma marca na relação (pelo comando 60 de verdade): a pessoa que responde depois do
--    robô não desfaz; o "voltar" tira. O "não é comigo" sem o número deixa a conversa sem retorno.
-- 3. O "esquecer" não encerra a missão permanente vazia; a prospecção vazia continua encerrando.
BEGIN;
DO $t$
DECLARE
  pr bigint; ps bigint; ps2 bigint; pa bigint; pb bigint; kx bigint; ky bigint; kj bigint; kc bigint; kp bigint; ke bigint;
  rx bigint; rj bigint; ra bigint; rb bigint; rc bigint; mp bigint; me bigint;
  h1 text := encode(sha256('pend170-1'::bytea), 'hex'); h2 text := encode(sha256('pend170-2'::bytea), 'hex');
  h3 text := encode(sha256('pend170-3'::bytea), 'hex'); h4 text := encode(sha256('pend170-4'::bytea), 'hex');
  h5 text := encode(sha256('pend170-5'::bytea), 'hex'); h6 text := encode(sha256('pend170-6'::bytea), 'hex');
  h7 text := encode(sha256('pend170-7'::bytea), 'hex');
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 170.', 'teste', 'RXSync', false) RETURNING id INTO pr;

  -- 1a. Dois contatos com o mesmo número; a relação parada pelo robô é do primeiro, e o segundo não tem ficha.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 170', '5548977' || '170001', h1, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id, pessoa_id INTO kx, ps;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 170', '5548977' || '170001', h1, 'pesquisa', 'teste', 'teste', false, 'respondeu')
  RETURNING id INTO ky;
  UPDATE ml.contatos SET pessoa_id = NULL WHERE id = ky;
  ASSERT (SELECT pessoa_id IS NULL FROM ml.contatos WHERE id = ky), 'o segundo contato ficou com ficha';
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em, retorno_base_em, etapa, aberta)
  VALUES (ps, ml.tipo_do_contato(kx), kx, now() + interval '1 day', now(), 'interessado', true) RETURNING id INTO rx;
  PERFORM ml.marcar_so_robo(kx);
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NOT NULL FROM ml.relacoes WHERE id = rx), 'o robô não parou';
  ASSERT ml.desmarcar_so_robo(ky), 'a marca não saiu pelo contato sem ficha';
  ASSERT (SELECT NOT retornos_parados AND parados_por_robo_em IS NULL AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = rx),
         'o retorno do mesmo número não voltou: ' || (SELECT row_to_json(r)::text FROM ml.relacoes r WHERE r.id = rx);

  -- 2a. O Jean para pelo comando 60, depois do robô: a pessoa que responde não desfaz; o "voltar" tira as marcas.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Jota Inventada 170', '5548977' || '170002', h2, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id, pessoa_id INTO kj, ps2;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em, retorno_base_em, etapa, aberta)
  VALUES (ps2, ml.tipo_do_contato(kj), kj, now() + interval '1 day', now(), 'interessado', true) RETURNING id INTO rj;
  PERFORM ml.marcar_so_robo(kj);
  ASSERT (ml.comando_atualizar_crm(jsonb_build_object('acao', 'parar_retornos', 'pessoa_id', ps2))->>'ok')::boolean, 'o parar do Jean não entrou';
  ASSERT (SELECT retornos_parados AND parados_pelo_jean_em IS NOT NULL FROM ml.relacoes WHERE id = rj), 'a marca do Jean não ficou na relação';
  -- A frase da linha do tempo não decide mais nada: mesmo trocada, a marca segura.
  UPDATE ml.atividades SET texto = 'Outra frase inventada' WHERE relacao_id = rj AND tipo = 'jean_contou';
  PERFORM ml.desmarcar_so_robo(kj);
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NULL AND parados_pelo_jean_em IS NOT NULL FROM ml.relacoes WHERE id = rj),
         'a pessoa desfez o parar do Jean';
  ASSERT (ml.comando_atualizar_crm(jsonb_build_object('acao', 'voltar_retornos', 'pessoa_id', ps2))->>'ok')::boolean, 'o voltar não entrou';
  ASSERT (SELECT NOT retornos_parados AND parados_pelo_jean_em IS NULL AND parados_por_robo_em IS NULL FROM ml.relacoes WHERE id = rj),
         'o voltar deixou marca';

  -- 1b. A junção das fichas: a relação que sai, parada pelo robô, passa a data à que fica; a pessoa responde e volta.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Junta Inventada 170', '5548977' || '170003', h3, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id, pessoa_id INTO kc, pa;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em, retorno_base_em, etapa, aberta, atualizada_em, ultima_conversa_em)
  VALUES (pa, ml.tipo_do_contato(kc), kc, now() + interval '1 day', now(), 'interessado', true, now() - interval '5 days',
          now() - interval '1 day') RETURNING id INTO ra;
  PERFORM ml.marcar_so_robo(kc);
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h4, 'Clínica Junta Inventada 170', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id INTO pb;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, aberta, atualizada_em) VALUES (pb, ml.tipo_do_contato(kc), 'interessado', true, now()) RETURNING id INTO rb;
  UPDATE ml.contatos SET numero = '5548977' || '170004', numero_hmac = h4 WHERE id = kc;
  UPDATE ml.contatos SET pessoa_id = pb WHERE id = kc;
  SELECT id INTO rc FROM ml.relacoes WHERE pessoa_id = pb AND tipo = ml.tipo_do_contato(kc);
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NOT NULL FROM ml.relacoes WHERE id = rc),
         'a junção perdeu a data do robô: ' || (SELECT row_to_json(r)::text FROM ml.relacoes r WHERE r.id = rc);
  ASSERT ml.desmarcar_so_robo(kc), 'a marca não saiu do contato juntado';
  ASSERT (SELECT NOT retornos_parados AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = rc), 'a relação juntada ficou parada: '
         || (SELECT row_to_json(r)::text FROM ml.relacoes r WHERE r.id = rc);
  -- A marca do Jean, de qualquer uma das duas, vence na junção.
  UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now(), retorno_em = NULL WHERE id = rc;
  PERFORM ml.juntar_campos_da_relacao(rc, (SELECT jsonb_populate_record(r, jsonb_build_object('retornos_parados', true, 'parados_pelo_jean_em', now())) FROM ml.relacoes r WHERE r.id = rj));
  ASSERT (SELECT retornos_parados AND parados_pelo_jean_em IS NOT NULL AND parados_por_robo_em IS NULL FROM ml.relacoes WHERE id = rc),
         'a marca do Jean não venceu na junção';

  -- 2b. O "não é comigo" sem o número: a conversa fica sem retorno; fora da prospecção, nada muda.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Recepção Inventada 170', '5548977' || '170005', h5, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO kp;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, etapa, aberta)
  VALUES ((SELECT pessoa_id FROM ml.contatos WHERE id = kp), ml.tipo_do_contato(kp), kp, 'conversando', true) RETURNING id INTO rc;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (kp, h5, 'entrada', 'Não é comigo (inventado).', 'texto', 'recebida');
  ASSERT ml.retornos_maximos(rc) = 3, 'antes do sinal, os retornos da venda da RXSync (DEC-603)';
  ASSERT ml.marcar_nao_e_comigo(kp), 'o não é comigo não marcou';
  ASSERT ml.retornos_maximos(rc) = 0, 'o não é comigo ficou com retorno';
  ASSERT NOT ml.marcar_nao_e_comigo(kp), 'marcou duas vezes';
  ASSERT (SELECT motivo = 'sem_numero' AND contato_id IS NULL FROM ml.indicacoes WHERE de_contato = kp), 'a indicação sem número';

  -- 3. O esquecer: a permanente vazia continua aberta; a prospecção vazia encerra, como antes.
  mp := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca)
  VALUES (mp, 'pessoa', 'Pessoa Inventada Esquecida 170', '5548977' || '170006', h6, 'site', 'Inventada', 'Inventada', 'a_contatar', true, 'rxsync')
  RETURNING id INTO ke;
  DELETE FROM ml.contatos WHERE missao_id = mp AND id <> ke;
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT (SELECT estado <> 'encerrada' FROM ml.missoes WHERE id = mp), 'o esquecer encerrou a permanente';
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Outra prospecção inventada do teste 170.', 'teste', 'RXSync', false) RETURNING id INTO me;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (me, 'empresa', 'Clínica Esquecida Inventada 170', '5548977' || '170007', h7, 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO ke;
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT (SELECT estado = 'encerrada' FROM ml.missoes WHERE id = me), 'a prospecção vazia não encerrou';
END
$t$;
ROLLBACK;
