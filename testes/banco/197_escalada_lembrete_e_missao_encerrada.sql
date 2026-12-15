-- Teste: a escalada esperando volta ao Jean uma vez por dia, entre 9h e 18h (DEC-426), a missão encerrada fecha as
-- escaladas dela com o motivo (DEC-427), trava 130, e o "›" dos caminhos sai como "›" (DEC-428); sql/197. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('lembra197a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('lembra197b', 'UTF8')), 'hex');
  h3 text := encode(sha256(convert_to('lembra197c', 'UTF8')), 'hex');
  r jsonb; v jsonb; d jsonb; m bigint; m2 bigint; k1 bigint; k2 bigint; k3 bigint; e1 bigint; e2 bigint; e3 bigint; msg bigint;
  -- O dia de hoje em Brasília, às 10h e às 19h; e a véspera.
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  as10 timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  as19 timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '19:00') AT TIME ZONE 'America/Sao_Paulo';
  as08 timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '08:30') AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Escalada Exemplo','numero','11 3456-73' || '41','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrano Hoje Exemplo','numero','11 3456-73' || '42','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE missao_id = m;
  -- Nenhuma escalada de outro teste atrapalha a conta.
  UPDATE ml.escaladas SET estado = 'usada' WHERE estado = 'esperando';

  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida', now() - interval '3 days') RETURNING id INTO msg;
  e1 := (ml.escalar_contato(k1, msg, 'escalar', 'hostil', 'Frase inventada.')->>'escalada_id')::bigint;
  UPDATE ml.escaladas SET criada_em = now() - interval '3 days' WHERE id = e1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'texto inventado', 'recebida', now()) RETURNING id INTO msg;
  e2 := (ml.escalar_contato(k2, msg, 'escalar', 'preco', 'Frase inventada.')->>'escalada_id')::bigint;
  UPDATE ml.escaladas SET criada_em = as10 - interval '1 hour' WHERE id = e2;

  -- 1. Fora da faixa de 9h às 18h, nada.
  ASSERT ml.escaladas_para_lembrar(as08) = '[]'::jsonb, 'lembrou antes das 9h';
  ASSERT ml.escaladas_para_lembrar(as19) = '[]'::jsonb, 'lembrou depois das 18h';
  ASSERT (SELECT lembrada_em FROM ml.escaladas WHERE id = e1) IS NULL, 'marcou fora da faixa';

  -- 2. Na faixa: um aviso só, com a escalada que espera desde outro dia, sem a de hoje (o aviso da hora já saiu).
  v := ml.escaladas_para_lembrar(as10);
  ASSERT jsonb_array_length(v) = 1 AND v->0->>'evento' = 'escaladas_esperando', 'o lembrete: ' || v::text;
  d := (v->0->>'detalhe')::jsonb;
  ASSERT (d->>'total')::int = 1 AND (d->'escaladas'->0->>'esc')::bigint = e1, 'a lista: ' || d::text;
  ASSERT d->'escaladas'->0->>'desde' = ml.quando_foi(now() - interval '3 days', as10), 'desde quando: ' || d::text;
  ASSERT d->'escaladas'->0->>'como' = 'orientacao', 'como destrava: ' || d::text;
  ASSERT v::text NOT LIKE '%inventad%' AND v::text NOT LIKE '%3456%' AND v::text NOT LIKE '%Fulana%', 'o lembrete levou texto, nome ou número';

  -- 3. Uma vez por dia: no mesmo dia, nada mais.
  ASSERT ml.escaladas_para_lembrar(as10 + interval '2 hours') = '[]'::jsonb, 'lembrou duas vezes no mesmo dia';
  -- No dia seguinte, de novo, com as duas.
  v := ml.escaladas_para_lembrar(as10 + interval '1 day');
  d := (v->0->>'detalhe')::jsonb;
  ASSERT (d->>'total')::int = 2, 'o lembrete do dia seguinte: ' || v::text;

  -- 4. A liberada não lembra mais.
  r := ml.liberar_contato(e1, 'diga que eu ligo amanhã');
  ASSERT (r->>'ok')::boolean, 'liberar: ' || r::text;
  v := ml.escaladas_para_lembrar(as10 + interval '2 days');
  d := (v->0->>'detalhe')::jsonb;
  ASSERT (d->>'total')::int = 1 AND (d->'escaladas'->0->>'esc')::bigint = e2, 'a liberada lembrou: ' || v::text;

  -- 5. A missão encerrada fecha as escaladas dela, com o motivo, por qualquer caminho.
  r := ml.criar_missao(jsonb_build_object('objetivo','o2','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Ciclana Outra Exemplo','numero','11 3456-73' || '43','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m2 := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m2;
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (k3, h3, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e3 := (ml.escalar_contato(k3, msg, 'escalar', 'hostil', 'Frase inventada.')->>'escalada_id')::bigint;

  PERFORM ml.encerrar_missao(m, 'encerrar', false, NULL);
  ASSERT (SELECT estado = 'fechada' AND fechada_por = 'missao_encerrada' AND fechada_em IS NOT NULL FROM ml.escaladas WHERE id = e2),
         'a escalada da missão encerrada ficou aberta';
  -- A liberada que ainda não foi usada também fecha; a de outra missão não muda.
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e1) IN ('fechada', 'usada'), 'a liberada ficou liberada';
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando', 'fechou a escalada de outra missão';
  ASSERT ml.escaladas_para_lembrar(as10 + interval '3 days') ->0->>'detalhe' NOT LIKE '%"esc": ' || e2 || '%', 'lembrou a fechada';
  -- A permanente encerrada não fecha: ela reabre com o lead novo, e o Jean precisa da escalada para liberar.
  UPDATE ml.missoes SET permanente = true WHERE id = m2;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = m2;
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando', 'fechou a escalada da permanente';
  UPDATE ml.missoes SET permanente = false, estado = 'em_andamento', encerrada_em = NULL WHERE id = m2;
  -- O encerramento por outro caminho (uma atualização direta, como o esquecer e a API fazem) também fecha.
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = m2;
  ASSERT (SELECT estado = 'fechada' AND fechada_por = 'missao_encerrada' FROM ml.escaladas WHERE id = e3), 'o outro caminho não fechou';
  ASSERT ml.escaladas_para_lembrar(as10 + interval '4 days') = '[]'::jsonb, 'lembrou sem nada esperando';

  -- 6. O "›" dos caminhos fica; as aspas angulares em par continuam virando aspas.
  ASSERT ml.limpar_sinais('Abra Agenda › Nova consulta') = 'Abra Agenda › Nova consulta', 'o caminho: ' || ml.limpar_sinais('Abra Agenda › Nova consulta');
  ASSERT ml.limpar_sinais('Agenda › Ajustes da agenda › Feriados') = 'Agenda › Ajustes da agenda › Feriados', 'o caminho de 3';
  ASSERT ml.limpar_sinais('o ‹modelo› novo') = 'o "modelo" novo', 'o par simples: ' || ml.limpar_sinais('o ‹modelo› novo');
  ASSERT ml.limpar_sinais('o «modelo» novo') = 'o "modelo" novo', 'o par duplo';
  ASSERT ml.limpar_sinais('»olá«') = '"olá"', 'o par invertido: ' || ml.limpar_sinais('»olá«');
  ASSERT ml.limpar_sinais('«a ‹b› c»') = '"a "b" c"', 'o aninhado: ' || ml.limpar_sinais('«a ‹b› c»');
  ASSERT ml.limpar_sinais('o » sozinho') = 'o " sozinho', 'o » sozinho';
END
$t$;
ROLLBACK;
