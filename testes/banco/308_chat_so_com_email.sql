-- Dados inventados. Teste do sql/308 (DEC-561, travas 91, 136 e 147): quem deixa só o e-mail no chat do site da AVX, com a Maria e com o
-- mordomo, vira contato e avisa o Jean com o endereço; o pedido sobre os dados avisa, também no limite e antes do contato; o telefone que
-- vem depois junta; o mesmo e-mail duas vezes é um contato e um aviso; nada sai por WhatsApp.
BEGIN;
CREATE FUNCTION pg_temp.ficha(p_email text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.site_avx_ficha(jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'formulario.enviado', 'ocorrido_em', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'pessoa', jsonb_build_object('nome', 'Bia Inventada', 'email', p_email), 'consentimento', '{"base_legal": "pedido_do_titular", "texto_versao": "2026-12-v13"}'::jsonb), 500, NULL);
$f$;
DO $t$
DECLARE r jsonb; av jsonb; l jsonb; cv uuid; cv2 uuid; k ml.contatos; k2 ml.contatos; m text; n int; n_msg int; i int := 0; v text; ev uuid;
  h text; ctx jsonb; mail text; tel text;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha', 'geral.mesma_pessoa');
  DELETE FROM ml.leads_novos; DELETE FROM ml.api_eventos;
  SELECT count(*) INTO n_msg FROM ml.mensagens;

  FOREACH m IN ARRAY ARRAY['maria', 'mordomo'] LOOP
    i := i + 1; h := encode(sha256(convert_to('end308-' || i, 'UTF8')), 'hex'); mail := 'pessoa' || i || '.inventada@exemplo.com.br'; tel := '5548934' || '308' || '00' || i;
    ctx := CASE WHEN m = 'mordomo' THEN '{"comodos": [{"id": "sala"}], "cenas": []}'::jsonb END;
    -- 1. Só o e-mail: o texto fica sem ele, o contato entra, e o aviso leva o endereço uma vez.
    r := ml.chat_site_mensagem(NULL, m, 'Meu e-mail é ' || upper(left(mail, 1)) || substr(mail, 2), ctx, h); cv := (r->>'conversa')::uuid;
    ASSERT r->'contato' = jsonb_build_object('email', mail) AND r->>'texto' NOT LIKE '%@%', m || ', o e-mail: ' || r::text;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, m, 'Uma fala.', '[]', NULL, '{}', 0);
    ASSERT ml.chat_site_contato(cv, NULL, mail, NULL, encode(sha256(convert_to(mail, 'UTF8')), 'hex'), '2026-12-v13')->>'resultado' = 'ok', 'não gravou';
    ASSERT ml.chat_site_contato(cv, NULL, 'outro@exemplo.com', NULL, h, '2026-12-v13')->>'resultado' = 'ja_recebido', 'o segundo e-mail trocou o primeiro';
    PERFORM ml.api_trabalhar_eventos();
    SELECT x.* INTO k FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv;
    ASSERT k.id IS NOT NULL AND k.email = mail AND k.numero IS NULL AND NOT k.ativo AND k.so_responder AND k.marca = 'avx' AND k.pessoa_id IS NOT NULL, m || ', o contato: ' || COALESCE(k::text, 'nenhum');
    ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos WHERE corpo IS NOT NULL) AND (SELECT motivo FROM ml.api_eventos ORDER BY id DESC LIMIT 1) = 'so_email', 'o evento guardou o corpo';
    l := ml.leads_para_avisar();
    ASSERT jsonb_array_length(l) = 1 AND (l->0->>'detalhe')::jsonb->>'email' = mail AND NOT ((l->0->>'detalhe')::jsonb->>'ela_chama')::boolean AND NOT (l->0->>'detalhe')::jsonb ? 'final', m || ', o aviso: ' || l::text;
    PERFORM ml.leads_avisados(jsonb_build_array(l->0->'lead_id'));
    ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE email IS NOT NULL) AND ml.leads_para_avisar() = '[]'::jsonb, 'o e-mail ficou na fila, ou avisou duas vezes';

    -- 2. O pedido sobre os dados: segura, e o aviso leva o endereço; e no limite.
    r := ml.chat_site_mensagem(cv, m, 'quero que apaguem tudo sobre mim', ctx, h);
    ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) = 'duvida', m || ', não segurou';
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, m, 'Uma fala.', '[]', NULL, '{}', 0);
    av := ml.api_trabalhar_eventos()->'avisos';
    ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'dados' AND (av->0->>'detalhe')::jsonb->>'email' = mail, m || ', o pedido não avisou: ' || av::text;
    ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k.id), 'não segurou o contato';
    UPDATE ml.chat_site_conversas SET mensagens = 20, vez_ate = NULL WHERE id = cv;
    ASSERT ml.chat_site_mensagem(cv, m, 'não usem meu e-mail', ctx, h)->>'parar' = 'duvida', m || ', no limite';
    ASSERT jsonb_array_length(ml.api_trabalhar_eventos()->'avisos') = 1, m || ', no limite não avisou';

    -- 3. O telefone depois do e-mail, na mesma conversa: um contato só, o do telefone, com o e-mail e a conversa segurada.
    UPDATE ml.chat_site_conversas SET mensagens = 3, vez_ate = NULL WHERE id = cv;
    r := ml.chat_site_contato(cv, tel, NULL, encode(sha256(convert_to(tel, 'UTF8')), 'hex'), encode(sha256(convert_to('c' || tel, 'UTF8')), 'hex'), '2026-12-v13');
    ASSERT r->>'resultado' = 'ok', m || ', o telefone depois do e-mail se perdeu: ' || r::text;
    ASSERT ml.chat_site_contato(cv, tel, NULL, h, h, '2026-12-v13')->>'resultado' = 'ja_recebido', 'o telefone entrou duas vezes';
    PERFORM ml.api_trabalhar_eventos();
    SELECT x.* INTO k2 FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv;
    ASSERT k2.numero = tel AND k2.email = mail AND k2.segurada_em IS NOT NULL, m || ', não juntou: ' || k2::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k.id) AND NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = k.pessoa_id), 'o contato do e-mail sobrou';
    ASSERT (SELECT count(*) FROM ml.origens_do_contato WHERE contato_id = k2.id) = 2, 'a origem do e-mail sumiu';
    l := ml.leads_para_avisar();
    ASSERT jsonb_array_length(l) = 1 AND (l->0->>'detalhe')::jsonb->>'final' = right(tel, 4) AND NOT (l->0->>'detalhe')::jsonb ? 'email', 'o aviso do telefone: ' || l::text;
    PERFORM ml.leads_avisados(jsonb_build_array(l->0->'lead_id'));
  END LOOP;
  ASSERT (SELECT sum(com_contato) FROM ml.chat_site_dia WHERE dia = ml.chat_site_hoje()) = 2, 'a conta do dia contou a conversa duas vezes';

  -- 4. O telefone antes de o motor trabalhar o e-mail: um evento só, um contato só, com os dois.
  h := encode(sha256('end308-4'::bytea), 'hex'); mail := 'quarta@exemplo.com'; tel := '5548934' || '308' || '044';
  r := ml.chat_site_mensagem(NULL, 'maria', 'não me liguem antes das 9h, ' || mail, NULL, h); cv := (r->>'conversa')::uuid;
  r := ml.chat_site_contato(cv, NULL, mail, NULL, h, '2026-12-v13'); ev := (r->>'evento_id')::uuid;
  r := ml.chat_site_contato(cv, tel, NULL, encode(sha256(convert_to(tel, 'UTF8')), 'hex'), encode(sha256('c4'::bytea), 'hex'), '2026-12-v13');
  ASSERT (SELECT motivo = 'trocado_pelo_telefone' AND corpo IS NULL FROM ml.api_eventos WHERE evento_id = ev), 'o evento do e-mail ficou na fila';
  av := ml.api_trabalhar_eventos()->'avisos';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE email = mail) = 1 AND (SELECT x.numero FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv) = tel, 'dois contatos';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(av) a WHERE (a->>'detalhe')::jsonb->>'tipo' = 'preferencia') = 1, 'a preferência dita antes: ' || av::text;

  -- 5. O mesmo e-mail em duas conversas: um contato, um aviso; o pedido dito antes do contato vale; e o telefone de uma não leva a outra.
  DELETE FROM ml.leads_novos; h := encode(sha256('end308-5'::bytea), 'hex'); mail := 'quinta@exemplo.com';
  r := ml.chat_site_mensagem(NULL, 'maria', 'oi, ' || mail, NULL, h); cv := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_contato(cv, NULL, mail, NULL, h, '2026-12-v13');
  r := ml.chat_site_mensagem(NULL, 'maria', 'apaguem meus dados', NULL, h); cv2 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, 'maria', 'Uma fala.', '[]', NULL, '{}', 0);
  UPDATE ml.chat_site_mensagens SET em = em - interval '1 minute' WHERE conversa_id = cv2;
  PERFORM ml.chat_site_contato(cv2, NULL, mail, NULL, h, '2026-12-v13');
  av := ml.api_trabalhar_eventos()->'avisos';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE email = mail) = 1 AND (SELECT count(DISTINCT contato_id) FROM ml.chat_site_conversas WHERE id IN (cv, cv2)) = 1, 'dois contatos do mesmo e-mail';
  ASSERT jsonb_array_length(ml.leads_para_avisar()) = 1, 'dois avisos do mesmo e-mail';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(av) a WHERE (a->>'detalhe')::jsonb->>'tipo' = 'dados') = 1, 'o pedido de antes do contato: ' || av::text;
  tel := '5548934' || '308' || '055';
  PERFORM ml.chat_site_contato(cv, tel, NULL, encode(sha256(convert_to(tel, 'UTF8')), 'hex'), encode(sha256('c5'::bytea), 'hex'), '2026-12-v13');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT x.numero FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv) = tel
     AND (SELECT x.numero IS NULL AND x.email = mail FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv2), 'a outra conversa foi junto com o telefone';
  -- Quem tem telefone e o mesmo e-mail não junta com quem digitou só o e-mail.
  ASSERT (SELECT count(*) FROM ml.contatos WHERE email = mail) = 2, 'juntou pelo e-mail digitado';

  -- 5b. Quem já era contato só com o e-mail (a ficha, a importação do sql/124, outra conversa que saiu, a ficha do CRM que ficou) e outra
  -- pessoa digita esse e-mail no chat e depois o próprio telefone: o contato e o CRM ficam com o dono, e só a conversa vai com o telefone.
  FOREACH v IN ARRAY ARRAY['ficha', 'importado', 'crm', 'ficha_depois'] LOOP
    i := i + 1; mail := v || '.dona@exemplo.com'; tel := '5548934' || '308' || '06' || i; h := encode(sha256(convert_to('end308-' || v, 'UTF8')), 'hex');
    IF v = 'ficha' THEN PERFORM pg_temp.ficha(mail);
    ELSIF v = 'importado' THEN
      PERFORM ml.api_receber_evento_da_marca('avx', jsonb_build_object('versao', 1, 'evento_id', gen_random_uuid(), 'tipo', 'contato.importacao', 'ocorrido_em', '2026-10-01T10:00:00Z',
        'pessoa', jsonb_build_object('nome', 'Vera Inventada', 'email', mail)), 500, NULL);
      ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE email = mail AND guardar_ate IS NOT NULL), 'não importou';
    ELSIF v = 'crm' THEN
      INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal, criada_em) VALUES (ml.marca_do_email(mail), 'Vera Inventada', 'pessoa', 'site', 'teste', 'teste', now() - interval '1 year');
    END IF;
    PERFORM ml.api_trabalhar_eventos();
    r := ml.chat_site_mensagem(NULL, 'maria', 'oi, ' || mail, NULL, h); cv := (r->>'conversa')::uuid;
    ASSERT ml.chat_site_contato(cv, NULL, mail, NULL, h, '2026-12-v13')->>'resultado' = 'ok', v || ', o e-mail';
    PERFORM ml.api_trabalhar_eventos();
    IF v = 'ficha_depois' THEN PERFORM pg_temp.ficha(mail); PERFORM ml.api_trabalhar_eventos(); END IF;
    SELECT x.* INTO k FROM ml.contatos x WHERE x.email = mail; n := (SELECT count(*) FROM ml.relacoes WHERE pessoa_id = k.pessoa_id);
    ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256(convert_to(tel, 'UTF8')), 'hex'), encode(sha256(convert_to('c' || v, 'UTF8')), 'hex'), '2026-12-v13')->>'resultado' = 'ok', v || ', o telefone';
    PERFORM ml.api_trabalhar_eventos();
    SELECT x.* INTO k2 FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv;
    ASSERT k2.numero = tel AND k2.id <> k.id AND k2.pessoa_id <> k.pessoa_id, v || ', a conversa não foi com o telefone';
    ASSERT (SELECT x.pessoa_id = k.pessoa_id AND x.email = mail AND x.numero IS NULL FROM ml.contatos x WHERE x.id = k.id), v || ', o contato da dona sumiu ou mudou';
    ASSERT n > 0 AND (SELECT count(*) FROM ml.relacoes WHERE pessoa_id = k.pessoa_id) = n AND EXISTS (SELECT 1 FROM ml.pessoas WHERE id = k.pessoa_id AND numero_hmac = k.numero_hmac), v || ', o CRM da dona mudou de mãos';
  END LOOP;

  -- 6. O e-mail inválido não entra, nem no texto da pessoa vira contato.
  h := encode(sha256('end308-6'::bytea), 'hex'); r := ml.chat_site_mensagem(NULL, 'maria', 'meu e-mail é fulano@exemplo', NULL, h); cv := (r->>'conversa')::uuid;
  ASSERT r->'contato' = 'null'::jsonb, 'virou contato: ' || r::text;
  FOREACH v IN ARRAY ARRAY['fulano@exemplo', 'fulano@', '@exemplo.com', 'a b@exemplo.com', repeat('a', 160) || '@exemplo.com'] LOOP
    ASSERT ml.chat_site_contato(cv, NULL, v, NULL, h, '2026-12-v13')->>'campo' = 'email', 'aceitou: ' || v;
  END LOOP;

  -- 7. A ficha do site (o 95) só com o e-mail segue o mesmo caminho; a RXSync não muda.
  mail := 'ficha@exemplo.com';
  DELETE FROM ml.leads_novos;   -- os casos de cima passam de 10 na hora, e o próximo iria no resumo (trava 91)
  PERFORM pg_temp.ficha(mail);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT nome = 'Bia Inventada' AND numero IS NULL FROM ml.contatos WHERE email = mail), 'a ficha só com o e-mail se perdeu';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.leads_para_avisar()) a WHERE (a->>'detalhe')::jsonb->>'email' = mail), 'o aviso da ficha';

  -- 8. O prazo: 25 horas depois, a conversa e o contato ficam; 7 meses depois, saem. E o esquecer apaga tudo.
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours' WHERE id = cv2; PERFORM ml.chat_site_limpar(); PERFORM ml.limpar_permanente();
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv2;
  ASSERT k.id IS NOT NULL AND k.email IS NOT NULL, 'a conversa do e-mail saiu em 24 horas';
  r := ml.esquecer_contato(k.id, true, false, NULL);
  ASSERT (r->>'ok')::boolean AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE id = cv2) AND NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = k.numero_hmac), 'o esquecer deixou sobra';
  SELECT id INTO k2.id FROM ml.contatos WHERE email = mail;
  UPDATE ml.origens_do_contato SET em = now() - interval '7 months' WHERE contato_id = k2.id; PERFORM ml.limpar_permanente();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2.id), 'passou do prazo';

  -- 9. Nada saiu nem abriu para quem só tem e-mail, e o endereço não está em nenhum registro.
  ASSERT (SELECT count(*) FROM ml.mensagens) = n_msg AND NOT EXISTS (SELECT 1 FROM ml.retomadas x JOIN ml.contatos c ON c.id = x.contato_id WHERE c.numero IS NULL AND c.email IS NOT NULL), 'algo saiu para quem só tem e-mail';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico x WHERE x::text LIKE '%@exemplo%') AND NOT EXISTS (SELECT 1 FROM ml.api_eventos x WHERE x::text LIKE '%@exemplo%')
     AND NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens x WHERE x::text LIKE '%@exemplo.com%'), 'o e-mail num registro';
END
$t$;
ROLLBACK;
