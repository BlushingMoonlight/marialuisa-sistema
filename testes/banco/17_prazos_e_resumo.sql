-- Teste: os prazos (o 41), o resumo (o 31) e a preferência de aviso (o 30) (DEC-088). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('praz' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 4) n;
DO $t$
DECLARE r jsonb; m bigint; k1 bigint; k2 bigint; hora int := extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int;
BEGIN
  r := ml.comando_criar_missao(('{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":false,"prazo_decisao":"'
        || ((now() AT TIME ZONE 'America/Sao_Paulo')::date + 5) || '","janela":{"inicio":"00:00","fim":"23:59"}}')::jsonb,
    jsonb_build_array(
      jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'),
      jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Oi');
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=1);
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=2);
  UPDATE ml.contatos SET estado = 'contatado' WHERE missao_id = m;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE lote_id = (r->>'lote_id')::bigint;
  -- Dentro do prazo e com gente sem resposta final: nada.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'parecer antes da hora';
  -- Todos com resposta final: parecer, uma vez só.
  UPDATE ml.contatos SET estado = 'proposta_recebida' WHERE id = k1;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k2;
  ASSERT (SELECT motivo FROM ml.vigiar_prazos()) = 'todos_responderam', 'não pediu o parecer com todos respondidos';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu o parecer de novo em seguida';
  -- Com o parecer pronto, nunca de novo.
  UPDATE ml.comandos SET quando = now() - interval '11 hours' WHERE comando = 'parecer_automatico';
  PERFORM ml.gravar_parecer(m, 'Recomendo A.', '[]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu parecer de missão com ele pronto';
  -- A retomada de verdade (um lote novo, com o prazo já vencido): o 41 não pede o parecer de novo logo em seguida.
  UPDATE ml.missoes SET prazo_decisao = (now() AT TIME ZONE 'America/Sao_Paulo')::date - 1 WHERE id = m;
  UPDATE ml.contatos SET estado = 'proposta_recebida' WHERE id = k1;
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', k1)), 'Podemos seguir?');
  ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.missoes WHERE id = m) = 'em_andamento', 'retomada: ' || r::text;
  -- O teste roda numa transação só (o now() não anda): o primeiro lote fica 10 horas antes, o parecer, 9, e o lote novo, 8 (as tentativas são empurradas 7 horas).
  UPDATE ml.lotes SET criado_em = now() - interval '10 hours' WHERE missao_id = m;
  UPDATE ml.pareceres SET criado_em = now() - interval '9 hours' WHERE missao_id = m;
  UPDATE ml.lotes SET criado_em = now() - interval '8 hours' WHERE id = (r->>'lote_id')::bigint;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu o parecer com a retomada ainda na fila';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu o parecer logo depois da retomada';
  -- O contato do lote novo respondeu: aí sim.
  PERFORM ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'Podemos, sim', 'texto', '{}');
  ASSERT (SELECT motivo FROM ml.vigiar_prazos()) = 'prazo', 'não pediu o parecer depois da resposta à retomada';
  -- No máximo duas tentativas automáticas desde o último lote.
  UPDATE ml.comandos SET quando = now() - interval '7 hours' WHERE id = (SELECT max(id) FROM ml.comandos WHERE comando = 'parecer_automatico');
  ASSERT (SELECT count(*) FROM ml.vigiar_prazos()) = 1, 'a segunda tentativa não veio';
  UPDATE ml.comandos SET quando = now() - interval '7 hours' WHERE id = (SELECT max(id) FROM ml.comandos WHERE comando = 'parecer_automatico');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'tentou mais de duas vezes';
  -- Prazo vencido: quem recebeu e não respondeu fica sem resposta; quem nunca recebeu fica a contatar.
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = k1;
  UPDATE ml.contatos SET estado = 'a_contatar', ativo = true WHERE id = k2;
  PERFORM ml.vigiar_prazos();
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'sem_resposta' AND (SELECT estado FROM ml.contatos WHERE id = k2) = 'a_contatar', 'sem resposta errado';
  -- A preferência de aviso.
  ASSERT ml.aviso_vai_agora('quer_fechar', m), 'sem preferência, não avisou';
  PERFORM ml.mudar_avisos(m, 'Só no resumo, às ' || hora || 'h');
  ASSERT NOT ml.aviso_vai_agora('quer_fechar', m) AND ml.aviso_vai_agora('mensagem_retida', m) AND ml.aviso_vai_agora('numero_caiu', NULL), 'preferência errada';
  -- O resumo na hora escolhida, uma vez por dia, só com a contagem.
  ASSERT (SELECT detalhe FROM ml.missoes_para_resumo() WHERE missao_id = m) LIKE 'a contatar 1.%mensagens retidas em 24 horas 0', 'resumo: ' || COALESCE((SELECT detalhe FROM ml.missoes_para_resumo()), 'nenhum');
  PERFORM ml.registrar_aviso('resumo', 'email', m);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'resumo duas vezes no dia';
  PERFORM ml.mudar_avisos(m, 'resumo às ' || ((hora + 1) % 24) || ':00');
  DELETE FROM ml.avisos WHERE evento = 'resumo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'resumo fora da hora';
  PERFORM ml.mudar_avisos(m, 'não me avise');
  ASSERT NOT ml.aviso_vai_agora('parecer_pronto', m) AND NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'não me avise não valeu';
  -- "Não me avise na hora, só no resumo": segura o aviso e manda o resumo.
  PERFORM ml.mudar_avisos(m, 'Não me avise na hora, só no resumo às ' || hora || 'h');
  ASSERT NOT ml.aviso_vai_agora('quer_fechar', m) AND EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'só no resumo não mandou o resumo';
  -- "Sem resumo" e "resumo a cada 2 horas" (sem o "às"): sem resumo; às 18h, respectivamente.
  PERFORM ml.mudar_avisos(m, 'sem resumo');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'sem resumo mandou resumo';
END
$t$;
ROLLBACK;
