-- Dados inventados. Teste: sem o resumo do dia, o que pede uma decisão ou avisa de perigo sai na hora, pela fila do envio confirmado e nunca de
-- 21h às 8h, junto num aviso só e nunca mais de um a cada 30 minutos; o que só informa não sai; o lembrete das escaladas é um só; o resumo de uma missão sai só quando o Jean pediu; e o que saiu não
-- deixou sobra, com o registro e os dados inteiros (DEC-615, DEC-616, travas 130, 155 e 167); sql/352 e sql/353.
BEGIN;
-- Uma escalada que espera o Jean, com o aviso dela.
CREATE FUNCTION pg_temp.escalada(p_contato bigint, p_mensagem bigint, p_saida text, p_tipo text, p_frase text) RETURNS jsonb LANGUAGE sql AS $f$
  WITH e AS (INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (p_contato, p_mensagem, p_saida, p_tipo, p_frase) RETURNING id)
  SELECT jsonb_build_object('evento', 'escalada', 'escalada_id', id, 'detalhe', 'escalada ' || id || ' Contato inventado (' || p_tipo || ')') FROM e $f$;
CREATE FUNCTION pg_temp.sai(p_ev text, p_det text, p_mi bigint DEFAULT NULL) RETURNS boolean LANGUAGE sql AS $f$
  SELECT ml.aviso_vai_agora(p_ev, p_mi) AND NOT ml.aviso_so_informa(p_ev, p_mi, p_det) AND NOT (ml.rota_com_fila(p_ev, p_det, p_mi)->>'so_registro')::boolean $f$;
