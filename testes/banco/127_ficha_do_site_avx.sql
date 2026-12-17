-- Teste: a ficha do site da AVX direto à Maria (sql/124, workflow 95; DEC-331, trava 108). Dados inventados.
-- Com o avx.site desligado, nada entra (503). Ligado: só o formulario.enviado com a base legal do pedido do titular
-- (400 no resto), pela mesma entrada dos eventos, com a marca avx. O contato fica só para responder, a vez abre com o
-- avx.ficha ligado, e a resposta sai como a resposta a um pedido, uma vez só, com os dois horários de reunião; a
-- iniciativa dela não sai. O "bora trabalhar" recusa a frente da AVX, e a entrada pela chave segue igual. Os contatos
-- antigos do banco da AVX (o contato.importacao) entram no CRM na hora, com a data original, sem mensagem nem aviso de lead,
-- e a resposta diz o que foi feito com cada um.
BEGIN;
DO $t$
DECLARE
  r jsonb; k bigint; ret bigint; m1 bigint; x record;
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx-127', 'UTF8')), 'hex');
  tel text := '5548934' || '562' || '127';
  h text := encode(sha256('ficha127'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_avx', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  ev := jsonb_build_object('versao', 1, 'evento_id', '7d7e1c2a-9d1f-4c55-8c1e-000000127001', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Morador Inventado', 'telefone', tel, 'email', 'MORADOR@exemplo.com.br', 'cidade', 'Cidade Exemplo (SC)'),
          'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'base_legal', 'pedido_do_titular',
                                              'texto_versao', 'ficha-avx-2026-12-v1', 'marcado_em', agora),
          'dados', jsonb_build_object('assunto', 'Automação de um apartamento inventado'));

  -- 1. Os touch points: o avx.site construído e desligado; a retomada da AVX saiu; a prospecção da AVX voltou
  -- construída e desligada (DEC-461, o sql/222).
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.site'), 'o avx.site';
  ASSERT (SELECT NOT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.retomada'), 'a retomada da AVX';
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.prospeccao'), 'a prospecção da AVX';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.frentes WHERE negocio = 'avx' AND estado <> 'fora'), 'uma frente da AVX ficou';

  -- 2. Desligado: 503, e nada entra.
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (r->>'codigo')::int = 503 AND r->'corpo'->>'erro' = 'desligado', 'desligado: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos), 'desligado guardou o evento';

  -- 3. Ligado: só a ficha, com a base legal do pedido do titular.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.site';
  r := ml.site_avx_ficha(ev || '{"tipo": "orcamento.pedido"}', 600, h);
  ASSERT (r->>'codigo')::int = 400 AND r->'corpo'->>'campo' = 'tipo', 'o tipo: ' || r::text;
  r := ml.site_avx_ficha(jsonb_set(ev, '{consentimento,base_legal}', '"consentimento"'), 600, h);
  ASSERT (r->>'codigo')::int = 400 AND r->'corpo'->>'campo' = 'consentimento', 'a base legal: ' || r::text;
  r := ml.site_avx_ficha(ev - 'consentimento', 600, h);
  ASSERT (r->>'codigo')::int = 400, 'sem o consentimento: ' || r::text;
  r := ml.site_avx_ficha('[]'::jsonb, 600, h);
  ASSERT (r->>'codigo')::int = 400, 'o corpo que não é objeto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos), 'a ficha recusada guardou o evento';

  -- 4. A ficha certa entra com a marca avx; sem o avx.ficha, a vez não abre.
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a ficha não entrou: ' || r::text;
  ASSERT (SELECT marca FROM ml.api_eventos WHERE evento_id = '7d7e1c2a-9d1f-4c55-8c1e-000000127001') = 'avx', 'a marca';
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (SELECT count(*) FROM ml.api_eventos) = 1, 'a mesma ficha entrou duas vezes: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas), 'a vez abriu sem o avx.ficha';

  -- 5. Com o avx.ficha ligado: o contato só para responder, com a base legal do pedido, e a vez aberta.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.ficha');
  r := ml.site_avx_ficha(ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127002"}', 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a segunda ficha: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h AND marca = 'avx';
  ASSERT (SELECT so_responder AND base_legal LIKE 'pedido do titular (art. 7º, V)%' AND email = 'morador@exemplo.com.br' FROM ml.contatos WHERE id = k),
    'o contato: ' || (SELECT row_to_json(c)::text FROM ml.contatos c WHERE id = k);
  SELECT id INTO ret FROM ml.retomadas WHERE contato_id = k AND gatilho = 'formulario.enviado' AND marca = 'avx';
  ASSERT ret IS NOT NULL, 'a vez da ficha não abriu';
  ASSERT (SELECT (detalhe->>'pedido')::boolean FROM ml.retomadas WHERE id = ret), 'a vez sem a marca do pedido';
  ASSERT ml.vezes_do_caso('avx', 'formulario.enviado') = 1, 'mais de uma vez';
  -- No CRM dela, sozinho (DEC-350, trava 109): a pessoa da ficha da AVX vira lead quente, com o número no contato.
  ASSERT (SELECT numero IS NOT NULL AND pessoa_id IS NOT NULL FROM ml.contatos WHERE id = k), 'a ficha da AVX sem o número ou fora do CRM';
  ASSERT (SELECT r2.etapa = 'lead' AND ml.temperatura(r2.etapa, r2.ultima_resposta_em) = 'quente'
          FROM ml.relacoes r2 JOIN ml.contatos c2 ON c2.pessoa_id = r2.pessoa_id WHERE c2.id = k LIMIT 1),
    'a ficha da AVX não está quente no CRM';
  -- Os dois horários de reunião vêm com a ficha.
  ASSERT jsonb_array_length(ml.horarios_para_oferecer(k)) = 2, 'os horários da ficha: ' || ml.horarios_para_oferecer(k)::text;

  -- 6. A resposta: sai como a resposta a um pedido, uma vez só.
  UPDATE ml.missoes SET janela = NULL WHERE permanente AND marca = 'avx';
  -- Na hora (DEC-350): o começo e a resposta na mesma rodada, sem a hora de espera de antes.
  ASSERT (SELECT proximo_em <= now() FROM ml.retomadas WHERE id = ret), 'a vez da resposta espera';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'contato' AND f.retomada_id = ret) = 1, 'a vez da resposta';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'a vez não ficou uma só';
  r := ml.gravar_retomada(ret, 'Oi, aqui é a Maria, da AVX. Uma resposta inventada.', 'respondeu');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NOT NULL, 'a resposta não entrou: ' || r::text;
  m1 := (r->>'na_fila')::bigint;
  ASSERT (SELECT chamada_em IS NOT NULL AND iniciativa IS NULL FROM ml.mensagens WHERE id = m1), 'a resposta não ficou como pedido';
  r := ml.liberar_envio(m1);
  ASSERT r->>'motivo' IS DISTINCT FROM 'so_responder', 'a resposta à ficha ficou presa: ' || r::text;
  r := ml.gravar_retomada(ret, 'Outra resposta inventada.', 'respondeu');
  ASSERT r->>'motivo' IN ('ja_saiu', 'nao_vale'), 'a resposta entrou duas vezes: ' || r::text;
  -- A iniciativa dela, para quem só pediu a resposta, não sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa)
  VALUES (k, h, 'saida', 'Uma retomada inventada.', 'na_fila', 'retomada') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'a iniciativa saiu a quem só pediu a resposta';

  -- 7. O "bora trabalhar" não aceita a AVX com o avx.prospeccao desligado (DEC-461, no lugar do avx_so_site).
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', jsonb_build_object(
         'frentes', '[{"negocio": "avx", "nicho": "arquitetura", "cidade": "Vila Inventada"}]'::jsonb,
         'verba_mes', 100, 'teto_dia', 10, 'janela', '{"inicio": "08:00", "fim": "18:00"}'::jsonb)));
  ASSERT r->>'motivo' = 'avx_prospeccao_desligada', 'a frente da AVX entrou: ' || r::text;

  -- 8. A entrada pela chave da AVX continua igual.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('avx', chave_avx, '{eventos}', 'avx eventos');
  r := ml.api_receber_evento(chave_avx, ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127003"}', 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a entrada pela chave: ' || r::text;
  r := ml.api_receber_evento(repeat('0', 64), ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127004"}', 600, h);
  ASSERT (r->>'codigo')::int = 401, 'a chave errada: ' || r::text;

  -- 9. Os contatos antigos do banco da AVX (contato.importacao): no CRM, com a data original, sem mensagem.
  DECLARE
    tel2 text := '5548934' || '562' || '128'; h2 text := encode(sha256('antigo127'::bytea), 'hex');
    h3 text := encode(sha256('antigo127saiu'::bytea), 'hex'); h4 text := encode(sha256('antigo127lista'::bytea), 'hex');
    tel3 text := '5548934' || '562' || '129'; h5 text := encode(sha256('antigo127outro'::bytea), 'hex');
    tel4 text := '5548934' || '562' || '130'; h6 text := encode(sha256('antigo127esquecido'::bytea), 'hex');
    tel5 text := '5548934' || '562' || '131'; h7 text := encode(sha256('antigo127juntaemail'::bytea), 'hex');
    tel6 text := '5548934' || '562' || '132'; h8 text := encode(sha256('antigo127saiudepois'::bytea), 'hex');
    tel7 text := '5548934' || '562' || '133'; h9 text := encode(sha256('antigo127negocio'::bytea), 'hex');
    tel8 text := '5548934' || '562' || '134'; h10 text := encode(sha256('antigo127prazo'::bytea), 'hex');
    tel9 text := '5548934' || '562' || '135'; h11 text := encode(sha256('antigo127vencido'::bytea), 'hex');
    v_orig timestamptz := date_trunc('second', now() - interval '9 months');
    v_dd text := to_char(date_trunc('second', now() - interval '9 months') AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY');
    ant jsonb; n_msg bigint; n_lead bigint; n_ret bigint; k2 bigint; k3 bigint; k4 bigint; k5 bigint; k6 bigint; p6 bigint; n_k bigint;
  BEGIN
    SELECT count(*) INTO n_msg FROM ml.mensagens;
    SELECT count(*) INTO n_lead FROM ml.leads_novos;
    SELECT count(*) INTO n_ret FROM ml.retomadas;
    ant := jsonb_build_object('versao', 1, 'evento_id', '7d7e1c2a-9d1f-4c55-8c1e-000000127101', 'tipo', 'contato.importacao',
             'ocorrido_em', v_orig, 'ref_externa', 'avx-contato-901',
             'pessoa', jsonb_build_object('nome', 'Antiga Inventada', 'telefone', tel2, 'email', 'ANTIGA@exemplo.com.br'),
             'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato/'),
             'consentimento', jsonb_build_object('base_legal', 'pedido_do_titular', 'whatsapp', true),
             'dados', jsonb_build_object('formulario', 'contato'));
    -- Pela chave da AVX, com o avx.site e o avx.ficha desligados: entra igual (não tem touch point).
    UPDATE ml.touch_points SET ligado = false WHERE nome IN ('avx.site', 'avx.ficha', 'avx.tudo');
    r := ml.api_receber_evento(chave_avx, ant, 600, h2);
    -- O "ok" (200, gravado) só depois de gravar: é a confirmação que a AVX conta antes de apagar o banco dela.
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'gravado' AND (r->'corpo'->>'gravado')::boolean, 'o antigo: ' || r::text;
    SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2 AND marca = 'avx';
    ASSERT (SELECT so_responder AND origem = 'site' AND origem_detalhe LIKE '%' || v_dd || '%' AND base_legal LIKE 'pedido do titular%'
                   AND email = 'antiga@exemplo.com.br'
            FROM ml.contatos WHERE id = k2), 'o contato antigo: ' || (SELECT row_to_json(c)::text FROM ml.contatos c WHERE id = k2);
    -- A data original fica escrita; o prazo de guarda conta do recebimento (senão, a limpeza da noite apagaria).
    ASSERT (SELECT em > now() - interval '1 minute' AND evento = 'contato.importacao' AND base_legal LIKE '%' || v_dd || '%'
            FROM ml.origens_do_contato WHERE contato_id = k2), 'a origem';
    ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h2), 'a pessoa no CRM';
    ASSERT (SELECT estado = 'trabalhado' AND motivo = 'gravado' AND corpo IS NULL FROM ml.api_eventos
            WHERE evento_id = '7d7e1c2a-9d1f-4c55-8c1e-000000127101'), 'o evento ficou guardado com o corpo';
    -- O reenvio responde o mesmo ok, sem gravar de novo.
    r := ml.api_receber_evento(chave_avx, ant, 600, h2);
    ASSERT (r->>'codigo')::int = 200 AND (r->'corpo'->>'duplicado')::boolean AND (r->'corpo'->>'gravado')::boolean, 'o reenvio: ' || r::text;
    -- Uma pessoa, um registro: o mesmo telefone, o mesmo e-mail (com outro telefone) e a mesma referência (sem telefone
    -- e com outro e-mail) juntam no contato que já existe.
    r := ml.api_receber_evento(chave_avx, ant || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127102"}', 600, h2);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'juntado', 'o mesmo número: ' || r::text;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel3)) || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127107", "ref_externa": "avx-contato-902"}', 600, h5);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'juntado', 'o mesmo e-mail: ' || r::text;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"outra@exemplo.com.br"') || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127108"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'juntado', 'a mesma referência: ' || r::text;
    ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac IN (h2, h5) OR email IN ('antiga@exemplo.com.br', 'outra@exemplo.com.br')) = 1,
           'a mesma pessoa virou dois contatos';
    ASSERT (SELECT count(*) FROM ml.origens_do_contato WHERE contato_id = k2 AND evento = 'contato.importacao') = 4, 'as origens juntadas';
    -- A importação de quem já mandou a ficha pelo site novo, só com o e-mail, junta no contato da ficha.
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"morador@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127113", "ref_externa": "avx-contato-910"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'juntado', 'o e-mail da ficha: ' || r::text;
    ASSERT EXISTS (SELECT 1 FROM ml.origens_do_contato WHERE contato_id = k AND evento = 'contato.importacao'), 'juntou noutro contato';
    -- Quem só deixou o e-mail entra sem número, pelo e-mail, e nunca recebe mensagem.
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"so.email@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127109", "ref_externa": "avx-contato-903"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'gravado', 'só com o e-mail: ' || r::text;
    SELECT id INTO k3 FROM ml.contatos WHERE email = 'so.email@exemplo.com.br';
    ASSERT (SELECT numero IS NULL AND NOT ativo AND so_responder AND numero_hmac = ml.marca_do_email('so.email@exemplo.com.br')
                   AND origem_detalhe LIKE '%só com o e-mail%' FROM ml.contatos WHERE id = k3), 'o contato só com o e-mail';
    ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = ml.marca_do_email('so.email@exemplo.com.br')), 'a pessoa só com o e-mail';
    -- Depois chega a mesma pessoa com o telefone: junta, e o contato só com o e-mail ganha o número (nunca se perde).
    r := ml.api_receber_evento(chave_avx, jsonb_set(jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel5)), '{pessoa,email}', '"so.email@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127114", "ref_externa": "avx-contato-911"}', 600, h7);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'juntado', 'o e-mail com o telefone: ' || r::text;
    ASSERT (SELECT numero IS NOT NULL AND numero_hmac = h7 AND ativo AND origem_detalhe NOT LIKE '%só com o e-mail%'
            FROM ml.contatos WHERE id = k3), 'o telefone se perdeu ao juntar: ' || (SELECT row_to_json(c)::text FROM ml.contatos c WHERE id = k3);
    ASSERT EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.id = k3 AND p.numero_hmac = h7)
           AND NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = ml.marca_do_email('so.email@exemplo.com.br')), 'a pessoa do CRM não passou ao número';
    -- O telefone que não vira número sai do evento: o contato entra pelo e-mail (nunca um 400 parado na fila da AVX).
    r := ml.api_receber_evento(chave_avx, jsonb_set(jsonb_set(ant, '{pessoa,telefone}', '"123"'), '{pessoa,email}', '"tel.ruim@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127115", "ref_externa": "avx-contato-912"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 200 AND r->'corpo'->>'resultado' = 'gravado', 'o telefone ruim: ' || r::text;
    ASSERT (SELECT numero IS NULL FROM ml.contatos WHERE email = 'tel.ruim@exemplo.com.br'), 'o telefone ruim entrou';
    -- Sem telefone e sem e-mail: recusado (422), sem "ok".
    r := ml.api_receber_evento(chave_avx, (ant #- '{pessoa,telefone}' #- '{pessoa,email}') || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127103", "ref_externa": "avx-contato-904"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'sem_contato', 'sem contato: ' || r::text;
    -- Quem saiu, a lista do Jean e quem foi esquecido: recusados (422), também no reenvio.
    INSERT INTO ml.bloqueios (numero_hmac) VALUES (h3);
    r := ml.api_receber_evento(chave_avx, (ant #- '{pessoa,email}') || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127104", "ref_externa": "avx-contato-905"}', 600, h3);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'saiu', 'quem saiu: ' || r::text;
    r := ml.api_receber_evento(chave_avx, (ant #- '{pessoa,email}') || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127104", "ref_externa": "avx-contato-905"}', 600, h3);
    ASSERT (r->>'codigo')::int = 422 AND (r->'corpo'->>'duplicado')::boolean, 'o reenvio de quem saiu deu ok: ' || r::text;
    INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h4, '0128');
    r := ml.api_receber_evento(chave_avx, (ant #- '{pessoa,email}') || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127105", "ref_externa": "avx-contato-906"}', 600, h4);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'nao_responder', 'a lista do Jean: ' || r::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac IN (h3, h4)), 'quem saiu ou está na lista entrou';
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel4)) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127110", "ref_externa": "avx-contato-907"}', 600, h6);
    SELECT id INTO k4 FROM ml.contatos WHERE numero_hmac = h6;
    PERFORM ml.esquecer_contato(k4, false, false, NULL);
    PERFORM ml.esquecer_contato(k3, false, false, NULL);
    -- O "esquecer" apaga o contato (o e-mail junto) e deixa só o número embaralhado e o resumo do e-mail.
    ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE email = 'so.email@exemplo.com.br'), 'o e-mail ficou depois do esquecer';
    ASSERT (SELECT count(*) FROM ml.esquecidos WHERE numero_hmac IN (h6, ml.marca_do_email('so.email@exemplo.com.br'))) = 2,
           'o esquecer não anotou quem foi esquecido';
    SELECT count(*) INTO n_k FROM ml.contatos;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel4)) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127111", "ref_externa": "avx-contato-908"}', 600, h6);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'esquecido', 'quem foi esquecido: ' || r::text;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"so.email@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127112", "ref_externa": "avx-contato-909"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'esquecido', 'quem foi esquecido, pelo e-mail: ' || r::text;
    ASSERT (SELECT count(*) FROM ml.contatos) = n_k, 'quem foi esquecido voltou';
    -- Quem saiu é recusado também quando chega só pelo e-mail (ou pela referência) do contato que saiu.
    r := ml.api_receber_evento(chave_avx, jsonb_set(jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel6)), '{pessoa,email}', '"saiu.depois@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127116", "ref_externa": "avx-contato-913"}', 600, h8);
    SELECT id INTO k5 FROM ml.contatos WHERE numero_hmac = h8;
    UPDATE ml.contatos SET estado = 'saiu' WHERE id = k5;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"saiu.depois@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127117", "ref_externa": "avx-contato-914"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'saiu', 'quem saiu, pelo e-mail: ' || r::text;
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant #- '{pessoa,telefone}', '{pessoa,email}', '"outro.saiu@exemplo.com.br"')
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127118", "ref_externa": "avx-contato-913"}', 600, NULL);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'saiu', 'quem saiu, pela referência: ' || r::text;
    -- O contato apagado (a limpeza) perde o e-mail.
    UPDATE ml.contatos SET apagado_em = now(), ativo = false WHERE id = k5;
    ASSERT (SELECT email IS NULL FROM ml.contatos WHERE id = k5), 'o e-mail ficou no contato apagado';
    -- O pessoa.esquecer de um negócio anota só a marca dele (a importação daquela marca recusa; as outras, não).
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel7)) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127119", "ref_externa": "avx-contato-920"}', 600, h9);
    ASSERT ml.api_esquecer_pessoa('avx', 'avx-contato-920', NULL) = 'esquecido', 'o esquecer do negócio';
    ASSERT EXISTS (SELECT 1 FROM ml.esquecidos WHERE numero_hmac = h9 AND marca = 'avx')
           AND NOT EXISTS (SELECT 1 FROM ml.esquecidos WHERE numero_hmac = h9 AND marca = 'todas'), 'a marca do esquecer do negócio';
    ASSERT COALESCE(current_setting('ml.esquecer_marca', true), '') = '', 'a marca do esquecer ficou na transação';
    r := ml.api_receber_evento(chave_avx, jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel7)) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127120", "ref_externa": "avx-contato-921"}', 600, h9);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'esquecido', 'o esquecido do negócio voltou: ' || r::text;
    -- Nada sai: nenhuma mensagem, nenhuma vez e nenhum aviso de lead novo, mesmo trabalhando a fila.
    PERFORM ml.api_trabalhar_eventos();
    ASSERT (SELECT count(*) FROM ml.mensagens) = n_msg, 'o contato antigo gerou mensagem';
    ASSERT (SELECT count(*) FROM ml.retomadas) = n_ret, 'o contato antigo abriu uma vez';
    ASSERT (SELECT count(*) FROM ml.leads_novos) = n_lead, 'o contato antigo virou lead novo';
    -- A limpeza da noite (o 02) não apaga o contato antigo recém-recebido, mesmo com a data original de meses atrás.
    PERFORM ml.limpeza_diaria(); PERFORM ml.limpar_permanente();
    ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2), 'a limpeza apagou o contato antigo';
    ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h2), 'a limpeza apagou a pessoa do CRM';
    -- O prazo (a Política da AVX v8): só o que restava no cadastro da AVX, 2 anos da data original, e nunca mais.
    ASSERT (SELECT guardar_ate = v_orig + interval '2 years' FROM ml.contatos WHERE id = k2), 'o prazo do contato antigo';
    ASSERT (SELECT guardar_ate IS NULL FROM ml.contatos WHERE id = k), 'a importação estendeu o prazo do contato da ficha';
    -- Já vencido no cadastro da AVX: não entra (422).
    r := ml.api_receber_evento(chave_avx, jsonb_set(jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel9)), '{ocorrido_em}', to_jsonb(now() - interval '25 months')) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127121", "ref_externa": "avx-contato-930"}', 600, h11);
    ASSERT (r->>'codigo')::int = 422 AND r->'corpo'->>'motivo' = 'prazo_vencido', 'o prazo vencido: ' || r::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h11), 'o vencido entrou';
    -- Faltando pouco: fica além dos 6 meses da missão permanente se o prazo de lá for maior, e sai no dia em que vence,
    -- com a pessoa do CRM.
    r := ml.api_receber_evento(chave_avx, jsonb_set(jsonb_set(ant, '{pessoa,telefone}', to_jsonb(tel8)), '{ocorrido_em}', to_jsonb(now() - interval '22 months')) #- '{pessoa,email}'
           || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127122", "ref_externa": "avx-contato-931"}', 600, h10);
    ASSERT (r->>'codigo')::int = 200, 'o que falta pouco: ' || r::text;
    SELECT id, pessoa_id INTO k6, p6 FROM ml.contatos WHERE numero_hmac = h10;
    ASSERT p6 IS NOT NULL, 'a pessoa do contato importado';
    -- Simula 8 meses depois do recebimento, com o prazo ainda correndo: fica.
    UPDATE ml.origens_do_contato SET em = now() - interval '8 months' WHERE contato_id IN (k2, k6);
    PERFORM ml.limpar_permanente();
    ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2), 'saiu antes do prazo que restava na AVX';
    -- A limpeza do CRM também espera o prazo: a pessoa criada há 8 meses, sem conversa, fica com o contato.
    UPDATE ml.pessoas SET criada_em = now() - interval '8 months' WHERE numero_hmac = h2;
    PERFORM ml.limpeza_diaria();
    ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h2), 'a limpeza do CRM apagou a pessoa antes do prazo';
    -- O prazo vence: sai na mesma noite, com a pessoa do CRM.
    UPDATE ml.contatos SET guardar_ate = now() - interval '1 minute' WHERE id = k6;
    PERFORM ml.limpar_permanente();
    ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k6), 'ficou depois do prazo que restava na AVX';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = p6), 'a pessoa do CRM ficou depois do prazo';
    ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2), 'o vencimento de um levou outro';
    -- Outra marca não manda o contato.importacao.
    INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo)
    VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-rx-127', 'UTF8')), 'hex'), '{eventos}', 'rx eventos');
    r := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-rx-127', 'UTF8')), 'hex'),
           ant || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127106"}', 600, h2);
    ASSERT (r->>'codigo')::int = 403, 'a RXSync mandou o contato.importacao: ' || r::text;
  END;
END
$t$;
ROLLBACK;
