-- Teste: a primeira mensagem em balões e nenhum balão descartado por quem responde no meio (sql/085, DEC-271). Um balão
-- por linha não vazia, a lista junto da linha de cima; a resposta automática no meio não tira balão da fila, a IA
-- espera o último e a fila chama o 21 uma vez; o opt-out no meio para os que faltam; o lote recusado nunca se separa; a
-- trava 35 compara a mensagem inteira; a condição que o Jean escreveu na abertura sai (DEC-345). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; e bigint; f record; b jsonb; a1 bigint; a2 bigint; p int; lote bigint;
  h1 text := encode(sha256('b89a'::bytea), 'hex'); h2 text := encode(sha256('b89b'::bytea), 'hex');
  h3 text := encode(sha256('b89c'::bytea), 'hex'); h4 text := encode(sha256('b89d'::bytea), 'hex');
  h5 text := encode(sha256('b89e'::bytea), 'hex'); k4 bigint; k5 bigint; e1 bigint; e2 bigint;
  txt text := E'Bom dia, aqui é a Maria do Exemplo\n\ndesculpa a demora pra voltar\nvi que vcs pediram três coisas:\n- agenda\n- lembretes\ncomo vcs fazem isso hoje?';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 10, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Balão Um','numero','11 3456-' || '0891','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Balão Dois','numero','11 3456-' || '0892','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       txt);
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);

  -- O envio normal: 4 balões, na ordem, a linha vazia some, a lista fica junto da linha de cima e os sinais saem (DEC-098).
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k;
  ASSERT f.texto = 'Bom dia, aqui é a Maria do Exemplo', 'o primeiro balão: ' || COALESCE(f.texto, '(nada)');
  a1 := f.mensagem_id;
  ASSERT (SELECT array_agg(texto ORDER BY id) FROM ml.mensagens WHERE parte_de = a1)
       = ARRAY['desculpa a demora pra voltar', E'vi que vcs pediram três coisas\n- agenda\n- lembretes', 'como vcs fazem isso hoje?'],
    'os balões: ' || (SELECT array_agg(texto ORDER BY id) FROM ml.mensagens WHERE parte_de = a1)::text;
  -- A trava 35 compara a mensagem inteira, com os balões juntos.
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), txt) = 'ja_na_fila', 'a trava 35 não viu os balões juntos';
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), txt) = 'enviada', 'a trava 35 depois do primeiro balão';
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Bom dia, aqui é a Maria do Exemplo') IS NULL,
    'a trava 35 confundiu um balão com a mensagem inteira';
  -- Cada balão espera o anterior e o intervalo de pessoa.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k AND x.acao = 'enviar'), 'o balão saiu sem o intervalo';

  -- A resposta automática no meio: nenhum balão sai da fila, e a IA espera.
  e := (ml.receber_mensagem(h1, h1, false, 'Olá! Recebemos sua mensagem e logo retornamos.', 'texto', '{}')->>'mensagem_id')::bigint;
  ASSERT ml.quem_responde(e)->>'motivo' = 'baloes_saindo', 'a IA respondeu no meio dos balões';
  FOR p IN 1 .. 3 LOOP
    UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE contato_id = k AND estado = 'enviada';
    SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k;
    ASSERT f.mensagem_id IS NOT NULL, 'o balão ' || (p + 1) || ' não saiu';
    IF p < 3 THEN
      ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k),
        'a fila chamou o 21 antes do último balão';
    END IF;
    PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'descartada'), 'um balão foi descartado';
  -- Entre o último balão e a fila, o 21 ainda espera (só a fila chama o 21: nunca duas respostas).
  ASSERT ml.quem_responde(e)->>'motivo' = 'baloes_saindo', 'o 21 responderia junto com a fila';
  ASSERT f.texto = 'como vcs fazem isso hoje?', 'o último balão: ' || f.texto;
  -- Depois do último, a fila chama o 21 uma vez, para a mensagem que chegou no meio.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k;
  ASSERT f.motivo = 'depois_dos_baloes' AND f.entrada_id = e, 'a fila não chamou o 21 depois dos balões';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k), 'chamou duas vezes';
  ASSERT (ml.quem_responde(e)->>'responder')::boolean, 'a IA continuou parada';

  -- O opt-out no meio: os balões que faltam não saem. (A abertura da segunda espera o ritmo da primeira.)
  UPDATE ml.mensagens SET enviada_em = now() - interval '30 minutes' WHERE contato_id = k AND estado = 'enviada';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k2;
  a2 := f.mensagem_id;
  ASSERT a2 IS NOT NULL, 'a abertura da segunda não saiu';
  PERFORM ml.marcar_enviada(a2, NULL, NULL);
  INSERT INTO ml.bloqueios VALUES (h2);
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = a2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k2),
    'saiu balão depois do opt-out';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de = a2 AND estado = 'enviada'), 'um balão foi enviado depois do opt-out';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k2),
    'chamou o 21 para quem saiu';

  -- A mensagem que chegou pouco antes do primeiro balão e a que a resposta fixa respondeu no meio: a fila chama o 21
  -- para a primeira, que ninguém respondeu.
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  r := ml.comando_criar_missao(b || jsonb_build_object('objetivo', 'Prospecção de teste 4'), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Balão Quatro','numero','11 3456-' || '0894','numero_hmac',h4,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Oi, aqui é a Maria do Exemplo\nvocês atendem convênio?');
  ASSERT (r->>'ok')::boolean, 'a quarta prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k4 := (SELECT id FROM ml.contatos WHERE missao_id = m);
  UPDATE ml.mensagens SET enviada_em = now() - interval '2 hours' WHERE estado = 'enviada';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  e1 := (ml.receber_mensagem(h4, h4, false, 'oi, quem fala?', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '1 minute' WHERE id = e1;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k4;
  ASSERT f.mensagem_id IS NOT NULL, 'o primeiro balão da quarta não saiu';
  a1 := f.mensagem_id;
  PERFORM ml.marcar_enviada(a1, NULL, NULL);
  ASSERT ml.quem_responde(e1)->>'motivo' = 'baloes_saindo', 'o 21 respondeu no meio dos balões';
  e2 := (ml.receber_mensagem(h4, h4, false, 'é robô?', 'texto', '{}')->>'mensagem_id')::bigint;
  PERFORM ml.enfileirar_resposta(k4, ml.texto_fixo('robo', 'a Empresa Exemplo'), 'fixa');
  ASSERT ml.tratada_pela_fixa(e2), 'a fixa não respondeu ao robô';
  UPDATE ml.mensagens SET enviada_em = now() - interval '1 minute' WHERE id = a1;
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k4 AND x.mensagem_id IN (SELECT id FROM ml.mensagens WHERE parte_de = a1);
  ASSERT f.texto = 'vocês atendem convênio?', 'o segundo balão da quarta: ' || COALESCE(f.texto, '(nada)');
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k4 AND tipo = 'fixa' AND estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'reescrever' AND x.contato_id = k4;
  ASSERT f.motivo = 'depois_dos_baloes' AND f.entrada_id = e1, 'a fila não chamou o 21 para a mensagem de antes do primeiro balão: ' || COALESCE(f.entrada_id::text, '(nada)');

  -- A condição que o Jean escreveu na abertura (o desconto no último balão) sai: a conferência de venda (trava 42) não
  -- segura o que o Jean autorizou (DEC-345), e o primeiro balão sai com os outros na fila, sem nenhum retido.
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  r := ml.comando_criar_missao(b || jsonb_build_object('objetivo', 'Prospecção de teste 5'), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Balão Cinco','numero','11 3456-' || '0895','numero_hmac',h5,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Oi, aqui é a Maria do Exemplo\ntudo bem?\nfaço com 10% de desconto pra vocês');
  ASSERT (r->>'ok')::boolean, 'a quinta prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k5 := (SELECT id FROM ml.contatos WHERE missao_id = m);
  UPDATE ml.mensagens SET enviada_em = now() - interval '2 hours' WHERE estado = 'enviada';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k5;
  ASSERT f.texto = 'Oi, aqui é a Maria do Exemplo', 'a abertura do Jean com o desconto ficou retida: ' || COALESCE(f.texto, '(nada)');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k5 AND direcao = 'saida' AND estado = 'retida'),
    'um balão ficou retido: ' || (SELECT string_agg(estado, ',' ORDER BY id) FROM ml.mensagens WHERE contato_id = k5 AND direcao = 'saida');
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);

  -- O lote recusado nunca se separa: a mensagem nunca passa pela fila.
  b := b || jsonb_build_object('aprovar_antes', true, 'objetivo', 'Prospecção de teste 2');
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Balão Três','numero','11 3456-' || '0893','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       E'Oi\nTudo bem?');
  ASSERT (r->>'ok')::boolean, 'a segunda prospecção não abriu: ' || r::text;
  lote := (SELECT l.id FROM ml.lotes l WHERE l.missao_id = (r->>'missao_id')::bigint);
  UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila';
  PERFORM * FROM ml.fila_para_enviar(5, ARRAY['', '']);
  r := ml.aprovar_lote(lote, 'recusar');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE lote_id = lote) = 1 AND (SELECT estado FROM ml.mensagens WHERE lote_id = lote) = 'descartada',
    'o lote recusado se separou ou ficou na fila';
END
$t$;
ROLLBACK;
