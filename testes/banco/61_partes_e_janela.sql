-- Teste: duas mensagens seguidas só com um intervalo de pessoa, a abertura em duas e quem ficou sem a primeira
-- mensagem (sql/055; DEC-195). A parte 2 espera a anterior e o intervalo; a abertura com quebra de linha sai em duas, a
-- segunda sem esperar de novo a janela nem o ritmo e sem contar nele, e não sai se a pessoa já respondeu; o que não saiu
-- na janela sai no começo da próxima; a missão encerrada ou parada pelo ritmo com alguém sem a primeira mensagem avisa o
-- Jean uma vez. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; a1 bigint; a2 bigint; s1 bigint; s2 bigint; e bigint; f record;
  h1 text := encode(sha256('p61a'::bytea), 'hex'); h2 text := encode(sha256('p61b'::bytea), 'hex');
  h3 text := encode(sha256('p61c'::bytea), 'hex');
  b jsonb; n int;
BEGIN
  -- O intervalo de pessoa: o tempo de escrever, de 6 a 30 segundos, mais 4 a 14.
  ASSERT ml.intervalo_entre_partes('oi', 0) = interval '10 seconds', 'o intervalo mínimo';
  ASSERT ml.intervalo_entre_partes(repeat('a', 500), 10) = interval '44 seconds', 'o intervalo máximo';

  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 2, "intervalo_min": 10}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Um','numero','11 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Dois','numero','11 3456-' || '0972','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Três','numero','11 3456-' || '0973','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Boa tarde! Sou a Maria Luísa, do Exemplo\nQuem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);

  -- A abertura sai em duas: a apresentação agora, a pergunta na fila como a parte 2.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar';
  ASSERT f.contato_id = k AND f.texto = 'Boa tarde! Sou a Maria Luísa, do Exemplo', 'a apresentação: ' || COALESCE(f.texto, '(nada)');
  a1 := f.mensagem_id;
  a2 := (SELECT id FROM ml.mensagens WHERE parte_de = a1);
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = a2) = 'Quem responde o WhatsApp da clínica à noite?', 'a pergunta não ficou na fila';
  -- Uma a frio por rodada: a segunda empresa espera; a parte 2 também, até a primeira sair.
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar') = 0, 'saiu algo antes da primeira';
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  -- Logo depois de a primeira sair: a pergunta ainda espera o intervalo de pessoa.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a2), 'a pergunta saiu no mesmo segundo';
  -- Passado o intervalo, sai, mesmo com o ritmo segurando a próxima empresa (o intervalo de 10 minutos) e fora da janela.
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE id = a1;
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', jsonb_build_array(extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7 + 1),
                                                   'inicio', '00:00', 'fim', '23:59') WHERE id = m;
  -- Com mais de 50 mensagens mais velhas na fila (as aberturas que esperam o ritmo), a pergunta vem na frente.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em)
  SELECT k3, h3, (SELECT lote_id FROM ml.mensagens WHERE id = a1), 'saida', 'velha ' || g, 'texto', 'na_fila', now() - interval '1 day'
  FROM generate_series(1, 60) g;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a2;
  ASSERT f.acao = 'enviar', 'a pergunta não saiu depois do intervalo: ' || COALESCE(f.acao, '(nada)');
  DELETE FROM ml.mensagens WHERE contato_id = k3 AND texto LIKE 'velha %';
  PERFORM ml.marcar_enviada(a2, NULL, NULL);
  -- A parte 2 não conta no ritmo: com 2 por dia, a segunda empresa ainda pode receber hoje (só falta o intervalo).
  UPDATE ml.missoes SET janela = '{"inicio":"00:00","fim":"23:59"}' WHERE id = m;
  UPDATE ml.mensagens SET enviada_em = now() - interval '20 minutes' WHERE id IN (a1, a2);
  ASSERT ml.ritmo_segura(m) IS NULL, 'a parte 2 contou no ritmo: ' || COALESCE(ml.ritmo_segura(m), '');

  -- Fora da janela, a abertura espera; na janela seguinte, ela é a primeira a sair.
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', jsonb_build_array(extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7 + 1),
                                                   'inicio', '00:00', 'fim', '23:59') WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar'), 'saiu fora da janela';
  ASSERT (SELECT estado FROM ml.mensagens WHERE contato_id = k2 AND parte_de IS NULL) = 'na_fila', 'a abertura saiu da fila fora da janela';
  UPDATE ml.missoes SET janela = '{"inicio":"00:00","fim":"23:59"}' WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar';
  ASSERT f.contato_id = k2, 'a abertura que esperou não saiu na janela seguinte';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  -- A pessoa respondeu à apresentação: a pergunta não sai mais.
  e := (ml.receber_mensagem(h2, h2, false, 'Oi, quem é?', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET enviada_em = now() - interval '2 minutes' WHERE id = f.mensagem_id;
  UPDATE ml.mensagens SET criada_em = now() - interval '1 minute' WHERE id = e;
  PERFORM * FROM ml.fila_para_enviar(5, ARRAY['', '']);
  ASSERT (SELECT estado || ':' || motivo FROM ml.mensagens WHERE parte_de = f.mensagem_id) = 'descartada:respondeu_a_primeira',
    'a pergunta saiu depois da resposta: ' || (SELECT estado FROM ml.mensagens WHERE parte_de = f.mensagem_id);

  -- A resposta separada da IA: a parte 2 espera o intervalo.
  s1 := (ml.gravar_resposta(e, k2, E'Sou a Maria Luísa, do Exemplo.\n\nVocês atendem à noite?', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  s2 := (SELECT id FROM ml.mensagens WHERE parte_de = s1);
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id IN (s1, s2);
  ASSERT (SELECT array_agg(x.mensagem_id) FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar') = ARRAY[s1], 'as duas partes saíram juntas';
  PERFORM ml.marcar_enviada(s1, NULL, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = s2), 'a parte 2 saiu sem o intervalo';
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = s1;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = s2 AND x.acao = 'enviar'), 'a parte 2 não saiu depois do intervalo';
  PERFORM ml.marcar_enviada(s2, NULL, NULL);

  -- Uma abertura sem quebra de linha sai num balão só.
  UPDATE ml.mensagens SET texto = 'Boa tarde! Sou a Maria Luísa, do Exemplo. Quem responde o WhatsApp à noite?'
  WHERE contato_id = k3 AND estado = 'na_fila';
  ASSERT NOT ml.separar_abertura((SELECT id FROM ml.mensagens WHERE contato_id = k3 AND estado = 'na_fila')), 'separou sem a quebra de linha';

  -- A missão parada pelo ritmo com a terceira sem receber: o Jean é avisado, uma vez.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 10, "parar_em": "2020-01-01"}' WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'sem_receber';
  ASSERT f.motivo = '1' AND f.missao_id = m, 'o aviso de quem ficou sem receber: ' || COALESCE(f.motivo, '(nada)');
  UPDATE ml.mensagens SET tentou_em = NULL WHERE contato_id = k3;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'sem_receber'), 'avisou duas vezes';
  -- Retomada a missão e encerrada sem a terceira receber: a resposta do encerrar diz quantos.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"por_dia": 10}', retomada_em = now() + interval '1 second' WHERE id = m;
  r := ml.comando_pausar_missao(m, 'encerrar', false, NULL, NULL);
  ASSERT (r->>'sem_receber')::int = 1, 'o encerrar não disse quantos ficaram sem receber: ' || r::text;
  -- O 17 lê o resultado do registro do comando: o mesmo número.
  ASSERT (ml.resultado_do_comando(0, 'pausar_missao')->>'sem_receber')::int = 1, 'o resultado do comando não diz quantos';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE contato_id = k3;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'sem_receber'), 'avisou de novo depois do encerrar';
  ASSERT (SELECT estado || ':' || motivo FROM ml.mensagens WHERE contato_id = k3 AND parte_de IS NULL AND lote_id IS NOT NULL) = 'descartada:missao_encerrada', 'a abertura não saiu da fila';
END
$t$;
ROLLBACK;
