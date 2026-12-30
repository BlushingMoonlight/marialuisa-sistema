-- Teste: duas mensagens seguidas só com um intervalo de pessoa, a abertura inteira e quem ficou sem a primeira
-- mensagem (sql/055 e sql/065; DEC-195, DEC-234). A parte 2 espera a anterior e o intervalo; a abertura com quebra de
-- linha sai em balões, um por linha (DEC-271, no lugar da abertura inteira da DEC-234); o que não saiu
-- na janela sai no começo da próxima; a missão encerrada ou parada pelo ritmo com alguém sem a primeira mensagem avisa o
-- Jean uma vez. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; a1 bigint; s1 bigint; s2 bigint; e bigint; f record;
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
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 2, "intervalo_min": 10}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Um','numero','11 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Dois','numero','11 3456-' || '0972','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Brisa Três','numero','11 3456-' || '0973','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Boa tarde! Sou a Maria, do Exemplo\nQuem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);

  -- A abertura sai em balões, um por linha (DEC-271, no lugar da abertura inteira da DEC-234): o primeiro agora, o
  -- segundo na fila, como parte.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar';
  ASSERT f.contato_id = k AND f.texto = ml.saudacao_da_hora('Boa tarde! Sou a Maria, do Exemplo', now()), 'o primeiro balão: ' || COALESCE(f.texto, '(nada)');
  a1 := f.mensagem_id;
  ASSERT (SELECT texto FROM ml.mensagens WHERE parte_de = a1 AND estado = 'na_fila') = 'Quem responde o WhatsApp da clínica à noite?',
    'o segundo balão não ficou na fila';
  -- Uma a frio por rodada: a segunda empresa espera o intervalo do ritmo.
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar') = 0, 'saiu outra abertura na mesma rodada';
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  UPDATE ml.mensagens SET enviada_em = now() - interval '20 minutes' WHERE id = a1;
  ASSERT ml.ritmo_segura(m) IS NULL, 'o ritmo segurou depois de 20 minutos: ' || COALESCE(ml.ritmo_segura(m), '');
  -- O segundo balão (o envio dele é testado no 89_baloes.sql).
  PERFORM ml.marcar_enviada((SELECT id FROM ml.mensagens WHERE parte_de = a1), NULL, NULL);

  -- Fora da janela, a abertura espera; na janela seguinte, ela é a primeira a sair.
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', jsonb_build_array(extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7 + 1),
                                                   'inicio', '00:00', 'fim', '23:59') WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar'), 'saiu fora da janela';
  ASSERT (SELECT estado FROM ml.mensagens WHERE contato_id = k2 AND parte_de IS NULL) = 'na_fila', 'a abertura saiu da fila fora da janela';
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = m;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar';
  ASSERT f.contato_id = k2, 'a abertura que esperou não saiu na janela seguinte';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  -- A pessoa respondeu à abertura inteira: nada ficou para trás, e não há pergunta da abertura a fazer de novo.
  e := (ml.receber_mensagem(h2, h2, false, 'Oi, quem é?', 'texto', '{}')->>'mensagem_id')::bigint;
  -- A pessoa respondeu no meio dos balões (DEC-346): o balão que falta vai ao 21 como o que ficou (a resposta já o
  -- leva) e a fila o tira na vez dele; se ele saiu antes, nada fica a fazer de novo.
  ASSERT ml.pergunta_da_abertura_que_ficou(k2) = (SELECT texto FROM ml.mensagens WHERE parte_de = f.mensagem_id), 'o balão que faltava não foi ao 21';
  PERFORM ml.marcar_enviada((SELECT id FROM ml.mensagens WHERE parte_de = f.mensagem_id), NULL, NULL);
  ASSERT ml.pergunta_da_abertura_que_ficou(k2) IS NULL, 'sobrou pergunta da abertura com os balões';

  -- A resposta separada da IA: a parte 2 espera o intervalo.
  s1 := (ml.gravar_resposta(e, k2, E'Sou a Maria Luísa, do Exemplo.\n\nVocês atendem à noite?', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  s2 := (SELECT id FROM ml.mensagens WHERE parte_de = s1);
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id IN (s1, s2);
  ASSERT (SELECT array_agg(x.mensagem_id) FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar') = ARRAY[s1], 'as duas partes saíram juntas';
  -- A pessoa escreveu antes da parte 1 sair (se escrevesse depois, a parte 2 sairia da fila, DEC-346).
  UPDATE ml.mensagens SET criada_em = now() - interval '5 minutes' WHERE contato_id = k2 AND direcao = 'entrada';
  PERFORM ml.marcar_enviada(s1, NULL, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = s2), 'a parte 2 saiu sem o intervalo';
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = s1;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = s2 AND x.acao = 'enviar'), 'a parte 2 não saiu depois do intervalo';
  PERFORM ml.marcar_enviada(s2, NULL, NULL);

  -- Os balões de um texto: um por linha não vazia, a lista junto da linha de cima (DEC-271).
  ASSERT ml.baloes_do_texto(E'Oi\n\nTudo bem?\n- um\n- dois') = ARRAY['Oi', E'Tudo bem?\n- um\n- dois'], 'os balões do texto';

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
