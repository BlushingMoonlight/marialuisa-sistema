-- Teste: o sql/156 (DEC-372 a DEC-374). Dados inventados.
-- 1. A marca sai quando uma pessoa responde: de todos os contatos da pessoa, e os retornos que o robô parou voltam com
--    data; o que o Jean parou fica parado.
-- 2. O robô seguido: da segunda resposta automática seguida em diante, a resposta dela não sai (o recado do Jean sai);
--    com a resposta de uma pessoa, a conversa volta ao normal.
-- 3. O "não incomodar" deixa de fora quem só respondeu robô (pelo número e pela pessoa), e volta quando a marca sai.
BEGIN;
DO $t$
DECLARE
  pr bigint; ou bigint; v bigint; ps bigint; ka bigint; kb bigint; k2 bigint; k6 bigint; k8 bigint; ps7 bigint;
  rel bigint; relj bigint; e1 bigint; r1 bigint; r2 bigint; r3 bigint; rc bigint; l bigint;
  h1 text := encode(sha256('robo156-1'::bytea), 'hex');
  h2 text := encode(sha256('robo156-2'::bytea), 'hex');
  h6 text := encode(sha256('robo156-6'::bytea), 'hex');
  h7 text := encode(sha256('robo156-7'::bytea), 'hex');
  h8 text := encode(sha256('robo156-8'::bytea), 'hex');
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 156.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Rodada nova inventada do teste 156.', 'teste', 'RXSync', false) RETURNING id INTO v;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'exemplo', 'em_andamento', 'Orçamento inventado do teste 156.', 'teste', 'Jean', false) RETURNING id INTO ou;

  -- 1. A marca sai. Dois contatos da mesma pessoa (A na rodada antiga, B na nova), a relação ainda em A.
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h1, 'Clínica Inventada 156', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id INTO ps;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (pr, 'empresa', 'Clínica Inventada 156', '5548988' || '156001', h1, 'pesquisa', 'teste', 'teste', false, 'respondeu', ps)
  RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (v, 'empresa', 'Clínica Inventada 156', '5548988' || '156001', h1, 'pesquisa', 'teste', 'teste', true, 'respondeu', ps)
  RETURNING id INTO kb;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em, retorno_base_em, etapa, aberta)
  VALUES (ps, ml.tipo_do_contato(kb), ka, now() + interval '1 day', now(), 'interessado', true) RETURNING id INTO rel;
  ASSERT ml.marcar_so_robo(kb), 'a marca em B';
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NOT NULL AND retorno_em IS NULL FROM ml.relacoes WHERE id = rel), 'o robô não parou a relação';
  ASSERT ml.so_robo_na_pessoa(ka), 'a pessoa não ficou marcada';
  -- Uma pessoa de verdade responde em A: a marca sai de B também, e o retorno volta, com data.
  ASSERT ml.desmarcar_so_robo(ka), 'a marca não saiu';
  ASSERT NOT ml.so_robo_na_pessoa(ka) AND NOT ml.so_robo_na_pessoa(kb), 'a marca ficou em algum contato da pessoa';
  ASSERT (SELECT NOT retornos_parados AND parados_por_robo_em IS NULL AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = rel),
         'o retorno não voltou: ' || (SELECT row_to_json(r)::text FROM ml.relacoes r WHERE id = rel);
  ASSERT (SELECT robo_seguidas FROM ml.contatos WHERE id = kb) = 1 AND (SELECT robo_seguidas FROM ml.contatos WHERE id = ka) = 0,
         'a contagem: só a do contato que respondeu volta a 0';
  ASSERT NOT ml.desmarcar_so_robo(ka), 'a segunda vez voltou true';
  -- O que o Jean parou não volta com a pessoa.
  UPDATE ml.relacoes SET retornos_parados = true, retorno_em = NULL WHERE id = rel;
  PERFORM ml.marcar_so_robo(kb);
  ASSERT (SELECT parados_por_robo_em IS NULL FROM ml.relacoes WHERE id = rel), 'a relação parada pelo Jean ganhou a marca do robô';
  PERFORM ml.desmarcar_so_robo(kb);
  ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = rel), 'o que o Jean parou voltou';
  -- O robô primeiro, depois o Jean pede para parar (o comando do CRM grava na linha do tempo): a pessoa não desfaz.
  UPDATE ml.relacoes SET retornos_parados = false, retorno_em = now() + interval '1 day' WHERE id = rel;
  PERFORM ml.marcar_so_robo(kb);
  ASSERT (SELECT parados_por_robo_em IS NOT NULL FROM ml.relacoes WHERE id = rel), 'o robô não marcou de novo';
  -- O comando de verdade (DEC-385): a marca do Jean fica na relação, não numa frase.
  ASSERT (ml.comando_atualizar_crm(jsonb_build_object('acao', 'parar_retornos', 'pessoa_id', ps))->>'ok')::boolean, 'o parar do Jean não entrou';
  PERFORM ml.desmarcar_so_robo(ka);
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NULL FROM ml.relacoes WHERE id = rel), 'a pessoa desfez o parar do Jean depois do robô';

  -- 2. O robô seguido, numa missão do Jean (vale em qualquer missão).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (ou, 'empresa', 'Fornecedor Inventado 156', '5548988' || '156002', h2, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Menu inventado: digite 1 para agendar, 2 para falar com a recepção.', 'texto', 'recebida', now() - interval '10 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k2, h2, 'saida', 'Resposta inventada um.', 'texto', 'na_fila', now() - interval '9 minutes') RETURNING id INTO r1;
  PERFORM ml.marcar_so_robo(k2);
  -- A mesma mensagem respondida de novo (o 22, o 05) não conta duas vezes.
  PERFORM ml.marcar_so_robo(k2);
  ASSERT (SELECT robo_seguidas FROM ml.contatos WHERE id = k2) = 1, 'a mesma mensagem contou duas vezes';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = r1), 'a resposta à primeira automática não saiu';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Menu inventado: digite 1 para agendar, 2 para falar com a recepção.', 'texto', 'recebida', now() - interval '1 minute') RETURNING id INTO e1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k2, h2, 'saida', 'Resposta inventada dois.', 'texto', 'na_fila') RETURNING id INTO r2;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (ou, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  VALUES (k2, h2, l, 'saida', 'Recado inventado do Jean.', 'texto', 'na_fila') RETURNING id INTO rc;
  PERFORM ml.marcar_so_robo(k2);
  ASSERT (SELECT robo_seguidas FROM ml.contatos WHERE id = k2) = 2, 'a contagem não chegou a 2';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'robo_seguido' FROM ml.mensagens WHERE id = r2), 'a resposta à segunda automática saiu';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = r1), 'mexeu na resposta de antes';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = rc), 'o recado do Jean não sai';
  -- Uma pessoa responde: a conversa volta ao normal.
  PERFORM ml.desmarcar_so_robo(k2);
  ASSERT (SELECT robo_seguidas = 0 AND so_robo_em IS NULL FROM ml.contatos WHERE id = k2), 'a conversa não voltou ao normal';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k2, h2, 'saida', 'Resposta inventada três.', 'texto', 'na_fila') RETURNING id INTO r3;
  PERFORM ml.marcar_so_robo(k2);
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = r3), 'a primeira automática depois da pessoa já cortou a resposta';

  -- 3. O "não incomodar": quem só respondeu robô, por número e pela pessoa, em qualquer negócio.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 156b', '5548988' || '156006', h6, 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO k6;
  ASSERT NOT ml.nao_incomodar(h6, 'avx'), 'já nasceu no não incomodar';
  PERFORM ml.marcar_so_robo(k6);
  ASSERT ml.nao_incomodar(h6, 'avx') AND ml.nao_incomodar(h6, 'rxsync') AND ml.nao_incomodar(h6, NULL), 'o robô não entrou no não incomodar';
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h7, 'Clínica Inventada 156c', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id INTO ps7;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (pr, 'empresa', 'Clínica Inventada 156c', '5548988' || '156008', h8, 'pesquisa', 'teste', 'teste', true, 'contatado', ps7)
  RETURNING id INTO k8;
  -- A mesma pessoa com outro número (DEC-356): o contato fica na ficha da pessoa.
  UPDATE ml.contatos SET pessoa_id = ps7 WHERE id = k8;
  ASSERT NOT ml.nao_incomodar(h7, 'avx'), 'a pessoa já nasceu no não incomodar';
  PERFORM ml.marcar_so_robo(k8);
  ASSERT ml.nao_incomodar(h7, 'avx'), 'o outro número da pessoa não entrou no não incomodar';
  PERFORM ml.desmarcar_so_robo(k6);
  ASSERT NOT ml.nao_incomodar(h6, 'avx'), 'a pessoa de verdade ficou no não incomodar';
  -- A missão do Jean continua fora da regra (DEC-342): o criar missão lê a ml.no_crm_recente, sempre falsa.
  PERFORM ml.marcar_so_robo(k6);
  ASSERT NOT ml.no_crm_recente(h6, 'rxsync'), 'a missão do Jean ficou presa ao robô';
END
$t$;
ROLLBACK;
