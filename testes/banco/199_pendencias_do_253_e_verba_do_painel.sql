-- Dados inventados. Teste: o sql/199 (DEC-431; trava 130).
--   1. A escalada fechada pelo Projeto: o "liberar contato" (o 26) numa escalada que a missão encerrada fechou volta com
--      o motivo "fechada", quando, por quê e se o contato está pausado (desde a DEC-432, fora da pausa), como o 17, e não
--      muda a escalada nem a pausa.
--   2. O resumo pelo WhatsApp do Jean: o gasto da IA inteira contra o teto da IA.
BEGIN;
-- O relógio do teste: as funções do ml leem a ml.now() antes da pg_catalog.now().
DO $$ BEGIN PERFORM set_config('t199.agora', '2026-12-16 10:00-03', true); END $$;   -- uma quarta-feira, de manhã
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t199.agora')::timestamptz $$;
DO $t$
DECLARE
  r jsonb;mm bigint; kk bigint; msg bigint; e1 bigint; antes numeric; h text := encode(sha256(convert_to('t199esc', 'UTF8')), 'hex');
BEGIN
  -- ---------- 1. A escalada fechada pelo Projeto ----------
  PERFORM set_config('t199.agora', '2026-12-16 14:30-03', true);
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulana Fechada Exemplo','numero','11 3456-73' || '99','numero_hmac',h,
                                             'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  mm := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = mm;
  SELECT id INTO kk FROM ml.contatos WHERE numero_hmac = h;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = kk;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (kk, h, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_pedido_de_dados(kk, msg)->>'escalada_id')::bigint;
  ASSERT e1 IS NOT NULL, 'não escalou';
  PERFORM ml.encerrar_missao(mm, 'encerrar', false, NULL);
  ASSERT (SELECT estado = 'fechada' FROM ml.escaladas WHERE id = e1), 'a escalada não fechou com a missão';
  r := ml.liberar_contato(e1, 'Diga que eu ligo amanhã.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'fechada', 'o 26 não devolveu fechada: ' || r::text;
  ASSERT r->>'fechada_por' = 'missao_encerrada' AND r->>'quando' = 'hoje' AND r->>'hora' = '14h30'
         AND (r->>'escalada_id')::bigint = e1 AND NOT (r->>'pausado')::boolean, 'o 26 sem quando, por quê ou a pausa: ' || r::text;
  -- A mesma conta do 17.
  ASSERT (r - 'ok' - 'motivo') = (ml.pedir_liberar_contato(e1, '') - 'ok' - 'motivo'), 'o 26 e o 17 contam diferente';
  ASSERT (SELECT estado = 'fechada' FROM ml.escaladas WHERE id = e1), 'o "liberar" mudou a escalada fechada';
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = kk), 'o "liberar" pausou de novo';

  -- ---------- 2. O gasto da IA no resumo do painel ----------
  antes := COALESCE((ml.verba_conta()->>'gasto_dia')::numeric, 0);
  INSERT INTO ml.diario (em, papel, operacao, resultado, custo_reais) VALUES (ml.now(), 'maria', 'chat', 'ok', 7.5);
  r := ml.painel_numeros()->'verba';
  ASSERT (r->>'gasto_hoje')::int = floor(antes + 7.5)::int, 'o gasto da IA da Maria não entrou no painel: ' || r::text;
  ASSERT (r->>'gasto_mes')::int = floor((ml.verba_conta()->>'gasto_mes')::numeric)::int, 'o gasto do mês do painel e o do teto diferem';
  ASSERT (r->>'verba_mes')::int = (SELECT floor(teto_mes_reais)::int FROM ml.verba WHERE id)
         AND (r->>'teto_dia')::int = (SELECT floor(COALESCE(teto_dia_reais, 0))::int FROM ml.verba WHERE id), 'o painel não mostra o teto da IA: ' || r::text;
END
$t$;
ROLLBACK;
