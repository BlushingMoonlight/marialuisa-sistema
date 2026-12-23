-- Dados inventados. Teste: a prospecção fria da RXSync por oferta direta (sql/265; DEC-516, trava 151). A abertura
-- aprovada passa só palavra por palavra; a versão nova vale sem esperar sair, e a de outro roteiro continua esperando; o
-- lote do dia vai metade A e metade B; a abertura antiga que ainda não saiu fica com o texto novo sem mudar de estado
-- (também a segurada uma a uma); a conta da Analista e a da Diretora separam a abertura nova; rodar de novo não muda nada.
BEGIN;
DO $t$
DECLARE nome text; ro bigint; mt bigint; lt bigint; k bigint; h bigint; i int; est text; ori text;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('prospeccao', 'Manual de teste.', repeat('a', 40));
  FOREACH nome IN ARRAY ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos'] LOOP
    INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes) VALUES ('rxsync', nome, 1,
      'Oi! Pergunta velha A de ' || nome || '?', 'Olá! Pergunta velha B de ' || nome || '?', 'Repetir a pergunta de outro jeito. Com Google Agenda ou Reservio, a assistente se conecta direto. Preço só o da tabela.') RETURNING id INTO ro;
    INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio, roteiro_id, pode_dizer)
    VALUES (CASE WHEN nome LIKE 'cl%' THEN 'em_andamento' ELSE 'pausada' END, 'Teste 265', nome, 'RXSync', false, 'rxsync', 'prospeccao', 4, 'rxsync', ro, ARRAY['7 dias grátis', 'integra com Google Agenda'])
    RETURNING id INTO mt;
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (mt, 'primeiro', true) RETURNING id INTO lt;
    -- 1 já recebeu; 2 e 3 na fila; 4 e 5 seguradas uma a uma; 6 retida; 7 envio incerto; 8 indicada pela empresa; 9 do site; 10 na
    -- fila e 11 segurada, de quem já escreveu.
    FOR i IN 1..11 LOOP
      ori := CASE i WHEN 8 THEN 'indicacao_empresa' WHEN 9 THEN 'site' ELSE 'pesquisa' END;
      est := CASE WHEN i = 1 THEN 'enviada' WHEN i IN (2, 3, 8, 9, 10) THEN 'na_fila' ELSE 'retida' END;
      INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, versao, segurada_em)
      VALUES (mt, 'empresa', 'Teste265 ' || i || left(md5(nome), 4), '5548' || (900000000 + i + CASE WHEN nome LIKE 'cl%' THEN 0 ELSE 100 END),
        encode(sha256(('t265' || nome || i)::bytea), 'hex'), ori, 'teste', 'teste', 'a', CASE WHEN i IN (4, 5, 11) THEN now() END) RETURNING id INTO k;
      INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, motivo, enviada_em)
      VALUES (k, encode(sha256(('t265' || nome || i)::bytea), 'hex'), lt, 'saida', 'Oi! Pergunta velha A de ' || nome || '?', est,
        CASE WHEN i IN (4, 5, 11) THEN 'segurada' WHEN i = 6 THEN 'preco_fora_da_tabela' WHEN i = 7 THEN 'envio_incerto' END,
        CASE WHEN i = 1 THEN now() - interval '5 days' END) RETURNING id INTO h;
      IF i >= 10 THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
        VALUES (k, encode(sha256(('t265' || nome || i)::bytea), 'hex'), 'entrada', 'texto inventado', 'recebida');
      END IF;
      IF i IN (3, 10) THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, parte_de)
        VALUES (k, encode(sha256(('t265' || nome || i)::bytea), 'hex'), lt, 'saida', 'A pergunta velha, no segundo balão?', 'na_fila', h);
      END IF;
    END LOOP;
  END LOOP;
