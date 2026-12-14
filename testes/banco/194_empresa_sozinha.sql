-- Dados inventados. Teste: a empresa sozinha (sql/194; DEC-418, trava 126). O nicho entra sem o teste de legítimo
-- interesse, só com o roteiro dele; cada nicho usa só a abertura testada dele (a de dentistas nunca vai a psicólogas);
-- a cota de abordagens novas é de 5 por horário (manhã, tarde, fim da tarde), só nos dias úteis, e a mesma mensagem
-- conta uma vez.
BEGIN;
DO $t$
DECLARE
  ro bigint; mt bigint; lt bigint; i int; ok int := 0;
BEGIN
  -- A chave do nicho.
  ASSERT ml.chave_do_nicho('Psicólogas') = 'psicologas', 'a chave com acento';
  ASSERT ml.chave_do_nicho('  Dentistas de bairro ') = 'dentistas_de_bairro', 'a chave com espaço';
  ASSERT ml.chave_do_nicho('') IS NULL, 'a chave vazia';

  -- O roteiro de dentistas, testado (saiu numa prospecção); o de psicólogas, aprovado mas nunca usado.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'dentistas', 1,
    'Oi! Quem responde os pacientes do consultório à noite?') RETURNING id INTO ro;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
  VALUES ('em_andamento', 'Teste', 'dentistas', 'RXSync', false, 'rxsync', 1, ro) RETURNING id INTO mt;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (mt, 'TST194', 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'psicólogas', 1,
    'Oi! Quem marca as sessões do consultório hoje?');
  INSERT INTO ml.testes_li (nicho, negocio, termo, roteiro_nicho) VALUES ('dentistas', 'rxsync', 'dentistas', 'dentistas'),
    ('psicologas', 'rxsync', 'psicólogas', NULL);
  -- Sem nenhuma mensagem enviada, o roteiro não é testado.
  ASSERT ml.abertura_do_nicho('dentistas') IS NULL, 'o roteiro sem envio valeu como testado';
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
  VALUES (lt, encode(sha256('t194'::bytea), 'hex'), 'saida', NULL, 'enviada', now());
  ASSERT ml.abertura_do_nicho('dentistas')->>'abertura_a' LIKE 'Oi! Quem responde os pacientes%', 'a abertura de dentistas';
  -- A abertura de um nicho nunca cai em outro: psicólogas não tem abertura testada, e não pega a de dentistas.
  ASSERT ml.abertura_do_nicho('psicologas') IS NULL, 'psicólogas pegou uma abertura';
  ASSERT ml.aberturas_do_nicho('psicologas') = '[]'::jsonb, 'psicólogas com aberturas';
  ASSERT ml.abertura_do_nicho('clinicas') IS NULL, 'clínicas sem roteiro com abertura';
  -- A versão nova do roteiro, ainda não usada, deixa o nicho sem abertura até sair.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'dentistas', 2, 'Oi! A recepção do consultório dá conta?');
  ASSERT ml.abertura_do_nicho('dentistas') IS NULL, 'a versão nova sem teste valeu';
  DELETE FROM ml.roteiros WHERE nicho = 'dentistas' AND versao = 2;
  -- O lead novo não precisa mais da versão do teste.
  ASSERT (SELECT is_nullable FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'leads'
          AND column_name = 'teste_versao') = 'YES', 'o lead ainda exige o teste';

  -- Os horários: de segunda a sexta, 8h às 12h, 12h às 16h e 16h às 19h (Brasília); fim de semana e noite, nada.
  ASSERT ml.horario_de_abordagem('2026-12-14 08:00-03') = 'manha', 'segunda 8h';
  ASSERT ml.horario_de_abordagem('2026-12-14 11:59-03') = 'manha', 'segunda 11h59';
  ASSERT ml.horario_de_abordagem('2026-12-14 12:00-03') = 'tarde', 'segunda 12h';
  ASSERT ml.horario_de_abordagem('2026-12-18 16:00-03') = 'fim_da_tarde', 'sexta 16h';
  ASSERT ml.horario_de_abordagem('2026-12-18 19:00-03') IS NULL, 'sexta 19h';
  ASSERT ml.horario_de_abordagem('2026-12-14 07:59-03') IS NULL, 'segunda 7h59';
  ASSERT ml.horario_de_abordagem('2026-12-19 09:00-03') IS NULL, 'sábado';
  ASSERT ml.horario_de_abordagem('2026-12-20 09:00-03') IS NULL, 'domingo';

  ASSERT ml.chave_do_nicho('a') IS NULL AND ml.chave_do_nicho('Dentistas!') = 'dentistas', 'a chave curta ou com sinal';
  -- A cota de agora: 5 no horário e nenhuma a mais; a mesma mensagem não conta duas vezes; fora do horário, nenhuma.
  ASSERT ml.abordagens_livres_hoje() = 15, 'o dia começa com 15';
  FOR i IN 1..7 LOOP
    IF ml.contar_abordagem(-i) THEN ok := ok + 1; END IF;
  END LOOP;
  IF ml.horario_de_abordagem(now()) IS NULL THEN
    ASSERT ok = 0, 'abordagem fora do horário';
    ASSERT ml.cota_do_horario_cheia(), 'a fila liberaria fora do horário';
  ELSE
    ASSERT ok = 5, 'o horário deixou ' || ok;
    ASSERT ml.contar_abordagem(-1), 'a mesma mensagem não passou de novo';
    ASSERT (SELECT count(*) FROM ml.abordagens) = 5, 'a mesma mensagem contou duas vezes';
    ASSERT ml.abordagens_livres_hoje() = 10, 'o que sobra hoje';
    -- Com as 5 do horário, a liberar_envio segura a primeira mensagem (ela vai ao fim da fila e não prende as outras).
    ASSERT ml.cota_do_horario_cheia(), 'o horário cheio liberaria';
  END IF;
END
$t$;
ROLLBACK;
