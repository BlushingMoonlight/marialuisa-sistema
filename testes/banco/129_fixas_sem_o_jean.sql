-- Teste: as respostas fixas da secretária sem o Jean para o cliente e o lead da RXSync e da AVX (sql/126, DEC-333,
-- trava 101). Na secretária comum, a resposta fixa continua com o Jean; com quem chegou por indicação para a AVX, sai
-- na voz da equipe da AVX, ao entrar na fila e ao ser trocada; o texto que não é uma das três fica. Dados inventados.
BEGIN;
DO $t$
DECLARE
  s bigint; k bigint; kc bigint; r jsonb; m bigint;
  h text := encode(sha256('fixas129-1'::bytea), 'hex'); h2 text := encode(sha256('fixas129-2'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  -- 1. A troca, sozinha.
  ASSERT ml.fixa_sem_o_jean('Sou uma assistente virtual, uma IA, e atendo pelo Jean. Quer deixar um recado?', 'avx')
         = 'Sou uma assistente virtual, uma IA, e atendo pela equipe da AVX. Quer deixar um recado?', 'o robô da AVX';
  ASSERT ml.fixa_sem_o_jean('Sou a assistente do Jean. Quer deixar um recado pra ele?', 'rxsync')
         = 'Sou a assistente da equipe da RXSync. Quer deixar um recado pra equipe?', 'o para quem da RXSync';
  ASSERT ml.fixa_sem_o_jean('Isso é com o Jean. Vou avisar ele agora', 'avx') = 'Isso é com a equipe. Vou avisar agora', 'o fechar';
  ASSERT ml.fixa_sem_o_jean('Isso é com o Jean. Vou avisar ele agora', NULL) = 'Isso é com o Jean. Vou avisar ele agora', 'sem marca trocou';

  -- 2. A secretária: a comum e a indicação para a AVX.
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual da secretária', repeat('a', 40)), ('vendas', 'manual de vendas', repeat('a', 40)),
    ('negocio_avx', 'manual da AVX', repeat('a', 40)) ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto;
  r := ml.receber_e_atender(h, h, false, 'Oi, queria falar com o Jean', 'texto', '{}', '11 98765-' || '1291', 'Pessoa');
  kc := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h);
  r := ml.receber_e_atender(h2, h2, false, 'Oi, um amigo me indicou, quero automatizar a casa', 'texto', '{}', '11 98765-' || '1292', 'Pessoa');
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = h2);
  PERFORM ml.marcar_indicacao(k, 'um amigo', 'AVX');

  -- 3. A secretária comum: a resposta fixa continua com o Jean.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (kc, h, 'saida', ml.texto_fixo_da_missao('robo', s), 'fixa', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT texto = 'Sou uma assistente virtual, uma IA, e atendo pelo Jean. Quer deixar um recado?' FROM ml.mensagens WHERE id = m),
    'a secretária comum perdeu o Jean: ' || (SELECT texto FROM ml.mensagens WHERE id = m);

  -- 4. A indicação para a AVX: as três saem na voz da equipe da AVX, ao entrar e ao ser trocadas.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k, h2, 'saida', ml.texto_fixo_da_missao('robo', s), 'fixa', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT texto = 'Sou uma assistente virtual, uma IA, e atendo pela equipe da AVX. Quer deixar um recado?' FROM ml.mensagens WHERE id = m),
    'o robô da indicação: ' || (SELECT texto FROM ml.mensagens WHERE id = m);
  UPDATE ml.mensagens SET texto = ml.texto_fixo_da_missao('fechar', s) WHERE id = m;
  ASSERT (SELECT texto = 'Isso é com a equipe. Vou avisar agora' FROM ml.mensagens WHERE id = m), 'o fechar trocado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k, h2, 'saida', 'Uma resposta inventada', 'texto', 'na_fila') RETURNING id INTO m;
  UPDATE ml.mensagens SET texto = ml.texto_fixo_da_missao('para_quem', s), tipo = 'fixa' WHERE id = m;
  ASSERT (SELECT texto = 'Sou a assistente da equipe da AVX. Quer deixar um recado pra equipe?' FROM ml.mensagens WHERE id = m), 'o para quem trocado';
  -- A fila não retém a resposta fixa da indicação (antes, o "atendo pelo Jean" ficava retido pela trava 101).
  PERFORM ml.fila_para_enviar(5, '{}');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND tipo = 'fixa' AND motivo = 'cita_o_jean'), 'a fixa ficou retida';
  -- O texto que não é uma das três fica como está (a conferência de sempre decide).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k, h2, 'saida', 'O Jean te chama', 'fixa', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT texto = 'O Jean te chama' FROM ml.mensagens WHERE id = m), 'trocou um texto que não é das três';
END
$t$;
ROLLBACK;
