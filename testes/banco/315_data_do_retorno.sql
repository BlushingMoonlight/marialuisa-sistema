-- Teste: a data do próximo retorno, pelo "atualizar o CRM" (sql/315, DEC-569, travas 52 e 53). A data que cai em dia sem iniciativa, em
-- feriado ou fora da janela vai ao primeiro horário em que ela escreve, e a resposta diz qual; a do passado, a de longe e a de quem não
-- tem retorno por vir são recusadas; a conversa que vem depois não antecipa a data; o retorno sai uma vez só, e o fim segue o intervalo da
-- regra; o que já estava na fila sai dela. Nenhuma mensagem nasce aqui. Dados inventados.
BEGIN;
CREATE FUNCTION pg_temp.manda(p_final text, p_data text) RETURNS jsonb LANGUAGE sql AS
$$ SELECT ml.comando_atualizar_crm(jsonb_build_object('acao', 'mudar_retorno', 'pessoa', 'Clínica Aurora', 'final', p_final, 'data', p_data)) $$;
-- O dia sem iniciativa é o que o teste disser (só dentro desta transação), para o dia de hoje não mudar o resultado.
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql STABLE AS
$$ SELECT COALESCE(p_dia::text = current_setting('teste.parado', true), false) $$;
CREATE FUNCTION pg_temp.br(t timestamptz) RETURNS text LANGUAGE sql AS $$ SELECT to_char(t AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI') $$;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; rel bigint; rel2 bigint; x record; msgs int; e bigint; v timestamptz; d date; dia date; hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  h1 text := encode(sha256('c315a'::bytea), 'hex'); h2 text := encode(sha256('c315b'::bytea), 'hex'); b jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas', 'em_nome_de','a Empresa Exemplo','aprovar_antes',false,
    'janela','{"dias":[1,2,3,4,5]}'::jsonb, 'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','Clínica Aurora Centro','numero','11 3456-' || '0951','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
    jsonb_build_object('tipo','empresa','nome','Clínica Aurora Norte','numero','11 3456-' || '0952','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')), 'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a missão não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5],"inicio":"09:00","fim":"18:00"}' WHERE id = m;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1); k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';

  -- Só a abertura saiu: não há retorno por vir (trava 52).
  r := pg_temp.manda('0952', (hoje + 20)::text); ASSERT r->>'motivo' = 'sem_retorno', 'quem não respondeu: ' || r::text;

  PERFORM ml.receber_mensagem(h1, h1, false, 'Pode me contar mais?', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  e := ml.enfileirar_resposta(k, 'Claro, funciona assim.', 'texto'); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = e;
  PERFORM ml.ajustar_acompanhamento(k);
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k;
  ASSERT (SELECT retorno_em IS NOT NULL AND retornos_feitos = 0 FROM ml.relacoes WHERE id = rel), 'o retorno da regra não nasceu';
  msgs := (SELECT count(*) FROM ml.mensagens);

  -- As recusas: sem data, texto, passado, hoje com a hora que passou, longe demais. Nada muda.
  v := (SELECT retorno_em FROM ml.relacoes WHERE id = rel);
  ASSERT pg_temp.manda('0951', '')->>'motivo' = 'sem_data', 'sem data';
  ASSERT pg_temp.manda('0951', 'semana que vem')->>'motivo' = 'data_invalida' AND pg_temp.manda('0951', '2027-02-30')->>'motivo' = 'data_invalida', 'data que não existe';
  ASSERT pg_temp.manda('0951', (hoje - 1)::text)->>'motivo' = 'data_invalida' AND pg_temp.manda('0951', pg_temp.br(now() - interval '1 minute'))->>'motivo' = 'data_invalida', 'passado';
  ASSERT pg_temp.manda('0951', (hoje + 200)::text)->>'motivo' = 'data_invalida', 'longe demais';
  ASSERT (SELECT retorno_em = v AND retorno_marcado_em IS NULL FROM ml.relacoes WHERE id = rel), 'a recusa mudou a data';

  -- Um dia de trabalho, com a hora: fica a pedida, e a resposta diz a de antes.
  d := hoje + 14; WHILE extract(isodow FROM d) > 5 OR ml.feriado_nacional(d) OR ml.dia_sem_iniciativa(d) LOOP d := d + 1; END LOOP;
  r := pg_temp.manda('0951', d || ' 14:30');
  ASSERT (r->>'ok')::boolean AND r->>'data' = d || ' 14:30' AND r->>'antes' = pg_temp.br(v) AND NOT r ? 'pedida' AND NOT r ? 'segura', 'o dia de trabalho: ' || r::text;
  ASSERT (SELECT pg_temp.br(retorno_em) = d || ' 14:30' FROM ml.relacoes WHERE id = rel), 'não gravou';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND quem = 'jean' AND texto LIKE 'O Jean pediu: o próximo retorno em %'), 'sem a linha do tempo';

  -- Só o dia: 10h. No sábado: a segunda (ou o dia útil seguinte), às 9h, com a pedida na resposta.
  r := pg_temp.manda('0951', d::text); ASSERT r->>'data' = d || ' 10:00', 'só o dia: ' || r::text;
  d := hoje + 14; WHILE extract(isodow FROM d) <> 6 LOOP d := d + 1; END LOOP;
  r := pg_temp.manda('0951', d || ' 09:00');
  dia := d + 2; WHILE ml.feriado_nacional(dia) OR ml.dia_sem_iniciativa(dia) LOOP dia := dia + 1; END LOOP;
  ASSERT r->>'data' = dia || ' 09:00' AND r->>'pedida' = d || ' 09:00', 'o sábado: ' || r::text;
  -- Depois do fim da janela: o dia de trabalho seguinte. E o dia sem iniciativa marcado pelo Jean passa adiante.
  d := hoje + 14; WHILE extract(isodow FROM d) <> 2 OR ml.feriado_nacional(d) OR ml.feriado_nacional(d + 1) OR ml.feriado_nacional(d + 2) OR ml.dia_sem_iniciativa(d) OR ml.dia_sem_iniciativa(d + 1) OR ml.dia_sem_iniciativa(d + 2) LOOP d := d + 1; END LOOP;
  r := pg_temp.manda('0951', d || ' 20:00'); ASSERT r->>'data' = (d + 1) || ' 09:00', 'fora da janela: ' || r::text;
  PERFORM set_config('teste.parado', (d + 1)::text, true);
  r := pg_temp.manda('0951', (d + 1) || ' 10:00'); ASSERT r->>'data' = (d + 2) || ' 09:00' AND r->>'pedida' = (d + 1) || ' 10:00', 'dia sem iniciativa: ' || r::text;
  PERFORM set_config('teste.parado', '', true);

  -- A pessoa e a Maria se falam depois: a data não vem para antes. Se a conversa for perto da data, espera o intervalo da regra.
  r := pg_temp.manda('0951', d || ' 10:00');
  PERFORM ml.receber_mensagem(h1, h1, false, 'Obrigada, depois eu vejo', 'texto', '{}');
  UPDATE ml.relacoes SET retorno_marcado_no = now() - interval '1 day' WHERE id = rel;
  e := ml.enfileirar_resposta(k, 'Combinado.', 'texto'); UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = e;
  UPDATE ml.relacoes SET retorno_base_em = now() WHERE id = rel; PERFORM ml.ajustar_acompanhamento(k);
  ASSERT (SELECT pg_temp.br(retorno_em) = d || ' 10:00' FROM ml.relacoes WHERE id = rel), 'a conversa antecipou: ' || (SELECT pg_temp.br(retorno_em) FROM ml.relacoes WHERE id = rel);
  UPDATE ml.relacoes SET retorno_marcado_em = now() + interval '1 hour' WHERE id = rel; PERFORM ml.agendar_retorno(rel);
  ASSERT (SELECT retorno_em > now() + interval '20 hours' FROM ml.relacoes WHERE id = rel), 'saiu em cima da conversa';

  -- Parado, segurada, só responder.
  PERFORM ml.comando_atualizar_crm('{"acao": "parar_retornos", "pessoa": "Clínica Aurora", "final": "0951"}');
  ASSERT (SELECT retorno_marcado_em IS NULL FROM ml.relacoes WHERE id = rel), 'parou e guardou a data';
  ASSERT pg_temp.manda('0951', d::text)->>'motivo' = 'retornos_parados', 'parado aceitou a data';
  PERFORM ml.comando_atualizar_crm('{"acao": "voltar_retornos", "pessoa": "Clínica Aurora", "final": "0951"}');
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
  ASSERT pg_temp.manda('0951', d::text)->>'segura' = 'conversa_segurada', 'não disse que a conversa está segurada';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'mudar a data soltou a conversa';
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;

  -- A etapa nova do Jean vale no lugar da data.
  PERFORM ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Clínica Aurora", "final": "0951", "etapa": "proposta_enviada"}');
  ASSERT (SELECT retorno_marcado_em IS NULL AND retorno_em < (d::timestamp AT TIME ZONE 'America/Sao_Paulo') FROM ml.relacoes WHERE id = rel), 'a etapa nova guardou a data velha';

  -- "Agora não" com data: a volta anda junto. E a data nova que a própria pessoa dá vale no lugar da do Jean.
  PERFORM ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa', 'Clínica Aurora', 'final', '0951', 'etapa', 'agora_nao', 'data', (hoje + 6)::text));
  r := pg_temp.manda('0951', d::text);
  ASSERT (r->>'ok')::boolean AND (SELECT volta_em = d AND pg_temp.br(retorno_em) = d || ' 10:00' FROM ml.relacoes WHERE id = rel), 'o agora não: ' || r::text;
  UPDATE ml.relacoes SET volta_em = d + 30 WHERE id = rel; PERFORM ml.agendar_retorno(rel);
  ASSERT (SELECT retorno_marcado_em IS NULL AND retorno_em > (d + 20)::timestamptz FROM ml.relacoes WHERE id = rel), 'a data nova da pessoa não valeu';
  PERFORM ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Clínica Aurora", "final": "0951", "etapa": "interessado"}');

  -- O retorno que já estava na fila sai dela; o que está saindo agora, não.
  e := ml.enfileirar_resposta(k, 'Oi, conseguiu ver?', 'texto'); UPDATE ml.mensagens SET retorno = true, enviando_em = now() WHERE id = e;
  ASSERT pg_temp.manda('0951', d::text)->>'motivo' = 'ja_saindo', 'mudou o que já está saindo';
  UPDATE ml.mensagens SET enviando_em = NULL WHERE id = e;
  r := pg_temp.manda('0951', d::text);
  ASSERT (r->>'ok')::boolean AND (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = e), 'o da fila ficou: ' || r::text;
  ASSERT (SELECT pg_temp.br(retorno_em) = d || ' 10:00' AND retorno_marcado_em IS NOT NULL AND retorno_espera_jean_em IS NULL FROM ml.relacoes WHERE id = rel), 'a fila derrubou a data';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(50) f WHERE f.relacao_id = rel), 'saiu antes do dia';

  -- Nada saiu por causa dos comandos: só o que o teste enfileirou à mão (2).
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') = (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida' AND id <= e), 'nasceu mensagem';
  ASSERT (SELECT count(*) FROM ml.mensagens) = msgs + 3, 'nasceu mensagem: ' || (SELECT count(*) FROM ml.mensagens) - msgs;

  -- Chegou o dia: o retorno sai uma vez, a data do Jean acaba, e o fim fica no intervalo da regra a partir da saída.
  UPDATE ml.relacoes SET retorno_marcado_em = now() - interval '1 minute' WHERE id = rel; PERFORM ml.agendar_retorno(rel);
  e := ml.enfileirar_resposta(k, 'Oi, voltando ao assunto.', 'texto'); UPDATE ml.mensagens SET retorno = true WHERE id = e;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = e; PERFORM ml.ajustar_acompanhamento(k);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.retornos_feitos = 1 AND x.retorno_marcado_em IS NULL AND x.retorno_em > now() + interval '2 days', 'depois do retorno: ' || row_to_json(x)::text;
  ASSERT pg_temp.manda('0951', d::text)->>'motivo' = 'sem_retorno', 'repetiu o retorno';
END
$t$;
ROLLBACK;