DO $t$
DECLARE
  h text[] := ARRAY(SELECT encode(sha256(convert_to('i352' || g, 'UTF8')), 'hex') FROM generate_series(1, 5) g);
  r jsonb; v jsonb; d jsonb; m bigint; k bigint[]; e_auto bigint; e_gente bigint; e_preco bigint; msg bigint; ev text; det text; x record; t time;
  as10 timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  amanha date := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1; hora int := extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  UPDATE ml.escaladas SET estado = 'usada' WHERE estado = 'esperando';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.lead_novo';
  r := ml.criar_missao(jsonb_build_object('objetivo','Missão inventada 352','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        (SELECT jsonb_agg(jsonb_build_object('tipo','pessoa','nome', (ARRAY['Ana','Bia','Caio','Davi','Eva'])[g] || ' Sobrenome Exemplo','numero','11 3456-72' || '0' || g,
           'numero_hmac',h[g],'origem','indicacao_jean','origem_detalhe','s','base_legal','b')) FROM generate_series(1, 5) g));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  k := ARRAY(SELECT c.id FROM ml.contatos c WHERE c.missao_id = m ORDER BY c.nome);
  UPDATE ml.contatos SET estado = 'contatado', ativo = true, marca = 'rxsync' WHERE missao_id = m;

  -- 1. Pede uma decisão ou avisa de perigo: entra na fila, e não no 30 direto; à noite, espera; de manhã, sai uma vez, com o texto inteiro.
  FOR ev, det IN VALUES ('missao_parada', '6'), ('parecer_pronto', ''),
      ('fim_dos_retornos', jsonb_build_object('contato', k[4], 'preso', 'missao_pausada')::text) LOOP
    DELETE FROM ml.falhas_a_avisar;
    ASSERT NOT ml.aviso_so_informa(ev, m, det), ev || ' não sai';
    ASSERT NOT pg_temp.sai(ev, det, m), ev || ' saiu sem passar pela fila';
    ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar WHERE evento = ev AND detalhe = det AND missao_id = m), ev || ' não entrou na fila, uma vez';
    FOREACH t IN ARRAY ARRAY['21:00', '23:59', '03:00', '07:59']::time[] LOOP
      ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_rodada((amanha + t) AT TIME ZONE 'America/Sao_Paulo')), ev || ' acordaria o Jean às ' || t;
    END LOOP;
    SELECT * INTO x FROM ml.avisos_da_rodada((amanha + 1 + time '08:00') AT TIME ZONE 'America/Sao_Paulo');
    ASSERT x.evento = ev AND x.missao_id = m AND substring(x.detalhe FROM 8)::jsonb->1->>'d' IS NOT DISTINCT FROM det, ev || ' não saiu de manhã: ' || COALESCE(x.detalhe, 'nada');
    ASSERT ml.rota_com_fila(x.evento, x.detalhe, m) = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}', ev || ' foi por outro canal';
    ASSERT ml.falhas_avisadas(x.detalhe) = 1 AND NOT EXISTS (SELECT 1 FROM ml.avisos_da_rodada((amanha + 3 + time '09:00') AT TIME ZONE 'America/Sao_Paulo')), ev || ' repetiu depois de confirmado';
  END LOOP;
  -- O alarme e o lembrete que o Jean marcou não esperam a manhã.
  DELETE FROM ml.falhas_a_avisar; PERFORM ml.por_na_fila('lembrete', 'Um remédio');
  ASSERT EXISTS (SELECT 1 FROM ml.avisos_da_rodada((amanha + time '03:00') AT TIME ZONE 'America/Sao_Paulo')), 'o lembrete esperou a manhã';
  DELETE FROM ml.falhas_a_avisar;

  -- 2. O que o 30 já mandava na hora continua na hora, a qualquer hora.
  FOREACH ev IN ARRAY ARRAY['lead_novo','lead','quer_fechar','precisa_do_jean','reuniao','ficha_de_passagem','ficha_secretaria','indicacao','correcao',
      'conferir_resposta','correcao_vencida','reuniao_vencida','mensagem_retida','revisora_reteve','saida_retida','lote_para_aprovar','depois_da_missao',
      'voltou_a_escrever','mensagem_de_fora','mensagem_depois_do_parecer','recado','recado_urgente','lembrete','teto_de_respostas',
      'protecao','mesma_pessoa','numero_caiu','numero_voltou','fora_do_ar','falha','falha_continua','falha_voltou',
      'troca_modelo','teto_do_dia','resumo','ajuda_no_teste','promessa_vencida','escaladas_esperando','evento_que_nao_existe'] LOOP
    ASSERT NOT ml.aviso_so_informa(ev, m, '{}') AND NOT ml.aviso_espera_o_dia(ev), ev || ' não vai na hora';
  END LOOP;
  FOREACH ev IN ARRAY ARRAY['cliente.cancelamento','whatsapp.caiu'] LOOP
    ASSERT pg_temp.sai('retomada', jsonb_build_object('gatilho', ev)::text, m), ev || ' não foi na hora';
  END LOOP;
  ASSERT pg_temp.sai('contato_respondeu', jsonb_build_object('contato', k[1], 'parada', 'contato_pausado')::text, m), 'respondeu e ela não segue';
  ASSERT pg_temp.sai('contato_respondeu', jsonb_build_object('contato', k[1], 'sem_resposta', true)::text, m), 'a pessoa sem resposta';
  ASSERT pg_temp.sai('contato_respondeu', '{"contato": 1', m) AND NOT ml.aviso_so_informa('fim_dos_retornos', m, '{"contato": 1'), 'o detalhe que não se lê sai';

  -- 3. O que só informa não sai, nem entra na fila.
  FOR ev, det IN VALUES ('abertura_adiada', '4'), ('esquecido', ''),
      -- Desde a DEC-626:
      ('sem_receber', '3'), ('conta_apagada', '{}'), ('fim_dos_retornos', jsonb_build_object('contato', k[4], 'missao_encerrada', true)::text), ('retomada', '{"gatilho": "cobranca.atrasada"}'),
      ('fim_dos_retornos', jsonb_build_object('contato', k[4])::text), ('fim_dos_retornos', jsonb_build_object('contato', k[4], 'preso', 'retomada_desmentida')::text),
      ('contato_respondeu', jsonb_build_object('contato', k[1])::text), ('retomada', '{"gatilho": "ficha.iniciada"}'),
      ('resposta_retida', jsonb_build_object('contato', k[1], 'resposta_pronta', 'x')::text) LOOP
    ASSERT NOT pg_temp.sai(ev, det, m) AND ml.por_na_fila(ev, det, m) AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar), ev || ' ainda sai: ' || det;
  END LOOP;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.lead_novo';
  ASSERT pg_temp.sai('retomada', '{"gatilho": "ficha.iniciada"}', m), 'sem o aviso do lead, a vez é o único aviso';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.lead_novo';

  -- 4. A escalada: a que nasceu só de resposta automática não sai na hora; a de gente, sim.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k[2], h[2], 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '2 days', now() - interval '2 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k[2], h[2], 'entrada', 'Olá! Seja bem-vindo(a). Ficamos felizes com seu contato. Para que possamos te atender da melhor forma, poderia por gentileza nos informar seu nome.',
          'recebida', now() - interval '2 days' + interval '3 seconds') RETURNING id INTO msg;
  r := pg_temp.escalada(k[2], msg, 'escalar', 'excecao', 'Só resposta automática, sem ninguém na conversa.');
  e_auto := (r->>'escalada_id')::bigint;
  ASSERT ml.escalada_so_automatica(e_auto), 'a escalada de resposta automática';
  ASSERT ml.aviso_so_informa(r->>'evento', m, r->>'detalhe'), 'a escalada automática saiu na hora: ' || r::text;
  -- O mesmo contato, com uma pessoa escrevendo depois: volta a ser de gente.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Quanto custa?', 'recebida') RETURNING id INTO msg;
  ASSERT NOT ml.escalada_so_automatica(e_auto), 'uma pessoa escreveu, e ainda conta como automática';
  DELETE FROM ml.mensagens WHERE id = msg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, tipo) VALUES (k[2], h[2], 'entrada', NULL, 'recebida', 'audio') RETURNING id INTO msg;
  ASSERT NOT ml.escalada_so_automatica(e_auto), 'o áudio é de pessoa';
  DELETE FROM ml.mensagens WHERE id = msg;
  -- A de gente: na hora, mesmo com a palavra "automática" na frase da escalada negada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[3], h[3], 'entrada', 'Vocês atendem convênio de empresa', 'recebida') RETURNING id INTO msg;
  r := ml.escalar_pedido_de_dados(k[3], msg);
  e_gente := (r->>'escalada_id')::bigint;
  UPDATE ml.escaladas SET tipo = 'excecao', frase = 'Não é resposta automática, é uma pessoa.' WHERE id = e_gente;
  ASSERT NOT ml.aviso_so_informa(r->>'evento', m, r->>'detalhe'), 'a escalada de gente não sai';
  ASSERT NOT ml.aviso_so_informa('resposta_retida', m, jsonb_build_object('escalada', e_gente)::text), 'a retida de gente';
  ASSERT NOT ml.aviso_so_informa('pergunta_ao_jean', m, jsonb_build_object('escalada', e_gente)::text), 'a pergunta de gente';
  -- A frase da escalada nunca basta: o texto é de uma pessoa, e a palavra "automática" na frase não muda isso.
  UPDATE ml.mensagens SET texto = 'Pode ser amanhã às 14h com a doutora', criada_em = now() - interval '1 hour' WHERE id = msg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k[3], h[3], 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '1 hour 10 seconds', now() - interval '1 hour 10 seconds');
  UPDATE ml.escaladas SET frase = 'A pessoa quer reunião amanhã; a resposta automática veio antes.' WHERE id = e_gente;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'a frase da escalada bastou';
  UPDATE ml.escaladas SET frase = 'Resposta automática.' WHERE id = e_gente;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'a frase da escalada bastou de novo';
  -- O texto pronto com um pedido no meio, dito devagar: pessoa.
  UPDATE ml.mensagens SET texto = 'Estamos fora do horário de atendimento, pode ser amanhã às 14h com a doutora', criada_em = now() - interval '58 minutes' WHERE id = msg;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'o pedido no meio do texto pronto';
  -- O preço vai sempre na hora, mesmo com texto automático.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, automatica) VALUES (k[4], h[4], 'entrada', 'Olá, recebemos sua mensagem', 'recebida', 'ausencia') RETURNING id INTO msg;
  r := pg_temp.escalada(k[4], msg, 'escalar', 'preco', 'Frase inventada.');
  e_preco := (r->>'escalada_id')::bigint;
  ASSERT NOT ml.aviso_so_informa(r->>'evento', m, r->>'detalhe'), 'o preço não sai';
  -- O lembrete do dia: um só, com todas as que esperam, também a automática: nenhuma fica sem o Jean saber (trava 130).
  UPDATE ml.escaladas SET criada_em = as10 - interval '2 days' WHERE id IN (e_auto, e_gente, e_preco);
  v := ml.escaladas_para_lembrar(as10); d := (v->0->>'detalhe')::jsonb;
  ASSERT jsonb_array_length(v) = 1 AND (d->>'total')::int = 3 AND d->'escaladas' @> jsonb_build_array(jsonb_build_object('esc', e_auto)), 'o lembrete: ' || v::text;
  ASSERT NOT ml.aviso_so_informa('escaladas_esperando', NULL, v->0->>'detalhe'), 'o lembrete não sai';
  ASSERT ml.escaladas_para_lembrar(as10 + interval '1 hour') = '[]', 'o lembrete saiu duas vezes no dia';

  -- 5. A preferência da missão manda, e o resumo da missão sai só quando o Jean pediu, na hora dele.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo() z WHERE z.missao_id = m), 'o resumo saiu sem pedido';
  PERFORM ml.mudar_avisos(m, 'não me avise'); ASSERT NOT ml.aviso_vai_agora('quer_fechar', m) AND NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo() z WHERE z.missao_id = m), 'não me avise';
  PERFORM ml.mudar_avisos(m, 'só no resumo'); ASSERT NOT ml.aviso_vai_agora('quer_fechar', m) AND ml.aviso_vai_agora('missao_parada', m), 'só no resumo';
  PERFORM ml.mudar_avisos(m, 'me avise na hora'); ASSERT NOT ml.aviso_so_informa('abertura_adiada', m, '6'), 'me avise na hora';
  PERFORM ml.mudar_avisos(m, 'não precisa ser na hora'); ASSERT ml.aviso_so_informa('abertura_adiada', m, '6'), 'o na hora negado';
  PERFORM ml.mudar_avisos(m, 'resumo às ' || hora || 'h'); ASSERT EXISTS (SELECT 1 FROM ml.missoes_para_resumo() z WHERE z.missao_id = m), 'o resumo que o Jean pediu não saiu';
  PERFORM ml.mudar_avisos(m, 'sem resumo'); ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo() z WHERE z.missao_id = m), 'sem resumo';

  -- 6. Sem sobra: nenhuma função cita o que saiu; o que o Jean ligou e desligou continua no registro.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE nome IN ('geral.melhorias', 'geral.resumo_dia', 'geral.resumo_semana', 'rxsync.funil', 'avx.email', 'avx.orcamento_fornecedores')), 'um touch point ficou';
  SELECT string_agg(p.proname, ', ') INTO det FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace WHERE s.nspname = 'ml'
    AND p.prosrc ~ 'ml\.(melhorias|resumos|avisos_do_resumo|avisos_na_hora|pedidos_de_orcamento|avx_email\w*|resumo_do_dia|resumos_a_mandar|perguntas_do_dia|aviso_para_o_resumo|guardar_para_o_resumo)\M|geral\.(melhorias|resumo_)|rxsync\.funil';
  ASSERT det IS NULL, 'ainda citam o que saiu: ' || det;
  INSERT INTO ml.touch_points_registro (nome, de, para) VALUES ('geral.resumo_dia', false, true);
