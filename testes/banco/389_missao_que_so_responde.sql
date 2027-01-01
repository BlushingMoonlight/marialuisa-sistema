-- Teste do sql/389 (DEC-646; DEC-617, trava 52): nas missões que a empresa de agentes abriu, ela só responde; quem ainda não tinha respondido em
-- 29/12/2026, ou só tinha a resposta de um robô, e escreve depois também não recebe retorno por iniciativa dela. Dados inventados.
BEGIN;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm', 'avx.tudo', 'avx.saida', 'avx.crm');
-- A da empresa, com o nome que o sql/354 deu; a do Jean, com o mesmo público; e a que o Jean criou depois, com o nome parecido.
CREATE FUNCTION pg_temp.missao(p_apelido text, p_objetivo text, p_em timestamptz, p_marca text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, apelido, em_nome_de, aprovar_antes, negocio, marca, papel_negocio, janela, criada_em)
  VALUES ('prospeccao', 'em_andamento', p_objetivo, 'publico_de_teste', p_apelido, 'a equipe', false, p_marca, p_marca, 2, '{"dias":[1,2,3,4,5,6,7]}', p_em) RETURNING id $$;
CREATE FUNCTION pg_temp.fala(k bigint, p_direcao text, p_texto text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT id, numero_hmac, p_direcao, p_texto, CASE p_direcao WHEN 'saida' THEN 'enviada' ELSE 'recebida' END, CASE p_direcao WHEN 'saida' THEN now() END FROM ml.contatos WHERE id = k $$;
-- Quem recebeu a abertura e ainda não respondeu.
CREATE FUNCTION pg_temp.pessoa(m bigint, p text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint;
BEGIN
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Empresa ' || p, '5500902' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), encode(sha256(('t389' || p)::bytea), 'hex'), 'pesquisa', 'inventado', 'base (teste)', 'contatado', true) RETURNING id INTO k;
  PERFORM pg_temp.fala(k, 'saida', 'Oi (inventado)'); RETURN k;
END $$;
-- Dois dias úteis depois: o 61 mandaria um retorno?
CREATE FUNCTION pg_temp.manda(k bigint) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE r bigint := (SELECT id FROM ml.relacoes WHERE contato_id = k);
BEGIN
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r AND aberta;
  RETURN ml.retorno_vale(r) OR EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = r AND f.acao = 'retorno');
END $$;
CREATE TEMP TABLE g AS SELECT x.marca, pg_temp.missao('a prospecção de publico de teste, 17/12', 'Prospecção de publico de teste', '2026-12-17 12:00-03', x.marca) AS empresa,
  pg_temp.missao('a prospecção de dezembro', 'Prospecção de publico de teste', '2026-12-17 12:00-03', x.marca) AS jean,
  pg_temp.missao('a prospecção de publico de teste, 30/12', 'Prospecção de publico de teste', '2026-12-30 12:00-03', x.marca) AS nova
FROM (VALUES ('rxsync'), ('avx')) x(marca);
CREATE TEMP TABLE robo AS SELECT g.marca, pg_temp.pessoa(g.empresa, 'robo ' || g.marca) AS k FROM g;
SELECT pg_temp.fala(k, 'entrada', 'Obrigado pelo contato! Responderemos em breve.'), ml.marcar_so_robo(k, false) FROM robo;
-- Quem respondeu entre o sql/354 e o sql/389: um com um retorno já na fila, um que o Jean soltou, um a quem ele deu uma data, e um na missão do Jean.
CREATE TEMP TABLE antes AS SELECT g.marca, c.caso, pg_temp.pessoa(CASE c.caso WHEN 'do_jean' THEN g.jean ELSE g.empresa END, 'antes ' || c.caso || g.marca) AS k
  FROM g, (VALUES ('parar'), ('solto'), ('data'), ('do_jean')) c(caso);
SELECT pg_temp.fala(k, 'entrada', 'Oi, me conta mais') FROM antes;
INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno)
  SELECT c.id, c.numero_hmac, 'saida', x.texto, 'na_fila', x.retorno FROM antes a JOIN ml.contatos c ON c.id = a.k, (VALUES ('Conseguiu ver? (inventado)', true), ('Custa tanto (inventado)', false)) x(texto, retorno);
INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  SELECT r.pessoa_id, r.id, 'jean', 'jean_contou', CASE a.caso WHEN 'solto' THEN 'O Jean pediu: os retornos voltam' ELSE 'O Jean pediu: o próximo retorno em 10/01/2027 10:00' END
  FROM antes a JOIN ml.relacoes r ON r.contato_id = a.k WHERE a.caso IN ('solto', 'data');
