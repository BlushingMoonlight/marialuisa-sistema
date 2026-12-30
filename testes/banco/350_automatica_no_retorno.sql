-- Teste: a resposta automática no meio do retorno não é resposta de gente (sql/350, DEC-612, travas 52 e 129). Dados inventados.
--   1. O resto do retorno sai, a IA fica calada, e o próximo retorno continua marcado, sem a conta voltar a zero.
--   2. A pessoa no meio tira o resto, como sempre; na dúvida também, mas o próximo retorno fica.
--   3. A iniciativa dela, o recado do Jean e a resposta comum; e quem só um robô respondeu continua sem retorno (DEC-370).
--   4. O "voltar os retornos" do Jean solta o só robô, menos quem pediu para sair, a lista e o número da assistente.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT false $$;
CREATE OR REPLACE FUNCTION ml.hoje_tem_retorno() RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
-- A hora em que o teste roda não muda o resultado: a janela do retorno tem os testes dela.
CREATE OR REPLACE FUNCTION ml.dentro_da_janela(p_janela jsonb, p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT true $$;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('aut350' || p)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.k(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ml.contatos WHERE numero_hmac = pg_temp.h(p) $$;
CREATE FUNCTION pg_temp.r(p text) RETURNS ml.relacoes LANGUAGE sql AS $$ SELECT r.* FROM ml.relacoes r JOIN ml.contatos c ON c.pessoa_id = r.pessoa_id WHERE c.id = pg_temp.k(p) AND r.tipo = 'venda_rxsync' $$;
-- Um lead que conversou com ela há 9 dias (p_quem: o que chegou naquele dia).
CREATE FUNCTION pg_temp.lead(p text, p_quem text DEFAULT 'oi, me conta mais') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa Inventada ' || p, '5500901' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), 'site', 'inventado', 'base (teste)', 'respondeu', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Oi (inventado)', 'enviada', now() - interval '9 days 2 hours', now() - interval '9 days 2 hours');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, pg_temp.h(p), 'entrada', p_quem, 'recebida', now() - interval '9 days 1 hour');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Te conto sim (inventado)', 'enviada', now() - interval '9 days', now() - interval '9 days');
  r := (pg_temp.r(p)).id;
  IF r IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', 'lead', id FROM ml.contatos WHERE id = k RETURNING id INTO r; END IF;
  UPDATE ml.relacoes SET etapa = 'lead', aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0, ultimo_retorno_em = NULL,
    ultima_resposta_em = now() - interval '9 days 1 hour', retorno_base_em = now() - interval '9 days', retorno_em = now() - interval '1 minute' WHERE id = r;
  RETURN r;
END $$;
-- O retorno em três balões, com o primeiro saído há p_seg segundos.
CREATE FUNCTION pg_temp.retorno(p text, p_seg integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE c jsonb; a bigint;
BEGIN
  -- Os dos outros contatos foram ontem: o limite de 10 por dia não é o que se testa aqui.
  UPDATE ml.mensagens SET criada_em = criada_em - interval '1 day' WHERE retorno AND direcao = 'saida' AND contato_id <> pg_temp.k(p);
  c := ml.gravar_retorno((pg_temp.r(p)).id, E'Oi, bom dia! Aqui é a Maria\n\nSobre a assistente, o teste só conta de quando ela entra no ar\n\nQuando quiser começar, é só me chamar');
  a := (c->>'na_fila')::bigint; ASSERT a IS NOT NULL, 'o retorno não foi à fila: ' || c::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a) = 2, 'não são três balões';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - make_interval(secs => p_seg) WHERE id = a;
  RETURN a;
