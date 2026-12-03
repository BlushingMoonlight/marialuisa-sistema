-- Teste: a biblioteca de material (DEC-199, trava 57). Guarda só PDF, imagem e vídeo de verdade (pelos bytes), até
-- 10 MB e 16 MB, até 30; o nome repetido no mesmo negócio não entra; o material só vai a quem já escreveu, do negócio da
-- conversa, uma vez por pessoa; entra na fila como a parte seguinte da resposta (espera ela sair e não sai se ela for
-- retida); tirar pede o "pode" e tira da fila; a "Ler estado" lista sem o arquivo. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; resp bigint; mat bigint; x bigint; b jsonb; n integer; est jsonb;
  h1 text := encode(sha256('i65a'::bytea), 'hex'); h2 text := encode(sha256('i65b'::bytea), 'hex');
  pdf text := encode('\x255044462d312e340a'::bytea || convert_to(repeat('x', 200), 'UTF8'), 'base64');
  png text := encode('\x89504e470d0a1a0a'::bytea || convert_to(repeat('y', 100), 'UTF8'), 'base64');
  mp4 text := encode('\x0000001866747970'::bytea || convert_to('isom' || repeat('z', 100), 'UTF8'), 'base64');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 0}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0981','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo','numero','47 3456-' || '0983','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';

  -- Guardar: o tipo vem dos bytes; o negócio, o nome e o tamanho são conferidos.
  r := ml.guardar_material('RXSync', ' a apresentação. ', pdf);
  ASSERT r->>'ok' = 'true' AND r->>'tipo' = 'pdf' AND r->>'nome' = 'a apresentação' AND r->>'negocio' = 'rxsync', 'o PDF: ' || r::text;
  mat := (r->>'material_id')::bigint;
  ASSERT ml.guardar_material('rxsync', 'A Apresentação', png)->>'motivo' = 'ja_existe', 'o nome repetido entrou';
  ASSERT ml.guardar_material('toada', 'outra', png)->>'motivo' = 'negocio', 'o negócio sem manual entrou';
  ASSERT ml.guardar_material('avx', 'x', png)->>'motivo' = 'nome', 'o nome curto entrou';
  ASSERT ml.guardar_material('avx', 'um texto', encode(convert_to('não é arquivo', 'UTF8'), 'base64'))->>'motivo' = 'tipo', 'o texto entrou';
  ASSERT ml.guardar_material('avx', 'quebrado', '!!!')->>'motivo' = 'sem_arquivo', 'o base64 quebrado entrou';
  ASSERT ml.guardar_material('avx', 'vazio', '')->>'motivo' = 'sem_arquivo', 'o vazio entrou';
  ASSERT ml.guardar_material('avx', 'a casa', png)->>'tipo' = 'imagem', 'a imagem não entrou';
  -- O HEIC e o MOV também começam com ftyp, mas não são MP4.
  ASSERT ml.guardar_material('avx', 'a foto do iPhone', encode('\x0000001866747970'::bytea || convert_to('heic' || repeat('z', 100), 'UTF8'), 'base64'))->>'motivo' = 'tipo', 'o HEIC entrou como vídeo';
  ASSERT ml.guardar_material('avx', 'o vídeo', mp4)->>'tipo' = 'video', 'o vídeo não entrou';
  -- Os tamanhos: a imagem de 11 MB não, o vídeo de 15 MB sim.
  ASSERT ml.guardar_material('avx', 'grande', encode('\x89504e470d0a1a0a'::bytea || convert_to(repeat('y', 11 * 1024 * 1024), 'UTF8'), 'base64'))->>'motivo' = 'grande', 'a imagem grande entrou';
  ASSERT ml.guardar_material('avx', 'o vídeo longo', encode('\x0000001866747970'::bytea || convert_to('mp42' || repeat('z', 15 * 1024 * 1024), 'UTF8'), 'base64'))->>'ok' = 'true', 'o vídeo de 15 MB ficou de fora';
  -- Até 30.
  FOR n IN 5..30 LOOP PERFORM ml.guardar_material('avx', 'material ' || n, png); END LOOP;
  ASSERT (SELECT count(*) FROM ml.materiais) = 30, 'não chegou a 30';
  ASSERT ml.guardar_material('avx', 'o trigésimo primeiro', png)->>'motivo' = 'cheia', 'passou de 30';

  -- A abertura a frio: a pessoa ainda não escreveu, nada pode ir.
  ASSERT ml.materiais_da_conversa(k) = '[]'::jsonb, 'material antes de a pessoa escrever';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'entrada', 'Quero ver mais', 'recebida');
  -- Só os do negócio da conversa (o RXSync), nunca os da AVX.
  ASSERT (SELECT array_agg((e->>'material_id')::bigint) FROM jsonb_array_elements(ml.materiais_da_conversa(k)) e) = ARRAY[mat], 'a lista: ' || ml.materiais_da_conversa(k)::text;
  -- Sem a resposta na fila, não entra.
  ASSERT ml.enfileirar_material(k, mat) IS NULL, 'entrou sem a resposta';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h1, 'saida', 'Te mando a apresentação aqui', 'na_fila') RETURNING id INTO resp;
  -- O material de outro negócio não entra.
  ASSERT ml.enfileirar_material(k, (SELECT id FROM ml.materiais WHERE nome = 'a casa')) IS NULL, 'o da AVX entrou na conversa do RXSync';
  x := ml.enfileirar_material(k, mat);
  ASSERT x IS NOT NULL, 'o material não entrou';
  ASSERT (SELECT parte_de = resp AND tipo = 'material' AND texto = 'a apresentação' AND estado = 'na_fila' FROM ml.mensagens WHERE id = x), 'a mensagem do material';
  -- Uma vez por pessoa: na fila, já não aparece nem entra de novo.
  ASSERT ml.materiais_da_conversa(k) = '[]'::jsonb AND ml.enfileirar_material(k, mat) IS NULL, 'entrou duas vezes';
  -- Sai depois da resposta: espera ela sair.
  ASSERT ml.parte_pode_sair(x) = 'esperar', 'saiu antes da resposta';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '2 minutes' WHERE id = resp;
  ASSERT ml.parte_pode_sair(x) IS NULL, 'não saiu depois da resposta';
  ASSERT (ml.material_da_mensagem(x))->>'mime' = 'application/pdf' AND (ml.material_da_mensagem(x))->>'arquivo' = 'a-apresentacao.pdf'
    AND decode((ml.material_da_mensagem(x))->>'base64', 'base64') = decode(pdf, 'base64'), 'o arquivo para o 22: ' || (ml.material_da_mensagem(x) - 'base64')::text;
  ASSERT ml.material_da_mensagem(resp) IS NULL, 'a resposta virou material';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = x;

  -- A mesma pessoa noutra missão (o mesmo número) não recebe de novo.
  ASSERT ml.materiais_da_conversa(k) = '[]'::jsonb, 'voltou para quem já recebeu';

  -- A resposta retida: o material fica sem ela e não sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'entrada', 'Manda mais', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'saida', 'Te mando aqui', 'na_fila') RETURNING id INTO resp;
  x := ml.enfileirar_material(k2, mat);
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso' WHERE id = resp;
  ASSERT ml.parte_pode_sair(x) = 'parte_sem_a_anterior', 'saiu sem a resposta';
  -- A próxima resposta pode levar o material de novo: o que ficou sem a resposta sai da fila antes.
  -- Esta resposta é a de quem voltou depois da missão: o material herda a marca e sai com ela encerrada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, depois_da_missao) VALUES (k2, h2, 'saida', 'Te mando agora', 'na_fila', true) RETURNING id INTO resp;
  ASSERT ml.enfileirar_material(k2, mat) IS NOT NULL, 'o material não voltou depois da retenção';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = x) = 'descartada', 'o antigo ficou na fila';
  x := (SELECT id FROM ml.mensagens WHERE contato_id = k2 AND tipo = 'material' AND estado = 'na_fila');
  ASSERT (SELECT depois_da_missao FROM ml.mensagens WHERE id = x), 'o material não herdou a marca da resposta';
  -- O envio incerto conta como mandado: não volta à lista.
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = x;
  ASSERT ml.materiais_da_conversa(k2) = '[]'::jsonb, 'voltou depois do envio incerto';
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL WHERE id = x;

  -- Quem saiu não recebe.
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k2;
  ASSERT ml.materiais_da_conversa(k2) = '[]'::jsonb, 'foi para quem saiu';
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k2;

  -- A "Ler estado" lista sem o arquivo.
  est := ml.ler_estado()->'materiais';
  ASSERT jsonb_array_length(est) = 30, 'a lista do estado';
  ASSERT NOT (est::text LIKE '%' || left(pdf, 20) || '%') AND (SELECT bool_and(NOT (j ? 'base64') AND NOT (j ? 'conteudo')) FROM jsonb_array_elements(est) j), 'o arquivo foi para a leitura';
  ASSERT (SELECT (j->>'pessoas')::int FROM jsonb_array_elements(est) j WHERE (j->>'material_id')::bigint = mat) = 1, 'a quantas pessoas foi';

  -- Tirar: pede o "pode"; depois dele, tira da fila e da biblioteca.
  ASSERT ml.pedir_tirar_material(999999)->>'motivo' = 'nao_achei', 'achou o que não existe';
  r := ml.pedir_tirar_material(mat);
  ASSERT r->>'ok' = 'true' AND r->>'nome' = 'a apresentação' AND (r->>'na_fila')::int = 1, 'o pedido: ' || r::text;
  ASSERT (SELECT comando = 'tirar_material' AND (campos->>'material_id')::bigint = mat FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1), 'a ordem não ficou esperando';
  ASSERT EXISTS (SELECT 1 FROM ml.materiais WHERE id = mat), 'tirou antes do pode';
  r := ml.tirar_material(mat);
  ASSERT r->>'ok' = 'true' AND (r->>'tirados_da_fila')::int = 1, 'o tirar: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.materiais WHERE id = mat), 'o material ficou';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'material_tirado' AND material_id IS NULL FROM ml.mensagens WHERE id = x), 'o da fila ficou';
  ASSERT ml.tirar_material(mat)->>'motivo' = 'nao_achei', 'tirou duas vezes';
  -- O que já estava saindo quando o Jean tirou é descartado na hora de mandar, sem sair nem como texto.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviando_em) VALUES (k2, h2, 'saida', 'a apresentação', 'material', 'na_fila', now()) RETURNING id INTO x;
  ASSERT ml.material_da_mensagem(x) = '{"descartada": true}'::jsonb, 'o material tirado foi ao 22';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'material_tirado' FROM ml.mensagens WHERE id = x), 'o material tirado ficou na fila';
  -- O que já foi fica no histórico, sem o arquivo.
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND tipo = 'material' AND estado = 'enviada' AND material_id IS NULL), 'o histórico sumiu';

  -- O tipo de mensagem material só sai.
  BEGIN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h1, 'entrada', 'x', 'material', 'recebida');
    RAISE EXCEPTION 'entrou um material de fora';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;
ROLLBACK;
