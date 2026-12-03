-- Teste: até 3 fotos da mesma sequência vão juntas à IA (DEC-168). A foto fica no banco só até a resposta: no máximo 3
-- por contato (as primeiras), tiradas na ordem em que chegaram, nada depois de 10 minutos, e a que sobrar sai de hora
-- em hora. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('foto' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 2) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}';
  r jsonb; m bigint; k bigint; ids bigint[] := '{}'; i int; f jsonb; texto bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('orcamento', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(b, jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7871','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')),
    'Bom dia, vocês fazem camisetas?');
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  -- Quatro fotos e um texto em seguida.
  FOR i IN 1..4 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, estado) VALUES (k, (SELECT x FROM h WHERE n=1), 'entrada', 'foto', 'recebida')
    RETURNING id INTO m;
    ids := ids || m;
  END LOOP;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, (SELECT x FROM h WHERE n=1), 'entrada', 'segue o orçamento', 'recebida')
  RETURNING id INTO texto;

  -- Só a foto de um contato, com o tipo de imagem: o texto, o tipo errado e o vazio não entram.
  ASSERT NOT ml.guardar_foto(texto, 'AAAA', 'image/jpeg'), 'guardou o texto como foto';
  ASSERT NOT ml.guardar_foto(ids[1], 'AAAA', 'application/pdf'), 'guardou outro tipo';
  ASSERT NOT ml.guardar_foto(ids[1], '', 'image/jpeg'), 'guardou a foto vazia';
  -- As 3 primeiras ficam; a quarta, não. Chegam fora de ordem (as execuções não esperam umas pelas outras).
  ASSERT ml.guardar_foto(ids[2], 'F2', 'image/png'), 'não guardou a segunda';
  ASSERT ml.guardar_foto(ids[1], 'F1', 'image/jpeg'), 'não guardou a primeira';
  ASSERT ml.guardar_foto(ids[3], 'F3', 'image/webp'), 'não guardou a terceira';
  ASSERT NOT ml.guardar_foto(ids[4], 'F4', 'image/jpeg'), 'guardou a quarta';
  ASSERT NOT ml.guardar_foto(ids[1], 'F1', 'image/jpeg'), 'guardou a mesma duas vezes';
  -- Na resposta: as 3, na ordem em que chegaram, e elas saem do banco.
  f := ml.tirar_fotos_da_vez(k);
  ASSERT jsonb_array_length(f) = 3 AND f->0->>'imagem' = 'F1' AND f->1->>'imagem' = 'F2' AND f->2->>'imagem' = 'F3'
     AND f->0->>'tipo' = 'image/jpeg', 'as fotos: ' || f::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez WHERE contato_id = k), 'as fotos ficaram no banco';
  ASSERT ml.tirar_fotos_da_vez(k) = '[]'::jsonb, 'tirou duas vezes';
  -- A sequência seguinte começa de novo.
  ASSERT ml.guardar_foto(ids[4], 'F4', 'image/jpeg'), 'a sequência nova não guardou';
  -- Depois de 10 minutos, a foto não vai mais à IA, e a que sobrou sai de hora em hora.
  UPDATE ml.fotos_da_vez SET criada_em = now() - interval '11 minutes' WHERE mensagem_id = ids[4];
  i := ml.apagar_fotos_velhas();
  ASSERT i = 1 AND NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez), 'a foto velha ficou: ' || i;
  ASSERT ml.guardar_foto(ids[4], 'F4', 'image/jpeg'), 'não guardou de novo';
  UPDATE ml.fotos_da_vez SET criada_em = now() - interval '11 minutes' WHERE mensagem_id = ids[4];
  ASSERT ml.tirar_fotos_da_vez(k) = '[]'::jsonb, 'a foto velha foi à IA';
  -- O esquecer apaga a mensagem, e a foto vai junto.
  PERFORM ml.guardar_foto(ids[4], 'F4', 'image/jpeg');
  DELETE FROM ml.mensagens WHERE id = ids[4];
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez), 'a foto ficou sem a mensagem';
  -- Ninguém de fora lê a tabela.
  ASSERT NOT has_table_privilege('ml_leitura', 'ml.fotos_da_vez', 'SELECT'), 'o ml_leitura lê as fotos';
END
$t$;
ROLLBACK;