END
$t$;
-- 7. A tabela com linha fica inteira; a vazia sai (o mesmo bloco do sql/353).
CREATE TABLE ml.melhorias (id bigint); INSERT INTO ml.melhorias VALUES (1); CREATE TABLE ml.resumos (id bigint);
\ir ../../sql/353_sai_o_que_ninguem_usa.sql
DO $t$ BEGIN ASSERT (SELECT count(*) = 1 FROM ml.melhorias) AND to_regclass('ml.resumos') IS NULL, 'a tabela com linha saiu, ou a vazia ficou'; END $t$;
-- 8. Juntos e com teto (o defeito da revisão): 13 paradas são 1 mensagem, 5 retornos presos são 1, e nunca duas em 30 minutos, somando os tipos.
DELETE FROM ml.falhas_a_avisar;
DO $t$
DECLARE
  dia date := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1; t0 timestamptz; m bigint[] := '{}'; k bigint[]; r jsonb; x record; j jsonb; n int; i int; g jsonb;
BEGIN
  t0 := (dia + time '08:00') AT TIME ZONE 'America/Sao_Paulo';
  FOR i IN 1..13 LOOP
    r := ml.criar_missao(jsonb_build_object('objetivo','Parada inventada ' || i,'publico','p','em_nome_de','o Jean','aprovar_antes',true),
      jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa' || i || ' Exemplo','numero','11 3457-' || '7' || lpad(i::text, 3, '0'),
        'numero_hmac',encode(sha256(convert_to('j352' || i, 'UTF8')), 'hex'),'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
    ASSERT (r->>'ok')::boolean, 'a missão ' || i || ': ' || r::text;
    m := m || (r->>'missao_id')::bigint;
  END LOOP;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = ANY (m);
  k := ARRAY(SELECT c.id FROM ml.contatos c WHERE c.missao_id = ANY (m) ORDER BY c.id LIMIT 5);
  -- Na madrugada, uma por minuto, como o 22 faz; às 8h, uma só mensagem, com as 13.
  FOR i IN 1..13 LOOP PERFORM ml.por_na_fila('missao_parada', '6', m[i]); END LOOP;
  UPDATE ml.falhas_a_avisar SET criado_em = t0 - interval '1 hour';
  n := 0;
  FOR i IN 0..85 LOOP
    FOR x IN SELECT * FROM ml.avisos_da_rodada(t0 + i * interval '20 seconds') LOOP
      n := n + 1; j := (substring(x.detalhe FROM 8)::jsonb->1->>'d')::jsonb; g := j->'grupos'->0;
      ASSERT x.evento = 'avisos_juntos' AND g->>'g' = 'missao_parada' AND (g->>'n')::int = 13 AND jsonb_array_length(g->'i') = 13, 'não juntou: ' || x.detalhe;
      ASSERT g->'i'->0->>'missao' LIKE '%arada inventada 1%' AND g->'i'->0->>'det' = '6', 'sem o nome: ' || (g->'i'->0)::text;
      ASSERT ml.rota_com_fila(x.evento, x.detalhe, NULL)->>'canal' = 'whatsapp' AND ml.aviso_vai_agora(x.evento, NULL) AND NOT ml.aviso_so_informa(x.evento, NULL, x.detalhe), 'o 30 não mandaria';
      ASSERT ml.falhas_avisadas(x.detalhe) = 13, 'não confirmou as 13';
      UPDATE ml.falhas_a_avisar SET dito_em = t0 + i * interval '20 seconds' WHERE dito_em IS NOT NULL;
    END LOOP;
  END LOOP;
  ASSERT n = 1, '13 paradas deram ' || n || ' mensagens';
  -- No meio dos 30 minutos chegam 5 retornos presos, um parecer e a missão parada que já encerrou: esperam, e vão juntos, sem a encerrada.
  FOR i IN 1..5 LOOP PERFORM ml.por_na_fila('fim_dos_retornos', jsonb_build_object('contato', k[i], 'preso', 'missao_pausada')::text, m[i]); END LOOP;
  PERFORM ml.por_na_fila('parecer_pronto', '', m[1]); PERFORM ml.por_na_fila('missao_parada', '7', m[13]);
  UPDATE ml.falhas_a_avisar SET criado_em = t0 + interval '5 minutes' WHERE dito_em IS NULL;
  ASSERT (ml.comando_pausar_missao(m[13], 'encerrar', false, '{}', NULL)->>'ok')::boolean, 'encerrar uma';
  FOR i IN 16..89 LOOP
    ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_rodada(t0 + i * interval '20 seconds')), 'a segunda saiu antes dos 30 minutos, aos ' || i * 20 || ' segundos';
  END LOOP;
  SELECT * INTO x FROM ml.avisos_da_rodada(t0 + interval '30 minutes 20 seconds');
  j := (substring(x.detalhe FROM 8)::jsonb->1->>'d')::jsonb;
  ASSERT x.evento = 'avisos_juntos' AND jsonb_array_length(j->'grupos') = 2 AND j->'grupos' @> '[{"g": "preso", "n": 5}, {"g": "parecer_pronto", "n": 1}]', 'o que esperou não foi junto: ' || COALESCE(x.detalhe, 'nada');
  -- Sem a confirmação, tenta de novo o mesmo lote, e não outro.
  ASSERT ml.falhas_devolver(x.detalhe) > 0, 'não devolveu';
  UPDATE ml.falhas_a_avisar SET tentar_de = t0 + interval '61 minutes' WHERE dito_em IS NULL AND sem_aviso_em IS NULL;
  SELECT count(*) INTO n FROM ml.avisos_da_rodada(t0 + interval '62 minutes') z WHERE split_part(z.detalhe, ':', 1) = split_part(x.detalhe, ':', 1);
  ASSERT n = 1, 'a tentativa seguinte: ' || n;
  DELETE FROM ml.falhas_a_avisar;

  -- 9. O "encerra todas": o que ela perguntou está na conversa com o Jean; as que faltam encerram, e a já encerrada não segura as outras.
  FOR i IN 1..3 LOOP PERFORM ml.por_na_fila('missao_parada', '6', m[i]); END LOOP;
  UPDATE ml.falhas_a_avisar SET dito_em = now(), pego_em = now();
  INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('avisos_juntos', 'whatsapp', now());
  ASSERT (SELECT y->'missoes' FROM jsonb_array_elements(ml.conversa_com_jean()) y WHERE y->>'evento' = 'avisos_juntos') = to_jsonb(m[1:3]), 'a conversa não diz de quais ela perguntou: ' || ml.conversa_com_jean()::text;
  UPDATE ml.missoes SET perguntou_encerrar_em = now() WHERE id = ANY (m);
  SELECT COALESCE(max(id), 0) INTO n FROM ml.comandos;
  r := ml.criar_ordem_pendente('encerrar_missao', jsonb_build_object('acao', 'encerrar', 'agradecer', false, 'missao_id', m[1]::text, 'missoes', to_jsonb(m)));
  ASSERT COALESCE((r->>'ok')::boolean, true) AND EXISTS (SELECT 1 FROM ml.ordens_pendentes o WHERE o.campos->'missoes' = to_jsonb(m)), 'a ordem perdeu a lista: ' || r::text;
  r := ml.encerrar_missoes(m);
  ASSERT (r->>'ok')::boolean AND (r->>'encerradas')::int = 12 AND r->'nao_deu' = jsonb_build_array(jsonb_build_object('missao_id', m[13], 'motivo', 'ja_encerrada')) AND NOT EXISTS (SELECT 1 FROM ml.missoes z WHERE z.id = ANY (m) AND z.estado <> 'encerrada'), 'encerrar todas: ' || r::text;
  ASSERT (ml.resultado_do_comando(n, 'pausar_missao')->>'quantas')::int = (r->>'encerradas')::int, 'a conta do 17: ' || ml.resultado_do_comando(n, 'pausar_missao')::text;
  DELETE FROM ml.falhas_a_avisar;
