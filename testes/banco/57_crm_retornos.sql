-- Teste: os retornos e o acompanhamento do CRM (DEC-182 a DEC-184, DEC-186, DEC-189, DEC-192). A cadência (2 dias
-- úteis, 7 dias, o fim 3 dias úteis depois); o fim antes do lead (perdido, sem resposta) e do lead em diante (vai ao
-- Jean); a pessoa que escreve zera a contagem; o "pausa os retornos", o "parar tudo", a janela da missão e o teto de
-- 10 por dia; o retorno não é resposta (espera a janela e o ritmo, menos o "parar em"), e velho só sai da fila; o acompanhamento
-- depois da missão; o "agora não" com data; a ficha marca a reunião; o retorno a frio; o briefing. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; rel bigint; rel2 bigint; rel3 bigint; f bigint; base timestamptz; x record;
  h1 text := encode(sha256('ret1'::bytea), 'hex'); h2 text := encode(sha256('ret2'::bytea), 'hex');
  h3 text := encode(sha256('ret3'::bytea), 'hex'); h4 text := encode(sha256('ret4'::bytea), 'hex');
  b jsonb;
  outro_dia int := (extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7) + 1;
  -- O começo de hoje no horário de Brasília: o que o teste conta como enviado hoje nunca cai no dia anterior, rode à hora
  -- que rodar (o limite do dia do ritmo conta pelo dia de Brasília).
  inicio_do_dia timestamptz := date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));

  -- Os dias úteis pulam o fim de semana.
  ASSERT ml.somar_dias_uteis('2026-12-04 10:00-03'::timestamptz, 1) = '2026-12-07 10:00-03'::timestamptz, 'sexta + 1 dia útil';
  ASSERT ml.somar_dias_uteis('2026-12-02 10:00-03'::timestamptz, 2) = '2026-12-04 10:00-03'::timestamptz, 'quarta + 2 dias úteis';

  -- O briefing: retornos só 0, 1 ou 2.
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','arquitetos',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "arquitetos"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b || '{"retornos": 3}', jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio R1','numero','11 3456-' || '0931','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'retornos_invalidos', 'aceitou 3 retornos: ' || r::text;

  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio R1','numero','11 3456-' || '0931','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Estúdio R2','numero','11 3456-' || '0932','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Estúdio R3','numero','11 3456-' || '0933','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT retornos IS NULL AND NOT retorno_a_frio FROM ml.missoes WHERE id = m), 'o padrão do briefing';
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = GREATEST(now() - interval '1 hour', inicio_do_dia)
  WHERE contato_id IN (k, k2, k3) AND direcao = 'saida';

  -- A pessoa respondeu e se interessou: a relação nasce aberta, com o primeiro retorno 2 dias úteis depois.
  PERFORM ml.receber_mensagem(h1, h1, false, 'Pode me contar mais?', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  rel := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.aberta AND x.fim IS NULL AND x.retornos_feitos = 0, 'o acompanhamento não abriu: ' || row_to_json(x)::text;
  ASSERT x.retorno_em = ml.somar_dias_uteis(x.retorno_base_em, 2), 'o primeiro retorno não ficou para 2 dias úteis';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel), 'o retorno saiu antes da hora';

  -- A vez do primeiro: a IA escreve, ele vai à fila marcado; não é resposta, e não sai de novo enquanto espera.
  base := now() - interval '10 days';
  UPDATE ml.relacoes SET retorno_base_em = base WHERE id = rel;
  PERFORM ml.agendar_retorno(rel);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel AND acao = 'retorno'), 'o primeiro retorno não veio';
  r := ml.contexto_do_retorno(rel);
  ASSERT (r->>'ok')::boolean AND (r->'retorno'->>'numero')::int = 1 AND NOT (r->'retorno'->>'ultimo')::boolean AND r->'retorno'->>'motivo' = 'sumiu'
     AND r->>'papel' = 'prospeccao' AND jsonb_array_length(r->'conversa') = 2
     AND r->>'manual' LIKE '%manual da prospecção%' AND r->>'manual' LIKE '%Manual de teste.%', 'o contexto do retorno: ' || r::text;
  r := ml.gravar_retorno(rel, 'Oi, conseguiu ver o que mandei?');
  f := (r->>'na_fila')::bigint;
  ASSERT (SELECT retorno AND NOT depois_da_missao FROM ml.mensagens WHERE id = f), 'o retorno não foi marcado';
  ASSERT NOT ml.e_resposta(f) AND NOT ml.sai_na_hora(f), 'o retorno virou resposta';
  ASSERT (ml.liberar_envio(f)->>'liberar')::boolean, 'o retorno não foi liberado: ' || ml.liberar_envio(f)::text;
  -- O ritmo vale (o por dia), mas o "parar em" do ritmo só para as aberturas (DEC-184).
  UPDATE ml.missoes SET ritmo_prospeccao = jsonb_build_object('por_dia', 50, 'intervalo_min', 1, 'parar_em', to_char(now() - interval '2 days', 'YYYY-MM-DD')) WHERE id = m;
  ASSERT (ml.liberar_envio(f)->>'liberar')::boolean, 'o parar em segurou o retorno';
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 3, "intervalo_min": 1}' WHERE id = m;
  ASSERT ml.liberar_envio(f)->>'motivo' = 'limite_do_dia', 'o por dia não segurou o retorno: ' || ml.liberar_envio(f)::text;
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 50, "intervalo_min": 1}' WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel), 'o retorno saiu duas vezes';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = f;
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.retornos_feitos = 1 AND x.retorno_em = GREATEST(base + interval '7 days', x.ultimo_retorno_em + interval '5 days'), 'o segundo não ficou para 7 dias (e 5 depois do primeiro): ' || row_to_json(x)::text;
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND tipo = 'retorno' AND texto = 'Retorno 1 enviado'), 'a linha do tempo do retorno';

  -- O segundo, o último: depois dele, o fim 3 dias úteis depois.
  UPDATE ml.relacoes SET ultimo_retorno_em = now() - interval '6 days' WHERE id = rel;
  PERFORM ml.agendar_retorno(rel);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel AND acao = 'retorno'), 'o segundo retorno não veio';
  ASSERT (ml.contexto_do_retorno(rel)->'retorno'->>'ultimo')::boolean, 'o segundo não é o último';
  f := (ml.gravar_retorno(rel, 'Vou deixar contigo, fico à disposição.')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = f;
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.retornos_feitos = 2 AND x.retorno_em = ml.somar_dias_uteis(x.ultimo_retorno_em, 3), 'o fim não ficou para 3 dias úteis';
  -- O fim antes do lead: perdido, sem resposta, sem aviso.
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel AND acao = 'fim'), 'o fim não veio';
  ASSERT ml.contexto_do_retorno(rel)->>'motivo' = 'nao_vale', 'escreveu um terceiro retorno';
  r := ml.fim_dos_retornos(rel);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT (r->>'ok')::boolean AND r->>'aviso' IS NULL AND x.etapa = 'perdido' AND x.motivo_perda = 'sem_resposta'
     AND NOT x.aberta AND x.fim = 'sem_resposta', 'o fim antes do lead: ' || row_to_json(x)::text;

  -- O lead: o fim dos retornos vai ao Jean e a etapa fica; se a pessoa escreve, a contagem zera e o acompanhamento volta.
  PERFORM ml.receber_mensagem(h2, h2, false, 'Quero marcar uma conversa', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k2;
  rel2 := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k2);
  UPDATE ml.relacoes SET retornos_feitos = 2, ultimo_retorno_em = now() - interval '10 days', retorno_em = now() - interval '1 minute' WHERE id = rel2;
  r := ml.fim_dos_retornos(rel2);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT r->>'aviso' = 'fim_dos_retornos' AND x.etapa = 'lead' AND NOT x.aberta AND x.fim = 'fim_dos_retornos', 'o fim do lead: ' || row_to_json(x)::text;
  PERFORM ml.ajustar_acompanhamento(rel2);
  ASSERT NOT (SELECT aberta FROM ml.relacoes WHERE id = rel2), 'o fim do lead reabriu sozinho';
  PERFORM ml.receber_mensagem(h2, h2, false, 'Desculpa a demora, ainda quero', 'texto', '{}');
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT x.aberta AND x.fim IS NULL AND x.retornos_feitos = 0 AND x.ultimo_retorno_em IS NULL, 'a pessoa escreveu e não reabriu: ' || row_to_json(x)::text;

  -- O que segura: o "pausa os retornos", o "parar tudo", a pessoa do retorno parado, a janela da missão; o fim sai
  -- fora da janela.
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days' WHERE id = rel2;
  PERFORM ml.agendar_retorno(rel2);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2), 'o retorno do lead não veio';
  UPDATE ml.estado_geral SET retornos_pausados = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10)) AND NOT ml.retorno_vale(rel2), 'a pausa dos retornos não segurou';
  UPDATE ml.estado_geral SET retornos_pausados = false, parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10)), 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  UPDATE ml.relacoes SET retornos_parados = true WHERE id = rel2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2), 'o retorno parado saiu';
  UPDATE ml.relacoes SET retornos_parados = false WHERE id = rel2;
  UPDATE ml.missoes SET janela = jsonb_build_object('inicio', '00:00', 'fim', '23:59', 'dias', jsonb_build_array(outro_dia)) WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2), 'o retorno saiu fora da janela';
  UPDATE ml.relacoes SET retornos_feitos = 2, ultimo_retorno_em = now() - interval '10 days' WHERE id = rel2;
  PERFORM ml.agendar_retorno(rel2);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2 AND acao = 'fim'), 'o fim esperou a janela';
  UPDATE ml.relacoes SET retornos_feitos = 0, ultimo_retorno_em = NULL WHERE id = rel2;
  PERFORM ml.agendar_retorno(rel2);
  -- Na janela, o retorno espera a janela também na fila.
  f := (SELECT id FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'entrada' ORDER BY id DESC LIMIT 1);
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = m;
  f := (ml.gravar_retorno(rel2, 'Oi, podemos marcar?')->>'na_fila')::bigint;
  UPDATE ml.missoes SET janela = jsonb_build_object('inicio', '00:00', 'fim', '23:59', 'dias', jsonb_build_array(outro_dia)) WHERE id = m;
  ASSERT ml.liberar_envio(f)->>'motivo' = 'fora_do_horario', 'o retorno saiu fora da janela: ' || ml.liberar_envio(f)::text;
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = m;
  -- Velho, só sai da fila (não volta ao 21 como resposta velha).
  UPDATE ml.mensagens SET criada_em = now() - interval '21 hours' WHERE id = f;
  -- A missão sai no mínimo uma a frio por minuto (DEC-355): a última saiu há mais de 1 minuto.
  UPDATE ml.mensagens mm SET enviada_em = now() - interval '2 minutes' FROM ml.contatos kk
  WHERE kk.id = mm.contato_id AND kk.missao_id = m AND mm.direcao = 'saida' AND mm.estado = 'enviada' AND mm.enviada_em > now() - interval '2 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, '{}') WHERE mensagem_id = f), 'o retorno velho voltou ao 21';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'retorno_velho' FROM ml.mensagens WHERE id = f), 'o retorno velho ficou na fila';

  -- O teto: 10 retornos no dia, e nenhum outro sai hoje.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, retorno)
  SELECT k3, h3, 'saida', 'retorno de teste', 'texto', 'enviada', now(), true FROM generate_series(1, 10);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE acao = 'retorno') AND NOT ml.retorno_vale(rel2), 'passou do teto de 10 por dia';
  DELETE FROM ml.mensagens WHERE contato_id = k3 AND retorno;

  -- O "agora não" com data: o acompanhamento fica aberto, e ela volta na data.
  PERFORM ml.receber_mensagem(h3, h3, false, 'Agora não, me chama em março', 'texto', '{}');
  f := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k3 AND direcao = 'entrada');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k3;
  r := ml.gravar_resposta(f, k3, 'Combinado, falo com você em março.', NULL, to_char(now() + interval '90 days', 'YYYY-MM-DD'), NULL, 'agora_nao');
  ASSERT (r->>'ok')::boolean, 'o agora não: ' || r::text;
  rel3 := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k3);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel3;
  ASSERT x.etapa = 'agora_nao' AND x.aberta AND x.volta_em = (now() + interval '90 days')::date
     AND x.retorno_em = (x.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', 'o agora não com data: ' || row_to_json(x)::text;
  -- Sem data, fecha (aparece no resumo aos 90 dias, DEC-189).
  UPDATE ml.relacoes SET volta_em = NULL WHERE id = rel3;
  PERFORM ml.ajustar_acompanhamento(rel3);
  ASSERT (SELECT NOT aberta AND fim = 'agora_nao' FROM ml.relacoes WHERE id = rel3), 'o agora não sem data ficou aberto';

  -- Depois da missão: o acompanhamento aberto conversa como na missão.
  PERFORM ml.encerrar_missao(m, 'encerrar', false, '{}');
  UPDATE ml.missoes SET encerrada_em = now() - interval '7 months' WHERE id = m;
  ASSERT ml.contato_depois_da_missao(h2) = k2, 'o acompanhamento aberto não segue depois da missão';
  ASSERT ml.contato_depois_da_missao(h3) IS NULL, 'o acompanhamento fechado seguiu depois dos 6 meses da missão';
  r := ml.receber_mensagem(h2, h2, false, 'Oi, e aquela proposta?', 'texto', '{}');
  ASSERT r->>'acao' = 'ia' AND (r->>'depois_da_missao')::boolean, 'não recebeu depois da missão: ' || r::text;
  f := (r->>'mensagem_id')::bigint;
  r := ml.contexto_da_resposta(f, NULL);
  ASSERT (r->>'ok')::boolean AND (r->>'acompanhamento')::boolean AND NOT (r->>'depois_da_missao')::boolean, 'o contexto do acompanhamento: ' || r::text;
  r := ml.gravar_resposta(f, k2, 'Te mando os horários.', NULL, NULL, NULL, 'lead');
  ASSERT (r->>'acompanhamento')::boolean AND (SELECT depois_da_missao FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint), 'a resposta do acompanhamento: ' || r::text;
  -- A ficha sozinha não marca a reunião na prospecção: só a reserva confirmada pelo Jean (DEC-197); com ela, é o fim
  -- do acompanhamento.
  r := ml.gravar_ficha(k2, 'lead', 'a dor', NULL, NULL, NULL, 'Reunião na terça às 10h');
  ASSERT r->>'aviso' = 'ficha_de_passagem', 'a ficha no acompanhamento: ' || COALESCE(r::text, 'nada');
  ASSERT (SELECT aberta AND etapa <> 'reuniao_marcada' FROM ml.relacoes WHERE id = rel2), 'a ficha marcou a reunião sem o ok do Jean';
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, estado, vence_em)
  VALUES (k2, m, now() + interval '3 days', now() + interval '3 days 30 minutes', true, 'confirmada', now() + interval '2 days');
  PERFORM ml.marcar_reuniao_pela_ficha(k2);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT x.etapa = 'reuniao_marcada' AND NOT x.aberta AND x.fim = 'reuniao_marcada', 'a reunião marcada: ' || row_to_json(x)::text;

  -- O retorno a frio, só quando o Jean liga: de 3 a 5 dias úteis depois da abertura, a quem nunca respondeu.
  r := ml.comando_criar_missao(b || '{"retorno_a_frio": true, "retornos": 1}', jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio R4','numero','11 3456-' || '0934','numero_hmac',h4,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção com o retorno a frio: ' || r::text;
  ASSERT (SELECT retornos = 1 AND retorno_a_frio FROM ml.missoes WHERE id = (r->>'missao_id')::bigint), 'o briefing não gravou';
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 day' WHERE contato_id = k AND direcao = 'saida';
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() WHERE contato_id = k), 'o retorno a frio antes de 3 dias úteis';
  -- A abertura há 3 dias úteis e meio, contando para trás a partir de hoje.
  base := now() - interval '12 hours';
  WHILE ml.somar_dias_uteis(base, 3) > now() LOOP base := base - interval '1 day'; END LOOP;
  UPDATE ml.mensagens SET enviada_em = base WHERE contato_id = k AND direcao = 'saida';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() WHERE contato_id = k), 'o retorno a frio não veio';
  UPDATE ml.missoes SET retorno_a_frio = false WHERE id = (r->>'missao_id')::bigint;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() WHERE contato_id = k), 'o retorno a frio sem o Jean ligar';
END
$t$;
ROLLBACK;
