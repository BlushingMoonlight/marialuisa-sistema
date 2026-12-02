-- Teste: o recado avulso do Jean a um número novo (DEC-125). Sem a secretária, não sai; com ela, o contato entra com a
-- origem "indicação do Jean" e o recado vai para a fila, liberado; o bloqueado, o da lista e o que está noutra missão
-- são recusados; um número de cada vez. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('avulso' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 6) n;
DO $t$
DECLARE r jsonb; s bigint; k bigint;
  um jsonb := jsonb_build_array(jsonb_build_object('tipo', 'empresa', 'nome', 'Pizzaria de teste', 'numero', '11 98765-' || '0711', 'numero_hmac', (SELECT x FROM h WHERE n = 1)));
BEGIN
  PERFORM ml.marcar_numero(true);
  -- Sem a secretária ligada, o recado avulso não sai.
  ASSERT ml.comando_criar_missao('{"tipo_lote": "recado"}', um, 'Oi, aqui é a Maria Luísa, assistente do Jean')->>'motivo' = 'secretaria_desligada',
    'o recado saiu sem a secretária';
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  -- Com ela: o contato entra na secretária, com a origem e a base legal, e a mensagem vai para a fila, liberada.
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', um, 'Oi, aqui é a Maria Luísa, assistente do Jean');
  ASSERT (r->>'ok')::boolean, 'o recado avulso não saiu: ' || r::text;
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 1);
  ASSERT (SELECT missao_id = s AND origem = 'indicacao_jean' AND origem_detalhe LIKE 'recado avulso%' AND base_legal LIKE 'legítimo interesse%' AND ativo
          AND estado = 'a_contatar' FROM ml.contatos WHERE id = k), 'o contato do recado sem a origem (ou já contatado antes de sair)';
  ASSERT (SELECT count(*) FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
          WHERE m.contato_id = k AND m.estado = 'na_fila' AND l.tipo = 'recado' AND l.liberado) = 1, 'o recado não ficou na fila, liberado';
  -- O mesmo recado de novo, logo depois: não sai duas vezes (trava 35).
  ASSERT ml.comando_criar_missao('{"tipo_lote": "recado"}', um, 'Oi, aqui é a Maria Luísa, assistente do Jean')->>'motivo' = 'mensagem_ja_na_fila', 'saiu duas vezes';
  -- Quem pediu para sair, quem está na lista dos que ela não responde e quem está noutra missão: recusados.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES ((SELECT x FROM h WHERE n = 2));
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0712', 'numero_hmac', (SELECT x FROM h WHERE n = 2))), 'Oi');
  ASSERT r->'recusas'->0->>'motivo' = 'bloqueado', 'mandou para quem pediu para sair: ' || r::text;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES ((SELECT x FROM h WHERE n = 3), '0713', 'teste');
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0713', 'numero_hmac', (SELECT x FROM h WHERE n = 3))), 'Oi');
  ASSERT r->'recusas'->0->>'motivo' = 'nao_responder', 'mandou para quem está na lista: ' || r::text;
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":true,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Outra','numero','11 98765-' || '0714','numero_hmac',(SELECT x FROM h WHERE n = 4),'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '11 98765-' || '0714', 'numero_hmac', (SELECT x FROM h WHERE n = 4))), 'Oi');
  ASSERT r->'recusas'->0->>'motivo' = 'ja_em_missao_ativa', 'mandou para quem está noutra missão: ' || r::text;
  -- Quem já estava na secretária, inativo, é reaberto, sem linha nova.
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id = k;
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', um, 'Oi de novo');
  ASSERT (r->>'ok')::boolean AND (SELECT count(*) FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n = 1)) = 1
         AND (SELECT ativo FROM ml.contatos WHERE id = k), 'não reabriu o mesmo contato: ' || r::text;
  -- O grupo não recebe recado avulso.
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('tipo', 'grupo', 'numero', '11 98765-' || '0715', 'numero_hmac', (SELECT x FROM h WHERE n = 6))), 'Oi');
  ASSERT r->'recusas'->0->>'motivo' = 'tipo_invalido', 'mandou recado avulso a um grupo: ' || r::text;
  -- Um número de cada vez; e o número que não é telefone.
  ASSERT ml.comando_criar_missao('{"tipo_lote": "recado"}', um || um, 'Oi')->>'motivo' = 'um_numero_por_recado', 'mandou para dois de uma vez';
  r := ml.comando_criar_missao('{"tipo_lote": "recado"}', jsonb_build_array(jsonb_build_object('numero', '123', 'numero_hmac', (SELECT x FROM h WHERE n = 5))), 'Oi');
  ASSERT r->'recusas'->0->>'motivo' = 'numero_invalido', 'aceitou número que não é telefone: ' || r::text;
END
$t$;
ROLLBACK;
