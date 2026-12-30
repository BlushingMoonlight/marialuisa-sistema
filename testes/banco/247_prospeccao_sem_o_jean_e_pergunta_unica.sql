-- Dados inventados. Teste do sql/247 (DEC-496): 1. o "pode dizer" da prospecção da RXSync nasce com a equipe, e o
-- acerto único tira o Jean do que ficou; 2. a prospecção de uma marca recusa quem já é contato da outra (a indicação do
-- Jean passa); 3. a resposta retida que leva a pergunta "como chegou" conta como perguntada: solta pelo Jean, a
-- resposta seguinte não pergunta de novo; não solta, a pergunta que não saiu volta a valer.
BEGIN;
DO $t$
DECLARE
  r jsonb; g jsonb; b jsonb; m bigint; mis bigint; prx bigint; pav bigint; kx bigint; ka bigint;
  hx text := encode(sha256('p247x'::bytea), 'hex'); ha text := encode(sha256('p247a'::bytea), 'hex');
  hn text := encode(sha256('p247n'::bytea), 'hex'); hr text := encode(sha256('p247r'::bytea), 'hex');
  hs text := encode(sha256('p247s'::bytea), 'hex'); h5 text := encode(sha256('p247c'::bytea), 'hex');
  h6 text := encode(sha256('p247d'::bytea), 'hex');
  k5 bigint; k6 bigint; msg bigint; resp bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_avx', 'Manual de teste da AVX.', repeat('a', 40));
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste da RXSync.', repeat('a', 40));
  INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
  VALUES ('avx.prospeccao', 'avx', 'a prospecção da AVX', true, true, 44)
  ON CONFLICT (nome) DO UPDATE SET ligado = true, construido = true, comando = NULL;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'rxsync.tudo');
  prx := ml.missao_permanente('rxsync'); pav := ml.missao_permanente('avx');

  -- 1. O "pode dizer" da RXSync nasce com a equipe, sem passar pelo gatilho; o da AVX com a frase dela.
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-0247','numero_hmac',hn,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção da RXSync não abriu: ' || r::text;
  ASSERT (SELECT pode_dizer @> ARRAY['a equipe da RXSync, que cuida pessoalmente da implantação'] AND NOT EXISTS (SELECT 1 FROM unnest(pode_dizer) x WHERE x ILIKE '%jean%')
          FROM ml.missoes WHERE id = (r->>'missao_id')::bigint), 'o pode dizer da RXSync cita o Jean';
  -- O acerto único (o corpo do sql/247, parte 1): uma missão antiga da RXSync e outra da AVX com o Jean e com a frase trocada.
  INSERT INTO ml.missoes (papel, marca, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, ARRAY['o Jean, que cuida pessoalmente da implantação']) RETURNING id INTO mis;
  -- O gatilho já troca; gravamos pelo caminho do gatilho desligado para simular o dado antigo.
  ALTER TABLE ml.missoes DISABLE TRIGGER pode_dizer_sem_o_jean;
  UPDATE ml.missoes SET pode_dizer = ARRAY['o Jean, que cuida pessoalmente da implantação'] WHERE id = mis;
  ASSERT (SELECT pode_dizer[1] LIKE 'o Jean%' FROM ml.missoes WHERE id = mis), 'o teste precisa do dado antigo';
  ALTER TABLE ml.missoes ENABLE TRIGGER pode_dizer_sem_o_jean;
  UPDATE ml.missoes SET pode_dizer = pode_dizer
  WHERE (marca IN ('rxsync', 'avx') OR (papel IS DISTINCT FROM 'orcamento' AND papel IS DISTINCT FROM 'secretaria' AND negocio IN ('rxsync', 'avx')))
    AND EXISTS (SELECT 1 FROM unnest(pode_dizer) u(p) WHERE ml.sem_o_jean(u.p, COALESCE(NULLIF(marca, ''), negocio)) IS DISTINCT FROM u.p);
  ASSERT (SELECT pode_dizer = ARRAY['a equipe da RXSync, que cuida pessoalmente da implantação'] FROM ml.missoes WHERE id = mis), 'o acerto não tirou o Jean';

  -- 2. A recusa cruzada a frio. Um contato da RXSync (conversa antiga, inativo) e um da AVX.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio, ativo)
  VALUES (prx, 'pessoa', 'Pessoa Inventada X', '5548988240247', hx, 'site', 'teste', 'teste', 'rxsync', 2, false) RETURNING id INTO kx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio, ativo)
  VALUES (pav, 'pessoa', 'Pessoa Inventada A', '5548988240248', ha, 'site', 'teste', 'teste', 'avx', 2, false) RETURNING id INTO ka;
  ASSERT ml.contato_da_outra_marca(hx, 'avx') AND NOT ml.contato_da_outra_marca(hx, 'rxsync'), 'o contato da RXSync na AVX';
  ASSERT ml.contato_da_outra_marca(ha, 'rxsync') AND NOT ml.contato_da_outra_marca(ha, 'avx'), 'o contato da AVX na RXSync';
  ASSERT NOT ml.contato_da_outra_marca(encode(sha256('p247zz'::bytea), 'hex'), 'avx') AND NOT ml.contato_da_outra_marca(hx, 'outro') AND NOT ml.contato_da_outra_marca(NULL, 'avx'), 'falso positivo';
  -- Apagado ou esquecido não conta.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = kx;
  ASSERT NOT ml.contato_da_outra_marca(hx, 'avx'), 'o esquecido contou';
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = kx;

  -- A prospecção da AVX com um contato da RXSync: recusada (a lista inteira, sem pular).
  b := jsonb_build_object('papel','prospeccao','negocio','avx','objetivo','Prospecção de teste','publico','escritórios',
         'em_nome_de','a AVX','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "Escritórios de arquitetura"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','5548988240247','numero_hmac',hx,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'contato_recusado' AND r->'recusas'->0->>'motivo' = 'contato_da_outra_marca',
    'a AVX abordou contato da RXSync: ' || r::text;
  -- E o inverso, com a RXSync.
  r := ml.comando_criar_missao(b || jsonb_build_object('negocio', 'rxsync', 'roteiro', '{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','5548988240248','numero_hmac',ha,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT NOT (r->>'ok')::boolean AND r->'recusas'->0->>'motivo' = 'contato_da_outra_marca', 'a RXSync abordou contato da AVX: ' || r::text;
  -- Com "pular recusados": o da outra marca fica de fora, o novo entra.
  r := ml.comando_criar_missao(b || jsonb_build_object('pular_recusados', true), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Exemplo','numero','5548988240247','numero_hmac',hx,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Estúdio Novo','numero','5548988240249','numero_hmac',hr,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean AND r->'pulados'->0->>'motivo' = 'contato_da_outra_marca' AND jsonb_array_length(r->'pulados') = 1,
    'o pular_recusados: ' || r::text;
  ASSERT (SELECT pode_dizer @> ARRAY['a equipe da AVX, que cuida pessoalmente de cada projeto'] FROM ml.missoes WHERE id = (r->>'missao_id')::bigint), 'a frase da AVX';
  -- A pessoa que o Jean indica passa pela regra (indicacao_jean).
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio Indicado','numero','5548988240247','numero_hmac',hx,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT COALESCE(r->'recusas'->0->>'motivo', '') <> 'contato_da_outra_marca', 'a indicação do Jean foi recusada: ' || r::text;

  -- 3. A resposta retida que leva a pergunta. A pessoa escreveu duas vezes; a resposta com a pergunta é retida pelo
  -- compromisso (os sinais rodam antes, como no 21).
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.como_chegou';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Pessoa Inventada 5', '5548988240250', h5, 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO k5;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal) VALUES (k5, 'rxsync', 'formulario.enviado', 'formulario', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k5, h5, 'entrada', 'Oi', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k5, h5, 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k5, 'Claro. Como você chegou até a gente?', '', '', '', 'respondeu');
  resp := (g->>'na_fila')::bigint;
  ASSERT resp IS NOT NULL, 'a resposta não foi para a fila: ' || g::text;
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso' WHERE id = resp;   -- o que o sinal "compromisso" faz
  r := ml.como_chegou_gravar(k5, m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'perguntada', 'a retida com a pergunta não contou: ' || r::text;
  -- O Jean solta (sem a pessoa ter escrito depois): a pergunta chega uma vez; a mensagem seguinte é a resposta dela.
  r := ml.soltar_mensagem(NULL, resp);
  ASSERT (r->>'ok')::boolean, 'não soltou: ' || r::text;
  UPDATE ml.mensagens SET estado = 'enviada' WHERE id = resp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k5, h5, 'entrada', 'Pelo Google', 'recebida') RETURNING id INTO m;
  r := ml.como_chegou_da_conversa(k5);
  ASSERT (r->>'esperando')::boolean AND NOT (r->>'perguntar')::boolean AND NOT COALESCE((r->>'nao_saiu')::boolean, false),
    'perguntaria de novo depois da soltura: ' || r::text;
  r := ml.como_chegou_gravar(k5, m, '{"fonte": "google"}');
  ASSERT r->>'gravou' = 'respondeu', 'a resposta não gravou: ' || r::text;

  -- 3b. Se a retida não sai e a pessoa escreve antes, a pergunta que não saiu volta a valer (pergunta de novo, uma vez).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Pessoa Inventada 6', '5548988240251', h6, 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO k6;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal) VALUES (k6, 'rxsync', 'formulario.enviado', 'formulario', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k6, h6, 'entrada', 'Oi', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k6, h6, 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k6, 'Claro. Como você chegou até a gente?', '', '', '', 'respondeu');
  resp := (g->>'na_fila')::bigint;
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso' WHERE id = resp;
  r := ml.como_chegou_gravar(k6, m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'perguntada', 'a retida (3b) não contou: ' || r::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k6, h6, 'entrada', 'Alguém aí?', 'recebida') RETURNING id INTO m;
  r := ml.como_chegou_da_conversa(k6);
  ASSERT (r->>'nao_saiu')::boolean AND (r->>'perguntar')::boolean AND NOT (r->>'esperando')::boolean,
    'a pergunta que não saiu não voltou a valer: ' || r::text;
  -- E a velha, já com a conversa adiante, não sai em dobro (o "pode" do Jean a descarta).
  UPDATE ml.mensagens SET criada_em = now() + interval '1 minute' WHERE id = m;   -- a transação do teste tem um só now()
  r := ml.soltar_mensagem(NULL, resp);
  ASSERT r->>'motivo' = 'conversa_andou', 'a velha saiu em dobro: ' || r::text;
END
$t$;
ROLLBACK;
