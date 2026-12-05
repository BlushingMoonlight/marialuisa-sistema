-- Teste: as melhorias no GitHub (sql/100; DEC-294; seção 3.13 de negocios.md; travas 29 e 86). O geral.melhorias nasce
-- construído e desligado; desligado, a lista do GitHub não muda nada. Ligado: a leitura que falhou não tira ninguém da
-- lista; o PR que saiu da lista sai da espera e volta se voltar; das 8h às 20h, ela pergunta por um PR por vez (o mais
-- antigo, sem ok, sem "não", não perguntado hoje), e fora do horário só marca; o "não" ao ok de um PR fica gravado
-- (nos 15 minutos, sem nada do Jean nem outro aviso dela no meio; fora disso, só descarta), ela não pergunta mais dele,
-- e a etiqueta "não do Jean" é marcada uma vez; o "não" a outra ordem continua como era; o "pode" depois dos 15 minutos diz o comando
-- da ordem vencida; o resumo do dia leva os recusados de hoje e não leva o que saiu. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; o jsonb; n integer;
  -- Hoje às 10h e às 22h, no horário de Brasília (a ordem vence pelo relógio de verdade: o dia é o de hoje).
  dez timestamptz := (date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') + interval '10 hours') AT TIME ZONE 'America/Sao_Paulo';
  noite timestamptz := (date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') + interval '22 hours') AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  -- 1. Construído e desligado: nada muda.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'geral.melhorias'), 'o touch point';
  ASSERT ml.prs_que_esperam('[{"pr": 700, "titulo": "Um PR inventado"}]', dez)->>'motivo' = 'desligado', 'desligado perguntou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.melhorias_prs), 'desligado gravou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.recusas_a_marcar()), 'desligado marcou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.melhorias';

  -- 2. Fora do horário, só marca; a leitura que falhou não tira ninguém.
  ASSERT ml.prs_que_esperam('[{"pr": 700, "titulo": "Um PR inventado"}]', noite)->>'motivo' = 'fora_do_horario', 'perguntou de noite';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'ok_do_jean'), 'a ordem de noite';
  ASSERT ml.prs_que_esperam('null', dez)->>'motivo' = 'sem_leitura', 'a leitura que falhou';
  ASSERT ml.prs_que_esperam(NULL, dez)->>'motivo' = 'sem_leitura', 'a leitura vazia';

  -- 3. Das 8h às 20h, um por vez: o mais antigo; o pr fora do formato é ignorado.
  r := ml.prs_que_esperam('[{"pr": 702, "titulo": "Outro PR inventado"}, {"pr": 700, "titulo": "Um PR <inventado>"}, {"pr": "1; drop"}]', dez);
  ASSERT (r->>'ok')::boolean AND (r->>'pr')::int = 700 AND r->>'titulo' = 'Um PR inventado'
    AND r->>'texto' LIKE 'Abri o PR 700 (Um PR inventado). É de risco alto%', 'a pergunta: ' || r::text;
  ASSERT (SELECT count(*) = 1 FROM ml.ordens_pendentes WHERE comando = 'ok_do_jean' AND campos->>'pr' = '700'), 'a ordem do 700';
  -- A ordem esperando o "pode": o 702 espera a próxima volta.
  UPDATE ml.ordens_pendentes SET expira_em = now() + interval '3 days' WHERE comando = 'ok_do_jean';
  ASSERT ml.prs_que_esperam('[{"pr": 700, "titulo": "Um PR inventado"}, {"pr": 702, "titulo": "Outro PR inventado"}]', dez)->>'motivo' = 'ordem_esperando', 'passou por cima da ordem';

  -- 4. O "não" ao ok do 700, nos 15 minutos, sem outro aviso dela no meio: fica gravado.
  UPDATE ml.ordens_pendentes SET expira_em = now() + interval '10 minutes' WHERE comando = 'ok_do_jean';
  o := ml.recusar_ultima_ordem();
  ASSERT (o->>'ok')::boolean AND o->>'comando' = 'ok_do_jean' AND (o->>'pr')::int = 700, 'o não: ' || o::text;
  ASSERT (SELECT recusado_em IS NOT NULL FROM ml.melhorias_prs WHERE pr = 700), 'o não não gravou';
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o não valeu duas vezes';
  ASSERT (SELECT array_agg(pr) = ARRAY[700] FROM ml.recusas_a_marcar()), 'a recusa a marcar';
  ASSERT ml.recusa_marcada(700), 'a etiqueta não marcou';
  ASSERT ml.recusa_marcada(700) IS NULL, 'a etiqueta marcou duas vezes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.recusas_a_marcar()), 'a recusa marcada continua a marcar';
  -- Ela não pergunta mais do 700, nem amanhã: o próximo é o 702.
  ASSERT ml.pedir_ok_do_jean(700, 'Um PR inventado', dez + interval '1 day')->>'motivo' = 'recusado', 'perguntou do recusado';
  r := ml.prs_que_esperam('[{"pr": 700, "titulo": "Um PR inventado"}, {"pr": 702, "titulo": "Outro PR inventado"}]', dez + interval '1 day');
  ASSERT (r->>'pr')::int = 702 AND (r->>'ok')::boolean, 'o próximo: ' || r::text;

  -- 5. Sem volta, o "não" só grava quando é claro: com outro aviso dela pelo WhatsApp depois da pergunta (o "não" pode
  --    ser à outra coisa), depois dos 15 minutos ou depois de outra mensagem do Jean, a ordem só é descartada.
  UPDATE ml.ordens_pendentes SET criada_em = now() - interval '5 minutes' WHERE comando = 'ok_do_jean' AND NOT descartada;
  INSERT INTO ml.avisos (evento, canal) VALUES ('missao_parada', 'whatsapp');
  o := ml.recusar_ultima_ordem();
  ASSERT (o->>'ok')::boolean AND NOT o ? 'pr', 'o não depois de outro aviso: ' || o::text;
  ASSERT (SELECT recusado_em IS NULL FROM ml.melhorias_prs WHERE pr = 702), 'gravou o não depois de outro aviso';
  PERFORM ml.criar_ordem_pendente('ok_do_jean', '{"pr": 702}'::jsonb);
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE comando = 'ok_do_jean' AND NOT descartada AND usada_em IS NULL;
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o não depois dos 15 minutos';
  PERFORM ml.criar_ordem_pendente('ok_do_jean', '{"pr": 702}'::jsonb);
  PERFORM ml.descartar_pendentes();
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o não depois de outra mensagem';
  ASSERT (SELECT recusado_em IS NULL FROM ml.melhorias_prs WHERE pr = 702), 'gravou o não fora da hora';

  -- 6. O "não" a outra ordem continua como era.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}'::jsonb);
  o := ml.recusar_ultima_ordem();
  ASSERT (o->>'ok')::boolean AND o->>'comando' = 'desligar_parar_tudo' AND NOT o ? 'pr', 'o não de outra ordem: ' || o::text;

  -- 7. O "pode" depois dos 15 minutos diz o comando da ordem vencida.
  PERFORM ml.criar_ordem_pendente('ok_do_jean', '{"pr": 702}'::jsonb);
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE comando = 'ok_do_jean' AND NOT descartada AND usada_em IS NULL;
  o := ml.confirmar_ultima_ordem();
  ASSERT o->>'motivo' = 'vencida' AND o->>'comando' = 'ok_do_jean', 'a vencida: ' || o::text;
  ASSERT (SELECT ok_em IS NULL FROM ml.melhorias_prs WHERE pr = 702), 'a vencida deu o ok';

  -- 8. O PR que saiu da lista (fechado, com Merge ou sem a etiqueta) sai da espera; o que volta, volta.
  r := ml.prs_que_esperam('[{"pr": 703, "titulo": "Mais um PR inventado"}]', noite + interval '1 day');
  ASSERT (SELECT saiu_em IS NOT NULL FROM ml.melhorias_prs WHERE pr = 702), 'o 702 não saiu';
  ASSERT ml.pedir_ok_do_jean(702, 'Outro PR inventado', dez + interval '2 days')->>'motivo' = 'saiu', 'perguntou do que saiu';
  r := ml.melhorias_do_dia((dez AT TIME ZONE 'America/Sao_Paulo')::date);
  ASSERT r->'esperam' = '[]'::jsonb, 'o que saiu e o recusado ainda esperam: ' || r::text;
  ASSERT r->'recusados' = '[700]'::jsonb, 'o recusado de hoje: ' || r::text;
  r := ml.prs_que_esperam('[{"pr": 702, "titulo": "Outro PR inventado"}, {"pr": 703, "titulo": "Mais um PR inventado"}]', noite + interval '1 day');
  ASSERT (SELECT saiu_em IS NULL FROM ml.melhorias_prs WHERE pr = 702), 'o 702 não voltou';
  ASSERT (SELECT recusado_em IS NOT NULL AND saiu_em IS NOT NULL FROM ml.melhorias_prs WHERE pr = 700), 'o 700 recusado e fora da lista';
END
$t$;
ROLLBACK;