END
$t$;
\i sql/206_aberturas_dentistas_psicologas.sql
INSERT INTO ml.frentes (negocio, nicho, cidade, abertura_escolhida) VALUES ('rxsync', 'dentistas', 'Cidade Exemplo', 'Oi! Pergunta velha A?');
UPDATE ml.missoes SET frente_id = (SELECT id FROM ml.frentes WHERE nicho = 'dentistas') WHERE objetivo = 'Teste 265' AND publico LIKE 'cl%';
INSERT INTO ml.analises (frente_id, sinal, numeros) SELECT id, 'respostas_cairam', '{}' FROM ml.frentes WHERE nicho = 'dentistas';
CREATE TEMP TABLE antes AS SELECT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada') AS escreveu, m.id, m.estado, m.motivo, m.texto, m.contato_id, k.segurada_em, k.origem FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id WHERE k.nome LIKE 'Teste265%' AND m.direcao = 'saida';
\i sql/265_oferta_direta_rxsync.sql
DO $t$
DECLARE r jsonb; f bigint; fr text; a text := ml.oferta_direta_texto('a'); b text := ml.oferta_direta_texto('b'); v bigint;
BEGIN
  -- O texto aprovado, exato, num balão só.
  ASSERT a = 'Oi, bom dia! Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. São 7 dias grátis, sem cartão, e eu te ajudo a configurar por aqui. Quer testar?', 'a A mudou';
  ASSERT b = replace(a, 'Quer testar?', 'Depois é R$ 299 por mês, sem fidelidade. Quer testar?'), 'a B mudou';
  ASSERT cardinality(ml.baloes_do_texto(a)) = 1 AND cardinality(ml.baloes_do_texto(b)) = 1, 'mais de um balão';
  -- Passa inteira, com a saudação da hora; mudou uma palavra, volta a regra de sempre.
  ASSERT ml.abertura_vale(a) IS NULL AND ml.abertura_vale(b) IS NULL, 'a oferta recusada';
  ASSERT ml.abertura_vale(ml.saudacao_da_hora(a, '2026-12-22 15:00-03')) IS NULL, 'a oferta da tarde recusada';
  ASSERT ml.saudacao_da_hora(b, '2026-12-22 15:00-03') LIKE 'Oi, boa tarde! Aqui é a Maria, da RXSync. %', 'a saudação da tarde não casou';
  ASSERT ml.saudacao_da_hora(a, '2026-12-22 09:00-03') = a, 'a saudação da manhã mudou o texto';
  ASSERT ml.abertura_vale(replace(a, 'Quer testar?', 'Quer ver?')) = 'abertura_cita_ia', 'outra abertura com assistente virtual passou';

  -- A versão nova vale já, nos dois nichos, com as duas aberturas; nada da pergunta velha ficou nas objeções.
  FOR r IN SELECT ml.abertura_do_nicho(x) FROM unnest(ARRAY['dentistas', 'psicologas']) x LOOP
    ASSERT r->>'abertura_a' = a AND r->>'abertura_b' = b AND (r->>'versao')::int = 2, 'a versão que vale: ' || COALESCE(r::text, 'nada');
    ASSERT r->>'objecoes' NOT LIKE '%Repetir a pergunta de outro jeito%' AND r->>'objecoes' LIKE '%Já tenho secretária.%', 'as objeções';
    ASSERT (SELECT frases_por_momento ? 'cumprimento' FROM ml.roteiros WHERE id = (r->>'roteiro_id')::bigint), 'sem as frases';
  END LOOP;
  -- As frases do roteiro passam na conferência de saída e de venda.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.roteiros ro, jsonb_each_text(ro.frases_por_momento) e, ml.missoes mi
    WHERE ro.aprovada_em IS NOT NULL AND mi.objetivo = 'Teste 265'
      AND ((ml.conferir_saida(e.value, mi.id, '{}')->>'ok')::boolean IS NOT TRUE OR ml.conferir_venda(e.value, mi.id, NULL) <> '{}')), 'uma frase não passa na saída';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes mi, unnest(ARRAY[a, b]) t WHERE mi.objetivo = 'Teste 265'
      AND ((ml.conferir_saida(t, mi.id, '{}')->>'ok')::boolean IS NOT TRUE OR ml.conferir_venda(t, mi.id, NULL) <> '{}')), 'a abertura não passa na saída';

  -- A fila: o mesmo estado, o mesmo motivo e a conversa segurada como estava; só o texto mudou, metade A e metade B.
  ASSERT NOT EXISTS (SELECT 1 FROM antes x JOIN ml.mensagens m ON m.id = x.id JOIN ml.contatos k ON k.id = x.contato_id
    WHERE m.parte_de IS NULL AND NOT x.escreveu AND (m.estado <> x.estado OR m.motivo IS DISTINCT FROM x.motivo OR k.segurada_em IS DISTINCT FROM x.segurada_em)), 'algo mudou de estado';
  ASSERT (SELECT count(*) FROM antes x JOIN ml.mensagens m ON m.id = x.id WHERE m.texto = a) = 6
     AND (SELECT count(*) FROM antes x JOIN ml.mensagens m ON m.id = x.id WHERE m.texto = b) = 4, 'a divisão da fila';
  ASSERT (SELECT count(*) FROM antes x JOIN ml.mensagens m ON m.id = x.id WHERE x.motivo = 'segurada' AND NOT x.escreveu AND m.estado = 'retida' AND ml.oferta_direta(m.texto) IS NOT NULL) = 4, 'a segurada ficou com o texto velho ou saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM antes x JOIN ml.mensagens m ON m.id = x.id JOIN ml.contatos k ON k.id = m.contato_id
    WHERE ml.oferta_direta(m.texto) IS DISTINCT FROM k.versao AND ml.oferta_direta(m.texto) IS NOT NULL), 'a versão do contato';
  -- Ficam como estavam: a enviada, a do envio incerto, a da pessoa indicada e a de quem veio do site.
  ASSERT NOT EXISTS (SELECT 1 FROM antes x JOIN ml.mensagens m ON m.id = x.id
    WHERE (x.estado = 'enviada' OR x.motivo = 'envio_incerto' OR x.origem IN ('indicacao_empresa', 'site')) AND m.texto <> x.texto), 'mudou o que não devia';
  ASSERT (SELECT count(*) FROM ml.mensagens m JOIN antes x ON x.id = m.id WHERE m.parte_de IS NOT NULL AND m.estado = 'descartada' AND m.motivo = 'substituida') = 2, 'o balão velho ficou';
  -- Quem já escreveu: a abertura e o balão dela descartados, com o texto de antes, e a conversa segurada como estava.
  ASSERT (SELECT count(*) = 6 AND bool_and(m.estado = 'descartada' AND m.motivo = 'ja_em_conversa' AND m.texto = x.texto AND k.segurada_em IS NOT DISTINCT FROM x.segurada_em)
          FROM antes x JOIN ml.mensagens m ON m.id = x.id JOIN ml.contatos k ON k.id = x.contato_id WHERE x.escreveu), 'a abertura de quem já escreveu ainda pode sair';
  -- As prospecções abertas (também a pausada) respondem pela versão nova e continuam no mesmo estado.
  ASSERT (SELECT count(*) FROM ml.missoes mi JOIN ml.roteiros ro ON ro.id = mi.roteiro_id WHERE mi.objetivo = 'Teste 265' AND ro.versao = 2) = 2, 'a missão com o roteiro velho';
  ASSERT (SELECT count(*) FROM ml.missoes WHERE objetivo = 'Teste 265' AND estado = 'pausada') = 1, 'a pausa mudou';

  -- Quem responde pela oferta direta: a prospecção fria da RXSync; nunca quem veio do site nem a AVX.
  ASSERT (SELECT bool_and(ml.oferta_direta_da_conversa(k.id) = (k.origem <> 'site')) FROM ml.contatos k WHERE k.nome LIKE 'Teste265%'), 'a conversa da oferta direta';
  UPDATE ml.missoes SET negocio = 'avx' WHERE objetivo = 'Teste 265' AND estado = 'pausada' RETURNING id INTO v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v AND ml.oferta_direta_da_conversa(k.id)), 'vazou para a AVX';
  ASSERT (SELECT texto LIKE '%Exceção, sempre sim%' FROM ml.revisora_regras WHERE regra = 'nao_vende_cedo' AND tipo = 'estilo' AND ativa), 'a regra da Revisora';

  -- A Analista e a Diretora: a escolha e a análise da abertura velha saem, e a conta nova começa do zero.
  SELECT id INTO f FROM ml.frentes WHERE nicho = 'dentistas';
  ASSERT (SELECT abertura_escolhida IS NULL FROM ml.frentes WHERE id = f), 'a escolha velha ficou';
  ASSERT (SELECT estado = 'recusada' AND motivo = 'roteiro_mudou' FROM ml.analises WHERE frente_id = f), 'a análise velha ficou';
  ASSERT (SELECT count(*) FROM ml.contatos_medidos(f, NULL)) = 0, 'a conta mistura a abertura velha';
  SELECT x INTO r FROM jsonb_array_elements(ml.totais_das_frentes()) x WHERE (x->>'frente')::bigint = f;
  ASSERT (r->>'contatos')::int = 1 AND (r->'abertura_nova'->>'contatos')::int = 0, 'os totais: ' || r::text;

  -- O fato da agenda: no roteiro sai só o trecho antigo que afirma a conexão; nenhuma missão é reescrita.
  ASSERT (SELECT objecoes = 'Repetir a pergunta de outro jeito. só com o Reservio a assistente se conecta direto (do Google Agenda, dá para trazer a agenda por um arquivo, sem ligar a conta). Preço só o da tabela.'
          FROM ml.roteiros WHERE versao = 1 AND nicho LIKE 'cl%'), 'o trecho antigo: ' || (SELECT objecoes FROM ml.roteiros WHERE versao = 1 AND nicho LIKE 'cl%');
  ASSERT (SELECT bool_and(objecoes LIKE '%Só o Reservio conecta direto com a assistente. Do Google Agenda%') FROM ml.roteiros WHERE aprovada_em IS NOT NULL), 'a versão nova sem o fato';
  ASSERT (SELECT bool_and(pode_dizer = ARRAY['7 dias grátis', 'integra com Google Agenda'] AND objetivo = 'Teste 265') FROM ml.missoes WHERE objetivo LIKE 'Teste 265%')
     AND (SELECT count(*) FROM ml.missoes WHERE objetivo = 'Teste 265') = 2, 'a missão foi reescrita';
  FOREACH fr IN ARRAY ARRAY['Planos a partir de R$ 299 por mês, 7 dias grátis, sem cartão, e integra com Google Agenda',
      'Avisar a clínica que a reunião está marcada no Google Agenda para quinta às 15h', 'Perguntar qual agenda usam, Google Agenda ou papel',
      'Não prometer integração com o Google Agenda', 'Funciona com Google Agenda (R$ 1.299,00)',
      'Não diga que com Google Agenda ou Reservio, a assistente se conecta direto', 'Com Google Agenda ou Reservio, a assistente se conecta direto?',
      'O Google Agenda não se conecta. Traga por arquivo .ics do Outlook'] LOOP
    ASSERT ml.corrigir_agenda_do_google(fr) = fr, 'mexeu em: ' || fr;
  END LOOP;
  ASSERT ml.corrigir_agenda_do_google('Preço R$ 299. Se a clínica usa Google Agenda ou Reservio, a assistente se conecta direto; o resto fica')
    = 'Preço R$ 299. só com o Reservio a assistente se conecta direto (do Google Agenda, dá para trazer a agenda por um arquivo, sem ligar a conta); o resto fica', 'o resto da frase mudou';
  -- "Da RXSync" e "da AVX", com e sem o artigo na missão.
  ASSERT ml.de_quem('RXSync') = 'da RXSync' AND ml.de_quem('a RXSync') = 'da RXSync' AND ml.de_quem('AVX') = 'da AVX'
     AND ml.de_quem('o Jean') = 'do Jean' AND ml.de_quem('Padaria Exemplo') = 'de Padaria Exemplo', 'o artigo da marca';

  -- Os outros roteiros continuam esperando sair (trava 126).
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'clínicas odontológicas', 3, 'Oi! Outra pergunta inventada?');
  ASSERT ml.abertura_do_nicho('dentistas') IS NULL, 'a versão sem texto aprovado valeu sem sair';
  DELETE FROM ml.roteiros WHERE nicho = 'clínicas odontológicas' AND versao = 3;
  -- A versão testada não vira outra quando o lote a manda de volta.
  ASSERT ml.guardar_roteiro((SELECT id FROM ml.missoes WHERE objetivo = 'Teste 265' AND negocio = 'rxsync'),
    jsonb_build_object('nicho', 'clínicas odontológicas') || (ml.abertura_do_nicho('dentistas') - 'nicho'), a)
    = (ml.abertura_do_nicho('dentistas')->>'roteiro_id')::bigint, 'o lote criaria outra versão';
END
$t$;
-- De novo: nada muda.
\i sql/265_oferta_direta_rxsync.sql
DO $t$
BEGIN
  ASSERT (SELECT count(*) FROM ml.roteiros WHERE aprovada_em IS NOT NULL) = 2, 'o 265 de novo duplicou';
END
$t$;
ROLLBACK;
