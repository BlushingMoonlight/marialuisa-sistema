-- Teste: a reserva ligada até a chave do Claude, as mensagens sem resposta de volta à IA e as ordens do Jean (DEC-084,
-- DEC-085; trava 29). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('ord' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 5) n;
DO $t$
DECLARE r jsonb; k1 bigint; e1 bigint; e2 bigint; c text;
BEGIN
  -- O 006 deixa a reserva ligada; o 05 a desliga quando o Claude responder.
  ASSERT (SELECT ia_reserva FROM ml.estado_geral WHERE id), 'a reserva não ficou ligada';
  -- As sem resposta: só a mais nova de cada contato volta; a mais velha sai da espera.
  PERFORM ml.publicar_manual('orcamento', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao('{"objetivo":"x","publico":"y","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
    jsonb_build_array(jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Oi');
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=1);
  e1 := (ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'tenho sim', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.marcar_sem_resposta_ia(e1);
  e2 := (ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'fica 20 reais', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.marcar_sem_resposta_ia(e2);
  ASSERT (SELECT array_agg(mensagem_id) FROM ml.retomar_sem_resposta_ia()) = ARRAY[e2], 'voltou a mais velha';
  -- A mais velha só sai da espera quando a nova tem resposta: a nova pode ser só uma automática (DEC-557).
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = e1) = 'sem_resposta_ia', 'a mais velha saiu da espera antes da nova';
  UPDATE ml.mensagens SET estado = 'recebida' WHERE id = e2; PERFORM ml.retomar_sem_resposta_ia();
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = e1) = 'recebida', 'a mais velha ficou esperando';
  -- As ordens: o "pode" vale uma vez, em 15 minutos; uma ordem nova descarta a anterior (trava 29).
  PERFORM ml.criar_ordem_pendente('encerrar_missao', '{"missao_id":1,"acao":"encerrar"}');
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{"ligado":false}');
  ASSERT (SELECT descartada FROM ml.ordens_pendentes WHERE comando = 'encerrar_missao'), 'a ordem velha valeu';
  ASSERT ml.confirmar_ultima_ordem()->>'comando' = 'desligar_parar_tudo', 'a ordem nova não valeu';
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'ja_confirmada', 'o "pode" valeu duas vezes';
  -- O resultado do comando que a ordem rodou: só o do tipo esperado, depois do ponto.
  e1 := ml.ponto_dos_comandos();
  ASSERT ml.resultado_do_comando(e1, 'parar_tudo')->>'feito' IS NULL, 'achou resultado de antes do ponto';
  PERFORM ml.mudar_avisos(999999, 'x');
  ASSERT ml.resultado_do_comando(e1, 'parar_tudo')->>'feito' IS NULL, 'achou resultado de outro comando';
  PERFORM ml.parar_tudo(true);
  r := ml.resultado_do_comando(e1, 'parar_tudo');
  ASSERT r->>'comando' = 'parar_tudo' AND (r->>'feito')::boolean, 'resultado: ' || r::text;
  -- Contato que saiu: a mensagem sem resposta sai da espera.
  PERFORM ml.marcar_sem_resposta_ia(e2);
  UPDATE ml.contatos SET estado = 'saiu', ativo = false WHERE id = k1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia()), 'voltou mensagem de quem saiu';
END
$t$;
ROLLBACK;
