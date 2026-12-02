-- Teste: os lembretes do Jean e a marcação de horário pela secretária, pendente 24 horas e só com o "pode" (DEC-111). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; s bigint; k bigint; k2 bigint; m bigint; livre timestamptz; livres jsonb; n int;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- O lembrete: o texto, o dia e a hora; no passado ou sem texto, não.
  ASSERT ml.comando_lembrete('', '2030-01-10 09:00')->>'motivo' = 'lembrete_sem_texto', 'lembrete sem texto';
  ASSERT ml.comando_lembrete('Ligar', '2020-01-10 09:00')->>'motivo' = 'lembrete_hora_invalida', 'lembrete no passado';
  ASSERT ml.comando_lembrete('Ligar', 'amanhã cedo')->>'motivo' = 'lembrete_hora_invalida', 'lembrete sem hora';
  r := ml.comando_lembrete('Ligar para o fornecedor: o das caixas', to_char((now() + interval '2 hours') AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI'));
  ASSERT (r->>'ok')::boolean AND r->>'quando' ~ '^(segunda|terça|quarta|quinta|sexta|sábado|domingo), \d{2}/\d{2}, às \d{1,2}h', 'o lembrete: ' || r::text;
  ASSERT (SELECT texto FROM ml.lembretes WHERE id = (r->>'lembrete_id')::bigint) NOT LIKE '%:%', 'o lembrete com dois-pontos';
  ASSERT jsonb_array_length(ml.lembretes_devidos()) = 0, 'deu o lembrete antes da hora';
  ASSERT jsonb_array_length(ml.ler_estado()->'lembretes') = 1, 'o lembrete não está na leitura';
  UPDATE ml.lembretes SET quando = now() - interval '1 minute';
  ASSERT ml.lembretes_devidos()->0->>'texto' LIKE 'Ligar para o fornecedor%', 'não deu o lembrete na hora';
  ASSERT jsonb_array_length(ml.lembretes_devidos()) = 0, 'deu o lembrete duas vezes';
  UPDATE ml.lembretes SET dado_em = now() - interval '31 days';
  PERFORM ml.lembretes_devidos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.lembretes), 'o lembrete de 31 dias ficou';

  -- A secretária e duas pessoas.
  s := (ml.comando_criar_missao('{"papel": "secretaria"}', '[]', NULL)->>'missao_id')::bigint;
  PERFORM ml.receber_e_atender(encode(sha256('ag1'::bytea), 'hex'), encode(sha256('ag1'::bytea), 'hex'), false, 'Quero marcar com o Jean', 'texto', '{}', '11 98765-0101', 'Pessoa Um');
  PERFORM ml.receber_e_atender(encode(sha256('ag2'::bytea), 'hex'), encode(sha256('ag2'::bytea), 'hex'), false, 'Eu também', 'texto', '{}', '11 98765-0102', 'Pessoa Dois');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = encode(sha256('ag1'::bytea), 'hex'));
  k2 := (SELECT id FROM ml.contatos WHERE numero_hmac = encode(sha256('ag2'::bytea), 'hex'));
  livre := date_trunc('hour', now()) + interval '2 days';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));

  -- Só um horário que o servidor leu como livre (a IA não inventa horário).
  ASSERT ml.pedir_marcacao(k, to_char((livre + interval '1 hour') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'Reunião', livres) IS NULL, 'marcou fora da lista';
  ASSERT ml.pedir_marcacao(k, 'amanhã', 'Reunião', livres) IS NULL, 'marcou sem hora';
  r := ml.pedir_marcacao(k, livres->>0, 'Reunião sobre a obra', livres);
  ASSERT r->>'aviso' = 'marcacao_pendente' AND r->>'detalhe' LIKE 'Pessoa Um, %, Reunião sobre a obra', 'a marcação: ' || COALESCE(r::text, 'nulo');
  m := (r->>'marcacao_id')::bigint;
  ASSERT (SELECT estado = 'pendente' AND expira_em <= now() + interval '24 hours' FROM ml.marcacoes WHERE id = m), 'não ficou pendente 24 horas';
  ASSERT ml.pedir_marcacao(k, livres->>0, 'Reunião sobre a obra', livres)->>'ja_pedida' = 'true', 'avisou duas vezes a mesma marcação';
  -- O mesmo horário para outra pessoa, não; e ele aparece como tomado para o 53.
  ASSERT ml.pedir_marcacao(k2, livres->>0, 'Outra', livres) IS NULL, 'marcou duas pessoas no mesmo horário';
  ASSERT jsonb_array_length(ml.agenda_regras()->'tomados') = 1, 'o horário pendente não está tomado';
  -- O "pode" do Jean confirma a última ordem: a da marcação.
  r := ml.confirmar_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->>'comando' = 'confirmar_marcacao' AND (r->'campos'->>'marcacao_id')::bigint = m, 'o pode não pegou a marcação: ' || r::text;
  -- Confirmar devolve o que marcar; a agenda fora deixa pendente; confirmada, a pessoa recebe a resposta na hora.
  r := ml.decidir_marcacao(m, NULL, 'confirmar');
  ASSERT r->>'acao' = 'marcar' AND r->>'inicio' = livres->>0 AND r->>'titulo' NOT LIKE '%Pessoa Um%', 'o que marcar: ' || r::text;
  ASSERT ml.decidir_marcacao(m, NULL, 'confirmar')->>'motivo' = 'marcacao_invalida', 'dois confirmar seguidos marcariam duas vezes';
  ASSERT ml.marcacao_feita(m, 'falhou', NULL, NULL)->>'motivo' = 'agenda_fora', 'a agenda fora';
  ASSERT (SELECT estado FROM ml.marcacoes WHERE id = m) = 'pendente', 'a agenda fora perdeu a marcação';
  ASSERT (ml.marcacao_feita(m, 'confirmada', 'evento1', 'agenda1')->>'ok')::boolean, 'não confirmou';
  ASSERT (SELECT calendario_id FROM ml.agenda_config) = 'agenda1', 'não guardou a agenda dela';
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' ORDER BY id DESC LIMIT 1) LIKE 'Combinado, ficou marcado com o Jean para %', 'a confirmação à pessoa';
  ASSERT (ml.liberar_envio((SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'))->>'liberar')::boolean, 'a confirmação esperou';
  ASSERT ml.decidir_marcacao(m, NULL, 'confirmar')->>'motivo' = 'marcacao_invalida', 'confirmou duas vezes';

  -- A agenda dela apagada pelo Jean: esquece, para criar outra.
  UPDATE ml.marcacoes SET estado = 'pendente' WHERE id = m;
  PERFORM ml.marcacao_feita(m, 'falhou', NULL, 'apagada');
  ASSERT (SELECT calendario_id FROM ml.agenda_config) IS NULL, 'não esqueceu a agenda apagada';
  UPDATE ml.marcacoes SET estado = 'confirmada' WHERE id = m;
  -- Recusar: a pessoa fica sabendo.
  livre := livre + interval '1 day';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  m := (ml.pedir_marcacao(k2, livres->>0, NULL, livres)->>'marcacao_id')::bigint;
  ASSERT ml.decidir_marcacao(NULL, k2, 'recusar')->>'acao' = 'recusada', 'não recusou pela pessoa';
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida' ORDER BY id DESC LIMIT 1) LIKE 'O Jean não vai conseguir %', 'a recusa à pessoa';

  -- 24 horas sem resposta: vence, e a pessoa fica sabendo.
  livre := livre + interval '1 day';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  m := (ml.pedir_marcacao(k2, livres->>0, NULL, livres)->>'marcacao_id')::bigint;
  ASSERT jsonb_array_length((SELECT mm->'marcacoes' FROM jsonb_array_elements(ml.ler_estado()->'missoes') mm WHERE (mm->>'id')::bigint = s)) = 2, 'as marcações na leitura';
  UPDATE ml.marcacoes SET expira_em = now() - interval '1 minute' WHERE id = m;
  ASSERT ml.decidir_marcacao(m, NULL, 'confirmar')->>'motivo' = 'marcacao_vencida', 'confirmou a vencida';
  n := ml.marcacoes_vencidas();
  ASSERT n = 1 AND (SELECT estado FROM ml.marcacoes WHERE id = m) = 'vencida', 'não venceu';
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida' ORDER BY id DESC LIMIT 1) LIKE 'O Jean não conseguiu confirmar%', 'a pessoa não soube';
  -- Uma ordem do Jean esperando o "pode" não é descartada por um pedido de horário: o aviso diz para ele pedir depois.
  PERFORM ml.criar_ordem_pendente('mudar_janela', '{"missao_id": 1}');
  livre := livre + interval '1 day';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  r := ml.pedir_marcacao(k, livres->>0, NULL, livres);
  ASSERT r->>'aviso' = 'marcacao_pendente_sem_pode', 'o aviso com a ordem do Jean esperando: ' || COALESCE(r::text, 'nulo');
  ASSERT (SELECT comando FROM ml.ordens_pendentes WHERE NOT descartada AND usada_em IS NULL ORDER BY id DESC LIMIT 1) = 'mudar_janela', 'descartou a ordem do Jean';
  -- Até 3 pedidos por pessoa em 24 horas.
  livre := livre + interval '1 day';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  ASSERT (SELECT count(*) FROM ml.marcacoes WHERE contato_id = k2) = 2 AND ml.pedir_marcacao(k2, livres->>0, NULL, livres) IS NOT NULL, 'o terceiro pedido';
  livre := livre + interval '1 day';
  livres := jsonb_build_array(to_char(livre AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  ASSERT ml.pedir_marcacao(k2, livres->>0, NULL, livres)->>'limite' = 'true', 'o quarto pedido em 24 horas';
  -- Na prospecção ou no orçamento, não há marcação.
  ASSERT ml.pedir_marcacao((SELECT min(id) FROM ml.contatos WHERE missao_id <> s), livres->>0, NULL, livres) IS NULL, 'marcou fora da secretária';
  -- Nenhuma mensagem dela com dois-pontos.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE direcao = 'saida' AND contato_id IN (k, k2) AND texto ~ '[:—–…]'), 'mensagem com os sinais';
END
$t$;
ROLLBACK;
