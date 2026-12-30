-- Teste: o painel de TV saiu do banco (sql/351, DEC-613, travas 70 e 94), e o resumo pelo WhatsApp do Jean continua. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  ASSERT (SELECT array_agg(p.proname::text ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'ml'::regnamespace AND p.proname LIKE '%painel%')
         = ARRAY['painel_numeros', 'painel_touch_points', 'painel_whatsapp', 'totais_do_painel'], 'ficou uma função da TV';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = 'ml'::regnamespace AND c.relname LIKE 'painel%'), 'ficou uma tabela da TV';
  -- Nenhuma função que ficou chama o que saiu.
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'ml'::regnamespace
                       AND p.prosrc ~ 'painel_(pedido|abrir|sortear|sha|tipo|no|conta_passo|codigos|aparelhos|sessoes)\M'), 'uma função chama o que saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE nome = 'geral.painel') AND NOT EXISTS (SELECT 1 FROM ml.touch_points_registro WHERE nome = 'geral.painel'), 'ficou o geral.painel';
  ASSERT strpos(ml.painel_touch_points()::text, '"geral.painel"') = 0 AND strpos(ml.painel_touch_points()::text, 'painel de TV') = 0, 'a Ler estado ainda cita o painel de TV';
  ASSERT NOT (ml.mudar_touch_point('{"acao": "ligar", "nome": "geral.painel"}')->>'ok')::boolean, 'ligou o que saiu';
  -- O que ficou: só o que o resumo mostra.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.painel_whatsapp';
  r := ml.painel_whatsapp(false); ASSERT (r->>'ok')::boolean, 'o resumo parou: ' || r::text;
  ASSERT (SELECT array_agg(c ORDER BY c) FROM jsonb_object_keys(r->'numeros') c) = ARRAY['andamento', 'em', 'esperam', 'marcas', 'verba'], 'os blocos: ' || r::text;
  -- O usuário do painel, enquanto o Jean não o apaga, não entra nem lê nada.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel') THEN
    ASSERT NOT has_database_privilege('ml_painel', current_database(), 'CONNECT') AND NOT has_schema_privilege('ml_painel', 'ml', 'USAGE')
           AND NOT has_function_privilege('ml_painel', 'ml.totais_do_painel()', 'EXECUTE'), 'o ml_painel ainda pode algo';
  END IF;
END
$t$;
ROLLBACK;
