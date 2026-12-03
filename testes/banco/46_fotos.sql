-- Teste: até 3 fotos da mesma sequência vão juntas à IA (DEC-168). A foto fica no banco só até a resposta: no máximo 3
-- por contato (as primeiras), tiradas na ordem em que chegaram, nada depois de 3 minutos, e a que sobrar sai de hora
-- em hora. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('foto' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 2) n;
DO $t$
DECLARE
  b jsonb := '{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}';
  r jsonb; m bigint; k bigint; outro bigint; ids bigint[] := '{}'; i int; f jsonb; texto bigint;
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
  -- Depois de 3 minutos, a foto não vai mais à IA, e a que sobrou sai de hora em hora.
  UPDATE ml.fotos_da_vez SET criada_em = now() - interval '4 minutes' WHERE mensagem_id = ids[4];
  i := ml.apagar_fotos_velhas();
  ASSERT i = 1 AND NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez), 'a foto velha ficou: ' || i;
  ASSERT ml.guardar_foto(ids[4], 'F4', 'image/jpeg'), 'não guardou de novo';
  UPDATE ml.fotos_da_vez SET criada_em = now() - interval '4 minutes' WHERE mensagem_id = ids[4];
  ASSERT ml.tirar_fotos_da_vez(k) = '[]'::jsonb, 'a foto velha foi à IA';
  -- Três fotos paradas (ninguém respondeu) não barram a foto nova depois de 3 minutos.
  DELETE FROM ml.fotos_da_vez;
  PERFORM ml.guardar_foto(ids[1], 'V1', 'image/jpeg'); PERFORM ml.guardar_foto(ids[2], 'V2', 'image/jpeg'); PERFORM ml.guardar_foto(ids[3], 'V3', 'image/jpeg');
  UPDATE ml.fotos_da_vez SET criada_em = now() - interval '4 minutes';
  ASSERT ml.guardar_foto(ids[4], 'NOVA', 'image/jpeg'), 'as fotos paradas barraram a nova';
  f := ml.tirar_fotos_da_vez(k);
  ASSERT jsonb_array_length(f) = 1 AND f->0->>'imagem' = 'NOVA', 'foram as fotos paradas: ' || f::text;
  -- Um contato não vê nem conta as fotos do outro.
  r := ml.comando_criar_missao(b, jsonb_build_array(
    jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7872','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')),
    'Bom dia, vocês fazem camisetas?');
  SELECT id INTO outro FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=2);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, estado) VALUES (outro, (SELECT x FROM h WHERE n=2), 'entrada', 'foto', 'recebida')
  RETURNING id INTO m;
  PERFORM ml.guardar_foto(ids[1], 'A1', 'image/jpeg'); PERFORM ml.guardar_foto(ids[2], 'A2', 'image/jpeg'); PERFORM ml.guardar_foto(ids[3], 'A3', 'image/jpeg');
  ASSERT ml.guardar_foto(m, 'B1', 'image/jpeg'), 'as fotos do outro contato contaram no limite';
  f := ml.tirar_fotos_da_vez(outro);
  ASSERT jsonb_array_length(f) = 1 AND f->0->>'imagem' = 'B1', 'um contato viu a foto do outro: ' || f::text;
  ASSERT (SELECT count(*) FROM ml.fotos_da_vez WHERE contato_id = k) = 3, 'tirar as do outro apagou as deste';
  DELETE FROM ml.fotos_da_vez;
  -- O esquecer apaga a mensagem, e a foto vai junto.
  ASSERT ml.guardar_foto(ids[4], 'F4', 'image/jpeg'), 'não guardou antes do esquecer';
  PERFORM ml.esquecer_contato(k, false, false, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez WHERE contato_id = k), 'a foto ficou depois do esquecer';
  -- Ninguém de fora lê a tabela.
  ASSERT NOT has_table_privilege('ml_leitura', 'ml.fotos_da_vez', 'SELECT'), 'o ml_leitura lê as fotos';
  ASSERT NOT has_function_privilege('ml_leitura', 'ml.guardar_foto(bigint, text, text)', 'EXECUTE')
     AND NOT has_function_privilege('ml_leitura', 'ml.tirar_fotos_da_vez(bigint)', 'EXECUTE')
     AND NOT has_function_privilege('ml_leitura', 'ml.apagar_fotos_velhas()', 'EXECUTE'), 'o ml_leitura roda as funções das fotos';
  -- A tabela é descartável: fora do WAL e do que o backup copia em andamento.
  ASSERT (SELECT relpersistence = 'u' FROM pg_class WHERE oid = 'ml.fotos_da_vez'::regclass), 'a tabela das fotos vai ao WAL';
END
$t$;
ROLLBACK;
