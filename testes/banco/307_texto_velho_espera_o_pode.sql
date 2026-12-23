-- Dados inventados. Teste: a abertura, a rodada e o retorno de mais de 24 horas esperam o "pode" do Jean quando a missão volta de uma pausa, a
-- cerca volta a trabalhar ou a conversa é solta: um aviso só, com quantos e de quais missões; com o "pode", saem com a data de hoje, um a
-- cada 10 minutos, na janela e no ritmo; sem ele, nada sai; e a pergunta que a pausa pegou no meio e a que já esperava o Jean entram no aviso
-- das perguntas (sql/307, DEC-560, travas 30 e 159).
\set consulta_ctx `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Ler o contexto').parameters.query)"`
\set consulta_grava `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Gravar a resposta').parameters.query)"`
BEGIN;
-- O relógio do teste fica no meio-dia de hoje: as voltas andam até umas horas para trás e não podem passar da meia-noite. As funções do ml
-- leem a ml.now() antes da pg_catalog.now(), e o que nasce leva a hora dele (o ROLLBACK do fim desfaz).
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT (date_trunc('day', pg_catalog.now() AT TIME ZONE 'America/Sao_Paulo') + interval '12 hours') AT TIME ZONE 'America/Sao_Paulo' $$;
DO $d$ DECLARE c record; BEGIN
  FOR c IN SELECT table_name, column_name, column_default FROM information_schema.columns JOIN information_schema.tables USING (table_schema, table_name)
           WHERE table_schema = 'ml' AND table_type = 'BASE TABLE' AND column_default = 'now()' LOOP
    EXECUTE format('ALTER TABLE ml.%I ALTER COLUMN %I SET DEFAULT ml.now()', c.table_name, c.column_name);
  END LOOP;
END $d$;
SELECT set_config('teste.ctx', :'consulta_ctx', true) IS NOT NULL AND set_config('teste.grava', :'consulta_grava', true) IS NOT NULL AS lidas;
CREATE FUNCTION pg_temp.com_valores(q text, v text[]) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  FOR i IN REVERSE array_length(v, 1)..1 LOOP q := regexp_replace(q, '\$' || i || '(?![0-9])', quote_literal(v[i]), 'g'); END LOOP;
  RETURN rtrim(q, E'; \n');
END $f$;
-- O começo do 21: o contexto e a porta da supervisão. "vai", ou por que parou.
CREATE FUNCTION pg_temp.le(e bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE c jsonb; k bigint;
BEGIN
  EXECUTE 'SELECT c FROM (' || pg_temp.com_valores(current_setting('teste.ctx'), ARRAY[e::text, '', 'responder', '']) || E'\n) z' INTO c;
  IF NOT (c->>'ok')::boolean THEN RETURN c->>'motivo'; END IF;
  k := (c->>'contato_id')::bigint;
  IF ml.contato_segurado(k) THEN RETURN 'contato_segurado'; END IF;
  RETURN CASE WHEN ml.supervisao(e, k, 'responder')->>'caminho' = 'seguir' THEN 'vai' ELSE 'parou' END;
END $f$;
-- O fim do 21: grava o que a IA escreveu.
CREATE FUNCTION pg_temp.grava(e bigint, t text, p_estado text DEFAULT 'respondeu') RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v text[] := ARRAY['', '', '', '', '', '', 'respondeu', '', '', 'false', 'false', 'false', 'false', '', '', '', '', '', '', '',
                          '', '', '', '', '', '', '', '', '', '', '', '', '', 'false', '', 'false', 'false', '', '']; g jsonb;
BEGIN
  v[1] := e::text; v[2] := (SELECT contato_id FROM ml.mensagens WHERE id = e)::text; v[3] := t; v[7] := p_estado;
  EXECUTE 'SELECT g FROM (' || pg_temp.com_valores(current_setting('teste.grava'), v) || E'\n) z' INTO g;
  RETURN g;
END $f$;
CREATE FUNCTION pg_temp.novo(p text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint; k bigint; l bigint; h text := encode(sha256(('e307' || p)::bytea), 'hex');
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa ' || p,'numero','11 98765-' || lpad(p, 4, '0'),'numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, ml.now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em, enviada_em)
  VALUES (k, h, l, 'saida', 'Oi, bom dia, aqui é a Maria', 'texto', 'enviada', ml.now() - interval '3 hours', ml.now() - interval '3 hours');
  RETURN k;
END $f$;
CREATE FUNCTION pg_temp.fala(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, 'entrada', t, 'texto', 'recebida', ml.now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.recado(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  WITH l AS (INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) SELECT c.missao_id, 'recado', true, ml.now() FROM ml.contatos c WHERE c.id = k RETURNING id)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em)
  SELECT k, c.numero_hmac, l.id, 'saida', t, 'texto', 'na_fila', ml.now() - make_interval(secs => p_min * 60) FROM ml.contatos c, l WHERE c.id = k RETURNING id $f$;
CREATE FUNCTION pg_temp.missao(k bigint, p_acao text) RETURNS void LANGUAGE sql AS $f$
  SELECT ml.comando_pausar_missao(c.missao_id, p_acao, false, '{}', NULL) FROM ml.contatos c WHERE c.id = k $f$;
CREATE FUNCTION pg_temp.segura(k bigint) RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.comandos WHERE comando = 'segurar_conversa'; SELECT ml.segurar_conversa(k::text) $f$;
CREATE FUNCTION pg_temp.solta(k bigint) RETURNS jsonb LANGUAGE sql AS $f$ SELECT ml.soltar_conversas(c.missao_id, NULL) FROM ml.contatos c WHERE c.id = k $f$;
CREATE FUNCTION pg_temp.escalada(k bigint, e bigint) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, estado, criada_em) VALUES (k, e, 'perguntar', 'pergunta', 'esperando', ml.now() - interval '20 minutes') RETURNING id $f$;
-- O teste roda numa transação só, e o ml.now() não anda: o que já aconteceu vai para trás, com a ordem mantida.
CREATE FUNCTION pg_temp.anda(k bigint, p interval) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p, tentou_em = tentou_em - p, enviando_em = enviando_em - p, sai_depois_de = sai_depois_de - p WHERE contato_id = k;
  UPDATE ml.escaladas SET criada_em = criada_em - p, liberada_em = liberada_em - p, usada_em = usada_em - p WHERE contato_id = k;
  UPDATE ml.contatos SET segurada_em = segurada_em - p WHERE id = k;
  UPDATE ml.perguntas_ao_jean SET guardada_em = guardada_em - p WHERE contato_id = k;
  UPDATE ml.missoes SET retomada_em = retomada_em - p WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k) $f$;
