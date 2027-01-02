-- Teste: a reserva da IA (DEC-069): o gasto em números (sem o aviso dos 80%, DEC-161), o aviso de que outro modelo
-- respondeu no lugar do de sempre uma vez por dia (DEC-160), a reserva e a parada avisando uma vez. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  -- O gasto soma em números (DEC-069), sem o aviso dos 80%, que saiu (DEC-161).
  r := ml.somar_uso('claude-sonnet-5-5', 1000000, 500000, 0, 0);
  ASSERT (r->>'custo_ciclo')::numeric = 7, 'o gasto não somou: ' || r::text;
  ASSERT NOT r ? 'avisar_80', 'o aviso dos 80% continua';
  r := ml.somar_uso('gpt-6.2-sol', 1000000, 1000000, 0, 0);
  ASSERT (r->>'custo_ciclo')::numeric = 19, 'a OpenAI não somou: ' || r::text;
  ASSERT (SELECT creditos_usd IS NULL FROM ml.ia_config WHERE id), 'o valor dos créditos continua';
  ASSERT to_regclass('ml.ciclo_ia') IS NULL, 'a ciclo_ia continua';
  -- O aviso de que outro modelo do Claude respondeu: uma vez por dia (DEC-160).
  ASSERT ml.avisar_claude_falhou() AND NOT ml.avisar_claude_falhou(), 'o aviso do Claude saiu duas vezes no dia';
  UPDATE ml.estado_workflows SET valor = '2000-01-01' WHERE workflow = 6 AND chave = 'aviso_claude_falhou';
  ASSERT ml.avisar_claude_falhou(), 'o aviso do Claude não voltou no dia seguinte';
  -- Ciclo novo começa do zero.
  ASSERT ml.ciclo_de(now() + interval '40 days') <> ml.ciclo_de(now()), 'o ciclo não muda';
  -- Modelo sem preço é erro, não conta zero.
  BEGIN PERFORM ml.somar_uso('modelo-inventado', 1, 1, 0, 0); ASSERT false, 'modelo sem preço passou';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  -- A reserva e a parada dizem "mudou" só na primeira vez.
  -- O 006 liga a reserva até a chave do Claude (DEC-084); o teste começa com ela desligada.
  PERFORM ml.marcar_reserva(false);
  ASSERT ml.marcar_reserva(true) AND NOT ml.marcar_reserva(true), 'a reserva avisou duas vezes';
  ASSERT ml.marcar_reserva(false), 'a volta não mudou';
  ASSERT ml.marcar_ia_parada(true) AND NOT ml.marcar_ia_parada(true), 'a parada avisou duas vezes';
END
$t$;
ROLLBACK;
