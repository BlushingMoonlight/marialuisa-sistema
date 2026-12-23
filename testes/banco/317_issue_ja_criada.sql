-- Dados inventados. Teste: o pedido cuja Issue já existe não vira outra, e os outros pedidos seguem (DEC-571, trava 86); sql/317.
BEGIN;
UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.melhorias';
DELETE FROM ml.melhorias;
INSERT INTO ml.melhorias (sinal, marca, assunto, vezes, risco, criada_em) VALUES
  ('escalada', 'rxsync', 'excecao', 3, 'alto', '2026-12-22 10:00:27+00'), ('escalada', 'rxsync', 'hostil', 3, 'alto', '2026-12-22 10:00:27+00'), ('escalada', 'avx', 'excecao', 3, 'alto', '2026-12-22 10:00:27+00');
DO $t$ BEGIN ASSERT (SELECT count(*) = 3 FROM ml.melhorias_a_criar() WHERE acao = 'criar'), 'o começo'; END $t$;
\i sql/317_issue_ja_criada.sql
DO $t$
BEGIN
  ASSERT (SELECT count(*) = 2 AND bool_and(acao = 'criar') FROM ml.melhorias_a_criar()), 'a Issue sairia de novo, ou outro pedido se perdeu';
  ASSERT (SELECT estado = 'criada' AND issue = 331 FROM ml.melhorias WHERE marca = 'rxsync' AND assunto = 'excecao'), 'sem o número da Issue';
  -- O pedido novo do mesmo assunto, depois de este fechar, não é tocado.
  UPDATE ml.melhorias SET estado = 'fechada' WHERE marca = 'rxsync' AND assunto = 'excecao';
  INSERT INTO ml.melhorias (sinal, marca, assunto, vezes, risco) VALUES ('escalada', 'rxsync', 'excecao', 4, 'alto');
  UPDATE ml.melhorias SET criada_em = '2027-01-10 10:00:00+00' WHERE estado = 'a_criar' AND marca = 'rxsync' AND assunto = 'excecao';
END
$t$;
\i sql/317_issue_ja_criada.sql
DO $t$ BEGIN ASSERT EXISTS (SELECT 1 FROM ml.melhorias_a_criar() x JOIN ml.melhorias m ON m.id = x.id WHERE x.acao = 'criar' AND m.marca = 'rxsync' AND m.assunto = 'excecao'), 'mexeu no pedido novo'; END $t$;
ROLLBACK;
