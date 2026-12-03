-- Teste: "as próximas" da busca de empresas começam de onde a busca parou (DEC-167). A busca só anda quando a
-- prospecção abre, só para a frente, e avisa quando acabou. Dados inventados.
BEGIN;
CREATE TEMP TABLE briefing AS SELECT jsonb_build_object('papel', 'prospeccao', 'negocio', 'exemplo', 'objetivo', 'Prospecção de arquitetos',
  'publico', 'arquitetos', 'em_nome_de', 'Exemplo', 'aprovar_antes', false, 'janela', '{"inicio":"00:00","fim":"23:59"}'::jsonb,
  'roteiro', '{"nicho": "arquitetos"}'::jsonb, 'pular_recusados', true) AS b;
DO $t$
DECLARE
  r jsonb; itens jsonb; b_id bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes)
  VALUES ('exemplo', 'arquitetos', 1, 'Abertura. Se não quiser receber mais, é só me dizer.', 'Objeção.');
  -- Cinco empresas, todas com WhatsApp (os números montados por partes, inventados).
  SELECT jsonb_agg(jsonb_build_object('nome', 'Estúdio ' || n, 'telefone', '55119876' || '500' || (20 + n), 'tem_whatsapp', true,
                                      'place_id', 'lugar' || n) ORDER BY n)
    INTO itens FROM generate_series(1, 5) n;
  b_id := (ml.guardar_busca('arquitetos', 'Cidade Exemplo', itens)->>'busca_id')::bigint;
  IF b_id IS NULL THEN SELECT max(id) INTO b_id FROM ml.buscas; END IF;

  -- As 2 primeiras: posições 1 e 2.
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', false);
  ASSERT (r->>'de')::int = 1 AND (r->>'ate')::int = 2 AND r->'contatos'->0->>'nome' = 'Estúdio 1', 'as primeiras: ' || r::text;
  -- Sem abrir a prospecção, a busca não anda: "as próximas" ainda começam do 1.
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', true);
  ASSERT (r->>'de')::int = 1, 'a busca andou sem a prospecção abrir: ' || r::text;
  -- A prospecção abre com as 2 primeiras: a busca vai até a 2.
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', false);
  r := ml.comando_criar_missao((SELECT b FROM briefing) || jsonb_build_object('busca_id', r->>'busca_id', 'busca_ate', r->>'ate'),
         (SELECT jsonb_agg(c || jsonb_build_object('numero_hmac', encode(sha256(convert_to(c->>'numero', 'UTF8')), 'hex')))
            FROM jsonb_array_elements(r->'contatos') c), r->>'mensagem');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 2, 'a busca não foi até a 2';
  -- "As próximas 2": posições 3 e 4.
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', true);
  ASSERT (r->>'de')::int = 3 AND (r->>'ate')::int = 4 AND (r->>'pedidos')::int = 2
     AND r->'contatos'->0->>'nome' = 'Estúdio 3' AND r->'contatos'->1->>'nome' = 'Estúdio 4', 'as próximas: ' || r::text;
  r := ml.comando_criar_missao((SELECT b FROM briefing) || jsonb_build_object('busca_id', r->>'busca_id', 'busca_ate', r->>'ate'),
         (SELECT jsonb_agg(c || jsonb_build_object('numero_hmac', encode(sha256(convert_to(c->>'numero', 'UTF8')), 'hex')))
            FROM jsonb_array_elements(r->'contatos') c), r->>'mensagem');
  ASSERT (r->>'ok')::boolean, 'a segunda prospecção não abriu: ' || r::text;
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 4, 'a busca não foi até a 4';
  -- Uma posição de antes não faz a busca voltar; número inválido não mexe; além do fim, para no fim.
  PERFORM ml.andar_busca(jsonb_build_object('busca_id', b_id::text, 'busca_ate', '1'));
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 4, 'a busca voltou';
  PERFORM ml.andar_busca(jsonb_build_object('busca_id', b_id::text, 'busca_ate', 'abc'));
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 4, 'número inválido mexeu na busca';
  PERFORM ml.andar_busca(jsonb_build_object('busca_id', b_id::text, 'busca_ate', '9999'));
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 5, 'a busca passou do fim';
  UPDATE ml.buscas SET ate_onde = 4 WHERE id = b_id;
  -- As próximas 30: só sobra a 5.
  r := ml.preparar_prospeccao(30, 'exemplo', 'arquitetos', true);
  ASSERT (r->>'de')::int = 5 AND (r->>'ate')::int = 5 AND (r->>'achados')::int = 1, 'a última: ' || r::text;
  UPDATE ml.buscas SET ate_onde = 5 WHERE id = b_id;
  -- Acabou.
  ASSERT ml.preparar_prospeccao(30, 'exemplo', 'arquitetos', true)->>'motivo' = 'busca_acabou', 'não disse que a busca acabou';
  -- "As primeiras" de novo começam do 1 (quem já está numa missão aberta fica de fora, como antes).
  r := ml.preparar_prospeccao(30, 'exemplo', 'arquitetos', false);
  ASSERT (r->>'de')::int = 1 AND (r->>'achados')::int = 1 AND r->'contatos'->0->>'nome' = 'Estúdio 5', 'as primeiras de novo: ' || r::text;
  -- Sem o quarto argumento, é como antes (as primeiras).
  ASSERT (ml.preparar_prospeccao(30, 'exemplo', 'arquitetos')->>'de')::int = 1, 'sem o quarto argumento';

  -- Uma janela sem ninguém aproveitável não trava "as próximas": ela segue até achar alguém.
  SELECT jsonb_agg(jsonb_build_object('nome', 'Ateliê ' || n, 'telefone', CASE WHEN n IN (3, 4) THEN NULL ELSE '55119876' || '600' || (20 + n) END,
                                      'tem_whatsapp', true, 'place_id', 'outro' || n) ORDER BY n)
    INTO itens FROM generate_series(1, 6) n;
  b_id := (ml.guardar_busca('arquitetos', 'Cidade Exemplo', itens)->>'busca_id')::bigint;
  IF b_id IS NULL OR b_id <> (SELECT max(id) FROM ml.buscas) THEN SELECT max(id) INTO b_id FROM ml.buscas; END IF;
  UPDATE ml.buscas SET ate_onde = 2 WHERE id = b_id;
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', true);
  ASSERT (r->>'ok')::boolean AND (r->>'de')::int = 3 AND (r->>'ate')::int = 6 AND r->'contatos'->0->>'nome' = 'Ateliê 5',
    'a janela vazia travou as próximas: ' || r::text;
  -- Todas recusadas (quem já está numa missão): a missão não abre, mas a busca anda, e "as próximas" não repetem.
  r := ml.comando_criar_missao((SELECT b FROM briefing) || jsonb_build_object('busca_id', b_id::text, 'busca_ate', '6'),
         (SELECT jsonb_agg(c || jsonb_build_object('numero_hmac', encode(sha256(convert_to(c->>'numero', 'UTF8')), 'hex')))
            FROM jsonb_array_elements(r->'contatos') c), r->>'mensagem');
  ASSERT (r->>'ok')::boolean, 'a terceira prospecção não abriu: ' || r::text;
  UPDATE ml.buscas SET ate_onde = 2 WHERE id = b_id;
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos', true);
  r := ml.comando_criar_missao((SELECT b FROM briefing) || jsonb_build_object('busca_id', b_id::text, 'busca_ate', r->>'ate'),
         (SELECT jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', 'Ateliê 5', 'numero', '55119876' || '600' || '25', 'origem', 'pesquisa',
                 'origem_detalhe', 'teste', 'base_legal', 'teste', 'numero_hmac', encode(sha256(convert_to('55119876' || '600' || '25', 'UTF8')), 'hex')))),
         'Abertura. Se não quiser receber mais, é só me dizer.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'contato_recusado', 'quem já está numa missão passou: ' || r::text;
  ASSERT (SELECT ate_onde FROM ml.buscas WHERE id = b_id) = 6, 'a busca não andou com todas recusadas';
END
$t$;
ROLLBACK;
