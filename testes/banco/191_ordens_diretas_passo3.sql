-- Teste: o passo 3 das ordens diretas (sql/191; DEC-411, DEC-415; travas 116, 117, 119 e 121): a pergunta de até 3
-- opções vale uma vez e por 15 minutos; o número sem o HMAC é recusado; o "já está assim" com o parar tudo já ligado; o
-- "esquecer" pelo primeiro nome; e a "Proteger" do Projeto, que só protege. Dados inventados. Publica o catálogo de
-- verdade (manuais/ordens.json).
\set cat `cat manuais/ordens.json`
BEGIN;
SELECT ml.publicar_manual('ordens', :'cat', repeat('a', 40));
-- A pergunta com opções (trava 117).
DO $t$
DECLARE r jsonb;
BEGIN
  ASSERT ml.tomar_pergunta_de_ordem() IS NULL, 'havia pergunta guardada';
  ASSERT NOT ml.guardar_pergunta_de_ordem('["ligar_touch_point"]'), 'guardou pergunta com uma opção só';
  ASSERT NOT ml.guardar_pergunta_de_ordem('["a", "b", "c", "d"]'), 'guardou pergunta com 4 opções';
  ASSERT NOT ml.guardar_pergunta_de_ordem('["Pausar; DELETE", "parar_tudo"]'), 'guardou opção fora do formato do catálogo';
  ASSERT ml.guardar_pergunta_de_ordem('["pausar_missao", "parar_tudo"]'), 'não guardou a pergunta';
  ASSERT ml.guardar_pergunta_de_ordem('["ligar_touch_point", "desfazer", "pausar_missao"]'), 'não guardou a segunda';
  -- Só a última vale, e vale uma vez.
  r := ml.tomar_pergunta_de_ordem();
  ASSERT (r->>'vale')::boolean AND r->'opcoes' = '["ligar_touch_point", "desfazer", "pausar_missao"]', 'a pergunta: ' || r::text;
  ASSERT ml.tomar_pergunta_de_ordem() IS NULL, 'a resposta valeu duas vezes';
  -- Depois de 15 minutos, não vale.
  PERFORM ml.guardar_pergunta_de_ordem('["pausar_missao", "parar_tudo"]');
  UPDATE ml.perguntas_de_ordem SET criada_em = now() - interval '16 minutes';
  r := ml.tomar_pergunta_de_ordem();
  ASSERT NOT (r->>'vale')::boolean, 'a pergunta de 16 minutos valeu: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.perguntas_de_ordem) = 0, 'a pergunta ficou guardada';
END
$t$;