END
$t$;
-- 9b. Quem escolhe os números é a IA; quem deixa encerrar é o banco. A lista misturada encerra só as perguntadas, no "pode" e outra vez na hora.
DO $t$
DECLARE
  m bigint[] := '{}'; r jsonb; i int; v_sec bigint; v_per bigint; v_velha bigint; v_lista jsonb;
  nomes text[] := ARRAY['o orçamento das camisetas azuis', 'o orçamento das camisetas pretas', 'o orçamento das canecas', 'o que entrou depois', 'a do site', 'a pergunta velha', 'a repetida', 'a repetida', 'a que está na fila', 'a secretária do teste'];
BEGIN
  UPDATE ml.missoes SET perguntou_encerrar_em = NULL; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.avisos;
  FOR i IN 1..10 LOOP
    r := ml.criar_missao(jsonb_build_object('objetivo','Mistura inventada ' || i,'publico','p','em_nome_de','o Jean','aprovar_antes',true),
      jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Gente' || i || ' Exemplo','numero','11 3458-' || '7' || lpad(i::text, 3, '0'),
        'numero_hmac',encode(sha256(convert_to('k352' || i, 'UTF8')), 'hex'),'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
    ASSERT (r->>'ok')::boolean, 'a missão ' || i || ': ' || r::text;
    m := m || (r->>'missao_id')::bigint;
    UPDATE ml.missoes SET estado = 'em_andamento', apelido = nomes[i], perguntou_encerrar_em = now() - interval '9 hours' WHERE id = m[i];
  END LOOP;
  UPDATE ml.missoes SET perguntou_encerrar_em = NULL WHERE id IN (m[4], m[7], m[8]);
  UPDATE ml.missoes SET perguntou_encerrar_em = now() - interval '49 hours' WHERE id = m[6];
  v_velha := m[6]; v_sec := m[10];
  UPDATE ml.missoes SET papel = 'secretaria' WHERE id = v_sec;
  v_per := ml.missao_permanente('rxsync');
  ASSERT v_per IS NOT NULL, 'sem a permanente';
  UPDATE ml.missoes SET perguntou_encerrar_em = now() WHERE id = v_per;
  PERFORM ml.por_na_fila('missao_parada', '6', m[9]);
  v_lista := to_jsonb(ARRAY[m[1], m[2], m[3], v_sec, v_per, m[4], v_velha, m[9], 987654321]);
  -- Antes do "pode": a ordem guardada e o texto só têm as 3.
  r := ml.guardar_ordem('encerrar_missao', jsonb_build_object('acao', 'encerrar', 'agradecer', false, 'missao_id', v_sec::text, 'missoes', v_lista), 'Encerra todas');
  ASSERT (r->>'ok')::boolean AND r->'campos'->'missoes' = to_jsonb(ARRAY[m[1]::text, m[2]::text, m[3]::text]) AND r->'campos'->>'missao_id' = m[1]::text, 'a lista conferida: ' || r::text;
  ASSERT jsonb_array_length(r->'encerrar') = 3 AND r->'encerrar'->0->>'nome' = nomes[1] AND (r->>'ficam')::int = 5, 'o que o "pode" diz: ' || r::text;
  ASSERT (SELECT o.campos->'missoes' = r->'campos'->'missoes' FROM ml.ordens_pendentes o ORDER BY o.id DESC LIMIT 1), 'a ordem guardada tem outra lista';
  -- Só o que não pode, ou o que não existe: nada espera o "pode".
  r := ml.guardar_ordem('encerrar_missao', jsonb_build_object('acao', 'encerrar', 'missoes', to_jsonb(ARRAY[v_sec, v_per, 987654321])), 'Encerra todas');
  ASSERT r->>'motivo' = 'encerrar_nenhuma', 'guardou sem nenhuma: ' || r::text;
  -- O nome que serve a duas: pergunta. O nome inteiro, o número e o "menos" tiram a dúvida.
  FOR i IN 1..2 LOOP
    r := ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(ARRAY[m[i], m[3]])), 'encerra a das camisetas e a das canecas');
    ASSERT r->>'motivo' = 'encerrar_qual' AND jsonb_array_length(r->'opcoes') = 2 AND r->'opcoes'->1->>'nome' = nomes[2], 'escolheu sem perguntar: ' || r::text;
  END LOOP;
  ASSERT (ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(m[1:2])), 'encerra as das camisetas')->>'ok')::boolean, 'as duas juntas não têm dúvida';
  ASSERT (ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(ARRAY[m[1], m[3]])), 'a das camisetas azuis e a das canecas')->>'ok')::boolean, 'o nome inteiro';
  ASSERT (ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(ARRAY[m[1], m[3]])), 'todas menos a das camisetas pretas')->>'ok')::boolean, 'o menos com o nome inteiro';
  ASSERT ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(ARRAY[m[1], m[3]])), 'todas menos a das camisetas')->>'motivo' = 'encerrar_qual', 'o menos que serve a duas';
  -- Uma só: como sempre sem o aviso junto; em resposta a ele, o nome que serve a duas pergunta, e o número resolve.
  v_lista := jsonb_build_object('acao', 'encerrar', 'missao_id', m[1]::text, 'agradecer', true, 'mensagem', 'Obrigada');
  ASSERT ml.conferir_encerrar(v_lista, 'encerra a das camisetas') = jsonb_build_object('ok', true, 'campos', v_lista), 'a ordem de uma mudou';
  INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('avisos_juntos', 'whatsapp', now());
  ASSERT ml.conferir_encerrar(v_lista, 'encerra a das camisetas')->>'motivo' = 'encerrar_qual', 'uma só, sem perguntar qual';
  ASSERT ml.conferir_encerrar(v_lista, 'a ' || m[1]) = jsonb_build_object('ok', true, 'campos', v_lista), 'o número não tirou a dúvida: ' || ml.conferir_encerrar(v_lista, 'a ' || m[1])::text || ml.palavras_do_nome('a ' || m[1])::text;
  ASSERT ml.conferir_encerrar(jsonb_build_object('missao_id', v_sec::text), 'encerra a secretária')->>'ok' = 'true', 'a ordem direta de uma, fora do aviso, mudou';
  UPDATE ml.missoes SET perguntou_encerrar_em = now() WHERE id IN (m[7], m[8]);
  ASSERT ml.conferir_encerrar(jsonb_build_object('missoes', to_jsonb(ARRAY[m[3], m[7]])), 'encerra essas duas')->>'motivo' = 'encerrar_qual', 'o nome igual sem perguntar';
  UPDATE ml.missoes SET perguntou_encerrar_em = NULL WHERE id IN (m[7], m[8]);
  -- Na hora, a mesma conferência: mesmo com a lista inteira, só as 3 encerram, e o resto fica aberto com o motivo.
  r := ml.encerrar_missoes(ARRAY[m[1], m[2], m[3], v_sec, v_per, m[4], v_velha, m[9], 987654321]);
  ASSERT (r->>'encerradas')::int = 3 AND (SELECT count(*) = 3 FROM ml.missoes z WHERE z.id = ANY (m[1:3]) AND z.estado = 'encerrada'), 'as 3: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes z WHERE z.id = ANY (ARRAY[v_sec, v_per, m[4], v_velha, m[9]]) AND z.estado = 'encerrada'), 'encerrou uma que não podia';
  ASSERT (SELECT jsonb_object_agg(x->>'missao_id', x->>'motivo') FROM jsonb_array_elements(r->'nao_deu') x) = jsonb_build_object(v_sec, 'secretaria', v_per, 'permanente',  m[4], 'nao_perguntou', v_velha, 'nao_perguntou', m[9], 'nao_perguntou', 987654321, 'nao_existe'), 'os motivos: ' || r::text;
  DELETE FROM ml.falhas_a_avisar;
