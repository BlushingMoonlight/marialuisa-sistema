-- Teste: a cerca do "bora trabalhar" e os freios (sql/068; DEC-210, DEC-211, DEC-239; travas 60 e 61). Sem a cerca
-- ligada, a missão da empresa não anda; o comando confere tudo (o nicho com o teste, a verba dentro do teto, a janela, a
-- abertura); pausar e retomar seguem a cerca; o 12 não mexe na missão da empresa; 3 pedidos para sair entre os últimos
-- 50 contatos e o número fora freiam; só o "retoma a frente" solta; o "parar tudo" pausa a cerca. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; f1 bigint; f2 bigint; k bigint; i int; n int; h text;
  ab jsonb := '{"rxsync": ["Boa tarde! Quem cuida das mensagens da clínica fora do horário?"], "avx": ["Boa tarde! Vocês indicam automação aos clientes?"]}';
  cerca jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  cerca := jsonb_build_object('frentes', '[{"negocio": "rxsync", "nicho": "clinicas", "cidade": "Cidade Exemplo"},
                                           {"negocio": "avx", "nicho": "arquitetura", "cidade": "Vila Inventada"}]'::jsonb,
    'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "00:00", "fim": "23:59"}'::jsonb, 'aberturas', ab);

  -- Sem cerca, a missão da empresa não anda (trava 60).
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro','{"nicho": "clínicas"}'::jsonb), (SELECT jsonb_agg(jsonb_build_object('tipo','empresa','nome','Clínica Teste ' || g,
           'numero','11 3456-' || '0' || (990 + g)::text,'numero_hmac',encode(sha256(('c74' || g)::bytea), 'hex'),'origem','pesquisa',
           'origem_detalhe','teste','base_legal','teste')) FROM generate_series(1, 6) g),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true WHERE id = m;
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'a missão da empresa andou sem a cerca';

  -- O comando confere tudo.
  ASSERT ml.bora_trabalhar('{"acao": "pausar"}')->>'motivo' = 'cerca_nao_ligada', 'pausar sem cerca';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes,0,nicho}', '"padarias"')))->>'motivo' = 'nicho_sem_teste', 'o nicho sem teste';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes,0,negocio}', '"avx"')))->>'motivo' = 'negocio_do_nicho', 'o negócio do nicho';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"verba_mes": 151}'))->>'motivo' = 'verba_fora_do_teto', 'a verba acima de R$ 150';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"teto_dia": 16}'))->>'motivo' = 'teto_dia_fora', 'o teto do dia acima de R$ 15';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca || '{"janela": {}}'))->>'motivo' = 'janela_invalida', 'a janela';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{aberturas,avx}', '["Oi? Tudo bem? Vocês indicam automação?"]')))->>'motivo' = 'abertura_pergunta', 'duas perguntas';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{aberturas,avx}', '["Sou uma IA do escritório. Vocês indicam automação?"]')))->>'motivo' = 'abertura_cita_ia', 'a abertura que cita a IA';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca - 'aberturas'))->>'motivo' = 'sem_abertura', 'sem abertura';
  ASSERT (SELECT estado FROM ml.cerca) = 'sem_cerca', 'a recusa gravou a cerca';

  -- Ligada: a missão da frente anda.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', cerca));
  ASSERT (r->>'ok')::boolean AND (r->>'versao')::int = 1, 'ligar: ' || r::text;
  f1 := (SELECT id FROM ml.frentes WHERE nicho = 'clinicas');
  f2 := (SELECT id FROM ml.frentes WHERE nicho = 'arquitetura');
  UPDATE ml.missoes SET frente_id = f1 WHERE id = m;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'a missão pausada pela cerca não pode andar sozinha';
  PERFORM ml.ajustar_missoes_da_empresa();
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela IS NULL FROM ml.missoes WHERE id = m), 'a missão da frente não andou';
  ASSERT (SELECT primeira_em IS NOT NULL FROM ml.cerca), 'as 4 semanas sem começo';
  ASSERT ml.ler_estado()->'empresa'->'cerca'->>'estado' = 'ligada', 'a Ler estado sem a cerca';
  ASSERT jsonb_array_length(ml.ler_estado()->'empresa'->'cerca'->'frentes') = 2, 'a Ler estado sem as frentes';

  -- O 12 não mexe na missão da empresa (o freio não se solta por outro caminho).
  ASSERT ml.comando_pausar_missao(m, 'pausar', false, NULL, NULL)->>'motivo' = 'missao_da_empresa', 'o 12 pausou a missão da empresa';

  -- Pausar e retomar seguem a cerca.
  ASSERT (ml.bora_trabalhar('{"acao": "pausar"}')->>'ok')::boolean, 'pausar';
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'a pausa não pausou a missão';
  ASSERT (ml.bora_trabalhar('{"acao": "retomar"}')->>'ok')::boolean, 'retomar';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'em_andamento', 'a volta não retomou a missão';

  -- O freio: 3 pedidos para sair entre os últimos 50 contatos que receberam mensagem (trava 61).
  FOR k IN SELECT id FROM ml.contatos WHERE missao_id = m ORDER BY id LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
    SELECT k, numero_hmac, 'saida', 'abertura de teste', 'enviada', now() FROM ml.contatos WHERE id = k;
  END LOOP;
  i := 0;
  FOR h IN SELECT numero_hmac FROM ml.contatos WHERE missao_id = m ORDER BY id LIMIT 2 LOOP
    PERFORM ml.registrar_saida(h);
  END LOOP;
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f1) = 'ativa', 'freou com 2';
  PERFORM ml.registrar_saida((SELECT numero_hmac FROM ml.contatos WHERE missao_id = m ORDER BY id OFFSET 2 LIMIT 1));
  ASSERT (SELECT estado = 'freada' AND freio = 'pedidos_para_sair' FROM ml.frentes WHERE id = f1), 'o 3º pedido para sair não freou';
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'freio' FROM ml.missoes WHERE id = m), 'o freio não pausou a missão';
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f2) = 'ativa', 'o freio parou a outra frente';
  -- O aviso, uma vez, sem texto de conversa.
  r := (SELECT jsonb_agg(to_jsonb(x)) FROM ml.freios_a_avisar() x);
  ASSERT jsonb_array_length(r) = 1 AND r->0->>'detalhe' = 'frente ' || f1 || ' rxsync clinicas (pedidos_para_sair)', 'o aviso do freio: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.freios_a_avisar()), 'o aviso duas vezes';
  -- Retomar a cerca não solta o freio; só o "retoma a frente".
  PERFORM ml.bora_trabalhar('{"acao": "pausar"}');
  r := ml.bora_trabalhar('{"acao": "retomar"}');
  ASSERT (r->>'frentes_freadas')::int = 1 AND (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'a cerca soltou o freio';
  ASSERT ml.bora_trabalhar('{"acao": "retomar_frente", "frente": 999999}')->>'motivo' = 'frente_nao_freada', 'a frente que não existe';
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'retomar_frente', 'frente', f1))->>'ok')::boolean, 'retomar a frente';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'em_andamento', 'a frente retomada não andou';
  -- Os pedidos de antes da volta não contam de novo.
  PERFORM ml.registrar_saida((SELECT numero_hmac FROM ml.contatos WHERE missao_id = m ORDER BY id OFFSET 3 LIMIT 1));
  ASSERT (SELECT estado FROM ml.frentes WHERE id = f1) = 'ativa', 'os pedidos de antes da volta contaram';

  -- O número fora com a cerca ligada freia todas as frentes.
  PERFORM ml.marcar_numero(false);
  ASSERT (SELECT count(*) FROM ml.frentes WHERE estado = 'freada' AND freio = 'numero_fora') = 2, 'o número fora não freou';
  PERFORM ml.marcar_numero(true);
  ASSERT (SELECT count(*) FROM ml.frentes WHERE estado = 'freada') = 2, 'o número voltou e soltou o freio sozinho';
  PERFORM ml.bora_trabalhar(jsonb_build_object('acao', 'retomar_frente', 'frente', f1));
  PERFORM ml.bora_trabalhar(jsonb_build_object('acao', 'retomar_frente', 'frente', f2));

  -- O "parar tudo" pausa a cerca; com ele ligado, a cerca não volta.
  UPDATE ml.estado_geral SET parado = true, parado_desde = now() WHERE id;
  ASSERT (SELECT estado = 'pausada' AND pausada_por = 'parar_tudo' FROM ml.cerca), 'o parar tudo não pausou a cerca';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'o parar tudo não pausou a missão';
  ASSERT ml.bora_trabalhar('{"acao": "retomar"}')->>'motivo' = 'parar_tudo_ligado', 'retomou com o parar tudo';
  UPDATE ml.estado_geral SET parado = false, parado_desde = NULL WHERE id;
  ASSERT (SELECT estado FROM ml.cerca) = 'pausada', 'desligar o parar tudo religou a cerca sozinha';
  PERFORM ml.bora_trabalhar('{"acao": "retomar"}');
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'em_andamento', 'a volta depois do parar tudo';

  -- Mudar a verba e a meta, dentro do teto.
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "verba_mes": 151}')->>'motivo' = 'verba_fora_do_teto', 'a verba acima';
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "teto_dia": 20}')->>'motivo' = 'teto_dia_fora', 'o teto do dia acima';
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta", "amostra_minima": 10}')->>'motivo' = 'meta_invalida', 'a amostra pequena';
  ASSERT ml.bora_trabalhar('{"acao": "mudar_verba_meta"}')->>'motivo' = 'nada_para_mudar', 'nada para mudar';
  r := ml.bora_trabalhar('{"acao": "mudar_verba_meta", "verba_mes": 80, "amostra_minima": 60, "resultados_meta": 2}');
  ASSERT (r->>'ok')::boolean AND (SELECT verba_mes_reais = 80 AND amostra_minima = 60 AND resultados_meta = 2 AND teto_dia_reais = 10 FROM ml.cerca), 'mudar a verba e a meta: ' || r::text;

  -- A cerca nova sem uma frente: ela sai, e as missões dela param.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_set(cerca, '{frentes}', (cerca->'frentes') - 0)));
  ASSERT (r->>'versao')::int = 2 AND (SELECT estado FROM ml.frentes WHERE id = f1) = 'fora', 'a frente que saiu: ' || r::text;
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'a missão da frente que saiu continuou';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'bora_trabalhar' AND feito)
     AND EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'mudar_verba_meta' AND NOT feito), 'os comandos anotados';
  ASSERT ml.ler_estado()::text NOT LIKE '%Quem cuida das mensagens%', 'a abertura foi à Ler estado';
END
$t$;
ROLLBACK;