-- S2, o "parar tudo já ligado" e o "esquecer" pelo primeiro nome.
DO $t$
DECLARE r jsonb; pr bigint; ke bigint;
BEGIN
  DELETE FROM ml.ordens_diretas;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.ordens_diretas';
  UPDATE ml.estado_geral SET parado = false;
  -- S2: ligadas, o "pôr nos Números que ela não responde" sem o HMAC é recusado, sem registrar.
  r := ml.guardar_ordem('nao_responder', '{"acao": "incluir", "numero": "47999990000"}', 'não responde esse');
  ASSERT r->>'motivo' = 'sem_numero_hmac' AND (SELECT count(*) FROM ml.ordens_diretas) = 0, 'o incluir sem o HMAC: ' || r::text;
  r := ml.guardar_ordem('nao_responder', '{"acao": "incluir", "numero_hmac": "nao-e-hmac", "final": "0000"}', 'não responde esse');
  ASSERT r->>'motivo' = 'sem_numero_hmac', 'o incluir com o HMAC fora do formato: ' || r::text;
  -- O "parar tudo" já ligado (conversa.md 2.2, nós I e J): ela diz que já está, sem registrar e sem esperar o "pode",
  -- mesmo com o parar tudo segurando o touch point (a ml.touch_point_ligado o dá como desligado).
  UPDATE ml.estado_geral SET parado = true;
  ASSERT NOT ml.touch_point_ligado('geral.ordens_diretas') AND ml.ordens_diretas_pelo_jean(), 'o touch point com o parar tudo';
  r := ml.guardar_ordem('parar_tudo', '{"ligado": true}', 'para tudo');
  ASSERT r->>'motivo' = 'ja_esta' AND r->>'item' = 'parar_tudo', 'o parar tudo já ligado: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 0, 'o parar tudo já ligado registrou';
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes WHERE usada_em IS NULL AND NOT descartada AND comando = 'parar_tudo') = 0,
    'o parar tudo já ligado ficou esperando o pode';
  -- Com o parar tudo ligado, o resto não sai direto: espera o "pode", como sempre.
  r := ml.guardar_ordem('pedir_parecer', '{"missao_id": 1}', 'parecer');
  ASSERT NOT COALESCE((r->>'direta')::boolean, false), 'saiu direto com o parar tudo ligado: ' || r::text;
  UPDATE ml.estado_geral SET parado = false;
  -- Desligadas, o "parar tudo" já ligado continua como hoje (sem o "já está").
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.ordens_diretas';
  UPDATE ml.estado_geral SET parado = true;
  ASSERT COALESCE(ml.guardar_ordem('parar_tudo', '{"ligado": true}', 'para tudo')->>'motivo', '') <> 'ja_esta', 'desligadas, disse já está';
  UPDATE ml.estado_geral SET parado = false;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.ordens_diretas';

  -- S3: o "esquecer" tira o registro que cita a pessoa pelo primeiro nome (a palavra inteira), e não o que cita outra
  -- palavra que só começa igual.
  ASSERT ml.cita_nome('me lembra de ligar pro Godofredo amanhã', 'Godofredo Inventado') AND ml.cita_nome('GODOFREDO fechou', 'Godofredo Inventado'),
    'o primeiro nome não achou';
  ASSERT NOT ml.cita_nome('o Godofredinho ligou', 'Godofredo Inventado') AND NOT ml.cita_nome('Li o relatório', 'Li Inventada'),
    'achou pedaço de palavra ou nome de 2 letras';
  ASSERT ml.cita_nome('a Li Inventada ligou', 'Li Inventada') AND NOT ml.cita_nome(NULL, 'Godofredo') AND NOT ml.cita_nome('x', ''), 'o nome inteiro';
  ASSERT NOT ml.cita_nome('o Godofredo ligou', 'Godo.* Inventado') AND ml.cita_nome('o (Godofredo) ligou', 'Godofredo [Inventado'),
    'o primeiro nome com símbolo virou busca';
  -- O nome dela e o do Jean não contam como primeiro nome (S2 do PR #244): "Maria, pausa..." é ordem do Jean.
  ASSERT NOT ml.cita_nome('Maria, pausa a missão 3', 'Maria Inventada') AND NOT ml.cita_nome('a Luísa ligou', 'Luísa Inventada')
    AND NOT ml.cita_nome('luisa, para tudo', 'LUISA Inventada') AND NOT ml.cita_nome('o Jean pediu', 'Jean Inventado'),
    'o primeiro nome Maria, Luísa ou Jean contou';
  ASSERT ml.cita_nome('a Maria Inventada ligou', 'Maria Inventada'), 'o nome inteiro de uma Maria não contou';
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 191.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'pessoa', 'Godofredo Inventado', '5548977' || '191001', repeat('f', 64), 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO ke;
  DELETE FROM ml.ordens_diretas;
  INSERT INTO ml.ordens_diretas (item, campos, frase, de) VALUES
    ('lembrete', '{"texto": "ligar"}', 'me lembra de ligar pro Godofredo amanhã', 'whatsapp'),
    ('atualizar_crm', '{"pessoa": "godofredo"}', 'ele fechou', 'whatsapp'),
    ('lembrete', '{"texto": "ligar"}', 'me lembra de ligar pro Godofredinho', 'whatsapp');
  INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok) VALUES ('projeto', 'quantas vezes o Godofredo respondeu?', 'SELECT 1', true);
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 1 AND (SELECT frase FROM ml.ordens_diretas) LIKE '%Godofredinho',
    'o esquecer pelo primeiro nome: ' || (SELECT string_agg(frase, ' | ') FROM ml.ordens_diretas);
  ASSERT (SELECT count(*) FROM ml.consultas_livres WHERE pergunta LIKE '%Godofredo%') = 0, 'a consulta livre que cita o primeiro nome ficou';
  -- Esquecer uma contato chamada Maria não leva as ordens do Jean que começam com "Maria," (S2 do PR #244).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'pessoa', 'Maria Inventada', '5548977' || '191002', repeat('9', 64), 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO ke;
  DELETE FROM ml.ordens_diretas;
  INSERT INTO ml.ordens_diretas (item, campos, frase, de) VALUES
    ('pausar_missao', '{"missao_id": 1}', 'Maria, pausa a missão 1', 'whatsapp'),
    ('lembrete', '{"texto": "ligar"}', 'me lembra de ligar pra Maria Inventada', 'whatsapp');
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 1 AND (SELECT frase FROM ml.ordens_diretas) LIKE 'Maria, pausa%',
    'o esquecer da Maria: ' || COALESCE((SELECT string_agg(frase, ' | ') FROM ml.ordens_diretas), 'nada ficou');
END
$t$;

-- A "Proteger" do Projeto (DEC-411, travas 116 e 119): só protege, registrada, com o limite.
DO $t$
DECLARE r jsonb; pr bigint; i integer;
BEGIN
  DELETE FROM ml.ordens_diretas;
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 191, a proteger.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  -- Desligadas, nada.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.ordens_diretas';
  ASSERT ml.proteger_pelo_projeto('parar_tudo', '{}', 'para tudo')->>'motivo' = 'desligado', 'protegeu desligado';
  ASSERT NOT (SELECT parado FROM ml.estado_geral WHERE id), 'ligou o parar tudo desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.ordens_diretas';
  -- Fora do que só protege: recusado, mesmo o que é direto no WhatsApp.
  FOREACH r IN ARRAY ARRAY['"retomar_missao"', '"desligar_parar_tudo"', '"ligar_touch_point"', '"pedir_parecer"', '"nao_responder_incluir"', '"aprovar_lote"', '"esquecer"']::jsonb[] LOOP
    ASSERT ml.proteger_pelo_projeto(r #>> '{}', jsonb_build_object('missao_id', pr, 'nome', 'geral.resumo_dia'), 'x')->>'motivo' = 'nao_so_protege', 'protegeu ' || r::text;
  END LOOP;
  -- O desligar que tira uma proteção pede o "pode": vai pelo comando.
  ASSERT ml.proteger_pelo_projeto('desligar_touch_point', '{"nome": "geral.avisos_de_negocio"}', 'x')->>'motivo' = 'pede_o_pode', 'desligou os avisos ao Jean';
  ASSERT ml.proteger_pelo_projeto('pausar_missao', '{"missao_id": "1; DELETE"}', 'x')->>'motivo' = 'missao_invalida', 'missão fora do formato';
  ASSERT ml.proteger_pelo_projeto('pausar_missao', '{"missao_id": 999999999}', 'x')->>'motivo' = 'nao_achei', 'missão que não existe';
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 0, 'a recusa registrou';
  -- Pausar: sai na hora, registrada de "projeto", e se desfaz.
  r := ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'pausa a missão');
  ASSERT (r->>'ok')::boolean AND (r->>'desfazivel')::boolean, 'o pausar: ' || r::text;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = pr) = 'pausada', 'a missão não pausou';
  ASSERT (SELECT de FROM ml.ordens_diretas ORDER BY id DESC LIMIT 1) = 'projeto', 'o registro não diz projeto';
  ASSERT ml.desfazer_ultima_ordem()->>'item' = 'retomar_missao' AND ml.desfazer_ultima_ordem()->>'grupo' = 'pode', 'o desfazer do pausar pelo Projeto';
  -- Já está assim: diz, sem registrar.
  ASSERT ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'motivo' = 'ja_esta', 'pausou a pausada';
  -- O parar tudo: liga; já ligado, diz.
  r := ml.proteger_pelo_projeto('parar_tudo', '{"ligado": false}', 'para tudo');
  ASSERT (r->>'ok')::boolean AND (SELECT parado FROM ml.estado_geral WHERE id), 'o parar tudo: ' || r::text;
  ASSERT ml.proteger_pelo_projeto('parar_tudo', '{}', 'x')->>'motivo' = 'ja_esta', 'o parar tudo já ligado';
  -- Com o parar tudo ligado, o resto vai pelo comando, com a aprovação.
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = pr;
  ASSERT ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'motivo' = 'parar_tudo_ligado', 'saiu direto com o parar tudo ligado';
  UPDATE ml.estado_geral SET parado = false;
  -- O limite de 20 por hora vale também para o Projeto (trava 119).
  DELETE FROM ml.ordens_diretas;
  FOR i IN 1..20 LOOP INSERT INTO ml.ordens_diretas (item, campos, frase, de) VALUES ('pedir_parecer', '{}', 'parecer', 'whatsapp'); END LOOP;
  ASSERT ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'motivo' = 'limite_hora', 'passou do limite';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = pr) = 'em_andamento', 'pausou depois do limite';
END
$t$;
ROLLBACK;
