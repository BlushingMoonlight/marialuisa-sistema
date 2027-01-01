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
-- O sql/389 de novo, agora com as missões no banco, como na publicação.
\i sql/389_missao_que_so_responde.sql
DO $t$
DECLARE x record; k bigint; kr bigint;
BEGIN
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
END
$t$;
ROLLBACK;
