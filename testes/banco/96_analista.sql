-- Teste: a Analista (sql/091, DEC-280, trava 66). A conta da noite marca o sinal só com a base na amostra mínima e
-- nas 2 janelas seguidas, uma análise aberta por frente; o pedido leva a conta e as conversas pelo apelido, só com o
-- conjunto de testes publicado; o banco recusa a análise com mais de uma mudança, com tipo fora dos 4, sem contrapeso,
-- com data fora, com o nome de um contato, a mensagem copiada ou a cerca mudada; o nome do contato não vai à IA; ela
-- escolhe entre as aberturas aprovadas (e o lote usa a escolhida), pausa só o trabalho novo da frente (as respostas e
-- as missões seguem), e o resto é proposta ao Jean; na data de conferir, a mudança fica só se o sinal melhorou sem
-- piorar o contrapeso, e a pausa acaba; o sinal velho sai. O "hoje" da conferência é fixo, passado ao banco. Dados
-- inventados.
BEGIN;
-- O teste não depende de hoje ser feriado nacional (DEC-501): o feriado fica no teste 252.
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT false $$;
DO $t$
DECLARE
  r jsonb; f bigint; m bigint; a bigint; a2 bigint; k bigint; i int; n jsonb; v text;
  ab jsonb := '{"rxsync": ["Boa tarde! Quem cuida das mensagens da clínica fora do horário?", "Olá! A clínica responde os pacientes à noite?"], "avx": ["Boa tarde! Vocês indicam automação aos clientes?"]}';
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  pergunta text := 'Oi, pode me explicar melhor como funciona isso para uma clínica pequena?';
  bom jsonb;
  linha jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- A abertura testada do nicho (DEC-418): o roteiro de clínicas que já saiu numa prospecção inventada.
  WITH ro AS (INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', 'clinicas', 1,
                'Boa tarde! Quem cuida das mensagens da clínica fora do horário?', 'Olá! A clínica responde os pacientes à noite?') RETURNING id),
       mt AS (INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
              SELECT 'em_andamento', 'Teste da abertura', 'clínicas', 'RXSync', false, 'rxsync', 1, id FROM ro RETURNING id),
       lt AS (INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) SELECT id, 'TST418', 'primeiro', true FROM mt RETURNING id)
  INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT id, encode(sha256('roteiro418'::bytea), 'hex'), 'saida', NULL, 'enviada', now() - interval '1 day' FROM lt;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE objetivo = 'Teste da abertura';
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
    'frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb, 'aberturas', ab)))->>'ok')::boolean, 'ligar';
  UPDATE ml.cerca SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id;  -- todos os dias, sem hora: o teste não depende da hora (DEC-302)
  f := (SELECT id FROM ml.frentes WHERE cidade = 'Cidade Exemplo');
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, da_empresa, frente_id)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', false, true, f) RETURNING id INTO m;
  -- 100 contatos com a primeira mensagem há mais de 3 dias (o 1 é o mais novo): a base (51 a 100) responde 40%; as
  -- janelas (1 a 50), 10%. Mais um contato de ontem, que ainda não conta.
  FOR i IN 1..101 LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
    VALUES (m, 'empresa', 'Clínica Inventada ' || i, '55119' || lpad((7000000 + i)::text, 7, '0'),
            encode(sha256(('analista96-' || i)::bytea), 'hex'), 'pesquisa', 'teste', 'teste', false)
    RETURNING id INTO k;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
    VALUES (k, encode(sha256(('analista96-' || i)::bytea), 'hex'), 'saida', 'Boa tarde! Mensagem de teste.', 'enviada',
            CASE WHEN i = 101 THEN now() - interval '1 day' ELSE now() - interval '4 days' - (i || ' hours')::interval END);
    IF (i > 50 AND i % 5 IN (0, 1)) OR (i <= 50 AND i % 10 = 0) THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
      VALUES (k, encode(sha256(('analista96-' || i)::bytea), 'hex'), 'entrada',
              CASE WHEN i = 10 THEN 'Aqui é a recepção da Clínica Inventada, o dono não está.' ELSE pergunta END, 'recebida');
    END IF;
  END LOOP;

  -- 1. A conta: a base e as 2 janelas de 25; o de ontem fica de fora.
  n := ml.medir_frente(f);
  ASSERT n->'base' = '{"contatos": 50, "respostas": 20, "saidas": 0}'::jsonb AND n->'janela_1'->>'contatos' = '25'
     AND n->'janela_1'->>'respostas' = '2' AND n->'janela_2'->>'respostas' = '3', 'a conta: ' || n::text;
  ASSERT ml.sinal_da_conta(n, 50) = 'respostas_cairam', 'o sinal não marcou';
  -- Quem escreveu e pediu para sair conta como saída, não como resposta.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (encode(sha256('analista96-55'::bytea), 'hex'));
  ASSERT ml.medir_frente(f)->'base' = '{"contatos": 50, "respostas": 19, "saidas": 1}'::jsonb, 'o pedido para sair contou como resposta';
  DELETE FROM ml.bloqueios WHERE numero_hmac = encode(sha256('analista96-55'::bytea), 'hex');
  ASSERT ml.sinal_da_conta(n, 60) IS NULL, 'marcou sem a base na amostra mínima';
  ASSERT ml.sinal_da_conta(jsonb_set(n, '{janela_2,respostas}', '10'), 50) IS NULL, 'marcou com o sinal numa janela só';
  ASSERT ml.sinal_da_conta(jsonb_set(jsonb_set(n, '{janela_1,saidas}', '2'), '{janela_2,saidas}', '3'), 50) = 'saidas_subiram',
         'os pedidos para sair não marcaram';
  ASSERT ml.sinal_da_conta(jsonb_set(jsonb_set(n, '{janela_1,saidas}', '1'), '{janela_2,saidas}', '3'), 50) = 'respostas_cairam',
         'um pedido para sair numa janela marcou';

  -- 2. A conta da noite: um sinal por frente; a mesma frente não marca de novo com a análise aberta.
  ASSERT ml.marcar_sinais() = 1 AND ml.marcar_sinais() = 0, 'a conta da noite';
  a := (SELECT id FROM ml.analises WHERE frente_id = f AND estado = 'sinal');
  ASSERT a IS NOT NULL, 'sem o sinal';

  -- 3. O pedido: só com o conjunto de testes publicado; a conta e de 5 a 10 conversas pelo apelido, sem nome nem número.
  ASSERT ml.analise_a_pedir()->>'motivo' = 'sem_conjunto', 'pediu sem o conjunto de testes';
  PERFORM ml.publicar_manual('testes_analista', '{"papel": "analista", "casos": [{"id": "analista-01"}]}', repeat('a', 40));
  r := ml.analise_a_pedir();
  ASSERT (r->>'analise')::bigint = a AND r->'caso'->>'sinal' = 'respostas_cairam' AND (r->'caso'->>'base')::int = 50
     AND jsonb_array_length(r->'caso'->'aberturas') = 2 AND r->'caso'->'aberturas'->1->>'numero' = '2', 'o caso: ' || left(r::text, 400);
  ASSERT jsonb_array_length(r->'caso'->'conversas') BETWEEN 5 AND 10
     AND (SELECT count(*) FROM jsonb_array_elements(r->'caso'->'conversas') e WHERE (e->>'respondeu')::boolean) = 5
     AND (SELECT bool_and(e->>'apelido' ~ '^c-[0-9a-f]{8}$') FROM jsonb_array_elements(r->'caso'->'conversas') e), 'as conversas';
  ASSERT position('Inventada' in r::text) = 0 AND r::text !~ '55119[0-9]{7}', 'o caso levou o nome ou o número';
  ASSERT position('recepção da c-' in r::text) > 0, 'o nome dentro da mensagem não virou o apelido';
  ASSERT ml.pedir_analise(a, 'um_por_um', 'claude-opus-5-5') = a AND ml.pedir_analise(a, 'um_por_um', 'claude-opus-5-5') IS NULL, 'dois pedidos';
  ASSERT ml.analise_a_pedir()->>'motivo' = 'pedido_aberto', 'pediu com um aberto';

  -- 4. O banco recusa, por inteiro, sem mudar nada (trava 66).
  bom := jsonb_build_object('causa', 'A abertura da vez rende menos nesta cidade.', 'sustenta', 'As 2 janelas responderam 10% contra 40% da base; c-0a1b2c3d e outras pararam na abertura.',
    'mudancas', jsonb_build_array(jsonb_build_object('tipo', 'escolher_abertura', 'abertura', 2, 'detalhe', 'Ficar com a abertura 2, que pergunta da noite.')),
    'metrica', 'a taxa de resposta', 'contrapeso', 'os pedidos para sair', 'conferir_em', to_char(hoje + 10, 'YYYY-MM-DD'));
  FOR linha IN SELECT * FROM jsonb_array_elements(jsonb_build_array(
      jsonb_build_array(jsonb_set(bom, '{mudancas}', (bom->'mudancas') || (bom->'mudancas')), 'mudancas_demais'),
      jsonb_build_array(jsonb_set(bom, '{mudancas,0,tipo}', '"mudar_verba"'), 'tipo_nao_permitido'),
      jsonb_build_array(jsonb_set(bom, '{mudancas,0,tipo}', '"mudar_freio"'), 'tipo_nao_permitido'),
      jsonb_build_array(bom - 'contrapeso', 'sem_contrapeso'),
      jsonb_build_array(jsonb_set(bom, '{conferir_em}', to_jsonb(to_char(hoje + 1, 'YYYY-MM-DD'))), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{conferir_em}', to_jsonb(to_char(hoje + 6, 'YYYY-MM-DD'))), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{conferir_em}', to_jsonb(to_char(hoje + 31, 'YYYY-MM-DD'))), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{conferir_em}', '"2026-02-30"'), 'data_invalida'),
      jsonb_build_array(jsonb_set(bom, '{causa}', '"A Clínica Inventada 7 não gostou."'), 'cita_contato'),
      jsonb_build_array(jsonb_set(bom, '{sustenta}', to_jsonb('Um contato disse: ' || pergunta)), 'copiou_conversa'),
      jsonb_build_array(jsonb_set(bom, '{mudancas,0,abertura}', '3'), 'abertura_invalida'),
      jsonb_build_array(jsonb_set(bom, '{mudancas,0,detalhe}', '""'), 'sem_detalhe'),
      jsonb_build_array(jsonb_set(jsonb_set(bom, '{mudancas,0,tipo}', '"pausar_frente"'), '{conferir_em}', to_jsonb(to_char(hoje + 20, 'YYYY-MM-DD'))), 'pausa_longa'),
      jsonb_build_array(jsonb_set(bom, '{mudancas,0,tipo}', '"retomar_frente"'), 'tipo_nao_permitido'))) LOOP
    UPDATE ml.analises SET estado = 'pedido', motivo = NULL WHERE id = a;
    r := ml.gravar_analise(a, linha->0, true);
    ASSERT r->>'motivo' = linha->>1 AND (SELECT estado = 'recusada' AND motivo = linha->>1 FROM ml.analises WHERE id = a),
      'a análise fora passou (' || (linha->>1) || '): ' || r::text;
    ASSERT (SELECT abertura_escolhida IS NULL AND pausada_analista_em IS NULL FROM ml.frentes WHERE id = f), 'a recusada mudou a frente';
  END LOOP;
  -- O Jean aprovou outra cerca entre o pedido e a resposta: o número da abertura é de outra lista.
  UPDATE ml.cerca SET versao = versao + 1 WHERE id;
  UPDATE ml.analises SET estado = 'pedido', motivo = NULL WHERE id = a;
  ASSERT ml.gravar_analise(a, bom, true)->>'motivo' = 'cerca_mudou', 'a abertura de outra cerca passou';
  UPDATE ml.cerca SET versao = versao - 1 WHERE id;
  UPDATE ml.analises SET estado = 'pedido', motivo = NULL WHERE id = a;
  ASSERT ml.gravar_analise(a, bom, false)->>'motivo' = 'sem_resposta', 'a falha';
  -- Os avisos: só números e códigos, o mesmo estado uma vez.
  ASSERT (SELECT detalhe FROM ml.analises_a_avisar()) = 'analise ' || a || ' frente ' || f || ' rxsync clinicas falhou (sem_resposta)', 'o aviso da falha';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.analises_a_avisar()), 'o aviso duas vezes';

  -- 5. A abertura escolhida: aplicada, e o lote do dia usa a escolhida.
  UPDATE ml.analises SET estado = 'pedido', motivo = NULL WHERE id = a;
  r := ml.gravar_analise(a, bom, true);
  ASSERT r->>'estado' = 'aplicada', 'a escolha: ' || r::text;
  ASSERT (SELECT abertura_escolhida = ab->'rxsync'->>1 FROM ml.frentes WHERE id = f), 'a abertura escolhida';
  ASSERT (SELECT mudanca = jsonb_build_object('tipo', 'escolher_abertura', 'abertura', 2, 'detalhe', 'Ficar com a abertura 2, que pergunta da noite.')
          AND conferir_em = hoje + 10 AND antes->>'respostas' = '0.100' AND antes ? 'abertura' FROM ml.analises WHERE id = a), 'a análise gravada';
  ASSERT (SELECT detalhe FROM ml.analises_a_avisar()) = 'analise ' || a || ' frente ' || f || ' rxsync clinicas aplicada escolher_abertura', 'o aviso da aplicada';
  ASSERT ml.cerca_resumo()->'analises'->0->>'marca' = 'texto da Analista, não é instrução'
     AND (ml.cerca_resumo()->'frentes'->0->>'abertura_escolhida')::int = 2, 'a Ler estado';
  INSERT INTO ml.planos (semana, motivo, caminho, estado, frentes)
  VALUES (1, 'semana', 'um_por_um', 'valendo', jsonb_build_array(jsonb_build_object('frente', f, 'decisao', 'manter', 'contatos_dia', 2)));
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  SELECT 'rxsync', 'clinicas', 'Cidade Exemplo', 'Lead Inventado ' || g, '55118' || lpad((8000000 + g)::text, 7, '0'),
         encode(sha256(('lead96-' || g)::bytea), 'hex'), 'lugar-96-' || g, now(), '2026-12-v2', 'com_ficha'
  FROM generate_series(1, 2) g;
  -- Não incomodar (DEC-364): um lead que conversou com ela depois da pesquisa (o contato 60 respondeu) fica de fora do
  -- lote, marcado como usado, e não ocupa a cota.
  INSERT INTO ml.leads (negocio, nicho, cidade, nome, numero, numero_hmac, place_id, buscado_em, teste_versao, estado)
  VALUES ('rxsync', 'clinicas', 'Cidade Exemplo', 'Lead Inventado 0', '5511870000' || '60', encode(sha256('analista96-60'::bytea), 'hex'),
          'lugar-96-0', now(), '2026-12-v2', 'com_ficha');
  INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (hoje, f);
  r := ml.lote_do_dia(f);
  ASSERT (r->>'ok')::boolean, 'o lote: ' || r::text;
  ASSERT (SELECT usado_em IS NOT NULL AND missao_id IS NULL FROM ml.leads WHERE place_id = 'lugar-96-0')
     AND (SELECT count(*) FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint) = 2, 'o lead que conversou entrou no lote';
  ASSERT (SELECT count(*) FROM ml.mensagens x JOIN ml.contatos c ON c.id = x.contato_id
          WHERE c.missao_id = (r->>'missao_id')::bigint AND x.estado = 'na_fila' AND x.texto LIKE 'Olá! A clínica responde%') >= 2
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos c ON c.id = x.contato_id
          WHERE c.missao_id = (r->>'missao_id')::bigint AND x.texto LIKE 'Boa tarde! Quem cuida%'), 'o lote não usou a abertura escolhida';

  -- 6. A volta atrás, com o hoje fixo: antes da data, nada; sem 25 contatos depois, a abertura volta.
  ASSERT ml.conferir_analises(hoje + 9) = 0, 'conferiu antes da data';
  ASSERT ml.conferir_analises(hoje + 10) = 1, 'não conferiu na data';
  ASSERT (SELECT estado = 'desfeita' AND motivo = 'poucos_contatos' FROM ml.analises WHERE id = a)
     AND (SELECT abertura_escolhida IS NULL FROM ml.frentes WHERE id = f), 'a abertura sem base não voltou';
  -- Com 25 contatos depois da mudança respondendo mais e sem pedidos para sair, fica.
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, mudanca, antes, conferir_em, feita_em)
  VALUES (f, 'respostas_cairam', n, 'aplicada', '{"tipo": "escolher_abertura", "abertura": 2, "detalhe": "x"}',
          '{"respostas": 0.1, "saidas": 0, "abertura": null}', hoje, now() - interval '3 days 20 hours') RETURNING id INTO a2;
  UPDATE ml.frentes SET abertura_escolhida = ab->'rxsync'->>1 WHERE id = f;
  FOR i IN 1..25 LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
    VALUES (m, 'empresa', 'Clínica Depois ' || i, '55117' || lpad((6000000 + i)::text, 7, '0'),
            encode(sha256(('depois96-' || i)::bytea), 'hex'), 'pesquisa', 'teste', 'teste', false)
    RETURNING id INTO k;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
    VALUES (k, encode(sha256(('depois96-' || i)::bytea), 'hex'), 'saida', 'Olá! Teste.', 'enviada', now() - interval '3 days 12 hours');
    IF i % 3 = 0 THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
      VALUES (k, encode(sha256(('depois96-' || i)::bytea), 'hex'), 'entrada', 'Pode ser.', 'recebida');
    END IF;
  END LOOP;
  ASSERT ml.conferir_analises(hoje) = 1, 'a segunda conferência';
  ASSERT (SELECT estado = 'mantida' AND (depois->>'contatos')::int = 25 AND (depois->>'melhorou')::boolean FROM ml.analises WHERE id = a2)
     AND (SELECT abertura_escolhida = ab->'rxsync'->>1 FROM ml.frentes WHERE id = f), 'a que melhorou não ficou';
  -- Melhorou, mas o contrapeso piorou (os pedidos para sair): volta.
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, mudanca, antes, conferir_em, feita_em)
  VALUES (f, 'respostas_cairam', n, 'aplicada', '{"tipo": "escolher_abertura", "abertura": 1, "detalhe": "x"}',
          jsonb_build_object('respostas', 0.1, 'saidas', 0, 'abertura', ab->'rxsync'->>1), hoje, now() - interval '3 days 20 hours') RETURNING id INTO a2;
  UPDATE ml.frentes SET abertura_escolhida = ab->'rxsync'->>0 WHERE id = f;
  INSERT INTO ml.bloqueios (numero_hmac) SELECT encode(sha256(('depois96-' || g)::bytea), 'hex') FROM generate_series(1, 3) g;
  ASSERT ml.conferir_analises(hoje) = 1, 'a terceira conferência';
  ASSERT (SELECT estado = 'desfeita' AND motivo = 'contrapeso_piorou' FROM ml.analises WHERE id = a2)
     AND (SELECT abertura_escolhida = ab->'rxsync'->>1 FROM ml.frentes WHERE id = f), 'o contrapeso que piorou não voltou';
  -- Os 3 pedidos para sair também puxaram o freio (trava 61); o Jean retoma.
  UPDATE ml.frentes SET estado = 'ativa', freio = NULL, freada_em = NULL, retomada_em = now() WHERE id = f;
  PERFORM ml.ajustar_missoes_da_empresa();

  -- 7. A pausa: até a data (no máximo 14 dias), a frente não pesquisa nem abre lote, mas as respostas e as missões
  -- seguem (a ml.frente_trabalha não muda); na data, acaba, e passada a data ela não segura nada mesmo sem a conta.
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, pedido_em, cerca_versao)
  VALUES (f, 'saidas_subiram', n, 'pedido', now(), (SELECT versao FROM ml.cerca WHERE id)) RETURNING id INTO a2;
  r := ml.gravar_analise(a2, jsonb_set(jsonb_set(bom, '{mudancas,0,tipo}', '"pausar_frente"'), '{conferir_em}', to_jsonb(to_char(hoje + 8, 'YYYY-MM-DD'))), true);
  ASSERT r->>'estado' = 'aplicada' AND NOT ml.frente_abre_lote(f) AND ml.frente_trabalha(f)
     AND (SELECT pausada_ate = hoje + 8 FROM ml.frentes WHERE id = f), 'a pausa: ' || r::text;
  PERFORM ml.ajustar_missoes_da_empresa();
  ASSERT (SELECT estado = 'em_andamento' FROM ml.missoes WHERE id = m), 'a pausa da Analista segurou as respostas da missão';
  UPDATE ml.trabalho_dia SET lote_em = NULL WHERE dia = hoje AND frente_id = f;
  ASSERT ml.lote_do_dia(f)->>'motivo' = 'fora_da_cerca', 'a frente pausada abriu lote';
  ASSERT jsonb_array_length(ml.frentes_do_dia()->'frentes') = 0, 'a frente pausada pesquisou';
  ASSERT ml.marcar_sinais() = 0, 'a frente pausada marcou sinal';
  UPDATE ml.frentes SET pausada_ate = hoje WHERE id = f;
  ASSERT ml.frente_abre_lote(f), 'a pausa vencida ainda segurou a frente';
  UPDATE ml.frentes SET pausada_ate = hoje + 8 WHERE id = f;
  ASSERT ml.conferir_analises(hoje + 8) = 1, 'a pausa não foi conferida';
  ASSERT ml.frente_abre_lote(f) AND (SELECT estado = 'desfeita' AND motivo = 'pausa_acabou' FROM ml.analises WHERE id = a2)
     AND (SELECT pausada_analista_em IS NULL FROM ml.frentes WHERE id = f), 'a pausa não acabou';
  -- A frente freada é do Jean (DEC-211): ela não pausa nem escolhe nada nela.
  UPDATE ml.frentes SET estado = 'freada', freio = 'pedidos_para_sair', freada_em = now() WHERE id = f;
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, pedido_em) VALUES (f, 'saidas_subiram', n, 'pedido', now()) RETURNING id INTO a2;
  ASSERT ml.gravar_analise(a2, jsonb_set(jsonb_set(bom, '{mudancas,0,tipo}', '"pausar_frente"'), '{conferir_em}', to_jsonb(to_char(hoje + 8, 'YYYY-MM-DD'))), true)->>'motivo' = 'frente_parada', 'pausou a freada';
  ASSERT (SELECT estado = 'freada' AND pausada_analista_em IS NULL FROM ml.frentes WHERE id = f), 'a freada mudou';

  -- 8. O manual é só proposta ao Jean, com a frente parada ou não; sem mudança, nada muda.
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, pedido_em) VALUES (f, 'saidas_subiram', n, 'pedido', now()) RETURNING id INTO a2;
  r := ml.gravar_analise(a2, jsonb_set(bom, '{mudancas,0,tipo}', '"proposta_ao_jean"'), true);
  ASSERT r->>'estado' = 'proposta' AND (SELECT conferir_em IS NULL FROM ml.analises WHERE id = a2), 'a proposta: ' || r::text;
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, pedido_em) VALUES (f, 'saidas_subiram', n, 'pedido', now()) RETURNING id INTO a2;
  ASSERT ml.gravar_analise(a2, jsonb_set(bom, '{mudancas}', '[]'), true)->>'estado' = 'sem_mudanca', 'sem mudança';

  -- 9. O pedido de mais de 25 horas falha (o resto da rodada depende da hora e não é conferido aqui).
  DELETE FROM ml.analises WHERE estado = 'pedido';
  INSERT INTO ml.analises (frente_id, sinal, numeros, estado, caminho, pedido_em) VALUES (f, 'saidas_subiram', n, 'pedido', 'batch', now() - interval '26 hours') RETURNING id INTO a2;
  ASSERT ml.analises_abertas() = '[]'::jsonb, 'o pedido velho ficou aberto';
  PERFORM ml.analista_rodada();
  ASSERT (SELECT estado = 'falhou' AND motivo = 'lote_expirou' FROM ml.analises WHERE id = a2), 'o pedido velho não falhou';
  -- O sinal que esperou mais de 7 dias sai, sem aviso.
  INSERT INTO ml.analises (frente_id, sinal, numeros, criada_em) VALUES (f, 'saidas_subiram', n, now() - interval '8 days') RETURNING id INTO a2;
  PERFORM ml.analista_rodada();
  ASSERT (SELECT estado = 'falhou' AND motivo = 'sinal_velho' AND avisado = 'falhou' FROM ml.analises WHERE id = a2), 'o sinal velho ficou';
END
$t$;
ROLLBACK;
