-- Teste: o cartão em que só um robô respondeu fecha sozinho, e o "não" fecha o lead da RXSync na hora (sql/346, DEC-607, travas 52 e 150). Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.rel(p text, p_etapa text, p_marca text DEFAULT 'rxsync', p_robo boolean DEFAULT true) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint; r bigint; h text := encode(sha256(('fecha346' || p)::bytea), 'hex'); t text := 'venda_' || p_marca;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente(p_marca), 'pessoa', 'Clínica ' || p, '5500902' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), h, 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k, h, 'saida', 'Oi (inventado)', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'Digite 1 para agendar', 'recebida');
  SELECT x.id INTO r FROM ml.relacoes x JOIN ml.contatos c ON c.pessoa_id = x.pessoa_id WHERE c.id = k AND x.tipo = t;
  IF r IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, ultima_resposta_em) SELECT pessoa_id, t, p_etapa, id, now() FROM ml.contatos WHERE id = k RETURNING id INTO r; END IF;
  UPDATE ml.relacoes SET etapa = p_etapa, aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 0 WHERE id = r;
  IF p_robo THEN PERFORM ml.marcar_so_robo(k); END IF;
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  -- A conversa parou há 20 dias.
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '20 days' WHERE id = r;
  RETURN r;
END $$;
CREATE FUNCTION pg_temp.k(r bigint) RETURNS bigint LANGUAGE sql AS $$ SELECT contato_id FROM ml.relacoes WHERE id = r $$;
CREATE FUNCTION pg_temp.pronto(r bigint) RETURNS boolean LANGUAGE sql AS $$ SELECT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(0) x WHERE x.relacao_id = r AND x.acao = 'fim') $$;
-- A resposta de antes já saiu, e a pessoa escreve de novo, um pouco depois.
CREATE FUNCTION pg_temp.escreve(r bigint, p_texto text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE e bigint;
BEGIN
  UPDATE ml.mensagens SET criada_em = criada_em - interval '1 hour', enviada_em = CASE WHEN direcao = 'saida' THEN COALESCE(enviada_em, now()) - interval '1 hour' END,
    estado = CASE WHEN direcao = 'saida' AND estado = 'na_fila' THEN 'enviada' ELSE estado END WHERE contato_id = pg_temp.k(r);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', p_texto, 'recebida' FROM ml.contatos WHERE id = pg_temp.k(r) RETURNING id INTO e;
  RETURN e;
END $$;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'rxsync.crm_procurados');
SELECT ml.missao_permanente('rxsync'), ml.missao_permanente('avx');
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id IN (ml.missao_permanente('rxsync'), ml.missao_permanente('avx'));
DO $t$
DECLARE r bigint; q bigint; n integer; m bigint; pid bigint; j jsonb; total integer := 0; v_avisos integer; rodadas integer := 0; ids bigint[] := '{}'; e bigint; caso record;
BEGIN
  -- 1. O robô: fecha no prazo, com o motivo, sem mandar nada.
  r := pg_temp.rel('a', 'conversando');
  ASSERT (SELECT retornos_parados AND parados_por_robo_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'o robô não parou os retornos';
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '4 days' WHERE id = r;
  ASSERT NOT pg_temp.pronto(r) AND NOT (ml.fim_dos_retornos(r)->>'ok')::boolean, 'fechou antes do prazo de 5 dias úteis';
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '20 days' WHERE id = r;
  ASSERT pg_temp.pronto(r), 'não fechou no prazo';
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = ml.missao_permanente('rxsync');
  ASSERT NOT pg_temp.pronto(r), 'fechou na missão que o Jean pausou';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');
  UPDATE ml.estado_geral SET numero_no_ar = false; ASSERT NOT pg_temp.pronto(r), 'fechou com o número fora do ar'; UPDATE ml.estado_geral SET numero_no_ar = true;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = r AND x.acao = 'retorno') AND NOT ml.retorno_vale(r), 'o robô ganhou um retorno';
  n := (SELECT count(*) FROM ml.mensagens);
  j := ml.fim_dos_retornos(r);
  ASSERT (j->>'ok')::boolean AND j->>'aviso' IS NULL, 'o fim avisou o Jean: ' || j::text;
  ASSERT (SELECT etapa || ' ' || motivo_perda || ' ' || fim || ' ' || aberta FROM ml.relacoes WHERE id = r) = 'perdido sem_resposta sem_resposta false', 'não fechou como perdido, sem resposta';
  ASSERT (SELECT texto FROM ml.atividades WHERE relacao_id = r ORDER BY id DESC LIMIT 1) LIKE '%só um robô respondeu%', 'a linha do tempo não diz o motivo';
  ASSERT (SELECT count(*) FROM ml.mensagens) = n, 'uma mensagem nasceu';
  ASSERT NOT pg_temp.pronto(r), 'voltou à lista depois de fechado';
  -- A pessoa de verdade escreve: reabre, e a marca do robô solta os retornos.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Bom dia, aqui é a recepção', 'recebida' FROM ml.contatos WHERE id = pg_temp.k(r);
  ASSERT (SELECT etapa || ' ' || aberta || ' ' || (fim IS NULL) FROM ml.relacoes WHERE id = r) = 'conversando true true', 'a pessoa escreveu e não reabriu';
  PERFORM ml.desmarcar_so_robo(pg_temp.k(r), true);
  ASSERT (SELECT NOT retornos_parados AND retorno_em > now() FROM ml.relacoes WHERE id = r) AND NOT pg_temp.pronto(r), 'os retornos não voltaram com a pessoa';

  -- 2. O lead do site em que só um robô respondeu fecha, e volta a lead.
  r := pg_temp.rel('b', 'lead');
  ASSERT pg_temp.pronto(r), 'o lead do robô não chegou ao fim';
  j := ml.fim_dos_retornos(r);
  ASSERT (j->>'ok')::boolean AND j->>'aviso' IS NULL AND (SELECT etapa FROM ml.relacoes WHERE id = r) = 'perdido', 'o lead do robô não fechou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Oi, vi agora', 'recebida' FROM ml.contatos WHERE id = pg_temp.k(r);
  ASSERT (SELECT etapa || ' ' || aberta FROM ml.relacoes WHERE id = r) = 'lead true', 'o lead não voltou a lead';
  -- O que fica: o que o Jean parou, o que ele segura, a conversa que espera por ele, e o lead da AVX.
  r := pg_temp.rel('c', 'conversando'); UPDATE ml.relacoes SET parados_pelo_jean_em = now() WHERE id = r; ASSERT NOT pg_temp.pronto(r), 'fechou o que o Jean parou';
  r := pg_temp.rel('d', 'conversando'); UPDATE ml.contatos SET segurada_em = now() WHERE id = pg_temp.k(r); ASSERT NOT pg_temp.pronto(r), 'fechou a conversa segurada';
  r := pg_temp.rel('e', 'conversando'); UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = pg_temp.k(r); ASSERT NOT pg_temp.pronto(r), 'fechou o que espera o Jean';
  r := pg_temp.rel('f', 'lead', 'avx'); ASSERT NOT pg_temp.pronto(r), 'o lead da AVX fechou sem o Jean';
  r := pg_temp.rel('g', 'conversando', 'avx'); ASSERT pg_temp.pronto(r), 'o robô da AVX, antes do lead, não fecha';

  -- 3. O "não" pela ml.gravar_resposta, o caminho de verdade: o reconhecido fecha, com o contato em qualquer estado; o que só a IA leu, não.
  FOR caso IN SELECT * FROM (VALUES (1, 'lead', 'lead', 'Obrigada, não tenho interesse', 'sem_interesse'), (2, 'lead', 'lead', 'Não tenho interesse', 'respondeu'),
      (3, 'lead', 'respondeu', 'Não tenho interesse', 'sem_interesse'), (4, 'proposta_enviada', 'lead', 'Não temos interesse', 'sem_interesse'),
      (5, 'lead', 'lead', 'Número errado', 'sem_interesse'), (6, 'lead', 'sem_interesse', 'Não tenho interesse', 'sem_interesse')) v(n, etapa, estado, texto, ia) LOOP
    r := pg_temp.rel('n' || caso.n, caso.etapa, 'rxsync', false);
    ALTER TABLE ml.contatos DISABLE TRIGGER USER; UPDATE ml.contatos SET estado = caso.estado WHERE id = pg_temp.k(r); ALTER TABLE ml.contatos ENABLE TRIGGER USER;
    e := pg_temp.escreve(r, caso.texto);
    j := ml.gravar_resposta(e, pg_temp.k(r), 'Tudo bem, obrigada.', '', '', '', caso.ia);
    ASSERT (j->>'ok')::boolean AND j->>'aviso' IS NULL AND NOT j ? 'disse_nao', 'o não claro avisou o Jean, caso ' || caso.n || ': ' || j::text;
    ASSERT (SELECT etapa || ' ' || motivo_perda || ' ' || aberta || ' ' || (retorno_em IS NULL) || ' ' || retornos_parados FROM ml.relacoes WHERE id = r) = 'perdido sem_interesse false true true',
      'o não deixou aberto, caso ' || caso.n || ': ' || (SELECT row_to_json(x)::text FROM ml.relacoes x WHERE id = r);
    ASSERT (SELECT estado FROM ml.contatos WHERE id = pg_temp.k(r)) = 'sem_interesse', 'o contato não ficou em sem interesse, caso ' || caso.n;
  END LOOP;
  -- A resposta neutra não reabre; o interesse reabre.
  e := pg_temp.escreve(r, 'Certo'); ASSERT (SELECT etapa FROM ml.relacoes WHERE id = r) = 'perdido', 'a resposta neutra reabriu';
  e := pg_temp.escreve(r, 'Mudei de ideia, tenho interesse sim'); ASSERT (SELECT etapa || ' ' || aberta FROM ml.relacoes WHERE id = r) = 'lead true', 'o interesse não reabriu';
  -- Só a leitura da IA: os retornos param, o lead fica, e o Jean ouve uma vez, sem escalada.
  FOR caso IN SELECT * FROM (VALUES (1, 'lead', 'lead'), (2, 'lead', 'respondeu'), (3, 'proposta_enviada', 'interessado')) v(n, etapa, estado) LOOP
    r := pg_temp.rel('i' || caso.n, caso.etapa, 'rxsync', false);
    ALTER TABLE ml.contatos DISABLE TRIGGER USER; UPDATE ml.contatos SET estado = caso.estado WHERE id = pg_temp.k(r); ALTER TABLE ml.contatos ENABLE TRIGGER USER;
    e := pg_temp.escreve(r, 'Não, pode ser amanhã');
    j := ml.gravar_resposta(e, pg_temp.k(r), 'Tudo bem.', '', '', '', 'sem_interesse');
    ASSERT j->>'aviso' = 'precisa_do_jean' AND (j->>'disse_nao')::boolean, 'o Jean não foi avisado, caso ' || caso.n || ': ' || j::text;
    j := ml.aviso_de_negocio(j, pg_temp.k(r), e);
    ASSERT j->>'aviso' = 'precisa_do_jean' AND ((j->>'detalhe')::jsonb->>'disse_nao')::boolean AND (j->>'detalhe')::jsonb->>'frase' LIKE '%amanhã%', 'o aviso: ' || j::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = pg_temp.k(r)), 'abriu escalada';
    ASSERT (SELECT etapa = caso.etapa AND retornos_parados AND retorno_em IS NULL FROM ml.relacoes WHERE id = r), 'a leitura da IA fechou o lead ou deixou o retorno, caso ' || caso.n;
    e := pg_temp.escreve(r, 'Não, hoje não dá'); j := ml.gravar_resposta(e, pg_temp.k(r), 'Certo.', '', '', '', 'sem_interesse');
    ASSERT j->>'aviso' IS NULL, 'o Jean foi avisado duas vezes, caso ' || caso.n || ': ' || j::text;
    -- O não claro, depois, fecha.
    IF caso.n = 1 THEN
      e := pg_temp.escreve(r, 'Não tenho interesse'); PERFORM ml.gravar_resposta(e, pg_temp.k(r), 'Tudo bem.', '', '', '', 'sem_interesse');
      ASSERT (SELECT etapa FROM ml.relacoes WHERE id = r) = 'perdido', 'o não claro, depois do que só a IA leu, não fechou';
    END IF;
  END LOOP;
  -- O "não" que chega com mais de 24 horas (DEC-606): fecha também, com o contato em lead, e com uma mensagem nossa depois da hora em que foi escrito.
  FOR caso IN SELECT * FROM (VALUES (1, 'lead', 'lead', 'Obrigada, não tenho interesse', 'perdido'), (2, 'proposta_enviada', 'lead', 'Não tenho interesse', 'perdido'), (3, 'lead', 'respondeu', 'Não tenho interesse', 'perdido'),
      (4, 'lead', 'lead', 'Não, pode ser amanhã', 'lead'), (5, 'lead', 'precisa_do_jean', 'Não tenho interesse', 'lead')) v(n, etapa, estado, texto, fica) LOOP
    r := pg_temp.rel('t' || caso.n, caso.etapa, 'rxsync', false);
    ALTER TABLE ml.contatos DISABLE TRIGGER USER; UPDATE ml.contatos SET estado = caso.estado WHERE id = pg_temp.k(r); ALTER TABLE ml.contatos ENABLE TRIGGER USER;
    UPDATE ml.mensagens SET criada_em = now() - interval '5 days' WHERE contato_id = pg_temp.k(r);
    UPDATE ml.mensagens SET enviada_em = now() - interval '10 hours' WHERE contato_id = pg_temp.k(r) AND direcao = 'saida';
    SELECT ml.receber_com_hora(c.numero_hmac, c.numero_hmac, false, caso.texto, 'texto', '{}', NULL, NULL, extract(epoch FROM now() - interval '50 hours')::bigint) INTO j FROM ml.contatos c WHERE c.id = pg_temp.k(r);
    ASSERT j->>'acao' = 'nada' AND (SELECT x.etapa = caso.fica AND x.aberta = (caso.fica <> 'perdido') FROM ml.relacoes x WHERE x.id = r), 'o não atrasado, caso ' || caso.n || ': ' || (SELECT row_to_json(x)::text FROM ml.relacoes x WHERE id = r);
    ASSERT caso.fica <> 'perdido' OR (SELECT estado = 'sem_interesse' FROM ml.contatos WHERE id = pg_temp.k(r)), 'o contato do não atrasado, caso ' || caso.n;
  END LOOP;
  ASSERT COALESCE(current_setting('ml.nao_certo', true), '') = '', 'a marca do não reconhecido ficou ligada';
  -- O que não muda: a AVX, a reunião e o contato que espera o Jean.
  FOR caso IN SELECT * FROM (VALUES (1, 'lead', 'lead', 'avx'), (2, 'reuniao_marcada', 'lead', 'rxsync'), (3, 'lead', 'precisa_do_jean', 'rxsync')) v(n, etapa, estado, marca) LOOP
    r := pg_temp.rel('f' || caso.n, caso.etapa, caso.marca, false);
    ALTER TABLE ml.contatos DISABLE TRIGGER USER; UPDATE ml.contatos SET estado = caso.estado WHERE id = pg_temp.k(r); ALTER TABLE ml.contatos ENABLE TRIGGER USER;
    e := pg_temp.escreve(r, 'Não tenho interesse'); j := ml.gravar_resposta(e, pg_temp.k(r), 'Tudo bem.', '', '', '', 'sem_interesse');
    ASSERT (SELECT etapa FROM ml.relacoes WHERE id = r) = caso.etapa AND NOT j ? 'disse_nao', 'mudou o que é do Jean, caso ' || caso.n;
  END LOOP;

  -- 4. Trinta de uma vez: uma linha por pessoa na fila da RXSync, até 20 por rodada, nenhum aviso e nenhuma mensagem.
  FOR n IN 1..30 LOOP
    r := pg_temp.rel('lote' || n, 'conversando'); ids := ids || r;
    SELECT id INTO pid FROM ml.crm_pessoas WHERE numero_hmac = (SELECT numero_hmac FROM ml.contatos WHERE id = pg_temp.k(r));
    IF pid IS NULL THEN pid := ml.crm_pessoa(pg_temp.k(r)); END IF;
    UPDATE ml.crm_pessoas SET estado = 'registrada', lead = 'LEAD-346' || lpad(n::text, 6, '0'), versao = 1, dono = 'maria', corpo = NULL WHERE id = pid;
  END LOOP;
  DELETE FROM ml.crm_fila; DELETE FROM ml.crm_pessoas WHERE estado <> 'registrada' OR lead NOT LIKE 'LEAD-346%';
  m := (SELECT count(*) FROM ml.mensagens);
  SELECT count(*), count(f.f->>'aviso') INTO n, v_avisos FROM ml.retornos_a_fazer(0) x, LATERAL (SELECT ml.fim_dos_retornos(x.relacao_id) AS f) f WHERE x.acao = 'fim' AND x.relacao_id = ANY (ids);
  ASSERT n = 30 AND v_avisos = 0, 'o lote: ' || n || ' fechados, ' || v_avisos || ' avisos';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_presos_a_avisar() p JOIN ml.relacoes x ON x.contato_id = p.contato_id WHERE x.id = ANY (ids)), 'o Jean seria avisado um por um';
  ASSERT (SELECT count(*) FROM ml.mensagens) = m, 'o lote criou mensagem';
  ASSERT (SELECT count(*) = 30 AND count(DISTINCT pessoa_id) = 30 AND bool_and(o_que = 'fim_das_tentativas') FROM ml.crm_fila WHERE estado = 'pendente'), 'a fila da RXSync não tem um fato por pessoa';
  WHILE total < 30 AND rodadas < 5 LOOP
    j := ml.crm_montar(20, '5500900000000'); rodadas := rodadas + 1;
    ASSERT jsonb_array_length(j) <= 20, 'passou de 20 numa rodada: ' || jsonb_array_length(j);
    total := total + jsonb_array_length(j);
    ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(j) z WHERE z->'corpo'->'dados'->>'o_que' <> 'fim_das_tentativas'), 'foi outro fato: ' || j::text;
  END LOOP;
  ASSERT total = 30 AND rodadas = 2, 'a fila: ' || total || ' em ' || rodadas || ' rodadas';
