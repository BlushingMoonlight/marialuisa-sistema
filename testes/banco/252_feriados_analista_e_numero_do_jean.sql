-- Dados inventados. Teste do sql/252 (DEC-501; travas 18 e 126): 1. o feriado nacional não é dia útil (os fixos e a
-- Sexta-feira da Paixão; no feriado, nenhum horário de abordagem, nenhuma abordagem nova e nenhuma frente abre o lote);
-- 2. o lote do dia: a A e a B divididas, a escolha da Analista (a A) em todo o lote, a cota do dia cheia (cota_do_dia)
-- e o nicho sem abertura testada (sem_abertura); a escolha da Analista é recusada se o roteiro mudou depois do pedido;
-- 3. o número que o Jean passou entra na prospecção com a origem "o Jean passou" e a base legal dele, e a primeira
-- mensagem que cita o Jean ou o Google é recusada.
BEGIN;
-- O relógio do teste (como o do 198): as funções do ml leem a ml.now() antes da pg_catalog.now().
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t252.agora')::timestamptz $$;
DO $t$
DECLARE f bigint;
BEGIN
  -- 1. Os feriados.
  ASSERT ml.domingo_de_pascoa(2026) = '2026-04-05' AND ml.domingo_de_pascoa(2027) = '2027-03-28', 'a Páscoa';
  ASSERT ml.feriado_nacional('2026-04-03') AND ml.feriado_nacional('2027-03-26'), 'a Sexta-feira da Paixão';
  ASSERT ml.feriado_nacional('2026-12-25') AND ml.feriado_nacional('2027-01-01') AND ml.feriado_nacional('2026-11-20')
     AND ml.feriado_nacional('2026-09-07') AND ml.feriado_nacional('2026-11-02'), 'os fixos';
  ASSERT NOT ml.feriado_nacional('2026-12-22') AND NOT ml.feriado_nacional('2026-02-16') AND NOT ml.feriado_nacional('2026-06-04')
     AND NOT ml.feriado_nacional(NULL), 'o dia comum, o Carnaval e o Corpus Christi não são feriado nacional';
  ASSERT ml.horario_de_abordagem('2026-12-25 10:00-03') IS NULL AND ml.horario_de_abordagem('2026-04-03 15:00-03') IS NULL,
    'o feriado teve horário de abordagem';
  ASSERT ml.horario_de_abordagem('2026-12-22 10:00-03') = 'manha', 'o dia útil sem horário';
  -- No feriado (pelo relógio do teste), nenhuma abordagem nova cabe nem sai, e nenhuma frente abre o lote.
  PERFORM set_config('t252.agora', '2026-12-22 09:00-03', true);
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('dentistas_feriado', 'rxsync', 'dentistas') ON CONFLICT DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'dentistas_feriado', 'Cidade Feriado') RETURNING id INTO f;
  ASSERT ml.frente_trabalha(f) IS NOT DISTINCT FROM ml.frente_abre_lote(f), 'a frente no dia útil';
  PERFORM set_config('t252.agora', '2026-12-25 10:00-03', true);
  ASSERT ml.abordagens_livres_hoje() = 0, 'coube abordagem no feriado';
  ASSERT NOT ml.contar_abordagem(-252), 'a abordagem saiu no feriado';
  ASSERT ml.cota_do_horario_cheia(-252), 'o feriado com cota';
  ASSERT NOT ml.frente_abre_lote(f), 'a frente abriu o lote no feriado';
  PERFORM set_config('t252.agora', '2026-12-22 10:00-03', true);
  ASSERT ml.abordagens_livres_hoje() = 15, 'o dia útil sem cota';
  ASSERT ml.contar_abordagem(-252), 'a abordagem não saiu no dia útil';
  DELETE FROM ml.abordagens WHERE mensagem_id = -252;
  DELETE FROM ml.frentes WHERE id = f;
