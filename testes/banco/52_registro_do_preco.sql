-- Teste: o preço só entra certo (DEC-175). O preço que não ficou claro não entra; o claro entra com o que cobre; a
-- proposta corrigida sai do registro e o contato volta a "respondeu"; o frete fica claro; o que foge do pedido sai do
-- menor preço; quem não atende fica inativo, com o motivo, fora da comparação, e a resposta dela ainda sai. Dados
-- inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('preco' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 3) n;
DO $t$
DECLARE r jsonb; m bigint; k1 bigint; k2 bigint; k3 bigint; e bigint; c record; cmp jsonb;
-- O que o 21 faz, na ordem do "Gravar a resposta": o preço só vai à ml.gravar_resposta com "claro"; depois o registro.
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de madeira de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(
          jsonb_build_object('tipo','empresa','nome','Madeireira A','numero','11 3456-' || '0801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','empresa','nome','Madeireira B','numero','11 3456-' || '0802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','empresa','nome','Madeireira C','numero','11 3456-' || '0803','numero_hmac',(SELECT x FROM h WHERE n=3),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE missao_id = m AND numero_hmac = (SELECT x FROM h WHERE n=1);
  SELECT id INTO k2 FROM ml.contatos WHERE missao_id = m AND numero_hmac = (SELECT x FROM h WHERE n=2);
  SELECT id INTO k3 FROM ml.contatos WHERE missao_id = m AND numero_hmac = (SELECT x FROM h WHERE n=3);
  UPDATE ml.contatos SET estado = 'contatado' WHERE missao_id = m;

  -- A: um valor solto, sem saber o que cobre: não entra, e o contato não vira "proposta recebida".
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'fica 330', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k1, 'Os 330 são das 7 peças de 5x5?', '', NULL, NULL, 'proposta_recebida');
  r := ml.registrar_proposta(e, k1, 'a_confirmar', '', '', '', '', '');
  ASSERT (SELECT preco FROM ml.campos_extraidos WHERE contato_id = k1) IS NULL, 'o preço a confirmar entrou';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'respondeu', 'proposta recebida sem preço: ' || r::text;
  -- Confirmado: entra, com o que cobre e o frete.
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'isso, das 7 e das 14', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k1, 'Certo, e o frete?', '330', NULL, NULL, 'proposta_recebida');
  PERFORM ml.registrar_proposta(e, k1, 'claro', '7 peças de 5x5 e 14 de 2,5x7', 'nao_incluso', '', '', '330');
  SELECT * INTO c FROM ml.campos_extraidos WHERE contato_id = k1;
  ASSERT c.preco = 330 AND c.cobre = '7 peças de 5x5 e 14 de 2,5x7' AND c.frete = 'nao_incluso', 'o claro não entrou';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'proposta_recebida', 'o claro não ficou como proposta';
  -- O frete que não é da lista não entra.
  PERFORM ml.registrar_proposta(e, k1, '', '', 'sem frete', '', '', '');
  ASSERT (SELECT frete FROM ml.campos_extraidos WHERE contato_id = k1) = 'nao_incluso', 'o frete ambíguo entrou';

  -- B: a proposta que o contato disse estar errada sai do registro até vir a nova.
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'fica 1500', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k2, 'Certo', '1500', '2026-12-20', NULL, 'proposta_recebida');
  PERFORM ml.registrar_proposta(e, k2, 'claro', 'tudo', '', '', '', '1500');
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'tá errado, vou refazer', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k2, 'Tá bom, fico no aguardo', '', NULL, NULL, 'proposta_recebida');
  PERFORM ml.registrar_proposta(e, k2, 'corrigido', '', '', '', '', '');
  ASSERT (SELECT preco IS NULL AND cobre IS NULL AND prazo IS NULL FROM ml.campos_extraidos WHERE contato_id = k2), 'a proposta corrigida ficou';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k2) = 'respondeu', 'a corrigida continuou como proposta';
  -- A nova, fora do pedido (outra madeira): entra, marcada, e fica fora do menor preço.
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'refiz, 200 no pinheiro bruto', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.gravar_resposta(e, k2, 'É pinus ou araucária?', '200', NULL, NULL, 'proposta_recebida');
  PERFORM ml.registrar_proposta(e, k2, 'claro', 'as mesmas peças', '', 'pinheiro bruto, talvez araucária, com nós', '', '200');
  cmp := ml.comparar(m);
  ASSERT (cmp->>'menor_preco')::numeric = 330, 'a proposta fora do pedido entrou no menor preço: ' || cmp::text;
  ASSERT (SELECT count(*) FROM jsonb_array_elements(cmp->'contatos') x WHERE x->>'fora_do_pedido' IS NOT NULL) = 1, 'a nota não aparece';

  -- C: não atende (só exporta). Fica inativo, com o motivo, fora da comparação; a resposta dela ainda sai.
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=3), (SELECT x FROM h WHERE n=3), false, 'só vendemos para exportação', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(e, k3, 'Entendi, obrigada', '', NULL, NULL, 'respondeu');
  ASSERT (ml.registrar_proposta(e, k3, '', '', '', '', 'só vende para exportação', '')->>'estado') = 'nao_atende', 'não virou nao_atende';
  ASSERT (SELECT NOT ativo AND estado = 'nao_atende' FROM ml.contatos WHERE id = k3), 'continuou ativo';
  ASSERT (SELECT nao_atende FROM ml.campos_extraidos WHERE contato_id = k3) = 'só vende para exportação', 'sem o motivo';
  cmp := ml.comparar(m);
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(cmp->'contatos') x WHERE (x->>'contato_id')::bigint = k3), 'quem não atende ficou na comparação';
  ASSERT jsonb_array_length(cmp->'nao_atendem') = 1, 'quem não atende sumiu: ' || cmp::text;
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id IN (k1, k2) AND estado = 'na_fila';
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE contato_id = k3;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = (r->>'na_fila')::bigint AND f.acao = 'enviar'), 'a resposta de quem não atende não saiu';
  -- Depois disso, nada mais do contato é registrado.
  ASSERT NOT (ml.registrar_proposta(e, k3, 'claro', 'x', '', '', '', '1')->>'ok')::boolean, 'registrou de quem saiu';
  -- O preço claro fora do formato não entrou: o que ele cobre fica o de antes.
  PERFORM ml.registrar_proposta(e, k1, 'claro', 'outra coisa', '', 'nota de outra coisa', '', '1.500,00');
  ASSERT (SELECT cobre FROM ml.campos_extraidos WHERE contato_id = k1) = '7 peças de 5x5 e 14 de 2,5x7', 'o que cobre mudou sem o preço';
  ASSERT (SELECT fora_do_pedido FROM ml.campos_extraidos WHERE contato_id = k1) IS NULL, 'a nota foi para a proposta antiga';
  -- O "quer fechar" não vira "não atende": só o Jean tira.
  UPDATE ml.contatos SET estado = 'quer_fechar' WHERE id = k1;
  PERFORM ml.registrar_proposta(e, k1, '', '', '', '', 'não faz mais', '');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k1) = 'quer_fechar', 'o quer fechar virou não atende';
  ASSERT (SELECT nao_atende FROM ml.campos_extraidos WHERE contato_id = k1) = 'não faz mais', 'o motivo não ficou anotado';
  -- O estado mostra o que o preço cobre, o frete e as notas, marcados.
  ASSERT (SELECT count(*) FROM jsonb_array_elements((SELECT x FROM jsonb_array_elements(ml.ler_estado()->'missoes') x WHERE (x->>'id')::bigint = m)->'contatos') k
          WHERE k->>'preco_cobre' IS NOT NULL AND k->>'marca_das_condicoes' IS NOT NULL) = 2, 'o estado sem o que o preço cobre';
  -- O resumo conta quem não atende à parte.
  INSERT INTO ml.avisos_preferencias (missao_id, preferencia) VALUES (m, 'resumo às ' || extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int || 'h')
  ON CONFLICT (missao_id) DO UPDATE SET preferencia = EXCLUDED.preferencia;
  ASSERT (SELECT detalhe FROM ml.missoes_para_resumo() WHERE missao_id = m) LIKE '%. não atendem 1%', 'o resumo sem quem não atende';
  -- Fora do orçamento, nada a registrar.
  UPDATE ml.missoes SET papel = 'secretaria' WHERE id = m;
  ASSERT (ml.registrar_proposta(e, k2, 'corrigido', '', '', '', '', '')->>'motivo') = 'nada_a_registrar', 'registrou fora do orçamento';
END
$t$;
ROLLBACK;
