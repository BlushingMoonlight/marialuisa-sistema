-- Dados inventados. Teste: a mesma pessoa com outro número, as correções do #271 (sql/211, DEC-451, trava 133): só o
-- número sem conversa anterior vira sugestão (o contato com conversa antiga e o que ela chamou primeiro, não); o aviso
-- sem sugestão sai no máximo uma vez por número por dia; o primeiro nome que é rótulo não vai ao aviso.
BEGIN;
DO $t$
DECLARE
  r jsonb; prx bigint; ka bigint; kn bigint; kv bigint; kv2 bigint; kp bigint; kr bigint; pa bigint;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('mesma211-' || i, 'UTF8')), 'hex') FROM generate_series(1, 6) i);
  hj text := encode(sha256(convert_to('jean211', 'UTF8')), 'hex');
BEGIN
  -- O dono_hmac é o número dela (sql/108), nunca o do Jean (DEC-452): o Jean é o hj que o 17 manda.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, dono_hmac = encode(sha256(convert_to('maria-numero', 'UTF8')), 'hex') WHERE id;
  prx := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Iara Inventada Prates', '5548988211001', h[1], 'site', 'teste', 'teste') RETURNING id INTO ka;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.mesma_pessoa';

  -- 1. O número sem conversa anterior: a sugestão nasce.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Iara', '5548988211002', h[2], 'site', 'teste', 'teste') RETURNING id INTO kn;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kn, h[2], 'entrada', 'Oi, troquei de número', 'recebida');
  ASSERT ml.mesma_pessoa_numero_novo(kn), 'o número novo não foi reconhecido';
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Iara Inventada Prates"}');
  ASSERT (r->>'sugestao')::boolean, 'a sugestão não nasceu: ' || r::text;

  -- 2. O contato com conversa antiga neste número (outro contato da marca com o mesmo número): nada.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Iara', '5548988211003', h[3], 'site', 'teste', 'teste') RETURNING id INTO kv;
  UPDATE ml.contatos SET ativo = false WHERE id = kv;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Iara', '5548988211003', h[3], 'site', 'teste', 'teste') RETURNING id INTO kv2;
  -- O segundo contato tem de existir: sem ele, a conferência abaixo passaria sozinha (o #271 deixou o "kv2 IS NULL OR").
  ASSERT kv2 IS NOT NULL, 'o segundo contato do mesmo número não entrou, e o caso não confere nada';
  ASSERT (SELECT count(*) FROM ml.contatos x WHERE x.numero_hmac = h[3] AND x.marca = 'rxsync') = 2, 'o mesmo número não ficou com dois contatos na marca';
  ASSERT NOT ml.mesma_pessoa_numero_novo(kv2), 'a conversa antiga contou como número novo';
  r := ml.mesma_pessoa_sugerir(kv2, '{"nome": "Iara Inventada Prates"}');
  ASSERT r->>'motivo' = 'conversa_anterior' AND NOT (r ? 'aviso_jean'), 'a conversa antiga virou sugestão: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes x WHERE x.numero_novo_hmac = h[3]), 'a conversa antiga gravou sugestão';

  -- 3. O contato que ela chamou primeiro (a prospecção, um retorno): não é número sem contato.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Iara', '5548988211004', h[4], 'site', 'teste', 'teste') RETURNING id INTO kp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (kp, h[4], 'saida', 'Oi, aqui é a Maria', 'enviada', now() - interval '2 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kp, h[4], 'entrada', 'Sou a Iara, troquei de número', 'recebida');
  ASSERT NOT ml.mesma_pessoa_numero_novo(kp), 'quem ela chamou primeiro contou como número novo';
  r := ml.mesma_pessoa_sugerir(kp, '{"nome": "Iara Inventada Prates"}');
  ASSERT r->>'motivo' = 'conversa_anterior', 'quem ela chamou primeiro virou sugestão: ' || r::text;

  -- 4. O aviso sem sugestão: uma vez por número por dia.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Rafa', '5548988211005', h[5], 'site', 'teste', 'teste') RETURNING id INTO kr;
  r := ml.mesma_pessoa_sugerir(kr, '{"nome": "Ninguém Inventado"}');
  ASSERT r->>'motivo' = 'nao_achou_uma_so' AND r ? 'aviso_jean', 'o primeiro aviso não saiu: ' || r::text;
  r := ml.mesma_pessoa_sugerir(kr, '{"nome": "Outro Inventado"}');
  ASSERT r->>'motivo' = 'nao_achou_uma_so' AND NOT (r ? 'aviso_jean') AND (r->>'ja_avisado_hoje')::boolean, 'o aviso saiu duas vezes no dia: ' || r::text;
  r := ml.mesma_pessoa_sugerir(kr, '{"diz_ser_jean": true}');
  ASSERT NOT (r ? 'aviso_jean'), 'o "diz ser o Jean" saiu de novo no mesmo dia: ' || r::text;
  -- No dia seguinte, o relógio apaga, e o aviso pode sair de novo.
  UPDATE ml.mesma_pessoa_avisos_do_dia SET dia = dia - 1;
  ASSERT (ml.mesma_pessoa_vencer()->>'avisos_do_dia_apagados')::int >= 1, 'o relógio não apagou o aviso do dia';
  r := ml.mesma_pessoa_sugerir(kr, '{"diz_ser_jean": true}');
  ASSERT r ? 'aviso_jean', 'o aviso não voltou no dia seguinte: ' || r::text;

  -- 5. O primeiro nome que é rótulo não vai ao aviso.
  pa := (SELECT pessoa_id FROM ml.contatos WHERE id = ka);
  FOREACH r IN ARRAY ARRAY['"Quem deixou o telefone no site da RXSync"', '"sem nome"', '"Nome"']::jsonb[] LOOP
    UPDATE ml.pessoas SET nome = r #>> '{}' WHERE id = pa;
    ASSERT ml.mesma_pessoa_aviso((SELECT id FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta' LIMIT 1))->>'primeiro_nome' IS NULL,
      'o rótulo virou nome: ' || (r #>> '{}');
  END LOOP;
  UPDATE ml.pessoas SET nome = 'Iara Inventada Prates' WHERE id = pa;
  ASSERT ml.mesma_pessoa_aviso((SELECT id FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta' LIMIT 1))->>'primeiro_nome' = 'Iara', 'o nome de verdade sumiu';
END
$t$;
ROLLBACK;