END
$t$;
DROP FUNCTION ml.now();
-- O resto não depende do dia em que roda: hoje não é feriado para o lote (o feriado já foi conferido acima).
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
DO $t$
DECLARE
  r jsonb; f bigint; m bigint; a bigint; ro bigint; mt bigint; lt bigint;
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  ta text := 'Boa tarde! Quem cuida das mensagens da clínica fora do horário?';
  tb text := 'Olá! A clínica responde os pacientes à noite?';
  bom jsonb;
  b jsonb; hj text := encode(sha256('p252jean'::bytea), 'hex'); hg text := encode(sha256('p252google'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  -- A abertura testada do nicho: o roteiro de clínicas que já saiu numa prospecção inventada.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', 'clinicas', 1, ta, tb) RETURNING id INTO ro;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
  VALUES ('em_andamento', 'Teste da abertura', 'clínicas', 'RXSync', false, 'rxsync', 1, ro) RETURNING id INTO mt;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (mt, 'TST252', 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
  VALUES (lt, encode(sha256('roteiro252'::bytea), 'hex'), 'saida', NULL, 'enviada', now() - interval '1 day');
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = mt;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
    'frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb)))->>'ok')::boolean, 'ligar';
  UPDATE ml.cerca SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id;
  f := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo');
  INSERT INTO ml.planos (semana, motivo, caminho, estado, frentes)
  VALUES (1, 'semana', 'um_por_um', 'valendo', jsonb_build_array(jsonb_build_object('frente', f, 'decisao', 'manter', 'contatos_dia', 4)));
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, estado)
  SELECT 'rxsync', 'clinicas', 'Cidade Exemplo', 'Lead Inventado ' || g, '55118' || lpad((8252000 + g)::text, 7, '0'),
         encode(sha256(('lead252-' || g)::bytea), 'hex'), 'lugar-252-' || g, now(), 'com_ficha'
  FROM generate_series(1, 2) g;
  INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (hoje, f);

  -- 2a. Sem escolha da Analista: a A e a B dividem o lote.
  r := ml.lote_do_dia(f);
  ASSERT (r->>'ok')::boolean, 'o lote: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT count(*) FILTER (WHERE x.texto = ta) = 1 AND count(*) FILTER (WHERE x.texto = tb) = 1
          FROM ml.mensagens x JOIN ml.contatos c ON c.id = x.contato_id WHERE c.missao_id = m AND x.estado = 'na_fila'), 'a A e a B';
  -- 2b. A escolha da Analista, a A: todo o lote com ela, e os contatos na versão a.
  UPDATE ml.frentes SET abertura_escolhida = ta WHERE id = f;
  UPDATE ml.trabalho_dia SET lote_em = NULL, resultado = NULL WHERE dia = hoje AND frente_id = f;
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, estado)
  SELECT 'rxsync', 'clinicas', 'Cidade Exemplo', 'Lead Inventado ' || g, '55118' || lpad((8252000 + g)::text, 7, '0'),
         encode(sha256(('lead252-' || g)::bytea), 'hex'), 'lugar-252-' || g, now(), 'com_ficha'
  FROM generate_series(3, 4) g;
  r := ml.lote_do_dia(f);
  ASSERT (r->>'ok')::boolean, 'o lote da escolha: ' || r::text;
  ASSERT (SELECT bool_and(x.texto = ta) AND count(*) = 2 FROM ml.mensagens x JOIN ml.contatos c ON c.id = x.contato_id
          WHERE c.missao_id = (r->>'missao_id')::bigint AND x.estado = 'na_fila' AND x.parte_de IS NULL), 'a escolha A não foi a todo o lote';
  ASSERT (SELECT bool_and(versao = 'a') FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint), 'a versão dos contatos';
  -- 2c. A cota do dia cheia: o lote grava cota_do_dia.
  UPDATE ml.trabalho_dia SET lote_em = NULL, resultado = NULL WHERE dia = hoje AND frente_id = f;
  INSERT INTO ml.abordagens (mensagem_id, dia, horario) SELECT -g, hoje, 'manha' FROM generate_series(1, 15) g;
  r := ml.lote_do_dia(f);
  ASSERT r->>'motivo' = 'cota_do_dia' AND (SELECT resultado = 'cota_do_dia' AND lote_em IS NOT NULL FROM ml.trabalho_dia
          WHERE dia = hoje AND frente_id = f), 'a cota do dia: ' || r::text;
  DELETE FROM ml.abordagens WHERE mensagem_id < 0;
  -- 2d. O roteiro novo ainda não saiu: o nicho fica sem abertura testada, e o lote grava sem_abertura.
  UPDATE ml.mensagens SET estado = 'descartada' WHERE estado = 'na_fila';
  UPDATE ml.trabalho_dia SET lote_em = NULL, resultado = NULL WHERE dia = hoje AND frente_id = f;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'clinicas', 2, 'Oi! A recepção da clínica dá conta?');
  r := ml.lote_do_dia(f);
  ASSERT r->>'motivo' = 'sem_abertura' AND (SELECT resultado = 'sem_abertura' FROM ml.trabalho_dia WHERE dia = hoje AND frente_id = f),
    'o nicho sem abertura testada: ' || r::text;
  DELETE FROM ml.roteiros WHERE nicho = 'clinicas' AND versao = 2;

  -- 2e. A Analista: o pedido guarda o roteiro; outra versão testada antes da resposta recusa a escolha (roteiro_mudou).
  UPDATE ml.frentes SET abertura_escolhida = NULL WHERE id = f;
  INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES (f, 'respostas_cairam',
    '{"base": {"contatos": 60, "respostas": 20, "saidas": 0}, "janela_1": {"contatos": 25, "respostas": 2, "saidas": 0}, "janela_2": {"contatos": 25, "respostas": 3, "saidas": 0}}')
  RETURNING id INTO a;
  ASSERT ml.pedir_analise(a, 'um_por_um', 'claude-opus-5-5') = a, 'o pedido';
  ASSERT (SELECT roteiro_id = ro FROM ml.analises WHERE id = a), 'o pedido sem o roteiro';
  bom := jsonb_build_object('causa', 'A abertura da vez rende menos nesta cidade.', 'sustenta', 'As 2 janelas responderam 10% contra 33% da base.',
    'mudancas', jsonb_build_array(jsonb_build_object('tipo', 'escolher_abertura', 'abertura', 2, 'detalhe', 'Ficar com a abertura 2.')),
    'metrica', 'a taxa de resposta', 'contrapeso', 'os pedidos para sair', 'conferir_em', to_char(hoje + 10, 'YYYY-MM-DD'));
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', 'clinicas', 2,
    'Oi! A recepção da clínica dá conta?', 'Oi! Quem atende a clínica no sábado?') RETURNING id INTO ro;
  UPDATE ml.missoes SET roteiro_id = ro WHERE id = mt;  -- a versão 2 saiu (testada)
  r := ml.gravar_analise(a, bom, true);
  ASSERT r->>'motivo' = 'roteiro_mudou' AND (SELECT abertura_escolhida IS NULL FROM ml.frentes WHERE id = f), 'o roteiro mudou: ' || r::text;
  -- Com o mesmo roteiro do pedido, a escolha vale.
  UPDATE ml.analises SET estado = 'pedido', motivo = NULL, roteiro_id = ro WHERE id = a;
  r := ml.gravar_analise(a, bom, true);
  ASSERT r->>'estado' = 'aplicada' AND (SELECT abertura_escolhida = 'Oi! Quem atende a clínica no sábado?' FROM ml.frentes WHERE id = f),
    'a escolha com o mesmo roteiro: ' || r::text;

  -- 3. O número que o Jean passou.
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Achei a clínica de vocês no Google. Quem cuida da agenda?');
  ASSERT r->>'motivo' = 'abertura_cita_google', 'a abertura que diz Google passou: ' || r::text;
  r := ml.comando_criar_missao(b || jsonb_build_object('roteiro', '{"nicho": "clínicas", "abertura_b": "Oi! O Jean me passou o contato de vocês."}'::jsonb),
       jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Quem cuida da agenda da clínica hoje?');
  ASSERT r->>'motivo' = 'abertura_cita_o_jean', 'a B que cita o Jean passou: ' || r::text;
  -- A lista do Google segue podendo dizer "Google" (a regra é só para o número que o Jean passou).
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Google','numero','47 3456-1252',
         'numero_hmac',hg,'origem','pesquisa','origem_detalhe','Google Maps, teste','base_legal','teste')),
       'Oi! Achei a clínica de vocês no Google. Quem cuida da agenda?');
  ASSERT (r->>'ok')::boolean, 'a lista do Google foi recusada: ' || r::text;
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0252',
         'numero_hmac',hj,'origem','indicacao_jean','origem_detalhe','conheceu numa feira','base_legal','qualquer')),
       'Oi! Quem cuida da agenda da clínica hoje?');
  ASSERT (r->>'ok')::boolean, 'o número que o Jean passou não entrou: ' || r::text;
  ASSERT (SELECT origem = 'indicacao_jean' AND origem_detalhe LIKE 'o Jean passou, por outro meio (não veio do Google), em %: conheceu numa feira'
                 AND base_legal = ml.base_legal_jean_passou() AND base_legal LIKE 'legítimo interesse (LGPD, art. 7º, IX)%'
          FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint), 'a origem e a base legal';
  ASSERT ml.numero_que_o_jean_passou((SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint)), 'o 21 não sabe da indicação';
  ASSERT NOT ml.numero_que_o_jean_passou((SELECT id FROM ml.contatos WHERE numero_hmac = hg)), 'o número do Google virou indicação';
END
$t$;
ROLLBACK;
