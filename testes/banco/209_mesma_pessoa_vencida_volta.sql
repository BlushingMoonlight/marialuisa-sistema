-- Dados inventados. Teste: a sugestão da mesma pessoa vencida em 7 dias pode voltar se a pessoa disser de novo quem é;
-- só o "não é" do Jean é para sempre (DEC-450, sql/209, trava 133). E o 02 vence pela ml.mesma_pessoa_vencer.
BEGIN;
DO $t$
DECLARE
  r jsonb; prx bigint; ka bigint; kn bigint; v jsonb;
  hj text := encode(sha256(convert_to('jean209v', 'UTF8')), 'hex');
BEGIN
  -- O dono_hmac é o número dela (sql/108), nunca o do Jean (DEC-452): o Jean é o hj que o 17 manda.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, dono_hmac = encode(sha256(convert_to('maria-numero', 'UTF8')), 'hex') WHERE id;
  prx := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Lia Inventada Moraes', '5548988209201', encode(sha256(convert_to('mesma209v-1', 'UTF8')), 'hex'), 'site', 'teste', 'teste') RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Lia', '5548988209202', encode(sha256(convert_to('mesma209v-2', 'UTF8')), 'hex'), 'site', 'teste', 'teste') RETURNING id INTO kn;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.mesma_pessoa';

  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Lia Inventada Moraes"}');
  ASSERT (r->>'sugestao')::boolean, 'a sugestão não nasceu: ' || r::text;
  -- 7 dias sem resposta: o relógio do 02 vence, sem lembrete.
  UPDATE ml.mesma_pessoa_sugestoes SET criada_em = now() - interval '7 days 1 minute' WHERE numero_novo_hmac = (SELECT numero_hmac FROM ml.contatos WHERE id = kn);
  v := ml.mesma_pessoa_vencer();
  ASSERT (v->>'sugestoes_vencidas')::int = 1, 'não venceu: ' || v::text;
  -- A pessoa diz de novo quem é: a sugestão volta (DEC-450).
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Lia Inventada Moraes"}');
  ASSERT (r->>'sugestao')::boolean, 'a vencida não voltou: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta') = 1, 'não abriu uma só';
  -- O "não é" é para sempre.
  r := ml.mesma_pessoa_responder(hj, (SELECT id FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta'), 'nao_e');
  ASSERT (r->>'ok')::boolean, 'o não é falhou: ' || r::text;
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Lia Inventada Moraes"}');
  ASSERT r->>'motivo' = 'par_recusado', 'o par recusado voltou: ' || r::text;
END
$t$;
ROLLBACK;
