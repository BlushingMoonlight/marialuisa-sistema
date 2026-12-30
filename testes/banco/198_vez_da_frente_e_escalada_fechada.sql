-- Dados inventados. Teste: o sql/198 (DEC-429, DEC-430; trava 130).
-- A escalada fechada: o "libera a escalada N" numa escalada que a missão encerrada fechou volta com o motivo
--      "fechada", a data, a hora, o porquê gravado e o contato fora da pausa (DEC-432, sql/200), sem ordem pendente; a
--      liberada continua "ja_liberada".
BEGIN;
-- O relógio do teste, que anda: as funções do ml leem a ml.now() antes da pg_catalog.now().
DO $$ BEGIN PERFORM set_config('t198.agora', '2026-12-16 09:00-03', true); END $$;   -- uma quarta-feira, de manhã
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t198.agora')::timestamptz $$;
DO $t$
DECLARE
  r jsonb; n int;
  mm bigint; kk bigint; msg bigint; e1 bigint; e2 bigint; h text := encode(sha256(convert_to('t198esc', 'UTF8')), 'hex');
BEGIN
  PERFORM set_config('t198.agora', '2026-12-16 14:30-03', true);
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulana Fechada Exemplo','numero','11 3456-73' || '98','numero_hmac',h,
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
  SELECT count(*) INTO n FROM ml.ordens_pendentes;
  r := ml.pedir_liberar_contato(e1, 'Diga que eu ligo amanhã.');
  ASSERT r->>'motivo' = 'fechada', 'a fechada não voltou como fechada: ' || r::text;
  ASSERT r->>'fechada_por' = 'missao_encerrada' AND r->>'quando' = 'hoje' AND r->>'hora' = '14h30'
         AND (r->>'escalada_id')::bigint = e1, 'a fechada sem quando ou por quê: ' || r::text;
  -- Desde a DEC-432 (sql/200), a missão encerrada tira a pausa ao fechar: o 17 diz que ela responde uma vez.
  ASSERT NOT (r->>'pausado')::boolean, 'a fechada disse que o contato continua pausado: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes) = n, 'a fechada criou uma ordem pendente';
  -- No dia seguinte, a data.
  PERFORM set_config('t198.agora', '2026-12-17 10:00-03', true);
  ASSERT ml.pedir_liberar_contato(e1, '')->>'quando' = 'em 16/12', 'a data do dia seguinte';
  -- A escalada usada (já liberada) continua "ja_liberada".
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, estado, liberada_em, usada_em)
  VALUES (kk, msg, 'escalar', 'hostil', 'Frase inventada.', 'usada', ml.now(), ml.now()) RETURNING id INTO e2;
  ASSERT ml.pedir_liberar_contato(e2, '')->>'motivo' = 'ja_liberada', 'a usada mudou de motivo';
END
$t$;
ROLLBACK;
