-- Teste do sql/164 (DEC-381): as duas colunas do aviso de IA saíram da tabela de mensagens, nenhuma função do esquema
-- ml cita as colunas (as funções não aparecem nas dependências do Postgres, então a conferência é pelo texto) e a
-- ml.mensagem_repetida (trava 35) continua achando a mensagem repetida.
BEGIN;
DO $$
DECLARE m bigint; k bigint; lt bigint; x bigint; citam text;
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'mensagens'
                     AND column_name IN ('aviso_ia', 'aviso_ia_antigo')), 'uma coluna do aviso de IA ficou';
  -- O nome do touch point ("rxsync.aviso_ia"), a chave 'aviso_ia' e os nomes de função continuam; a coluna, não.
  SELECT string_agg(p.proname, ', ') INTO citam FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'ml' AND regexp_replace(p.prosrc, '(rxsync|avx)\.aviso_ia|''aviso_ia''', '', 'g') ~ '\maviso_ia';
  ASSERT citam IS NULL, 'uma função ainda cita as colunas: ' || citam;

  -- A trava 35: a mesma mensagem, para o mesmo contato, nos últimos 30 minutos, é achada (na fila e enviada).
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO m;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Pessoa Inventada', '5511900' || '000164', encode(sha256('sem-colunas-164'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, tudo bem? Passo amanhã.', 'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x;
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, tudo bem?  Passo amanhã.') = 'ja_na_fila', 'não achou a da fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = x;
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, tudo bem? Passo amanhã.') = 'enviada', 'não achou a enviada';
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Outra coisa.') IS NULL, 'achou uma diferente';
END
$$;
ROLLBACK;