END $$;
-- O que chega, p_seg segundos atrás, pelo caminho de verdade.
CREATE FUNCTION pg_temp.chega(p text, p_texto text, p_seg integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE e bigint;
BEGIN
  e := (ml.receber_mensagem(pg_temp.h(p), pg_temp.h(p), false, p_texto, 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - make_interval(secs => p_seg) WHERE id = e;
  -- O "Quem responde" do 21, antes de chamar a IA.
  IF (ml.quem_responde(e)->>'responder')::boolean THEN PERFORM ml.tirar_respostas_na_fila(pg_temp.k(p)); END IF;
  RETURN e;
END $$;
-- A fila, até acabar, com o tempo de escrever passado entre os balões.
CREATE FUNCTION pg_temp.fila(p text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE f record; n integer;
BEGIN
  FOR n IN 1 .. 4 LOOP
    UPDATE ml.mensagens SET tentou_em = NULL, sai_depois_de = NULL WHERE contato_id = pg_temp.k(p) AND estado = 'na_fila';
    SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = pg_temp.k(p) AND x.acao = 'enviar';
    EXIT WHEN f.mensagem_id IS NULL;
    PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
    UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE id = f.mensagem_id;
  END LOOP;
END $$;
DO $t$
DECLARE r bigint; k bigint; a bigint; e bigint; c jsonb; x ml.relacoes; i integer; t text; caso text; l bigint; n integer;
  -- A ausência com o nome da empresa e o horário: tem o texto pronto e sobra texto.
  ausencia text := 'CLÍNICA INVENTADA agradece imensamente o seu contato. Sua saúde é muito importante para nós! No momento, não estamos disponíveis para atendimento, mas nossa equipe estará pronta para ajudar você nos seguintes horários: de segunda a sexta, das 8h às 12h e das 14h às 17h. Ficaremos felizes em atender você!';
  menu text := 'Olá! Seja bem-vindo à Clínica Inventada. Para agendar, digite 1. Para falar com a recepção, digite 2.';
BEGIN
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual inventado', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  -- ---------- 1. A automática, 4 segundos depois do primeiro balão ----------
  FOREACH t IN ARRAY ARRAY[ausencia, menu] LOOP
    caso := 'ana' || length(t); PERFORM pg_temp.lead(caso); k := pg_temp.k(caso); a := pg_temp.retorno(caso, 50); e := pg_temp.chega(caso, t, 46);
    ASSERT ml.automatica_da_abertura(e), 'a automática no retorno não foi vista: ' || t;
    -- A IA lê antes ou depois dos balões: dá no mesmo.
    IF t = ausencia THEN ASSERT (ml.calar_resposta_automatica(e, k, false)->>'calar')::boolean, 'não calou'; PERFORM pg_temp.fila(caso);
    ELSE PERFORM pg_temp.fila(caso); ASSERT (ml.calar_resposta_automatica(e, k, false)->>'calar')::boolean, 'não calou'; END IF;
    ASSERT (SELECT count(*) FROM ml.mensagens WHERE (id = a OR parte_de = a) AND estado = 'enviada') = 3, 'o resto do retorno se perdeu: '
      || (SELECT string_agg(estado || '/' || COALESCE(motivo, '-'), ' ' ORDER BY id) FROM ml.mensagens WHERE id = a OR parte_de = a);
    x := pg_temp.r(caso);
    ASSERT NOT x.retornos_parados AND x.parados_por_robo_em IS NULL AND x.aberta, 'a automática parou os retornos';
    ASSERT x.retornos_feitos = 1 AND x.ultimo_retorno_em IS NOT NULL, 'a automática zerou a conta: ' || x.retornos_feitos;
    ASSERT x.retorno_em > now() + interval '2 days', 'sem o próximo, ou na hora: ' || COALESCE(x.retorno_em::text, 'nulo');
    ASSERT x.ultima_resposta_em < now() - interval '9 days', 'a automática contou como resposta';
    ASSERT (SELECT so_robo_em IS NULL AND estado = 'respondeu' FROM ml.contatos WHERE id = k), 'quem já conversou virou só robô';
    ASSERT (SELECT automatica IS NOT NULL FROM ml.mensagens WHERE id = e), 'a entrada ficou sem a marca';
  END LOOP;
  -- A cada retorno, a mesma automática: a conta anda e chega ao fim, nunca recomeça.
  FOR i IN 2 .. 3 LOOP
    UPDATE ml.mensagens SET criada_em = criada_em - interval '7 days', enviada_em = enviada_em - interval '7 days' WHERE contato_id = k;
    UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = x.id;
    PERFORM pg_temp.retorno(caso, 50); e := pg_temp.chega(caso, t, 46); PERFORM ml.calar_resposta_automatica(e, k, false);
    ASSERT (pg_temp.r(caso)).retornos_feitos = i, 'a conta no ' || i || 'º: ' || (pg_temp.r(caso)).retornos_feitos;
    PERFORM pg_temp.fila(caso);
  END LOOP;
  -- Depois, a pessoa escreve: conta de novo do zero.
  PERFORM pg_temp.chega(caso, 'oi, voltei', 0); ASSERT (pg_temp.r(caso)).retornos_feitos = 0, 'a pessoa não zerou a conta';
  -- O Jean que recomeçou a conta depois da última palavra da pessoa: vale o que veio depois dele.
  r := pg_temp.lead('jean'); k := pg_temp.k('jean');
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto, quando) SELECT pessoa_id, r, 'ela', 'retorno', 'Retorno 3 enviado', now() - interval '3 days' FROM ml.contatos WHERE id = k;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto, quando) SELECT pessoa_id, r, 'jean', 'jean_contou', 'O Jean contou: lead', now() - interval '1 day' FROM ml.contatos WHERE id = k;
  PERFORM pg_temp.retorno('jean', 50); e := pg_temp.chega('jean', ausencia, 46); PERFORM ml.calar_resposta_automatica(e, k, false);
  ASSERT (pg_temp.r('jean')).retornos_feitos = 1, 'contou os retornos de antes da ordem do Jean';

  -- ---------- 2. A pessoa no meio, e a dúvida ----------
  FOREACH t IN ARRAY ARRAY['Oi', 'Oi Maria, pode falar', 'Olá Maria, a gente já usa um sistema aqui na clínica que responde de noite', 'Obrigada pelo contato, mas já usamos outro programa no atendimento da clínica'] LOOP
    caso := 'bia' || length(t); PERFORM pg_temp.lead(caso); a := pg_temp.retorno(caso, 50); e := pg_temp.chega(caso, t, 46);
    ASSERT NOT ml.automatica_da_abertura(e), 'a pessoa contou como automática: ' || t;
    ASSERT (ml.quem_responde(e)->>'responder')::boolean, 'a IA não respondeu à pessoa'; PERFORM pg_temp.fila(caso);
    ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a AND estado = 'enviada') = 0, 'o balão saiu por cima da pessoa: ' || t;
  END LOOP;
  -- O texto com cara de pronto que uma pessoa teve tempo de escrever: o resto não sai. Com o sinal de pessoa, a IA responde; sem ele, o próximo fica.
  t := 'Oi Maria, no momento não estamos disponíveis, a doutora viajou e volta na outra semana';
  r := pg_temp.lead('duvida'); k := pg_temp.k('duvida'); a := pg_temp.retorno('duvida', 100); e := pg_temp.chega('duvida', t, 55);
  ASSERT ml.resposta_automatica(t) IS NOT NULL AND NOT ml.automatica_da_abertura(e), 'o cenário da dúvida mudou'; PERFORM pg_temp.fila('duvida');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a AND estado = 'descartada') = 2, 'na dúvida, o balão saiu';
  ASSERT NOT (ml.calar_resposta_automatica(e, k, true)->>'calar')::boolean, 'calou a pessoa';
  ASSERT (ml.calar_resposta_automatica(e, k, false)->>'calar')::boolean, 'o cenário da dúvida mudou (a IA)'; x := pg_temp.r('duvida');
  ASSERT NOT x.retornos_parados AND x.retorno_em > now() + interval '2 days', 'na dúvida, ficou sem o próximo passo';
  -- A IA leu a automática como pessoa e respondeu, ou o Jean escreveu à mão: o resto do retorno não sai por cima.
  FOREACH caso IN ARRAY ARRAY['ia', 'aparelho'] LOOP
    PERFORM pg_temp.lead(caso); k := pg_temp.k(caso); a := pg_temp.retorno(caso, 50); e := pg_temp.chega(caso, ausencia, 46);
    ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a AND estado = 'na_fila') = 2, 'o controle: o resto já tinha saído da fila';
    IF caso = 'ia' THEN PERFORM ml.tirar_respostas_na_fila(k); PERFORM ml.enfileirar_resposta(k, 'Combinado, obrigada (inventado)', 'texto');
    ELSE ASSERT (ml.jean_escreveu_do_aparelho(pg_temp.h(caso), NULL, 'EVO350', 'Oi, sou da equipe (inventado)')->>'ok')::boolean, 'o do aparelho não entrou'; END IF;
    PERFORM pg_temp.fila(caso); ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a AND estado = 'descartada') = 2, 'o resto saiu por cima: ' || caso;
  END LOOP;
  -- O robô que só a IA viu (sem texto conhecido), a quem já conversou: o próximo também fica.
  r := pg_temp.lead('iaviu'); k := pg_temp.k('iaviu'); PERFORM pg_temp.retorno('iaviu', 200); e := pg_temp.chega('iaviu', 'protocolo 000 aberto', 60);
  ASSERT NOT ml.marcar_so_robo(k, false), 'disse que marcou'; x := pg_temp.r('iaviu'); ASSERT NOT x.retornos_parados AND x.retornos_feitos = 1 AND x.retorno_em > now(), 'o robô que a IA viu parou os retornos';

  -- B1: esse mesmo robô, retorno após retorno: a conta chega ao limite, nunca recomeça.
  FOR i IN 2 .. 3 LOOP
    UPDATE ml.mensagens SET criada_em = criada_em - interval '7 days', enviada_em = enviada_em - interval '7 days' WHERE contato_id = k;
    UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k AND estado = 'na_fila';
    UPDATE ml.atividades SET quando = quando - interval '7 days' WHERE relacao_id = r;
    UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r;
    PERFORM pg_temp.retorno('iaviu', 200); e := pg_temp.chega('iaviu', 'protocolo 000' || i || ' aberto', 60); PERFORM ml.marcar_so_robo(k, false);
    ASSERT (pg_temp.r('iaviu')).retornos_feitos = i, 'o robô que só a IA vê recomeçou a conta: ' || (pg_temp.r('iaviu')).retornos_feitos || ' no ' || i || 'º';
  END LOOP;
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k AND estado = 'na_fila'; UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r;
  ASSERT (SELECT array_agg(f.acao) = '{fim}' FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = r), 'saiu um 4º retorno ao robô';
  -- B2: quem já estava escrevendo quando o balão chegou, e a chama pelo nome, é pessoa: o resto não sai, e a IA responde.
  FOREACH t IN ARRAY ARRAY['Bom dia Maria, consegui falar com a doutora, ela atende hoje as 14h', 'Oi MARIA! hoje não estamos atendendo, a doutora volta amanhã às 9h'] LOOP
    caso := 'nome' || length(t); PERFORM pg_temp.lead(caso); a := pg_temp.retorno(caso, 50); e := pg_temp.chega(caso, t, 46);
    ASSERT ml.rapido_demais(t, 4) AND NOT ml.automatica_da_abertura(e), 'quem já estava escrevendo contou como robô: ' || t;
    PERFORM pg_temp.fila(caso); ASSERT (SELECT count(*) FROM ml.mensagens WHERE parte_de = a AND estado = 'enviada') = 0, 'o balão saiu por cima: ' || t;
    IF ml.resposta_automatica(t) IS NULL THEN ASSERT NOT (ml.calar_resposta_automatica(e, pg_temp.k(caso), false)->>'calar')::boolean, 'calou a pessoa: ' || t; END IF;
  END LOOP;

  -- ---------- 3. O resto dela ----------
  -- A iniciativa dela em balões (a retomada, a cobrança): como o retorno. A resposta comum: como antes.
  FOREACH caso IN ARRAY ARRAY['retomada', 'comum', 'recado'] LOOP
    PERFORM pg_temp.lead(caso); k := pg_temp.k(caso); l := NULL; UPDATE ml.relacoes SET retorno_em = now() + interval '2 days' WHERE id = (pg_temp.r(caso)).id;
    IF caso = 'recado' THEN INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (ml.missao_permanente('rxsync'), 'recado', true, now()) RETURNING id INTO l; END IF;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em, iniciativa) VALUES (k, pg_temp.h(caso), l, 'saida', 'Oi, bom dia! (inventado)', 'texto', 'enviada', now() - interval '50 seconds', CASE caso WHEN 'retomada' THEN 'retomada' END) RETURNING id INTO a;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, iniciativa) VALUES (k, pg_temp.h(caso), l, 'saida', 'O segundo balão (inventado)', 'texto', 'na_fila', a, CASE caso WHEN 'retomada' THEN 'retomada' END) RETURNING id INTO i;
    e := pg_temp.chega(caso, ausencia, 46);
    ASSERT ml.parte_pode_sair(i) IS NOT DISTINCT FROM CASE caso WHEN 'comum' THEN 'respondeu_a_primeira' END, caso || ': ' || COALESCE(ml.parte_pode_sair(i), 'sai');
    ASSERT (ml.calar_resposta_automatica(e, k, false)->>'calar')::boolean, 'não calou: ' || caso; x := pg_temp.r(caso);
    ASSERT NOT x.retornos_parados AND x.retorno_em > now() AND x.retornos_feitos = 0, 'a automática parou os retornos: ' || caso;
  END LOOP;
  -- Quem só um robô respondeu, antes e agora: nenhum retorno (DEC-370).
  r := pg_temp.lead('robo', ausencia); k := pg_temp.k('robo'); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE contato_id = k AND direcao = 'entrada';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, pg_temp.h('robo'), 'saida', 'Oi de novo (inventado)', 'enviada', now() - interval '50 seconds');
  e := pg_temp.chega('robo', ausencia, 46); PERFORM ml.calar_resposta_automatica(e, k, false); x := pg_temp.r('robo');
  ASSERT x.retornos_parados AND x.retorno_em IS NULL AND (SELECT so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o só robô ganhou retorno';

  -- ---------- 4. O "voltar os retornos" do Jean solta quem estava como só robô, e nada sai na hora ----------
  FOREACH caso IN ARRAY ARRAY['volta', 'saiu', 'bloqueado', 'lista', 'assistente'] LOOP
    r := pg_temp.lead(caso); k := pg_temp.k(caso); UPDATE ml.contatos SET so_robo_em = now(), robo_seguidas = 2 WHERE id = k;
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now(), retorno_em = NULL, retornos_feitos = 3 WHERE id = r;
    CASE caso WHEN 'saiu' THEN UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
      WHEN 'bloqueado' THEN INSERT INTO ml.bloqueios (numero_hmac) VALUES (pg_temp.h(caso));
      WHEN 'lista' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h(caso), '0000');
      WHEN 'assistente' THEN UPDATE ml.contatos SET numero_da_assistente_em = now() WHERE id = k; ELSE NULL; END CASE;
    c := ml.comando_atualizar_crm(jsonb_build_object('acao', 'voltar_retornos', 'pessoa_id', (SELECT pessoa_id::text FROM ml.contatos WHERE id = k)));
    ASSERT ml.so_robo_na_pessoa(k) = (caso <> 'volta'), 'o voltar: ' || caso || ' ' || c::text;
    IF caso = 'volta' THEN x := pg_temp.r(caso); ASSERT (c->>'ok')::boolean AND NOT x.retornos_parados AND x.retornos_feitos = 0 AND x.retorno_em > now() + interval '1 day', 'não soltou, ou sai na hora: ' || COALESCE(x.retorno_em::text, 'nulo');
      UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT ml.retorno_vale(r), 'solto, mas o retorno não sairia'; END IF;
    ASSERT caso = 'volta' OR NOT ml.retorno_vale(r), 'soltou: ' || caso;
  END LOOP;
END
$t$;
ROLLBACK;