END
$t$;
-- 10. O que esperava o resumo do dia e pede uma decisão passa à fila; o que só informa, e o que já foi dito, fica (o sql/353, seção 3).
DO $t$ BEGIN ASSERT to_regclass('ml.avisos_do_resumo') IS NULL, 'a tabela vazia do resumo ficou'; END $t$;
CREATE TABLE ml.avisos_do_resumo (id bigint GENERATED ALWAYS AS IDENTITY, evento text, detalhe text NOT NULL DEFAULT '', missao_id bigint, contato_id bigint, criado_em timestamptz DEFAULT now(), dito_em timestamptz);
INSERT INTO ml.avisos_do_resumo (evento, detalhe, contato_id, dito_em) VALUES ('parecer_pronto', '', NULL, NULL),
  ('fim_dos_retornos', 'preso missao_pausada', (SELECT max(id) FROM ml.contatos), NULL), ('fim_dos_retornos', 'preso retomada_desmentida', (SELECT max(id) FROM ml.contatos), NULL),
  ('fim_dos_retornos', '', (SELECT max(id) FROM ml.contatos), NULL), ('contato_respondeu', '', NULL, NULL), ('esquecido', '', NULL, NULL), ('sem_receber', '3', NULL, now());
\ir ../../sql/353_sai_o_que_ninguem_usa.sql
\ir ../../sql/353_sai_o_que_ninguem_usa.sql
DO $t$ BEGIN
  ASSERT (SELECT array_agg(evento ORDER BY evento) = '{fim_dos_retornos,parecer_pronto}' FROM ml.falhas_a_avisar WHERE dito_em IS NULL), 'o que passou à fila: ' || (SELECT string_agg(evento, ', ') FROM ml.falhas_a_avisar);
  ASSERT (SELECT count(*) = 4 FROM ml.avisos_do_resumo WHERE dito_em IS NULL) AND (SELECT count(*) = 7 FROM ml.avisos_do_resumo), 'o que só informa saiu da tabela';
  ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar WHERE detalhe::text LIKE '%"preso": "missao_pausada"%'), 'o detalhe do preso';
END $t$;
ROLLBACK;