-- O sql/389 de novo, agora com as missões no banco, como na publicação.
\i sql/389_missao_que_so_responde.sql
DO $t$
DECLARE x record; k bigint; kr bigint;
BEGIN
  -- 0. Quem já estava em conversa na publicação: para, e o retorno da fila cai (a resposta fica). Quem o Jean soltou, e a missão dele, não mudam.
  FOR x IN SELECT a.*, r.retornos_parados AND r.parados_pelo_jean_em IS NOT NULL AS parou,
             (SELECT m.estado FROM ml.mensagens m WHERE m.contato_id = a.k AND m.retorno) AS na_fila,
             (SELECT m.estado FROM ml.mensagens m WHERE m.contato_id = a.k AND m.texto LIKE 'Custa%') AS resposta FROM antes a JOIN ml.relacoes r ON r.contato_id = a.k LOOP
    ASSERT x.parou = (x.caso = 'parar') AND x.na_fila = CASE x.caso WHEN 'parar' THEN 'descartada' ELSE 'na_fila' END AND x.resposta = 'na_fila', 'quem já conversava: ' || x::text;
    ASSERT x.caso <> 'parar' OR NOT pg_temp.manda(x.k), 'retorno a quem respondeu antes da publicação: ' || x.marca;
  END LOOP;
  FOR x IN SELECT * FROM g LOOP
    ASSERT (SELECT so_responde FROM ml.missoes WHERE id = x.empresa) AND NOT EXISTS (SELECT 1 FROM ml.missoes WHERE id IN (x.jean, x.nova) AND so_responde), 'marcou a missão errada';
    -- 1. O controle: na missão do Jean, quem responde e para recebe o retorno, como sempre.
    k := pg_temp.pessoa(x.jean, 'do jean ' || x.marca); PERFORM pg_temp.fala(k, 'entrada', 'Oi, me conta mais');
    ASSERT pg_temp.manda(k), 'a missão do Jean parou de mandar retorno: ' || x.marca;
    -- 2. Na da empresa, quem responde depois não recebe.
    k := pg_temp.pessoa(x.empresa, 'da empresa ' || x.marca); PERFORM pg_temp.fala(k, 'entrada', 'Oi, me conta mais');
    ASSERT (SELECT etapa = 'conversando' FROM ml.relacoes WHERE contato_id = k), 'a resposta não abriu a conversa';
    ASSERT NOT pg_temp.manda(k), 'retorno por iniciativa dela numa missão que só responde: ' || x.marca;
    -- A ordem do Jean solta, e a conversa dele não para de novo sozinha.
    UPDATE ml.relacoes SET retornos_parados = false, parados_pelo_jean_em = NULL WHERE contato_id = k;
    PERFORM ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r WHERE r.contato_id = k; PERFORM pg_temp.fala(k, 'entrada', 'E quanto tempo leva?');
    ASSERT pg_temp.manda(k), 'o Jean não conseguiu soltar: ' || x.marca;
    -- 3. Quem fechou sem responder e volta a escrever.
    k := pg_temp.pessoa(x.empresa, 'voltou ' || x.marca);
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false, fim = 'sem_resposta' WHERE contato_id = k;
    PERFORM pg_temp.fala(k, 'entrada', 'Oi, vi agora');
    ASSERT (SELECT etapa = 'conversando' AND aberta FROM ml.relacoes WHERE contato_id = k) AND NOT pg_temp.manda(k), 'quem voltou recebe retorno: ' || x.marca;
    -- 4. Quem só tinha a resposta de um robô, e agora é uma pessoa.
    SELECT q.k INTO kr FROM robo q WHERE q.marca = x.marca;
    ASSERT ml.so_robo_na_pessoa(kr), 'o teste não marcou o robô';
    PERFORM pg_temp.fala(kr, 'entrada', 'Oi, aqui é a dona da empresa, pode falar'); PERFORM ml.desmarcar_so_robo(kr, true);
    ASSERT NOT ml.so_robo_na_pessoa(kr) AND NOT pg_temp.manda(kr), 'retorno depois do robô: ' || x.marca;
  END LOOP;
  -- 5. O Jean solta quem parou, e rodar de novo não para.
  UPDATE ml.relacoes SET retornos_parados = false, parados_pelo_jean_em = NULL WHERE contato_id IN (SELECT a.k FROM antes a WHERE a.caso = 'parar');
  PERFORM ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r JOIN antes a ON a.k = r.contato_id WHERE a.caso = 'parar';
END
$t$;
\i sql/389_missao_que_so_responde.sql
DO $t$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN antes a ON a.k = r.contato_id WHERE a.caso = 'parar' AND r.retornos_parados), 'rodar de novo parou quem o Jean soltou';
END $t$;
ROLLBACK;
