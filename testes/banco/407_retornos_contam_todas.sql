-- Teste do sql/407 (DEC-668; travas 52 e 165): o recado e o texto aprovado contam como contato, nunca mais de 3 sem resposta, e com o link ou a conta vale o
-- 1º, 3º e 7º dia da Política. Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.rel(p text, p_dias integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint; h text := encode(sha256(('ret407' || p)::bytea), 'hex'); q timestamptz := now() - make_interval(days => p_dias);
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa ' || p, '5500902' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), h, 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, h, 'entrada', 'oi, me conta mais', 'recebida', q);
  SELECT x.id INTO r FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k AND x.tipo = 'venda_rxsync';
  IF r IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', 'lead', id FROM ml.contatos WHERE id = k RETURNING id INTO r; END IF;
  UPDATE ml.relacoes SET etapa = 'lead', aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0, ultimo_retorno_em = NULL, ultima_resposta_em = q, retorno_base_em = q WHERE id = r;
  PERFORM pg_temp.sai(r, p_dias, 'resposta'); RETURN r;
END $$;
-- Uma mensagem dela que saiu há tantos dias: a resposta, o recado do Jean, o retorno ou o texto aprovado.
CREATE FUNCTION pg_temp.sai(p_r bigint, p_dias integer, p_tipo text, p_texto text DEFAULT 'Oi (inventado)') RETURNS void LANGUAGE plpgsql AS $$
DECLARE k ml.contatos; l bigint; q timestamptz := now() - make_interval(days => p_dias) + interval '1 minute';
BEGIN
  SELECT c.* INTO k FROM ml.contatos c JOIN ml.relacoes r ON r.contato_id = c.id WHERE r.id = p_r;
  IF p_tipo = 'recado' THEN INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', true) RETURNING id INTO l; END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em, enviada_em, retorno, iniciativa)
  VALUES (k.id, k.numero_hmac, l, 'saida', p_texto, 'enviada', q, q, p_tipo = 'retorno', CASE WHEN p_tipo = 'aprovado' THEN 'retomada' END);
  UPDATE ml.relacoes SET retorno_base_em = CASE WHEN p_tipo = 'retorno' THEN ml.relacoes.retorno_base_em ELSE q END, aberta = true, fim = NULL,
    ultima_resposta_em = (SELECT max(criada_em) FROM ml.mensagens WHERE contato_id = k.id AND direcao = 'entrada') WHERE id = p_r;
END $$;
DO $t$
DECLARE r bigint; v timestamptz; base timestamptz;
BEGIN
  -- Só a resposta dela: nada conta ainda.
  r := pg_temp.rel('so a resposta', 20); ASSERT ml.iniciativas_sem_resposta(r) = 0 AND ml.retornos_maximos(r) = 3, 'a resposta contou: ' || ml.iniciativas_sem_resposta(r);
  -- O caso que deu origem: dois recados e um retorno, o próximo seria o 4º.
  r := pg_temp.rel('dois recados', 20); PERFORM pg_temp.sai(r, 18, 'recado'); ASSERT ml.iniciativas_sem_resposta(r) = 1, 'o 1º recado';
  PERFORM pg_temp.sai(r, 14, 'recado'); UPDATE ml.relacoes SET retornos_feitos = 0 WHERE id = r; ASSERT ml.retornos_maximos(r) = 1, 'sobra um: ' || ml.retornos_maximos(r);
  PERFORM pg_temp.sai(r, 8, 'retorno'); UPDATE ml.relacoes SET retornos_feitos = 1, ultimo_retorno_em = now() - interval '8 days', retorno_em = now() - interval '1 minute', retornos_parados = false WHERE id = r;
  ASSERT ml.iniciativas_sem_resposta(r) = 3 AND ml.retornos_maximos(r) = 1 AND NOT ml.retorno_vale(r), 'sairia a 4ª: ' || ml.iniciativas_sem_resposta(r);
  -- O texto aprovado também conta, e dois balões no mesmo dia são um contato só.
  r := pg_temp.rel('aprovado', 20); PERFORM pg_temp.sai(r, 18, 'aprovado'); PERFORM pg_temp.sai(r, 18, 'aprovado'); ASSERT ml.iniciativas_sem_resposta(r) = 1, 'os balões';
  -- A data que o Jean marcou vale mais.
  r := pg_temp.rel('marcada', 20); PERFORM pg_temp.sai(r, 18, 'recado'); PERFORM pg_temp.sai(r, 14, 'recado'); PERFORM pg_temp.sai(r, 10, 'recado'); UPDATE ml.relacoes SET retornos_feitos = 0 WHERE id = r;
  ASSERT ml.retornos_maximos(r) = 0, 'três recados e ainda sairia'; UPDATE ml.relacoes SET retorno_marcado_em = now(), retorno_marcado_no = now() WHERE id = r; ASSERT ml.retornos_maximos(r) = 3, 'passou por cima do Jean';
  -- A ordem de voltar os retornos recomeça a conta.
  UPDATE ml.relacoes SET retorno_marcado_em = NULL WHERE id = r; INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) SELECT pessoa_id, id, 'jean', 'jean_contou', 'Jean: os retornos voltam' FROM ml.relacoes WHERE id = r;
  ASSERT ml.iniciativas_sem_resposta(r) = 0, 'a ordem do Jean não recomeçou a conta';
  -- Com o link do teste: 1º, 3º e 7º dia, e nada depois.
  r := pg_temp.rel('link', 0); PERFORM pg_temp.sai(r, 0, 'resposta', (SELECT 'O link: ' || (fatos->>'link_teste') FROM ml.conhecimento WHERE marca = 'rxsync')); UPDATE ml.relacoes SET retornos_feitos = 0, retornos_parados = false WHERE id = r;
  ASSERT ml.tem_dia_prometido(r), 'não viu o link'; base := ml.conta_os_dias_de(r); v := ml.agendar_retorno(r);
  ASSERT v <= ml.dia_de_retorno(base + interval '1 day 2 minutes') AND v >= ml.dia_de_retorno(base + interval '1 day'), 'o 1º dia: ' || v;
  r := pg_temp.rel('link velho', 20); PERFORM pg_temp.sai(r, 20, 'resposta', (SELECT 'O link: ' || (fatos->>'link_teste') FROM ml.conhecimento WHERE marca = 'rxsync')); UPDATE ml.relacoes SET retornos_feitos = 0 WHERE id = r;
  ASSERT ml.retornos_maximos(r) = 0, 'depois do 7º dia ainda sairia';
  -- O dia combinado com a clínica sobrevive ao 7º dia: o que a pessoa deu, o que a Maria disse, a volta do recesso e a data do Jean. Passados 7 dias dele, acabou.
  UPDATE ml.relacoes SET volta_em = current_date WHERE id = r; ASSERT ml.retornos_maximos(r) = 3, 'o dia que a pessoa deu se perdeu'; UPDATE ml.relacoes SET volta_em = NULL WHERE id = r;
  UPDATE ml.relacoes SET retorno_marcado_em = now(), retorno_marcado_no = now() WHERE id = r; ASSERT ml.retornos_maximos(r) = 3, 'a data do Jean se perdeu'; UPDATE ml.relacoes SET retorno_marcado_em = NULL WHERE id = r;
  PERFORM pg_temp.sai(r, 20, 'resposta', 'Combinado, volto a falar com vocês no dia ' || to_char(now() - interval '1 day', 'DD/MM')); UPDATE ml.relacoes SET retornos_feitos = 0 WHERE id = r; ASSERT ml.retornos_maximos(r) = 3, 'o dia que a Maria disse se perdeu';
  DELETE FROM ml.mensagens WHERE texto LIKE 'Combinado, volto%'; ASSERT ml.retornos_maximos(r) = 0, 'o controle';
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto, quando) SELECT pessoa_id, id, 'ela', 'retorno', 'A clínica está fechada: o retorno espera até ' || to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'DD/MM'), now() - interval '17 days' FROM ml.relacoes WHERE id = r;
  ASSERT ml.retornos_maximos(r) = 3 AND (ml.dia_combinado(r) AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date, 'a volta do recesso se perdeu: ' || ml.dia_combinado(r);
  UPDATE ml.atividades SET quando = now() - interval '18 days', texto = 'A clínica está fechada: o retorno espera até ' || to_char(now() - interval '12 days', 'DD/MM') WHERE relacao_id = r AND texto LIKE 'A clínica está fechada%';
  ASSERT ml.retornos_maximos(r) = 0, 'sairia 12 dias depois da volta';
  -- O texto do link também para no 3º contato.
  r := pg_temp.rel('texto do link', 9); PERFORM pg_temp.sai(r, 8, 'recado'); PERFORM pg_temp.sai(r, 6, 'recado'); ASSERT ml.para_o_retorno_fixo((SELECT contato_id FROM ml.relacoes WHERE id = r), 'link_7_dia') IS NULL, 'parou antes do 3º';
  PERFORM pg_temp.sai(r, 4, 'recado'); ASSERT ml.para_o_retorno_fixo((SELECT contato_id FROM ml.relacoes WHERE id = r), 'link_7_dia') = 'prazo', 'o texto aprovado seria o 4º';
  -- A resposta da pessoa zera.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT c.id, c.numero_hmac, 'entrada', 'oi, voltei', 'recebida' FROM ml.contatos c JOIN ml.relacoes x ON x.contato_id = c.id WHERE x.id = r;
  ASSERT ml.iniciativas_sem_resposta(r) = 0, 'a resposta não zerou';
END
$t$;
ROLLBACK;