-- Uma rodada do 22, pela consulta inteira dele (o envio incluído): a ação e o número da mensagem.
CREATE FUNCTION pg_temp.rodada(k bigint) RETURNS TABLE(acao text, m bigint, t text) LANGUAGE sql AS $f$
  SELECT f.acao, COALESCE(f.entrada_id, f.mensagem_id), COALESCE(f.texto, f.motivo)
  FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(50, ARRAY['', ''])) f
  WHERE f.contato_id = k OR (f.contato_id IS NULL AND f.acao = 'conferir_resposta') $f$;
CREATE FUNCTION pg_temp.ve(k bigint) RETURNS text LANGUAGE sql AS $f$ SELECT COALESCE(string_agg(acao || ':' || m, ','), '(nada)') FROM pg_temp.rodada(k) $f$;
CREATE FUNCTION pg_temp.saiu(p bigint) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now(), enviando_em = NULL, tentou_em = NULL WHERE id = p $f$;

-- Uma volta: o 05 (se pedido) e o 22 inteiro, com o 21 atrás, de todas as conversas, como em produção (5 por rodada). Conta o que sai.
CREATE TEMP TABLE saidas (contato bigint, acao text, texto text) ON COMMIT DROP;
CREATE FUNCTION pg_temp.volta(p_05 boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE f record; q bigint[] := '{}'; e bigint; c bigint;
BEGIN
  IF p_05 THEN q := ARRAY(SELECT mensagem_id FROM ml.retomar_sem_resposta_ia()); END IF;
  FOR f IN SELECT * FROM (SELECT * FROM ml.reler_quentes() UNION ALL SELECT * FROM ml.desmentidos_na_fila() UNION ALL SELECT * FROM ml.fila_para_enviar(5, ARRAY['', ''])) z LOOP
    IF f.acao = 'enviar' THEN PERFORM pg_temp.saiu(f.mensagem_id); INSERT INTO saidas VALUES (f.contato_id, 'enviar', f.texto);
    ELSIF f.acao = 'reescrever' THEN q := q || f.entrada_id;
    ELSE INSERT INTO saidas VALUES (f.contato_id, 'aviso', f.motivo); END IF;
  END LOOP;
  FOREACH e IN ARRAY q LOOP
    c := (SELECT contato_id FROM ml.mensagens WHERE id = e);
    CONTINUE WHEN pg_temp.le(e) <> 'vai' OR (ml.calar_resposta_automatica(e, c, false)->>'calar')::boolean;
    PERFORM pg_temp.grava(e, 'Aceita sim');
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.passa(p interval) RETURNS void LANGUAGE sql AS $f$
  UPDATE ml.mensagens SET criada_em = criada_em - p, enviada_em = enviada_em - p, tentou_em = tentou_em - p, enviando_em = enviando_em - p, sai_depois_de = sai_depois_de - p;
  UPDATE ml.escaladas SET criada_em = criada_em - p, liberada_em = liberada_em - p, usada_em = usada_em - p;
  UPDATE ml.contatos SET segurada_em = segurada_em - p WHERE segurada_em IS NOT NULL;
  UPDATE ml.perguntas_ao_jean SET guardada_em = guardada_em - p;
  UPDATE ml.lotes SET velho_em = velho_em - p WHERE velho_em IS NOT NULL;
  UPDATE ml.missoes SET retomada_em = retomada_em - p WHERE retomada_em IS NOT NULL $f$;
CREATE FUNCTION pg_temp.respondeu(k bigint, t text, p_min numeric) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em, enviada_em)
  SELECT k, c.numero_hmac, 'saida', t, 'texto', 'enviada', ml.now() - make_interval(secs => p_min * 60), ml.now() - make_interval(secs => p_min * 60) FROM ml.contatos c WHERE c.id = k RETURNING id $f$;


