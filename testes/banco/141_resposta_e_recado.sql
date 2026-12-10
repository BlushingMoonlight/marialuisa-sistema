-- Teste: o aviso de que o contato respondeu e o recado pelo contato (sql/141, DEC-353 e DEC-354, trava 110). A
-- resposta depois de uma mensagem dela que saiu, com pelo menos 1 hora sem escrever, avisa o Jean uma vez, sem o texto;
-- a conversa que segue não avisa de novo; quem saiu e a lista do não, nunca. O recado do Jean pelo contato_id ou pelo
-- nome do CRM vira o recado na missão do contato, sem o número; o nome ambíguo volta com as opções, sem telefone; o
-- bloqueado é recusado; o recado com o número segue o caminho de antes. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('resposta141a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('resposta141b', 'UTF8')), 'hex');
  h3 text := encode(sha256(convert_to('resposta141c', 'UTF8')), 'hex');
  h4 text := encode(sha256(convert_to('resposta141d', 'UTF8')), 'hex');
  r jsonb; v jsonb; m bigint; k1 bigint; k2 bigint; k3 bigint; k4 bigint; n integer;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulano Respondeu Exemplo','numero','11 3456-71' || '41','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrana Inventada Um','numero','11 3456-71' || '42','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrana Inventada Dois','numero','11 3456-71' || '43','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Ciclano Saiu Exemplo','numero','11 3456-71' || '44','numero_hmac',h4,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3;
  SELECT id INTO k4 FROM ml.contatos WHERE numero_hmac = h4;
  -- O CRM: cada contato com a sua pessoa (o nome que o recado procura).
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  SELECT k.numero_hmac, k.nome, 'pessoa', 'indicacao_jean', 's', 'b' FROM ml.contatos k WHERE k.missao_id = m
  ON CONFLICT (numero_hmac) DO NOTHING;
  UPDATE ml.contatos k SET pessoa_id = p.id FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac AND k.missao_id = m;
  UPDATE ml.contatos SET estado = 'contatado' WHERE missao_id = m;

  -- 1. O aviso da resposta (DEC-353).
  -- Nada antes de ela escrever: a mensagem que só chegou não avisa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'texto inventado', 'recebida', now() - interval '5 minutes');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2),
         'avisou quem escreveu sem ela ter escrito antes';
  -- Ela escreveu há 3 horas; ele responde agora: avisa uma vez, com o contato, a marca, o primeiro nome e o final.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '3 hours'),
         (k1, h1, 'entrada', 'Texto secreto inventado da pessoa', 'recebida', now() - interval '2 minutes');
  v := ml.respostas_para_avisar();
  SELECT count(*) INTO n FROM jsonb_array_elements(v) x WHERE (x->>'contato_id')::bigint = k1;
  ASSERT n = 1, 'a resposta não avisou uma vez: ' || v::text;
  SELECT x INTO r FROM jsonb_array_elements(v) x WHERE (x->>'contato_id')::bigint = k1;
  ASSERT r->>'evento' = 'contato_respondeu' AND (r->>'missao_id')::bigint = m, 'o evento: ' || r::text;
  ASSERT (r->>'detalhe')::jsonb->>'nome' = 'Fulano' AND (r->>'detalhe')::jsonb->>'final' = '7141'
         AND ((r->>'detalhe')::jsonb->>'contato')::bigint = k1, 'o detalhe: ' || r::text;
  ASSERT v::text NOT LIKE '%secreto%' AND v::text NOT LIKE '%3456%', 'o aviso levou o texto ou o número inteiro';
  -- Não avisa duas vezes a mesma resposta.
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k1),
         'avisou duas vezes';
  -- A conversa que segue (menos de 1 hora depois da última dele) não avisa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'saida', 'Que bom', 'enviada', now() - interval '1 minute'),
         (k1, h1, 'entrada', 'texto inventado', 'recebida', now());
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k1),
         'a conversa que segue avisou a cada mensagem';
  -- A resposta antiga (mais de 30 minutos) não avisa: ligar não avisa o passado.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'saida', 'Oi', 'enviada', now() - interval '5 hours'),
         (k3, h3, 'entrada', 'texto inventado', 'recebida', now() - interval '2 hours');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k3),
         'a resposta antiga avisou';
  -- Quem saiu e a lista do não, nunca.
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k4, h4, 'saida', 'Oi', 'enviada', now() - interval '3 hours'),
         (k4, h4, 'entrada', 'texto inventado', 'recebida', now() - interval '1 minute');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k4),
         'quem saiu foi avisado';
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (h3, '7143', 'teste 141');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'texto inventado', 'recebida', now() - interval '1 minute');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k3),
         'a lista do não foi avisada';
  DELETE FROM ml.nao_responder WHERE numero_hmac = h3;

  -- 2. O recado pelo contato (DEC-354).
  -- Pelo contato_id: o recado na missão do contato, liberado, sem o número no pedido.
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k1)),
         'Oi, a equipe pediu para avisar que amanhã liga.');
  ASSERT (r->>'ok')::boolean, 'o recado pelo contato_id: ' || r::text;
  ASSERT (SELECT l.missao_id = m AND l.tipo = 'recado' AND l.liberado FROM ml.lotes l WHERE l.id = (r->>'lote_id')::bigint),
         'o recado não ficou na missão do contato';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.lote_id = (r->>'lote_id')::bigint AND x.contato_id = k1 AND x.estado = 'na_fila'),
         'a mensagem do recado não está na fila do contato';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h1) = 1, 'o recado criou outro contato';
  ASSERT (r->'para'->>'contato_id')::bigint = k1 AND r->'para'->>'nome' <> '', 'a resposta não diz quem recebeu: ' || r::text;
  -- Pelo pedaço do nome, mesmo de uma pessoa só: as opções, sem nada na fila (o Jean confirma pelo contato).
  SELECT count(*) INTO n FROM ml.mensagens WHERE estado = 'na_fila';
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'fulano respondeu')),
         'Outro recado inventado.');
  ASSERT r->>'motivo' = 'nome_ambiguo' AND jsonb_array_length(r->'opcoes') = 1 AND (r->'opcoes'->0->>'contato_id')::bigint = k1,
         'o pedaço do nome escolheu sozinho: ' || r::text;
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'ana')), 'Recado.');
  ASSERT NOT COALESCE((r->>'ok')::boolean, false), 'o pedaço curto escolheu sozinho: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') = n, 'o pedaço do nome pôs recado na fila';
  -- Pelo nome igual do CRM (sem acento e sem maiúscula): o mesmo contato.
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'fulano respondeu exemplo')),
         'Outro recado inventado.');
  ASSERT (r->>'ok')::boolean AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.lote_id = (r->>'lote_id')::bigint AND x.contato_id = k1),
         'o recado pelo nome: ' || r::text;
  -- O nome que serve a duas pessoas: as opções, com o contato, o nome e a marca, sem telefone; nada na fila.
  SELECT count(*) INTO n FROM ml.mensagens WHERE estado = 'na_fila';
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'Beltrana Inventada')),
         'Recado inventado.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'nome_ambiguo' AND jsonb_array_length(r->'opcoes') = 2, 'o nome ambíguo: ' || r::text;
  ASSERT r::text NOT LIKE '%3456%' AND r::text NOT LIKE '%numero%', 'as opções levaram o telefone: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') = n, 'o nome ambíguo pôs recado na fila';
  -- O nome completo escolhe uma.
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'Beltrana Inventada Um')),
         'Recado inventado.');
  ASSERT (r->>'ok')::boolean AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.lote_id = (r->>'lote_id')::bigint AND x.contato_id = k2),
         'o nome igual: ' || r::text;
  -- Quem saiu, o bloqueado e o que não existe: recusados, sem nada na fila.
  SELECT count(*) INTO n FROM ml.mensagens WHERE estado = 'na_fila';
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k4)), 'Recado.');
  ASSERT r->>'motivo' = 'contato_nao_pode', 'quem saiu: ' || r::text;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h2);
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k2)), 'Recado.');
  ASSERT r->>'motivo' = 'contato_nao_pode', 'o bloqueado: ' || r::text;
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', 999999999)), 'Recado.');
  ASSERT r->>'motivo' = 'contato_nao_existe', 'o que não existe: ' || r::text;
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('nome', 'Ninguém Inventado Assim')), 'Recado.');
  ASSERT r->>'motivo' = 'contato_nao_existe', 'o nome que não existe: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') = n, 'a recusa pôs recado na fila';
  -- Com o número, o caminho de antes (o recado avulso, DEC-125, que pede a secretária ligada): nada do recado pelo
  -- contato (nem o nome procurado no CRM).
  r := ml.comando_criar_missao(jsonb_build_object('tipo_lote', 'recado'),
         jsonb_build_array(jsonb_build_object('nome', 'Pessoa Nova Inventada', 'numero', '11 3456-71' || '45',
           'numero_hmac', encode(sha256(convert_to('resposta141e', 'UTF8')), 'hex'))), 'Recado avulso.');
  ASSERT r->>'motivo' = 'secretaria_desligada'
         OR ((r->>'ok')::boolean AND (SELECT papel FROM ml.missoes WHERE id = (r->>'missao_id')::bigint) = 'secretaria'),
         'o recado com o número: ' || r::text;
END
$t$;
ROLLBACK;
