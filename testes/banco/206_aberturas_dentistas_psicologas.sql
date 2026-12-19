-- Dados inventados. Teste: os nichos dentistas e psicólogas ligados ao roteiro testado deles (sql/206; DEC-442, trava
-- 126). O nicho que não está na lista nem tem roteiro de mesma chave recusa a cerca (nicho_sem_abertura); o nicho da
-- lista ainda sem abertura testada entra e volta em nichos_sem_abertura; com o sql/206, dentistas e psicólogas
-- usam a abertura do roteiro deles, sem trocar uma pela outra, e a cerca do Jean (verba de R$ 150, teto de R$ 25) liga.
BEGIN;
DO $t$
DECLARE ro bigint; mt bigint; lt bigint; nome text;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  -- Os dois roteiros, com outro nome de nicho, cada um numa prospecção com a primeira mensagem enviada.
  FOREACH nome IN ARRAY ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos'] LOOP
    INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', nome, 1,
      'Oi! Pergunta inventada de ' || nome || '?', 'Olá! Outra pergunta inventada de ' || nome || '?') RETURNING id INTO ro;
    INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
    VALUES ('em_andamento', 'Teste 206', nome, 'RXSync', false, 'rxsync', 1, ro) RETURNING id INTO mt;
    INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (mt, 'T206' || left(md5(nome), 4), 'primeiro', true) RETURNING id INTO lt;
    INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
    VALUES (lt, encode(sha256(('t206' || nome)::bytea), 'hex'), 'saida', NULL, 'enviada', now());
  END LOOP;
  -- Um roteiro aprovado que nunca saiu.
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'nutricionistas', 1, 'Oi! Pergunta inventada?');

  -- Antes do sql/206: dentistas não está na lista nem tem roteiro de mesma chave; a cerca inteira é recusada.
  ASSERT ml.abertura_do_nicho('dentistas') IS NULL, 'dentistas com abertura antes do 206';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
    'frentes', '[{"negocio": "rxsync", "nicho": "dentistas", "cidade": "Cidade Exemplo"}]'::jsonb,
    'verba_mes', 150, 'teto_dia', 25)))->>'motivo' = 'nicho_sem_abertura', 'dentistas sem a lista não recusou';
  ASSERT (SELECT estado FROM ml.cerca) = 'sem_cerca', 'a recusa gravou a cerca';
END
$t$;
\i sql/206_aberturas_dentistas_psicologas.sql
DO $t$
DECLARE r jsonb;
BEGIN
  -- Cada nicho aponta para o roteiro dele, e a abertura é a mesma linha do roteiro (nenhum texto novo).
  ASSERT (SELECT roteiro_nicho FROM ml.testes_li WHERE nicho = 'dentistas') = 'clínicas odontológicas', 'dentistas sem o roteiro';
  ASSERT (SELECT roteiro_nicho FROM ml.testes_li WHERE nicho = 'psicologas') = 'profissionais de saúde que atendem sozinhos', 'psicólogas sem o roteiro';
  ASSERT (ml.abertura_do_nicho('dentistas')->>'roteiro_id')::bigint = (SELECT id FROM ml.roteiros WHERE nicho = 'clínicas odontológicas'), 'a abertura de dentistas';
  ASSERT (ml.abertura_do_nicho('psicologas')->>'roteiro_id')::bigint = (SELECT id FROM ml.roteiros WHERE nicho = 'profissionais de saúde que atendem sozinhos'), 'a abertura de psicólogas';
  ASSERT ml.abertura_do_nicho('dentistas')->>'abertura_a' = (SELECT abertura_a FROM ml.roteiros WHERE nicho = 'clínicas odontológicas'), 'o texto mudou';
  ASSERT jsonb_array_length(ml.aberturas_do_nicho('psicologas')) = 2, 'psicólogas sem a A e a B';
  ASSERT NOT (ml.aberturas_do_nicho('psicologas') ?| ARRAY(SELECT jsonb_array_elements_text(ml.aberturas_do_nicho('dentistas')))), 'uma abertura foi ao outro nicho';

  -- O nicho de roteiro que nunca saiu: a cerca liga, e ele volta em nichos_sem_abertura (não recebe abordagem).
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
    'frentes', '[{"negocio": "rxsync", "nicho": "Nutricionistas", "cidade": "Cidade Exemplo"}]'::jsonb,
    'verba_mes', 150, 'teto_dia', 25)));
  ASSERT (r->>'ok')::boolean AND r->'nichos_sem_abertura' = '["nutricionistas"]'::jsonb, 'o nicho sem abertura testada: ' || r::text;

  -- A cerca do Jean: dentistas e psicólogas em duas cidades, verba de R$ 150 e teto de R$ 25.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
    'frentes', '[{"negocio": "rxsync", "nicho": "dentistas", "cidade": "Cidade Exemplo"},
                 {"negocio": "rxsync", "nicho": "dentistas", "cidade": "Vila Inventada"},
                 {"negocio": "rxsync", "nicho": "psicólogas", "cidade": "Cidade Exemplo"},
                 {"negocio": "rxsync", "nicho": "psicólogas", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 150, 'teto_dia', 25)));
  ASSERT (r->>'ok')::boolean, 'a cerca do Jean não ligou: ' || r::text;
  ASSERT r->'nichos_sem_abertura' = '[]'::jsonb, 'nicho sem abertura: ' || r::text;
  ASSERT jsonb_array_length(r->'frentes') = 4, 'as 4 frentes';
  ASSERT (SELECT verba_mes_reais = 150 AND teto_dia_reais = 25 FROM ml.cerca), 'a verba e o teto da cerca';
  -- O teto do dia acima do da verba (R$ 40) continua recusado.
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "teto_dia": "41"}'::jsonb)->>'motivo' = 'teto_dia_fora', 'o teto acima de R$ 40';
END
$t$;
-- De novo: nada muda.
\i sql/206_aberturas_dentistas_psicologas.sql
DO $t$
BEGIN
  ASSERT (SELECT count(*) FROM ml.testes_li WHERE nicho IN ('dentistas', 'psicologas')) = 2, 'o 206 de novo duplicou';
END
$t$;
ROLLBACK;