END
$t$;
-- 5. A publicação acerta quem já tinha dito não com clareza, e a resposta dela já saiu; o que só a IA leu fica.
CREATE TEMP TABLE velho AS SELECT x.c, pg_temp.rel('velho' || x.c, 'lead', 'rxsync', false) AS r, x.t FROM (VALUES (1, 'Obrigada não tenho interesse'), (2, 'Número errado'), (3, 'Hoje não dá')) x(c, t);
SELECT pg_temp.escreve(r, t) FROM velho;
UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id IN (SELECT pg_temp.k(r) FROM velho);
UPDATE ml.relacoes SET etapa = 'lead', motivo_perda = NULL, fim = NULL, aberta = true WHERE id IN (SELECT r FROM velho);
SELECT pg_temp.escreve(r, 'Quem é?') FROM velho WHERE c = 2;
\ir ../../sql/346_cartoes_que_fecham.sql
DO $t$ BEGIN
  ASSERT (SELECT string_agg(x.etapa || ' ' || x.aberta, ', ' ORDER BY v.c) FROM velho v JOIN ml.relacoes x ON x.id = v.r) = 'perdido false, perdido false, lead true',
    'a publicação: ' || (SELECT string_agg(x.etapa || ' ' || x.aberta, ', ' ORDER BY v.c) FROM velho v JOIN ml.relacoes x ON x.id = v.r);
END $t$;
ROLLBACK;
