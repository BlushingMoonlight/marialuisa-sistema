-- Teste: os lembretes do Jean (DEC-111) e a agenda só pelo Projeto: o pedido de horário vira recado, e o Jean responde à pessoa por um recado na secretária (DEC-114). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; s bigint; k bigint; m bigint;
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

  -- A agenda só pelo Projeto (DEC-114): a marcação pelo WhatsApp saiu; o pedido de horário é recado, e o Jean, depois
  -- de marcar no Projeto, manda a Maria responder à pessoa por um recado na secretária.
  ASSERT to_regclass('ml.marcacoes') IS NULL AND to_regclass('ml.agenda_config') IS NULL, 'as tabelas da marcação ficaram';
  ASSERT to_regprocedure('ml.decidir_marcacao(bigint,bigint,text)') IS NULL AND to_regprocedure('ml.marcacao_feita(bigint,text,text,text)') IS NULL, 'as funções da marcação ficaram';
  ASSERT to_regprocedure('ml.pedir_marcacao(bigint,text,text,jsonb)') IS NULL AND to_regprocedure('ml.marcacoes_vencidas()') IS NULL AND to_regprocedure('ml.agenda_regras()') IS NULL, 'as funções vazias da troca ficaram (sql/035)';
  ASSERT NOT (ml.ler_estado()::text LIKE '%marcacoes%'), 'a leitura ainda traz as marcações';
  s := (ml.comando_criar_missao('{"papel": "secretaria"}', '[]', NULL)->>'missao_id')::bigint;
  PERFORM ml.receber_e_atender(encode(sha256('ag1'::bytea), 'hex'), encode(sha256('ag1'::bytea), 'hex'), false, 'Quero marcar com o Jean quinta à tarde', 'texto', '{}', '11 98765-0101', 'Pessoa Um');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = encode(sha256('ag1'::bytea), 'hex'));
  ASSERT ml.gravar_recado(k, 'Pessoa Um', 'quer marcar uma conversa, sugeriu quinta à tarde', 'false')->>'aviso' = 'recado', 'o pedido de horário não virou recado';
  -- O Jean marcou no Projeto e manda a resposta: o recado na secretária sai na hora.
  r := ml.comando_criar_missao(jsonb_build_object('origem', s, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)),
         'Combinado, ficou marcado com o Jean para quinta, às 15h.');
  ASSERT (r->>'ok')::boolean, 'o recado do Jean na secretária: ' || r::text;
  m := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida');
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = m) = 'Combinado, ficou marcado com o Jean para quinta, às 15h.', 'o recado não entrou na fila';
  ASSERT (ml.liberar_envio(m)->>'liberar')::boolean, 'o recado do Jean esperou';
  -- Dias depois (o contato ficou inativo pelos 7 dias), o recado do Jean reabre o contato e sai.
  UPDATE ml.mensagens SET criada_em = now() - interval '8 days', estado = CASE WHEN estado = 'na_fila' THEN 'enviada' ELSE estado END WHERE contato_id = k;
  PERFORM ml.limpeza_diaria();
  ASSERT NOT (SELECT ativo FROM ml.contatos WHERE id = k), 'o contato não ficou inativo';
  r := ml.comando_criar_missao(jsonb_build_object('origem', s, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)),
         'Combinado, então fica para sexta, às 10h.');
  ASSERT (r->>'ok')::boolean AND (SELECT ativo FROM ml.contatos WHERE id = k), 'o recado dias depois: ' || r::text;
  -- Quem pediu para sair não é reaberto.
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (encode(sha256('ag1'::bytea), 'hex'));
  ASSERT NOT (ml.comando_criar_missao(jsonb_build_object('origem', s, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)),
         'Oi de novo, tudo certo?')->>'ok')::boolean AND NOT (SELECT ativo FROM ml.contatos WHERE id = k), 'reabriu quem pediu para sair';
  -- A rodada nova e a mensagem a quem não escreveu continuam recusadas na secretária.
  ASSERT ml.comando_criar_missao(jsonb_build_object('origem', s, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi de novo.')->>'motivo' = 'papel_invalido', 'a rodada nova na secretária';
END
$t$;
ROLLBACK;
