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
  -- Dentro do prazo e com gente sem resposta final: nada.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'parecer antes da hora';
  -- Todos com resposta final: parecer, uma vez só.
  UPDATE ml.contatos SET estado = 'proposta_recebida' WHERE id = k1;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k2;
  ASSERT (SELECT motivo FROM ml.vigiar_prazos()) = 'todos_responderam', 'não pediu o parecer com todos respondidos';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu o parecer de novo em seguida';
  -- Com o parecer pronto, nunca de novo.
  UPDATE ml.comandos SET quando = now() - interval '7 hours' WHERE comando = 'parecer_automatico';
  PERFORM ml.gravar_parecer(m, 'Recomendo A.', '[]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu parecer de missão com ele pronto';
  -- Retomada sem lote novo depois do parecer: não; prazo vencido: quem não respondeu fica sem resposta.
  UPDATE ml.missoes SET estado = 'em_andamento', prazo_decisao = (now() AT TIME ZONE 'America/Sao_Paulo')::date - 1 WHERE id = m;
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos()), 'pediu parecer sem lote novo depois do parecer';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'sem_resposta', 'não ficou sem resposta no prazo';
  -- A preferência de aviso.
  ASSERT ml.aviso_vai_agora('quer_fechar', m), 'sem preferência, não avisou';
  PERFORM ml.mudar_avisos(m, 'Só no resumo, às ' || hora || 'h');
  ASSERT NOT ml.aviso_vai_agora('quer_fechar', m) AND ml.aviso_vai_agora('mensagem_retida', m) AND ml.aviso_vai_agora('numero_caiu', NULL), 'preferência errada';
  -- O resumo na hora escolhida, uma vez por dia, só com a contagem.
  ASSERT (SELECT detalhe FROM ml.missoes_para_resumo() WHERE missao_id = m) LIKE 'a contatar 0. contatados 0.%saíram 1. mensagens retidas hoje 0', 'resumo: ' || COALESCE((SELECT detalhe FROM ml.missoes_para_resumo()), 'nenhum');
  PERFORM ml.registrar_aviso('resumo', 'email', m);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'resumo duas vezes no dia';
  PERFORM ml.mudar_avisos(m, 'resumo às ' || ((hora + 1) % 24) || ':00');
  DELETE FROM ml.avisos WHERE evento = 'resumo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'resumo fora da hora';
  PERFORM ml.mudar_avisos(m, 'não me avise');
  ASSERT NOT ml.aviso_vai_agora('parecer_pronto', m) AND NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'não me avise não valeu';
END
$t$;
ROLLBACK;
