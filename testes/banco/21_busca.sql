-- Teste: a busca guardada pelo WhatsApp e a prospecção montada a partir dela e do roteiro do nicho (DEC-108, DEC-109). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; itens jsonb; c jsonb;
BEGIN
  itens := '[
    {"nome": "Estúdio Um", "bairro": "Centro", "nota": "4.8", "avaliacoes": "120", "telefone": "5511987650011", "tem_whatsapp": true, "place_id": "lugar1"},
    {"nome": "Estúdio Dois", "bairro": "Trindade", "nota": "4.1", "telefone": "5511987650012", "tem_whatsapp": false, "place_id": "lugar2"},
    {"nome": "Estúdio Três", "bairro": "Centro", "nota": "nota", "place_id": "lugar3"},
    {"nome": "Estúdio Quatro", "telefone": "5511987650014", "tem_whatsapp": true, "place_id": "lugar4", "extra": "não guarda"},
    {"nome": ""}
  ]';
  -- Sem busca: não prepara.
  ASSERT ml.preparar_prospeccao(30, 'exemplo', 'arquitetos')->>'motivo' = 'sem_busca', 'preparou sem busca';
  ASSERT ml.guardar_busca('', 'Cidade', itens)->>'motivo' = 'busca_invalida', 'guardou a busca sem termo';
  r := ml.guardar_busca('arquitetos', 'Cidade Exemplo', itens);
  ASSERT (r->>'ok')::boolean AND (r->>'total')::int = 4 AND (r->>'com_whatsapp')::int = 2, 'a busca: ' || r::text;
  ASSERT NOT (r->'itens'->3 ? 'extra') AND r->'itens'->2->'nota' = 'null', 'guardou campo de fora ou a nota inválida';
  -- Sem roteiro do nicho: não prepara (a primeira de um nicho nasce no Projeto).
  ASSERT ml.preparar_prospeccao(30, 'exemplo', 'arquitetos')->>'motivo' = 'sem_roteiro', 'preparou sem roteiro';
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes)
  VALUES ('exemplo', 'arquitetos', 1, 'Abertura um. Se não quiser receber mais, é só me dizer.', NULL, 'Objeção um.'),
         ('exemplo', 'arquitetos', 2, 'Abertura dois. Se não quiser receber mais, é só me dizer.', 'B dois. Se não quiser, é só me dizer.', 'Objeção dois.');
  -- Com roteiro: as primeiras com WhatsApp (ou sem a conferência), na ordem, com a origem e a base legal, e a última versão.
  r := ml.preparar_prospeccao(30, 'Exemplo', NULL);
  ASSERT (r->>'ok')::boolean, 'não preparou: ' || r::text;
  ASSERT (r->>'achados')::int = 2 AND r->'contatos'->0->>'nome' = 'Estúdio Um' AND r->'contatos'->1->>'nome' = 'Estúdio Quatro', 'os contatos: ' || (r->'contatos')::text;
  c := r->'contatos'->0;
  ASSERT c->>'origem' = 'pesquisa' AND c->>'origem_detalhe' LIKE 'Google Maps pela SerpAPI, place_id lugar1, busca "arquitetos" em Cidade Exemplo,%'
     AND c->>'base_legal' LIKE 'legítimo interesse%', 'a origem: ' || c::text;
  ASSERT r->>'mensagem' LIKE 'Abertura dois.%' AND r->'roteiro'->>'abertura_b' LIKE 'B dois.%' AND (r->>'roteiro_versao')::int = 2, 'não pegou a última versão do roteiro';
  ASSERT (ml.preparar_prospeccao(1, 'exemplo', 'arquitetos')->>'achados')::int = 1, 'não respeitou a quantidade';
  -- "As 2 primeiras" são as posições 1 e 2 da lista que o Jean viu: só a 1 tem WhatsApp.
  r := ml.preparar_prospeccao(2, 'exemplo', 'arquitetos');
  ASSERT (r->>'achados')::int = 1 AND (r->>'pedidos')::int = 2, 'contou além das posições pedidas: ' || r::text;

  -- Do "criar missão" com o pular_recusados: quem não pode entrar fica de fora, e a prospecção sai com o resto.
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (encode(sha256(convert_to('busca2', 'UTF8')), 'hex'));
  r := ml.comando_criar_missao(jsonb_build_object('papel', 'prospeccao', 'negocio', 'exemplo', 'objetivo', 'Prospecção de arquitetos',
         'publico', 'arquitetos', 'em_nome_de', 'Exemplo', 'aprovar_antes', false, 'janela', '{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro', '{"nicho": "arquitetos"}'::jsonb, 'pular_recusados', true),
       jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Um','numero','11 3456-7821','numero_hmac',encode(sha256(convert_to('busca1', 'UTF8')), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Dois','numero','11 3456-7822','numero_hmac',encode(sha256(convert_to('busca2', 'UTF8')), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Um de novo','numero','11 3456-7821','numero_hmac',encode(sha256(convert_to('busca1', 'UTF8')), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Zero oito','numero','0800','numero_hmac',encode(sha256(convert_to('busca4', 'UTF8')), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi. Se não quiser receber mais, é só me dizer.');
  ASSERT (r->>'ok')::boolean, 'a prospecção com os recusados não saiu: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint) = 1, 'entrou quem não podia';
  ASSERT r->'pulados' @> '[{"posicao": 1, "motivo": "bloqueado"}, {"posicao": 2, "motivo": "numero_repetido"}, {"posicao": 3, "motivo": "numero_invalido"}]', 'os pulados: ' || (r->'pulados')::text;
  ASSERT (SELECT recusas FROM ml.comandos WHERE comando = 'criar_missao' AND feito ORDER BY id DESC LIMIT 1) = r->'pulados', 'os pulados não ficaram no comando';
  -- A busca velha sai em 7 dias; com mais de 24 horas, não serve para "pega as primeiras".
  UPDATE ml.buscas SET criada_em = now() - interval '2 days';
  ASSERT ml.preparar_prospeccao(30, 'exemplo', 'arquitetos')->>'motivo' = 'sem_busca', 'usou a busca de anteontem';
  -- A busca vazia não é guardada (não esconde a anterior).
  ASSERT (ml.guardar_busca('outro', 'Cidade', '[]')->>'busca_id') IS NULL AND (SELECT count(*) FROM ml.buscas) = 1, 'guardou a busca vazia';
  -- A limpeza diária tira a de mais de 7 dias, mesmo sem busca nova.
  UPDATE ml.buscas SET criada_em = now() - interval '8 days';
  PERFORM ml.limpeza_diaria();
  ASSERT (SELECT count(*) FROM ml.buscas) = 0, 'a busca de 8 dias não saiu na limpeza';
END
$t$;
ROLLBACK;