-- Uma missão de prospecção com N aberturas na fila, escritas há tantas horas, pausada. Os contatos levam o nome da missão.
CREATE FUNCTION pg_temp.fria(p text, p_n int, p_texto text, p_horas numeric, p_ritmo jsonb DEFAULT '{"por_dia": 20, "intervalo_min": 1}') RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb; m bigint;
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a RXSync","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
    (SELECT jsonb_agg(jsonb_build_object('tipo','empresa','nome', p || ' ' || i,'numero','11 97' || lpad((abs(hashtext(p)) % 1000)::text, 3, '0') || '-' || lpad(i::text, 4, '0'),'numero_hmac',encode(sha256(('f307' || p || i)::bytea), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')) FROM generate_series(1, p_n) i));
  m := (r->>'missao_id')::bigint; ASSERT m IS NOT NULL, r::text;
  UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'rxsync', apelido = 'a prospecção ' || p, ritmo_prospeccao = p_ritmo WHERE id = m;
  UPDATE ml.contatos SET marca = 'rxsync', papel_negocio = 4 WHERE missao_id = m;
  PERFORM ml.enfileirar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), p_texto, ARRAY(SELECT id FROM ml.contatos WHERE missao_id = m));
  UPDATE ml.mensagens SET criada_em = ml.now() - make_interval(secs => (p_horas * 3600)::int) WHERE contato_id IN (SELECT id FROM ml.contatos WHERE missao_id = m);
  RETURN m;
END $f$;
CREATE FUNCTION pg_temp.acao(m bigint, a text) RETURNS void LANGUAGE sql AS $f$ SELECT ml.comando_pausar_missao(m, a, false, '{}', NULL) $f$;
CREATE FUNCTION pg_temp.voltas(n int, p interval) RETURNS void LANGUAGE plpgsql AS $f$ BEGIN FOR i IN 1..n LOOP PERFORM pg_temp.volta(false); PERFORM pg_temp.passa(p); END LOOP; END $f$;
CREATE FUNCTION pg_temp.saiu_de(m bigint) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM saidas s JOIN ml.contatos k ON k.id = s.contato WHERE k.missao_id = m AND s.acao = 'enviar' $f$;

-- A cerca do Jean ligada (a empresa trabalha) ou pausada (só responde).
CREATE FUNCTION pg_temp.cerca(p boolean) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE format('CREATE OR REPLACE FUNCTION ml.frente_trabalha(p_frente bigint) RETURNS boolean LANGUAGE sql STABLE AS $x$ SELECT %L::boolean $x$', p);
  EXECUTE format('CREATE OR REPLACE FUNCTION ml.cerca_so_responde(p_frente bigint) RETURNS boolean LANGUAGE sql STABLE AS $x$ SELECT %L::boolean $x$', NOT p);
END $f$;

-- 1. A data acertada: a distância é a mesma, pulando o fim de semana e o feriado; e o que não dá para acertar volta vazio.
DO $t$
DECLARE c record; v_dia date; v_novo text;
BEGIN
  -- 21/12/2026 é segunda; 11/01/2027, segunda; 15/01, sexta; 06/04, terça; 20/04, terça, véspera de feriado.
  FOR c IN SELECT * FROM (VALUES
      ('Podemos falar amanhã, dia 22/12?', '2027-01-11'::date, 'Podemos falar amanhã, dia 12/01?'),
      ('Podemos falar amanhã, dia 22/12?', '2027-01-15', 'Podemos falar segunda, dia 18/01?'),
      ('Podemos falar amanhã, dia 22/12?', '2027-04-20', 'Podemos falar depois de amanhã, dia 22/04?'),
      ('Que tal na terça-feira, 22/12?', '2027-01-12', 'Que tal na quarta-feira, 13/01?'),
      ('Falamos dia 23?', '2027-01-11', 'Falamos dia 13?'),
      ('Te chamo amanhã', '2027-01-15', 'Te chamo segunda'),
      ('Podemos falar hoje, dia 21/12?', '2027-01-11', 'Podemos falar hoje, dia 11/01?'),
      ('Podemos marcar uma conversa na quarta, dia 23/12?', '2027-01-11', 'Podemos marcar uma conversa na quarta, dia 13/01?'), ('Oi! Posso te ligar dia 22/12?', '2027-01-11', 'Oi! Posso te ligar dia 12/01?'),
      ('Oi, aqui é a Maria. Atendemos 24/7. Como vocês confirmam as consultas hoje?', '2027-01-11', 'Oi, aqui é a Maria. Atendemos 24/7. Como vocês confirmam as consultas hoje?'),
      ('Vocês usam algum sistema hoje?', '2027-01-11', 'Vocês usam algum sistema hoje?'), ('A agenda de vocês hoje é no papel?', '2027-01-11', 'A agenda de vocês hoje é no papel?'),
      ('Hoje vocês têm alguém só para o WhatsApp?', '2027-01-11', 'Hoje vocês têm alguém só para o WhatsApp?'), ('Podemos falar amanhã, dia 22/12? É rapidinho.', '2027-01-11', 'Podemos falar amanhã, dia 12/01? É rapidinho.'),
      ('Como vocês marcam as consultas? Podemos falar amanhã, dia 22/12?', '2027-01-11', 'Como vocês marcam as consultas? Podemos falar amanhã, dia 12/01?'),
      ('Amanhã às 10h?', '2027-01-11', NULL), ('Dia 22/12, 14:30?', '2027-01-11', NULL), ('Antes do Natal?', '2027-01-11', NULL), ('Dia 22 de dezembro?', '2027-01-11', NULL),
      ('Dia 22/12 ou 23/12?', '2027-01-11', NULL), ('Na quinta, 22/12?', '2027-01-11', NULL), ('Vi vocês em 20/12', '2027-01-11', NULL), ('Dia 31/02?', '2027-01-11', NULL),
      ('Dia 1º a gente começa', '2027-01-11', NULL), ('Pode ser 22 ou 23/12?', '2027-01-11', NULL), ('Pode ser amanhã, dia 22.12?', '2027-01-11', NULL), ('Pode ser dia 22-12?', '2027-01-11', NULL), ('Vi o post de vocês do dia 20', '2027-01-11', NULL),
      ('Atendo nos dias 22 e 23', '2027-01-11', NULL), ('Pode ser dia 22 ou 23?', '2027-01-11', NULL), ('De 22 a 24/12?', '2027-01-11', NULL), ('Dá para começar ainda em dezembro?', '2027-01-11', NULL), ('Boas festas! Quem cuida das mensagens?', '2027-01-11', NULL),
      ('Pode ser na terça, 22?', '2027-01-11', NULL), ('Pode ser amanhã, 22?', '2027-01-11', NULL), ('Amanhã, dia 22/12, na sala 12?', '2027-01-11', NULL),
      ('Podemos falar amanhã, dia 22/12, por 15 minutos?', '2027-01-11', 'Podemos falar amanhã, dia 12/01, por 15 minutos?'), ('Nota 4.9 no Google, mais de 100 clínicas. Falamos amanhã?', '2027-01-11', 'Nota 4.9 no Google, mais de 100 clínicas. Falamos amanhã?')) v(t, hoje, certo)
  LOOP ASSERT ml.texto_na_data(c.t, '2026-12-21', c.hoje) IS NOT DISTINCT FROM c.certo, format('1: "%s" em %s virou "%s"', c.t, c.hoje, ml.texto_na_data(c.t, '2026-12-21', c.hoje)); END LOOP;

  -- 1b. O fato e o prazo nunca mudam de data: ficam como estão enquanto não chegaram, e retidos depois (as frases da revisão e outras).
  FOR c IN SELECT * FROM (VALUES
      ('O prazo termina 31/12', '2026-12-31'::date), ('O plano sobe dia 02/01', '2027-01-02'), ('O evento é dia 28/12', '2026-12-28'), ('A partir de 04/01 abrimos a agenda', '2027-01-04'), ('O prazo termina 12/01, quer ver?', '2027-01-12'),
      ('O feriado é dia 25/12, vocês abrem?', '2026-12-25'), ('O reajuste entra dia 04/01', '2027-01-04'), ('A entrega fica para 30/12', '2026-12-30'), ('A palestra vai ser dia 07/01, às 19h', '2027-01-07'),
      ('Volto de férias dia 08/01', '2027-01-08'), ('O boleto vence 05/01', '2027-01-05'), ('A promoção vai até 29/12', '2026-12-29'), ('O curso começa em 06/01, posso mandar o link?', '2027-01-06'), ('A obra fica pronta dia 28/12', '2026-12-28'),
      ('A lei nova vale desde 02/01', '2027-01-02'), ('Fechamos de 24/12 em diante', '2026-12-24'), ('A turma abre 05/01. Podemos falar?', '2027-01-05'), ('A condição vale até 23/12', '2026-12-23'), ('Podemos fazer a entrega dia 28/12', '2026-12-28'), ('Vamos passar o dia 28/12 na feira', '2026-12-28'),
      ('O evento pode ser dia 28/12', '2026-12-28'), ('O sistema muda dia 04/01, quer conversar?', '2027-01-04'), ('A visita da vigilância é dia 29/12', '2026-12-29'), ('O curso é dia 28 de dezembro, às 19h', '2026-12-28')) v(t, ate)
  LOOP
    FOR v_dia IN SELECT d::date FROM generate_series('2026-12-22'::date, '2027-01-20', interval '1 day') d LOOP
      v_novo := ml.texto_na_data(c.t, '2026-12-21', v_dia);
      ASSERT v_novo IS NOT DISTINCT FROM CASE WHEN v_dia <= c.ate THEN c.t END, format('1b: "%s" em %s virou "%s"', c.t, v_dia, COALESCE(v_novo, '(retido)'));
    END LOOP;
  END LOOP;
  -- E o que só valia no dia em que foi escrito, ou o convite misturado com um fato, fica sempre retido.
  FOR c IN SELECT * FROM (VALUES ('Só até hoje'), ('Vale até sexta'), ('A condição é só até hoje, quer ver?'), ('Hoje é o último dia da promoção'), ('Como hoje é o último dia, quer ver?'), ('Amanhã é feriado, vocês abrem?'), ('Amanhã o preço sobe'), ('A entrega é na quinta'),
      ('O evento é amanhã, dia 22/12'), ('O prazo é amanhã, dia 22/12. Podemos falar?'), ('O prazo termina dia 22/12, podemos falar?'), ('Podemos falar amanhã, dia 22/12, último dia da promoção?'), ('Podemos falar amanhã, dia 22/12, antes do reajuste?'), ('O reajuste sai amanhã, podemos falar hoje?'),
      ('Faltam 3 dias para o feriado'), ('Daqui a 2 dias o plano muda'), ('Volto de férias na segunda'), ('O boleto venceu ontem'), ('Nesta semana a agenda abre'), ('A última semana de inscrição'),
      ('Pode marcar dia 22/12, vai ter live'), ('Pode marcar na agenda, amanhã, dia 22/12'), ('Podemos falar do evento de amanhã, dia 22/12?'), ('Amanhã, dia 22/12, a gente tem live, podemos falar?'),
      ('Podemos falar amanhã, dia 22/12, que é aniversário da clínica?'), ('Podemos falar dia 22/12, que é aniversário de vocês?'), ('Podemos falar amanhã, dia 22/12, no congresso?'), ('Podemos falar amanhã, dia 22/12, sobre o congresso?'), ('Podemos falar dia 22/12? É quando o técnico está na cidade'), ('Podemos falar amanhã, dia 22/12? É quando a equipe está na cidade.'),
      ('Posso passar aí amanhã, dia 22/12, junto com a visita do fornecedor?'), ('Podemos falar amanhã, dia 22/12? Vou estar na cidade.'), ('Podemos falar amanhã, dia 22/12? Nesse dia a equipe está aí.'),
      ('Conforme você pediu, podemos falar amanhã, dia 22/12?'), ('Como vocês pediram, te ligo amanhã, dia 22/12'), ('A pedido de vocês, podemos falar amanhã, dia 22/12?'), ('Conforme pedido, te chamo amanhã'), -- DEC-566
      ('Como combinado, te ligo amanhã, dia 22/12'), ('Como combinado. Te ligo amanhã, dia 22/12.'), ('Conforme combinamos, te chamo amanhã'), ('Já marcamos: podemos falar amanhã, dia 22/12?'), ('Confirmando, te ligo amanhã, dia 22/12'),
      ('Vocês têm evento hoje?'), ('Vocês estão em promoção hoje?'), ('Vi que vocês postaram hoje, posso falar?'), ('Vocês têm consulta hoje às 14h?'), ('Vocês usam algum sistema. Hoje tem visita aí')) v(t)
  LOOP FOR v_dia IN SELECT d::date FROM generate_series('2026-12-23'::date, '2027-01-20', interval '1 day') d LOOP
      ASSERT ml.texto_na_data(c.t, '2026-12-21', v_dia) IS NULL, format('1b: "%s" em %s saiu "%s"', c.t, v_dia, ml.texto_na_data(c.t, '2026-12-21', v_dia)); END LOOP; END LOOP;
  -- O convite, de todo jeito e em qualquer dia: a data que sai é a do dia certo, nunca passada, e o resto do texto não muda.
  FOR c IN SELECT a.x || b.x AS antes, n FROM unnest(ARRAY['', 'Oi, aqui é a Maria, da RXSync. ', 'Oi! ']) a(x), unnest(ARRAY['Podemos falar ', 'Posso te ligar ', 'Vamos conversar ', 'Dá para marcar uma conversa ', 'Posso passar aí ', 'Que tal ']) b(x), generate_series(1, 4) n LOOP
    FOR v_dia IN SELECT d::date FROM generate_series('2026-12-28'::date, '2027-02-28', interval '3 days') d LOOP
      v_novo := ml.texto_na_data(c.antes || 'dia ' || to_char('2026-12-21'::date + c.n, 'DD/MM') || '?', '2026-12-21', v_dia);
      ASSERT v_novo = c.antes || 'dia ' || to_char(ml.dia_de_falar(v_dia + c.n), 'DD/MM') || '?', format('1b: o convite "%s" + %s em %s virou "%s"', c.antes, c.n, v_dia, COALESCE(v_novo, '(retido)'));
    END LOOP;
  END LOOP;

END
$t$;
-- Daqui em diante o teste roda em qualquer dia: o fim de semana e o feriado, já conferidos acima, não contam.
CREATE OR REPLACE FUNCTION ml.dia_de_falar(p_dia date) RETURNS date LANGUAGE sql STABLE AS $f$ SELECT p_dia $f$;

DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; k bigint; e bigint; l bigint; v text; n bigint; x bigint; r jsonb; hoje date; q text;
  velho CONSTANT text := 'Oi, aqui é a Maria, da RXSync. Podemos falar amanhã, dia ' || to_char((ml.now() AT TIME ZONE 'America/Sao_Paulo')::date - 19, 'DD/MM') || '?';
BEGIN
  PERFORM ml.marcar_numero(true); UPDATE ml.missoes SET estado = 'encerrada' WHERE estado <> 'encerrada'; UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)), ('prospeccao', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;

  -- 2. O caso provado: 12 aberturas de 20 dias, em duas missões, e 3 de 5 horas numa terceira. As de 5 horas saem; das velhas, nada, e um aviso só.
  a := pg_temp.fria('de Lages', 8, velho, 480); b := pg_temp.fria('de Itajaí', 4, velho, 480); c := pg_temp.fria('de Blumenau', 3, 'Oi, aqui é a Maria, da RXSync. Tudo bem?', 5);
  PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(b, 'pausar'), pg_temp.acao(c, 'pausar'); PERFORM pg_temp.acao(a, 'retomar'); PERFORM pg_temp.passa('1 minute'); PERFORM pg_temp.acao(b, 'retomar'), pg_temp.acao(c, 'retomar');
  PERFORM pg_temp.voltas(12, '5 minutes');
  ASSERT pg_temp.saiu_de(a) = 0 AND pg_temp.saiu_de(b) = 0 AND pg_temp.saiu_de(c) = 3, format('2: sem o pode, saíram %s, %s e %s', pg_temp.saiu_de(a), pg_temp.saiu_de(b), pg_temp.saiu_de(c));
  SELECT string_agg(texto, ' | ') INTO v FROM saidas WHERE acao = 'aviso';
  ASSERT v = 'textos_velhos 12 mensagens escritas há mais de 24 horas estão presas, de a prospecção de Lages (8 aberturas), a prospecção de Itajaí (4 aberturas). Com o seu pode, eu acerto a data para o dia em que cada uma sair e mando no ritmo normal, uma a cada 10 minutos e até 15 por dia (o lote ' || (SELECT min(id) FROM ml.lotes WHERE velho_em IS NOT NULL AND decidido_em IS NULL) || ', pode)', '2: ' || COALESCE(v, '(nada)');
  -- O "pode", pela ordem que o 17 lê: as duas missões, uma a cada 10 minutos ou mais, com a data de amanhã.
  r := ml.confirmar_ultima_ordem(true); ASSERT r->>'comando' = 'aprovar_lote', '2: o pode não achou a ordem: ' || r::text;
  r := ml.aprovar_lote((r->'campos'->>'lote_id')::bigint, r->'campos'->>'decisao'); ASSERT (r->>'ok')::boolean AND r->>'lotes' = '2', '2: ' || r::text;
  TRUNCATE saidas; PERFORM pg_temp.voltas(6, '5 minutes'); n := pg_temp.saiu_de(a) + pg_temp.saiu_de(b);
  ASSERT n BETWEEN 2 AND 3, '2: em 30 minutos saíram ' || n;
  PERFORM pg_temp.voltas(30, '5 minutes'); n := pg_temp.saiu_de(a) + pg_temp.saiu_de(b); ASSERT n = 12, '2: depois do pode, saíram ' || n || ' de 12';
  hoje := (ml.now() AT TIME ZONE 'America/Sao_Paulo')::date;
  ASSERT (SELECT bool_and(texto LIKE '%amanhã, dia ' || to_char(hoje + 1, 'DD/MM') || '?') FROM saidas WHERE acao = 'enviar'), '2: saiu com a data velha: ' || (SELECT min(texto) FROM saidas WHERE acao = 'enviar');
  ASSERT NOT EXISTS (SELECT 1 FROM saidas WHERE acao = 'aviso'), '2: avisou de novo';
  PERFORM pg_temp.acao(a, 'encerrar'), pg_temp.acao(b, 'encerrar'), pg_temp.acao(c, 'encerrar');

  -- 3. O "não": nada sai, e a missão continua. A data que não dá para acertar fica presa, mesmo com o "pode", e o aviso diz.
  TRUNCATE saidas; a := pg_temp.fria('do não', 2, velho, 480); PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(a, 'retomar'); PERFORM pg_temp.voltas(3, '3 minutes');
  l := (SELECT max(id) FROM ml.lotes WHERE missao_id = a); ASSERT (ml.aprovar_lote(l, 'recusar')->>'ok')::boolean, '3'; PERFORM pg_temp.voltas(4, '10 minutes');
  ASSERT pg_temp.saiu_de(a) = 0 AND (SELECT estado = 'em_andamento' FROM ml.missoes WHERE id = a), '3: o não mandou, ou encerrou a missão'; PERFORM pg_temp.acao(a, 'encerrar');
  TRUNCATE saidas; a := pg_temp.fria('com hora', 2, 'Oi, aqui é a Maria, da RXSync. Pode ser amanhã às 10h?', 480); PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(a, 'retomar'); PERFORM pg_temp.voltas(3, '3 minutes');
  ASSERT (SELECT count(*) = 1 AND bool_and(texto LIKE '%. 2 delas têm uma data que eu não sei acertar, e essas não saem%') FROM saidas), '3: ' || (SELECT string_agg(texto, ' | ') FROM saidas);
  l := (SELECT max(id) FROM ml.lotes WHERE missao_id = a); PERFORM ml.aprovar_lote(l, 'aprovar'); PERFORM pg_temp.voltas(5, '10 minutes');
  ASSERT pg_temp.saiu_de(a) = 0 AND (SELECT count(*) = 2 FROM ml.mensagens WHERE lote_id = l AND estado = 'retida' AND motivo = 'data_velha'), '3: a data que não dá para acertar saiu'; PERFORM pg_temp.acao(a, 'encerrar');

  -- 3b. O "pode" perdido: vencido, ou com outra ordem no meio, o número do lote continua valendo; e a missão que volta de novo com o lote sem
  -- decisão avisa outra vez, com todos os que esperam e o mesmo número.
  TRUNCATE saidas; a := pg_temp.fria('esquecida', 2, velho, 480); b := pg_temp.fria('vizinha', 1, velho, 480); PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(b, 'pausar'); PERFORM pg_temp.acao(a, 'retomar'), pg_temp.acao(b, 'retomar'); PERFORM pg_temp.voltas(2, '3 minutes');
  l := (SELECT min(id) FROM ml.lotes WHERE missao_id = a AND velho_em IS NOT NULL); UPDATE ml.ordens_pendentes SET expira_em = ml.now() - interval '2 hours' WHERE usada_em IS NULL AND NOT descartada;
  ASSERT ml.confirmar_ultima_ordem(true)->>'motivo' = 'vencida', '3b: o pode não venceu'; PERFORM ml.criar_ordem_pendente('parar_tudo', '{"ligado": false}');
  PERFORM pg_temp.voltas(3, '5 minutes'); ASSERT (SELECT count(*) = 1 FROM saidas), '3b: avisou sem a missão voltar';
  PERFORM pg_temp.acao(b, 'pausar'), pg_temp.acao(b, 'retomar'); PERFORM pg_temp.voltas(2, '3 minutes'); SELECT string_agg(texto, ' | ') INTO v FROM saidas;
  ASSERT (SELECT count(*) = 2 FROM saidas) AND v LIKE '%presas, % | textos_velhos 3 mensagens %esquecida (2 aberturas), %vizinha (1 abertura)%(o lote ' || l || ')', '3b: a volta não avisou de novo: ' || v;
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL; PERFORM pg_temp.acao(b, 'pausar'), pg_temp.acao(b, 'retomar'); PERFORM pg_temp.voltas(2, '3 minutes');
  ASSERT (SELECT count(*) = 3 AND bool_or(texto LIKE '%(o lote ' || l || ', pode)') FROM saidas), '3b: o terceiro aviso'; r := ml.aprovar_lote(l, 'aprovar'); ASSERT (r->>'lotes')::int = 2, '3b: o número do primeiro aviso não valeu por todos: ' || r::text;
  PERFORM pg_temp.voltas(8, '6 minutes'); ASSERT pg_temp.saiu_de(a) = 2 AND pg_temp.saiu_de(b) = 1, '3b: não saíram'; PERFORM pg_temp.acao(a, 'encerrar'), pg_temp.acao(b, 'encerrar');

  -- 4. A empresa: a cerca que volta a trabalhar (a missão não muda de estado) segura também; só respondendo, espera; e parada, nem com o "pode" sai.
  UPDATE ml.mensagens SET sai_depois_de = ml.now() - interval '3 days', texto_do_dia = NULL WHERE estado = 'enviada' AND texto_do_dia IS NOT NULL;   -- as 15 do dia
  TRUNCATE saidas; PERFORM pg_temp.cerca(false); a := pg_temp.fria('da empresa', 2, velho, 480); UPDATE ml.missoes SET da_empresa = true WHERE id = a;
  ASSERT (SELECT pausada_pela = 'cerca' AND estado = 'em_andamento' FROM ml.missoes WHERE id = a), '4: a cerca pausada não ficou só respondendo';
  UPDATE ml.missoes SET retomada_em = ml.now() WHERE id = a; ASSERT NOT EXISTS (SELECT 1 FROM ml.lotes WHERE missao_id = a AND velho_em IS NOT NULL), '4: segurou com a cerca pausada, sem nada para sair';
  UPDATE ml.missoes SET retomada_em = NULL WHERE id = a; PERFORM pg_temp.cerca(true); PERFORM ml.ajustar_missoes_da_empresa();
  l := (SELECT id FROM ml.lotes WHERE missao_id = a AND velho_em IS NOT NULL); ASSERT l IS NOT NULL AND (SELECT count(*) = 2 FROM ml.mensagens WHERE lote_id = l), '4: a volta da cerca não segurou as aberturas';
  PERFORM ml.aprovar_lote(l, 'aprovar'); PERFORM pg_temp.cerca(false); PERFORM ml.ajustar_missoes_da_empresa(); ASSERT (SELECT pausada_pela = 'cerca' FROM ml.missoes WHERE id = a), '4'; PERFORM pg_temp.voltas(4, '10 minutes');
  ASSERT pg_temp.saiu_de(a) = 0 AND (SELECT bool_and(sai_depois_de = 'infinity') FROM ml.mensagens WHERE lote_id = l), '4: a prospecção pausada saiu'; PERFORM ml.encerrar_missao(a, 'encerrar', false, '{}');

  -- 5. A conversa solta, com a abertura de 20 dias; a que a pessoa já escreveu depois sai da fila; a pausa de novo segura de novo.
  TRUNCATE saidas; a := pg_temp.fria('solta', 2, velho, 480); FOR k IN SELECT id FROM ml.contatos WHERE missao_id = a LOOP PERFORM pg_temp.segura(k); END LOOP; PERFORM ml.soltar_conversas(a, NULL);
  l := (SELECT max(id) FROM ml.lotes WHERE missao_id = a); ASSERT (SELECT velho_em IS NOT NULL FROM ml.lotes WHERE id = l), '5: a conversa solta mandaria o texto velho'; PERFORM pg_temp.voltas(2, '3 minutes'); ASSERT pg_temp.saiu_de(a) = 0, '5: saiu';
  k := (SELECT min(id) FROM ml.contatos WHERE missao_id = a); PERFORM pg_temp.fala(k, 'Oi, quem é?', 0); PERFORM ml.aprovar_lote(l, 'aprovar'); PERFORM pg_temp.acao(a, 'pausar'); PERFORM pg_temp.acao(a, 'retomar');
  ASSERT (SELECT max(id) > l FROM ml.lotes WHERE missao_id = a AND velho_em IS NOT NULL AND NOT liberado), '5: a segunda pausa não segurou de novo';
  PERFORM ml.aprovar_lote((SELECT max(id) FROM ml.lotes WHERE missao_id = a), 'aprovar'); PERFORM pg_temp.voltas(4, '10 minutes');
  ASSERT (SELECT count(*) = 1 FROM saidas WHERE acao = 'enviar' AND texto LIKE '%amanhã, dia%') AND (SELECT motivo = 'ja_em_conversa' FROM ml.mensagens WHERE contato_id = k AND lote_id IS NOT NULL), '5: a abertura a quem já escreveu: ' || (SELECT string_agg(acao || ' ' || texto, ' | ') FROM saidas);
  PERFORM pg_temp.acao(a, 'encerrar');

  -- 6. O retorno que a pausa deixou na fila: não cai na pausa, espera o "pode", e então o 61 escreve outro.
  TRUNCATE saidas; k := pg_temp.novo('600'); a := (SELECT missao_id FROM ml.contatos WHERE id = k); PERFORM pg_temp.fala(k, 'Me chama depois', 1500); e := ml.enfileirar_resposta(k, 'Oi, tudo bem? Conseguiu ver ontem?', 'texto');
  UPDATE ml.mensagens SET retorno = true, criada_em = ml.now() - interval '30 hours' WHERE id = e; PERFORM pg_temp.acao(a, 'pausar'); PERFORM ml.retornos_a_fazer(10); ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = e), '6: o retorno sumiu na pausa';
  PERFORM pg_temp.acao(a, 'retomar'); PERFORM ml.retornos_a_fazer(10); PERFORM pg_temp.voltas(3, '3 minutes'); l := (SELECT lote_id FROM ml.mensagens WHERE id = e);
  ASSERT (SELECT count(*) = 1 AND bool_and(acao = 'aviso' AND texto LIKE '%(1 retorno)%') FROM saidas) AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = e), '6: ' || COALESCE((SELECT string_agg(acao || ' ' || texto, ' | ') FROM saidas), '(nada)');
  PERFORM ml.aprovar_lote(l, 'aprovar'); PERFORM pg_temp.voltas(2, '10 minutes'); ASSERT (SELECT estado = 'descartada' AND motivo = 'retorno_velho' FROM ml.mensagens WHERE id = e) AND pg_temp.saiu_de(a) = 0, '6: o retorno velho saiu'; PERFORM pg_temp.acao(a, 'encerrar');

  -- 7. Quinze por dia, somando as missões; e o que saiu do número do aviso vale por todos os lotes dele.
  UPDATE ml.mensagens SET sai_depois_de = ml.now() - interval '3 days', texto_do_dia = NULL WHERE estado = 'enviada' AND texto_do_dia IS NOT NULL;   -- as dos casos de cima não contam
  TRUNCATE saidas; a := pg_temp.fria('grande', 11, velho, 480); b := pg_temp.fria('outra', 9, velho, 480); PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(b, 'pausar'); PERFORM pg_temp.acao(a, 'retomar'), pg_temp.acao(b, 'retomar'); PERFORM pg_temp.voltas(2, '3 minutes');
  PERFORM ml.aprovar_lote((SELECT velho_grupo FROM ml.lotes WHERE missao_id = b AND velho_em IS NOT NULL), 'aprovar');
  -- As que já saíram ficam na hora de hoje (o teste anda o relógio para trás e não pode passar da meia-noite).
  FOR i IN 1..20 LOOP PERFORM pg_temp.volta(false); UPDATE ml.mensagens SET sai_depois_de = GREATEST(date_trunc('day', ml.now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo', ml.now() - interval '11 minutes'), enviada_em = enviada_em - interval '11 minutes'
    WHERE estado = 'enviada' AND texto_do_dia IS NOT NULL; END LOOP;
  n := pg_temp.saiu_de(a) + pg_temp.saiu_de(b); ASSERT n = 15 OR (ml.now() AT TIME ZONE 'America/Sao_Paulo')::time < '00:11', '7: num dia só saíram ' || n; PERFORM pg_temp.acao(a, 'encerrar'), pg_temp.acao(b, 'encerrar');

  -- 8. As perguntas: a que a pausa pegou no meio antes da DEC-551 (recebida, sem resposta) e a que já esperava o Jean, num aviso só. A respondida, a
  -- que só um robô escreveu e a de quem disse não, não entram.
  TRUNCATE saidas; k := pg_temp.novo('801'); a := (SELECT missao_id FROM ml.contatos WHERE id = k); UPDATE ml.missoes SET apelido = 'o orçamento do piso' WHERE id = a;
  FOR i IN 802..806 LOOP INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    SELECT a, 'empresa', 'Empresa ' || i, '5511970000' || i, encode(sha256(('g307' || i)::bytea), 'hex'), 'indicacao_jean', 'teste', 'teste', CASE WHEN i = 804 THEN 'sem_interesse' ELSE 'respondeu' END, true, 'avx', c.papel_negocio FROM ml.contatos c WHERE c.id = k; END LOOP;
  FOR x IN SELECT id FROM ml.contatos WHERE missao_id = a LOOP PERFORM pg_temp.fala(x, 'Aceita cartão?', 7200); END LOOP;
  UPDATE ml.contatos SET so_robo_em = ml.now() WHERE nome = 'Empresa 803' AND missao_id = a; PERFORM pg_temp.respondeu((SELECT id FROM ml.contatos WHERE nome = 'Empresa 805' AND missao_id = a), 'Aceita sim', 7100);
  x := (SELECT id FROM ml.contatos WHERE nome = 'Empresa 806' AND missao_id = a); PERFORM pg_temp.respondeu(x, 'Vou confirmar com a equipe', 7199); e := pg_temp.escalada(x, (SELECT max(id) FROM ml.mensagens WHERE contato_id = x AND direcao = 'entrada'));
  UPDATE ml.escaladas SET criada_em = ml.now() - interval '5 days' WHERE id = e; UPDATE ml.contatos SET pausado_em = ml.now(), pausa = 'escalada' WHERE id = x;
  PERFORM pg_temp.acao(a, 'pausar'), pg_temp.acao(a, 'retomar'); PERFORM pg_temp.voltas(4, '3 minutes'); SELECT string_agg(acao || ' ' || texto, ' | ') INTO v FROM saidas;
  ASSERT v LIKE 'aviso perguntas_ao_jean 3. Pergunta de mais de 24 horas, Empresa 80_ (5 dias), Empresa 80_ (5 dias). Já esperava a sua resposta, Empresa 806 (5 dias)' AND v LIKE '%801%802%' OR v LIKE '%802%801%806%', '8: ' || COALESCE(v, '(nada)');
END
$t$;
ROLLBACK;
