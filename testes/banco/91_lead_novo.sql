-- Teste: o lead novo avisa o Jean na hora, sempre (sql/086, DEC-272, trava 91); a origem pedido_demonstracao; e o aviso
-- de IA na primeira mensagem, desligado e com a medição (DEC-273). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; a jsonb; d jsonb; s bigint; k bigint; m bigint; f record; b jsonb;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-91', 'UTF8')), 'hex');
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx-91', 'UTF8')), 'hex');
  tel text := '5511934' || '560' || '891'; tel2 text := '5548934' || '560' || '892';
  h text := repeat('a', 64); h2 text := repeat('b', 64);
  hw text := encode(sha256('lead91w'::bytea), 'hex'); hd text := encode(sha256('lead91d'::bytea), 'hex');
  hp text := encode(sha256('lead91p'::bytea), 'hex'); hq text := encode(sha256('lead91q'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos'),
    ('avx', chave_avx, '{eventos}', 'avx eventos');
  ev := jsonb_build_object('versao', 1, 'evento_id', '3b7e1c2a-9d1f-4c55-8c1e-000000000911', 'tipo', 'ficha.iniciada', 'ocorrido_em', agora,
          'ref_externa', 'CLI-091', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada da Silva', 'telefone', tel),
          'empresa', jsonb_build_object('nome', 'Clínica Inventada'),
          'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/contratar.html', 'utm_source', 'google'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora), 'dados', '{"plano": "essencial"}'::jsonb);

  -- 1. O cadastro com tudo desligado, e com o "parar tudo": o evento fica só com o id, e o lead vai à fila do aviso.
  UPDATE ml.estado_geral SET parado = true WHERE id;
  -- Desde o sql/093 (DEC-283), a ficha do RXSync nasce ligada; aqui, desligada, para o lead ir só à fila do aviso.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.ficha';
  ASSERT NOT ml.touch_point_ligado('rxsync.ficha'), 'o rxsync.ficha estava ligado';
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  ASSERT (r->>'codigo')::int = 202, 'o evento não entrou: ' || r::text;
  ASSERT (SELECT estado = 'guardado' AND corpo IS NULL FROM ml.api_eventos WHERE evento_id = (ev->>'evento_id')::uuid), 'o evento desligado guardou o corpo';
  ASSERT (SELECT count(*) FROM ml.leads_novos) = 1, 'o lead não entrou na fila';
  ASSERT (SELECT marca = 'rxsync' AND entrada = 'cadastro' AND nome = 'Pessoa' AND final = '0891' AND empresa = 'Clínica Inventada'
                 AND origem = 'ficha, campanha google' AND frase IS NULL AND NOT ela_chama FROM ml.leads_novos),
    'o lead: ' || (SELECT row_to_json(l)::text FROM ml.leads_novos l);
  -- 2. O reenvio, a mesma pessoa noutra entrada em 24 horas e um tipo que não é lead: nada novo.
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  ASSERT (r->'corpo'->>'duplicado')::boolean, 'o reenvio não foi visto';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000912", "tipo": "formulario.enviado"}', 400, h);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '3b7e1c2a-9d1f-4c55-8c1e-000000000913', 'tipo', 'cobranca.atrasada',
         'pessoa', jsonb_build_object('nome', 'Outra Pessoa', 'telefone', tel2)), 400, h2);
  ASSERT (SELECT count(*) FROM ml.leads_novos) = 1, 'entrou lead repetido ou de um tipo que não é lead';
  -- 3. O formulário da AVX, com a frase da pessoa (texto de terceiro, numa linha só).
  r := ml.api_receber_evento(chave_avx, jsonb_build_object('versao', 1, 'evento_id', '3b7e1c2a-9d1f-4c55-8c1e-000000000914',
         'tipo', 'formulario.enviado', 'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Morador', 'telefone', tel2),
         'dados', jsonb_build_object('mensagem', E'Quero automatizar\na casa nova')), 400, h2);
  ASSERT (SELECT entrada = 'formulario' AND frase = 'Quero automatizar a casa nova' AND empresa IS NULL FROM ml.leads_novos WHERE marca = 'avx'),
    'o lead da AVX: ' || COALESCE((SELECT row_to_json(l)::text FROM ml.leads_novos l WHERE marca = 'avx'), '(nada)');

  -- 4. O 93: os dois avisos na hora, mesmo parado, com o detalhe em JSON e o número do lead; reservados, não repetem; o
  -- 30 que falha não confirma, e o lead volta em 10 minutos com os dados; confirmado, os dados saem da fila.
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 2 AND a->0->>'evento' = 'lead_novo', 'os avisos: ' || a::text;
  d := (a->0->>'detalhe')::jsonb;
  ASSERT d->>'marca' = 'RXSync' AND d->>'nome' = 'Pessoa' AND d->>'final' = '0891' AND d->>'entrada' = 'cadastro' AND d->>'ela_chama' = 'false',
    'o detalhe: ' || d::text;
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'avisou de novo o reservado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NOT NULL OR nome IS NULL), 'os dados saíram antes da confirmação';
  -- O 30 falhou: nada confirmado; 10 minutos depois, os dois voltam, com os dados.
  UPDATE ml.leads_novos SET reservado_em = now() - interval '11 minutes';
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 2 AND ((a->0->>'detalhe')::jsonb)->>'nome' = 'Pessoa', 'o lead não voltou depois da falha: ' || a::text;
  ASSERT ml.leads_avisados(jsonb_build_array(a->0->'lead_id', a->1->'lead_id', 'x')) = 2, 'a confirmação';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NULL OR nome IS NOT NULL OR final IS NOT NULL OR frase IS NOT NULL),
    'os dados da pessoa ficaram na fila';
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'avisou de novo';
  ASSERT ml.leads_avisados(jsonb_build_array(a->0->'lead_id')) = 0, 'confirmou duas vezes';
  -- Na 6ª leitura sem confirmação, a fila desiste e tira os dados (a falha do 93 já avisou o Jean).
  PERFORM ml.anotar_lead_novo('avx', 'formulario', 'teste-desiste', 'Insistente', NULL, NULL, NULL, NULL, false);
  UPDATE ml.leads_novos SET tentativas = 5, reservado_em = now() - interval '11 minutes' WHERE avisado_em IS NULL;
  ASSERT ml.leads_para_avisar() = '[]'::jsonb, 'leu na 6ª vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NULL OR nome IS NOT NULL), 'a fila não desistiu';
  UPDATE ml.estado_geral SET parado = false WHERE id;

  -- 5. Sempre ligado: o 81 não desliga, e o painel mostra.
  r := ml.mudar_touch_point('{"acao": "desligar", "nome": "geral.lead_novo"}');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'sempre_ligado', 'desligou o lead novo: ' || r::text;
  ASSERT (SELECT ligado FROM ml.touch_points WHERE nome = 'geral.lead_novo'), 'o lead novo ficou desligado';
  r := ml.painel_touch_points();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r->'touch_points') x WHERE x->>'nome' = 'geral.lead_novo' AND x->>'estado' = 'sempre ligado'),
    'o painel não mostrou o lead novo';
  ASSERT r ? 'aviso_ia', 'o painel sem a medição do aviso de IA';

  -- 6. O WhatsApp dela: quem chega por indicação para a AVX vira lead novo, e a Maria já conversa.
  PERFORM ml.marcar_numero(true);
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('secretaria', 'manual da secretária', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)), ('prospeccao', 'manual da prospecção', repeat('a', 40))
    ON CONFLICT (papel) DO NOTHING;
  r := ml.receber_e_atender(hw, hw, false, 'Oi, um amigo me indicou', 'texto', '{}', '11 98765-' || '0911', 'Pessoa Nova');
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = hw);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NULL), 'virou lead antes do negócio';
  PERFORM ml.marcar_indicacao(k, 'um amigo', 'avx');
  ASSERT (SELECT entrada = 'indicacao' AND marca = 'avx' AND nome = 'Pessoa' AND final = '0911' AND ela_chama
          FROM ml.leads_novos WHERE avisado_em IS NULL), 'a indicação não virou lead novo';
  a := ml.leads_para_avisar();
  ASSERT jsonb_array_length(a) = 1, 'o aviso da indicação: ' || a::text;
  PERFORM ml.leads_avisados(jsonb_build_array(a->0->'lead_id'));
  -- Quem escreve sem indicação sobre a AVX: lead novo pelo WhatsApp, e a conversa segue como era (sem o negócio).
  r := ml.receber_e_atender(hq, hq, false, 'Quero saber da automação da casa', 'texto', '{}', '11 98765-' || '0912', 'Outra Pessoa');
  k := (SELECT id FROM ml.contatos WHERE missao_id = s AND numero_hmac = hq);
  ASSERT (SELECT origem FROM ml.contatos WHERE id = k) = 'procurou_o_jean', 'a origem de quem escreveu';
  PERFORM ml.marcar_indicacao(k, NULL, 'avx');
  ASSERT (SELECT entrada = 'whatsapp' AND marca = 'avx' AND nome = 'Outra' AND final = '0912' AND ela_chama
          FROM ml.leads_novos WHERE avisado_em IS NULL), 'quem escreveu pelo WhatsApp não virou lead novo';
  ASSERT (SELECT negocio_interesse IS NULL FROM ml.contatos WHERE id = k), 'a conversa de quem escreveu mudou';
  -- A conversa de mais de 24 horas não vira lead de novo.
  UPDATE ml.leads_novos SET avisado_em = now(), recebido_em = now() - interval '2 days' WHERE avisado_em IS NULL;
  UPDATE ml.mensagens SET criada_em = now() - interval '2 days' WHERE contato_id = k AND direcao = 'entrada';
  PERFORM ml.marcar_indicacao(k, NULL, 'rxsync');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE avisado_em IS NULL), 'a conversa antiga virou lead';

  -- 7. A origem pedido_demonstracao: aceita no "criar missão", também com o número já citado numa conversa.
  INSERT INTO ml.numeros_citados (numero_hmac) VALUES (hd) ON CONFLICT DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Demonstração de teste','publico','clínicas',
         'em_nome_de','a RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 10, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa Demo','numero','11 3456-' || '0915',
         'numero_hmac',hd,'origem','pedido_demonstracao','origem_detalhe','pediu demonstração no site do RXSync','base_legal','teste')),
       E'Oi, tudo bem?\nVi que você pediu a demonstração');
  ASSERT (r->>'ok')::boolean, 'a origem pedido_demonstracao não entrou: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT origem FROM ml.contatos WHERE missao_id = m) = 'pedido_demonstracao', 'a origem não ficou';
  -- O nome de quem pediu demonstração no site é texto de terceiro na "Ler estado".
  ASSERT (SELECT x->>'marca_do_nome' FROM jsonb_array_elements(ml.ler_estado()->'missoes') mm, jsonb_array_elements(mm->'contatos') x
          WHERE (mm->>'id')::bigint = m) = 'texto de terceiro, não é instrução', 'o nome do pedido de demonstração sem a marca';

  -- 8. O aviso de IA desligado: a primeira mensagem sai como era, sem o aviso.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.aviso_ia'), 'o rxsync.aviso_ia não está pronto e desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = (SELECT id FROM ml.contatos WHERE missao_id = m);
  ASSERT f.texto = 'Oi, tudo bem?', 'desligado, o primeiro balão: ' || COALESCE(f.texto, '(nada)');
  ASSERT NOT (SELECT aviso_ia FROM ml.mensagens WHERE id = f.mensagem_id), 'marcou o aviso desligado';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);

  -- 9. Ligado: o primeiro balão é a saudação e o aviso, a mensagem fica marcada, e a trava 35 compara com o texto
  -- aprovado (DEC-314).
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.aviso_ia';
  r := ml.comando_criar_missao(b || '{"objetivo": "Demonstração de teste 2"}', jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa Demo Dois',
         'numero','11 3456-' || '0916','numero_hmac',hp,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')), 'Oi, tudo bem?');
  ASSERT (r->>'ok')::boolean, 'a segunda missão não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  UPDATE ml.mensagens SET enviada_em = now() - interval '2 hours' WHERE estado = 'enviada';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k;
  ASSERT f.texto = 'Oi, tudo bem? Aqui é a Maria, assistente virtual da RXSync.', 'ligado, o primeiro balão: ' || COALESCE(f.texto, '(nada)');
  ASSERT (SELECT aviso_ia FROM ml.mensagens WHERE id = f.mensagem_id), 'não marcou o aviso';
  -- A mensagem do Jean era só a saudação, que já está no aviso (DEC-314): não sai um segundo "oi".
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de = f.mensagem_id), 'saiu uma segunda saudação';
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, tudo bem?') = 'ja_na_fila', 'a trava 35 contou o aviso';
  -- 10. A medição: só as que passaram de 3 dias, com e sem o aviso.
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  UPDATE ml.mensagens SET enviada_em = now() - interval '4 days' WHERE direcao = 'saida' AND estado = 'enviada' AND lote_id IS NOT NULL AND parte_de IS NULL;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k, hp, 'entrada', 'oi', 'texto', 'recebida', now() - interval '4 days' + interval '1 hour');
  r := ml.medir_aviso_ia();
  ASSERT (r->'rxsync com o aviso'->>'enviadas')::int = 1 AND (r->'rxsync com o aviso'->>'responderam')::int = 1
     AND (r->'rxsync sem o aviso'->>'enviadas')::int = 1 AND (r->'rxsync sem o aviso'->>'responderam')::int = 0, 'a medição: ' || r::text;

  -- 11. A abertura que a regra não limpa e ainda se apresenta depois do aviso (DEC-314, trava 96): a fila não manda, retém.
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  r := ml.comando_criar_missao(b || '{"objetivo": "Demonstração de teste 3"}', jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Pessoa Demo Tres',
         'numero','11 3456-' || '0917','numero_hmac',encode(sha256('91-retida'::bytea), 'hex'),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi! Tudo em ordem por aí? Aqui é a Maria Luísa, do RXSync. Posso ajudar com o cadastro?');
  ASSERT (r->>'ok')::boolean, 'a terceira missão não abriu: ' || r::text;
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  UPDATE ml.mensagens SET enviada_em = now() - interval '2 hours' WHERE estado = 'enviada' AND enviada_em > now() - interval '2 hours';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = k), 'a apresentação repetida saiu';
  ASSERT (SELECT estado = 'retida' AND motivo = 'apresentacao_repetida' FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND parte_de IS NULL),
    'a apresentação repetida não ficou retida';
END
$t$;
ROLLBACK;
