-- Teste: a reserva da IA (DEC-069): o aviso dos 80% uma vez por ciclo, a reserva e a parada avisando uma vez. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  UPDATE ml.ia_config SET creditos_usd = 10;
  -- 7 dólares do Sonnet: 70%, sem aviso.
  r := ml.somar_uso('claude-sonnet-5-5', 1000000, 500000, 0);
  ASSERT NOT (r->>'avisar_80')::boolean, 'avisou antes dos 80%';
  -- O gasto da OpenAI não conta nos créditos do Claude.
  r := ml.somar_uso('gpt-6.2-sol', 1000000, 1000000, 0);
  ASSERT NOT (r->>'avisar_80')::boolean, 'a OpenAI contou nos créditos do Claude';
  -- Mais 1 dólar: 80%, avisa; de novo, não avisa.
  r := ml.somar_uso('claude-haiku-5-5', 0, 2000000, 0);
  ASSERT (r->>'avisar_80')::boolean, 'não avisou nos 80%: ' || r::text;
  r := ml.somar_uso('claude-haiku-5-5', 0, 2000000, 0);
  ASSERT NOT (r->>'avisar_80')::boolean, 'avisou duas vezes no mesmo ciclo';
  -- Ciclo novo começa do zero.
  ASSERT ml.ciclo_de(now() + interval '40 days') <> ml.ciclo_de(now()), 'o ciclo não muda';
  -- Modelo sem preço é erro, não conta zero.
  BEGIN PERFORM ml.somar_uso('modelo-inventado', 1, 1, 0); ASSERT false, 'modelo sem preço passou';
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
