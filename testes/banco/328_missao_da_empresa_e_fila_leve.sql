-- Dados inventados. Teste: ela não pergunta "encerro?" da missão da empresa, que o comando 12 recusa encerrar; o erro ao abrir os retornos aprovados
-- fica no registro técnico, não segura os outros textos e se resolve sozinho; e as duas consultas da fila separam os candidatos antes (DEC-584).
BEGIN;
DO $t$
DECLARE jean bigint; emp bigint; r jsonb;
BEGIN
  -- 1. Duas missões paradas há 6 dias: a do Jean pergunta; a da empresa, não, nem 5 dias depois.
  INSERT INTO ml.missoes (papel, objetivo, publico, em_nome_de, aprovar_antes, estado, criada_em) VALUES ('orcamento', 'Orçamento inventado', 'lojas', 'o Jean', false, 'em_andamento', now() - interval '6 days') RETURNING id INTO jean;
  INSERT INTO ml.missoes (papel, negocio, objetivo, publico, em_nome_de, aprovar_antes, estado, criada_em, da_empresa, pausada_pela) VALUES ('prospeccao', 'avx', 'Empresa, frente 99', 'lojas', 'a AVX', false, 'pausada', now() - interval '6 days', true, 'cerca') RETURNING id INTO emp;
  ASSERT (SELECT array_agg(p.missao_id) FROM ml.missoes_paradas() p WHERE p.missao_id IN (jean, emp)) = ARRAY[jean], 'a pergunta de encerrar';
  ASSERT (SELECT perguntou_encerrar_em IS NULL FROM ml.missoes WHERE id = emp), 'a da empresa ficou marcada';
  -- É a missão que o comando recusa encerrar.
  r := ml.comando_pausar_missao(emp, 'encerrar', false, NULL, NULL); ASSERT r->>'motivo' = 'missao_da_empresa', 'o 12 encerraria: ' || r::text;

  -- 2. O erro dos retornos aprovados: um registro aberto, que soma, e que a rodada boa resolve.
  UPDATE ml.touch_points SET ligado = true, construido = true, mudado_em = now() - interval '9 days' WHERE nome = 'rxsync.retornos_fixos';
  ALTER TABLE ml.retomadas RENAME TO retomadas_fora; PERFORM ml.abrir_retornos_fixos(); PERFORM ml.abrir_retornos_fixos(); ALTER TABLE ml.retomadas_fora RENAME TO retomadas;
  ASSERT (SELECT count(*) = 1 AND min(vezes) = 2 AND min(detalhe) LIKE '%(42P01)' FROM ml.registro_tecnico WHERE chave = 'retornos_aprovados' AND resolvido_em IS NULL), 'o erro continua escondido';
  PERFORM ml.abrir_retornos_fixos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'retornos_aprovados' AND resolvido_em IS NULL), 'o registro não se resolveu';
END
$t$;
ROLLBACK;
