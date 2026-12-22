-- Teste: o e-mail que chega nas caixas da AVX vira aviso ao Jean (sql/278, DEC-529; trava 161): a assinatura, o que não é
-- da AVX, o laço, o repetido, pessoa ou dúvida, a rodada e a volta quando o 30 falha. Dados inventados.
BEGIN;
-- Monta o aviso do Resend, assinado como ele assina (svix). Nos endereços inventados, o # é a arroba.
CREATE FUNCTION pg_temp.manda(p_d jsonb, p_seg text DEFAULT 'whsec_' || encode('segredo inventado para o teste', 'base64'), p_atraso integer DEFAULT 0, p_tipo text DEFAULT 'email.received')
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE c bytea := convert_to(jsonb_build_object('type', p_tipo, 'data', p_d)::text, 'UTF8'); h text := (extract(epoch FROM clock_timestamp())::bigint - p_atraso)::text; r jsonb;
BEGIN
  r := ml.avx_email_receber('msg_teste', h, encode(c, 'base64'),
    'v1,errada v1,' || encode(ml.hmac_sha256(convert_to('msg_teste.' || h || '.', 'UTF8') || c, decode(substr(p_seg, 7), 'base64')), 'base64'));
  RETURN (r->>'codigo') || ' ' || (r->>'motivo');
END $f$;
CREATE FUNCTION pg_temp.manda_cru(p_id text, c bytea) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE h text := extract(epoch FROM clock_timestamp())::bigint::text; r jsonb;
BEGIN
  r := ml.avx_email_receber(p_id, h, encode(c, 'base64'), 'v1,' || encode(ml.hmac_sha256(convert_to(p_id || '.' || h || '.', 'UTF8') || c, convert_to('segredo inventado para o teste', 'UTF8')), 'base64'));
  RETURN (r->>'codigo') || ' ' || (r->>'motivo');
END $f$;
CREATE FUNCTION pg_temp.email(p_n integer, p_de text, p_para text, p_assunto text, p_mid text DEFAULT '<a#b>', p_anexos integer DEFAULT 0)
RETURNS jsonb LANGUAGE sql AS $f$
  SELECT jsonb_build_object('email_id', 'aaaaaaaa-0000-0000-0000-' || lpad(p_n::text, 12, '0'), 'from', replace(p_de, '#', '@'), 'to', jsonb_build_array(replace(p_para, '#', '@')), 'cc', '[]'::jsonb,
    'subject', p_assunto, 'message_id', replace(p_mid, '#', '@'), 'attachments', (SELECT COALESCE(jsonb_agg('{"filename":"x.pdf"}'::jsonb), '[]') FROM generate_series(1, p_anexos)));
$f$;
DO $t$
DECLARE r record; t text; dia timestamptz := date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  -- O HMAC, pelos casos 1, 2 e 6 da RFC 4231.
  ASSERT encode(ml.hmac_sha256('Hi There', decode(repeat('0b', 20), 'hex')), 'hex') = 'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7', 'HMAC 1';
  ASSERT encode(ml.hmac_sha256('what do ya want for nothing?', 'Jefe'), 'hex') = '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843', 'HMAC 2';
  ASSERT encode(ml.hmac_sha256('Test Using Larger Than Block-Size Key - Hash Key First', decode(repeat('aa', 131), 'hex')), 'hex') = '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54', 'HMAC 6';

  -- Nasce desligado e sem segredo: 503, para o Resend tentar de novo.
  ASSERT (SELECT NOT ligado AND construido FROM ml.touch_points WHERE nome = 'avx.email'), 'não nasceu desligado';
  ASSERT pg_temp.manda(pg_temp.email(1, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'Oi')) = '503 sem_segredo', 'sem o segredo';
  ASSERT ml.avx_email_guardar_segredo('abc') LIKE 'Não guardei%' AND ml.avx_email_guardar_segredo(NULL) LIKE 'Não guardei%', 'segredo ruim aceito';
  ASSERT NOT (SELECT ligado FROM ml.touch_points WHERE nome = 'avx.email'), 'o segredo ruim ligou';
  t := ml.avx_email_guardar_segredo(' whsec_' || encode('segredo inventado para o teste', 'base64') || ' ');
  ASSERT t LIKE 'Pronto%' AND t NOT LIKE '%whsec%', 'o segredo: ' || t;
  ASSERT (SELECT ligado AND mudado_por = 'jean' FROM ml.touch_points WHERE nome = 'avx.email')
     AND (SELECT count(*) FROM ml.touch_points_registro WHERE nome = 'avx.email' AND para) = 1, 'não ligou com o registro';

  -- A assinatura.
  ASSERT pg_temp.manda(pg_temp.email(1, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'Oi'), 'whsec_' || encode('outro segredo bem diferente', 'base64')) = '401 assinatura_errada', 'assinatura errada';
  ASSERT pg_temp.manda(pg_temp.email(1, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'Oi'), p_atraso => 400) = '401 fora_do_prazo', 'fora do prazo';
  ASSERT ml.avx_email_receber(NULL, NULL, NULL, NULL)->>'codigo' = '401' AND ml.avx_email_receber('a', '1', 'e30=', 'v1,x')->>'codigo' = '401', 'sem assinatura';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails), 'guardou o que não conferiu';

  -- O que não é da AVX, o que sai de casa e outro evento: nada fica guardado.
  ASSERT pg_temp.manda(pg_temp.email(2, 'ana#exemplo.com', 'contato#rxsync.com.br', 'Oi')) = '200 de_outro_dominio', 'outro domínio';
  ASSERT pg_temp.manda(pg_temp.email(2, 'ana#exemplo.com', 'sac#avxautomacao.com.br.golpe.com', 'Oi')) = '200 de_outro_dominio', 'domínio parecido';
  ASSERT pg_temp.manda(pg_temp.email(2, 'Maria <aviso#duartecavalheiro.com>', 'sac#avxautomacao.com.br', 'Oi')) = '200 da_casa', 'o laço';
  ASSERT pg_temp.manda(pg_temp.email(2, 'a#exemplo.com', 'sac#avxautomacao.com.br', 'Oi'), p_tipo => 'email.sent') = '200 outro_evento', 'outro evento';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails), 'guardou o que não é da AVX';

  -- Pessoa ou dúvida.
  FOR r IN SELECT * FROM (VALUES
    ('sac', 'ana', 'Projeto da casa', '<a#b>', 'pessoa'), ('sac', 'ana', 'Re: Invoice 10', '<a#b>', 'pessoa'), ('sac', 'ana', NULL, NULL, 'pessoa'),
    ('sac', 'noreplay.silva', 'Oi', '<a#b>', 'pessoa'), ('sac', 'ana', 'Quero suspender a cortina', '<a#b>', 'pessoa'),
    ('sac', 'billing', 'Update your payment details', '<a#b>', 'duvida'), ('sac', 'x', 'Purchase Order 33', '<a#b>', 'duvida'), ('sac', 'ana', 'Preciso do boleto da parcela', '<a#b>', 'pessoa'), ('sac', 'ana', 'Garantia vencida, câmera parou', '<a#b>', 'pessoa'),
    ('sac', 'ana', 'Nota fiscal e fatura', '<a#b>', 'pessoa'), ('sac', 'no-reply', 'Sua fatura', '<a#b>', 'duvida'), ('sac', 'x', 'Boleto vencido', '<77-missing-id#inbound.resend.dev>', 'duvida'),
    ('sac', 'x', 'Cobrança em aberto', '<a#b>', 'pessoa'), ('sac', 'no-reply', 'Oi', '<a#b>', 'duvida'), ('sac', 'mailer-daemon', 'Oi', '<a#b>', 'duvida'),
    ('sac', 'x', 'Oi', '<77-missing-id#inbound.resend.dev>', 'duvida'), ('outra', 'ana', 'Oi', '<a#b>', 'duvida'),
    ('privacidade', 'no-reply', 'Sua fatura', '<77-missing-id#inbound.resend.dev>', 'pessoa')) v(caixa, quem, assunto, mid, espera) LOOP
    ASSERT ml.avx_email_tipo(r.caixa, r.quem, r.assunto, replace(r.mid, '#', '@')) = r.espera, 'o tipo de ' || r::text;
  END LOOP;

  -- Guarda uma vez, sem o endereço, o nome nem o assunto; o domínio é o do endereço, não o do nome.
  ASSERT pg_temp.manda(pg_temp.email(10, '"banco#confiavel.com" <Ana#Exemplo.com>', 'AVX <SAC#avxautomacao.com.br>', E'Assunto\tsecreto', p_anexos => 1)) = '200 guardado', 'não guardou';
  ASSERT pg_temp.manda(pg_temp.email(10, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'x')) = '200 repetido', 'o repetido';
  ASSERT (SELECT caixa = 'sac' AND dominio = 'exemplo.com' AND tipo = 'pessoa' AND anexo FROM ml.avx_emails), 'o que guardou';
  ASSERT (SELECT to_jsonb(a)::text !~* 'secreto|ana|banco|confiavel' FROM ml.avx_emails a), 'guardou texto de terceiro';
  -- A cópia (cc) e o caractere nulo também entram.
  ASSERT pg_temp.manda(jsonb_set(pg_temp.email(11, 'rui#exemplo.org', 'outro#exemplo.net', 'meus dados'), '{cc}', replace('["privacidade#avxautomacao.com.br"]', '#', '@')::jsonb)) = '200 guardado', 'a cópia';
  ASSERT (SELECT caixa = 'privacidade' FROM ml.avx_emails WHERE dominio = 'exemplo.org'), 'a caixa da cópia';
  ASSERT pg_temp.manda(pg_temp.email(12, 'x#golpe.info', 'info#avxautomacao.com.br', 'Payment')) = '200 guardado', 'a outra caixa';

  -- O corpo cru, como o Resend manda: o meio emoji, o \u0000, a barra dupla, o sem código e o que não dá para ler nunca
  -- levantam erro, e nada se perde.
  FOR r IN SELECT * FROM (VALUES
    ('m1', '{"type":"email.received","data":{"email_id":"bbbbbbbb-1","from":"a#exemplo.com","to":["sac+casa#avxautomacao.com.br"],"subject":"Oi \ud83d fim \u0000 \uDE00"}}', '200 guardado', 'sac', 'exemplo.com'),
    ('m2', '{"type":"email.received","data":{"email_id":"bbbbbbbb-2","from":"a#exemplo.com","to":["privacidade+x#avxautomacao.com.br"],"subject":"C:\\u0000 \\\ud83d \ud83d\ude00"}}', '200 guardado', 'privacidade', 'exemplo.com'),
    ('m3', '{"type":"email.received","data":{"from":"a#exemplo.com","to":["sac#avxautomacao.com.br"],"subject":"Oi"}}', '200 guardado', 'sac', 'exemplo.com'),
    ('m3', '{"type":"email.received","data":{"from":"a#exemplo.com","to":["sac#avxautomacao.com.br"],"subject":"Oi"}}', '200 repetido', NULL, NULL),
    ('m4', '{"type":"email.received","data":{"from":"a#exemplo.com","to":["contato#rxsync.com.br"],"subject":"\ud83d"}}', '200 de_outro_dominio', NULL, NULL),
    ('m5', '{"type":"email.received","data":{"to":["contato#rxsync.com.br"], quebrado', '200 de_outro_dominio', NULL, NULL),
    ('m6', '{"type":"email.received","data":{"from":"segredo#exemplo.com","to":["SAC#AVXautomacao.com.br"], quebrado', '200 guardado_sem_ler', 'outra', ''),
    ('m6', '{"type":"email.received","data":{"from":"segredo#exemplo.com","to":["SAC#AVXautomacao.com.br"], quebrado', '200 repetido', NULL, NULL),
    ('m7', '{"type":"email.received","data":"sac#avxautomacao.com.br"}', '200 guardado_sem_ler', 'outra', ''),
    ('m8', '[]', '200 outro_evento', NULL, NULL)) v(id, corpo, espera, caixa, dom) LOOP
    t := pg_temp.manda_cru(r.id, convert_to(replace(r.corpo, '#', '@'), 'UTF8'));
    ASSERT t = r.espera, r.id || ' deu ' || t;
    ASSERT r.caixa IS NULL OR (SELECT a.caixa = r.caixa AND a.dominio = r.dom AND a.tipo = 'pessoa' FROM ml.avx_emails a ORDER BY a.id DESC LIMIT 1), r.id || ' guardou errado';
  END LOOP;
  -- Byte que não é UTF-8: genérico também.
  ASSERT pg_temp.manda_cru('m9', convert_to(replace('{"to":"sac#avxautomacao.com.br"', '#', '@'), 'UTF8') || '\xff'::bytea) = '200 guardado_sem_ler', 'o byte errado';
  DELETE FROM ml.avx_emails WHERE email_id LIKE 'bbbbbbbb-%' OR email_id LIKE 'sem-codigo-%';

  -- A rodada: um aviso só com os de pessoa; a dúvida espera as 18h.
  SELECT * INTO r FROM ml.avx_emails_da_rodada(dia + interval '10 hours');
  ASSERT r.detalhe = 'pessoa sac 1 privacidade 1 outra 0 anexo 1 de exemplo.com exemplo.org', 'a rodada: ' || COALESCE(r.detalhe, 'vazia');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '10 hours 1 minute')), 'duas rodadas ao mesmo tempo';
  -- O 30 falhou: volta inteira, e nada se perde.
  ASSERT ml.avx_emails_avisados(r.lote, false) = 2, 'não devolveu';
  SELECT * INTO r FROM ml.avx_emails_da_rodada(dia + interval '10 hours 2 minutes');
  ASSERT r.detalhe LIKE 'pessoa sac 1 privacidade 1 %', 'não voltou';
  -- O n8n caiu no meio: volta depois de 15 minutos.
  SELECT * INTO r FROM ml.avx_emails_da_rodada(dia + interval '10 hours 20 minutes');
  ASSERT r.detalhe LIKE 'pessoa sac 1 privacidade 1 %', 'a rodada presa não voltou';
  ASSERT ml.avx_emails_avisados(r.lote, true) = 2 AND ml.avx_emails_avisados(r.lote, true) = 0 AND ml.avx_emails_avisados('x', true) = 0, 'não marcou uma vez';
  UPDATE ml.avx_emails SET avisado_em = dia + interval '10 hours 20 minutes' WHERE avisado_em IS NOT NULL;
  -- A enxurrada: dentro dos 30 minutos, nada; depois, um aviso só.
  FOR i IN 20..60 LOOP PERFORM pg_temp.manda(pg_temp.email(i, 'p' || i || '@exemplo.com', 'sac#avxautomacao.com.br', 'Oi')); END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '10 hours 45 minutes')), 'avisou antes dos 30 minutos';
  SELECT * INTO r FROM ml.avx_emails_da_rodada(dia + interval '10 hours 51 minutes');
  ASSERT r.detalhe = 'pessoa sac 41 privacidade 0 outra 0 anexo 0 de exemplo.com', 'a enxurrada: ' || COALESCE(r.detalhe, 'vazia');
  PERFORM ml.avx_emails_avisados(r.lote, true);
  UPDATE ml.avx_emails SET avisado_em = dia + interval '10 hours 51 minutes' WHERE lote = r.lote::uuid;
  -- A dúvida, uma vez por dia, a partir das 18h.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '17 hours 59 minutes')), 'a dúvida saiu antes das 18h';
  SELECT * INTO r FROM ml.avx_emails_da_rodada(dia + interval '18 hours');
  ASSERT r.detalhe = 'duvida sac 0 privacidade 0 outra 1 anexo 0 de golpe.info', 'a dúvida: ' || COALESCE(r.detalhe, 'vazia');
  PERFORM ml.avx_emails_avisados(r.lote, true);
  UPDATE ml.avx_emails SET avisado_em = dia + interval '18 hours' WHERE lote = r.lote::uuid;
  PERFORM pg_temp.manda(pg_temp.email(70, 'y#golpe.info', 'info#avxautomacao.com.br', 'Payment'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '19 hours')), 'duas dúvidas no mesmo dia';
  ASSERT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '42 hours')), 'a dúvida de ontem não saiu hoje';

  -- Desligado: nada entra e nada sai. O aviso vai pelo canal de negócio e não é alarme do sistema.
  PERFORM ml.mudar_touch_point('{"acao":"desligar","nome":"avx.email"}');
  ASSERT pg_temp.manda(pg_temp.email(80, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'Oi')) = '200 desligado', 'desligado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails_da_rodada(dia + interval '66 hours')), 'avisou desligado';
  PERFORM ml.marcar_numero(true);
  ASSERT ml.canal_do_aviso('email_avx', 'pessoa sac 1') = 'whatsapp' AND NOT ml.desviar_tecnico('email_avx', 'pessoa sac 1'), 'o canal';
  -- 30 dias.
  PERFORM ml.avx_emails_da_rodada(now() + interval '31 days');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avx_emails), 'passou dos 30 dias';
  -- Se nem guardar der, 500 sem levantar: a consulta, que leva o corpo, nunca vai ao log.
  PERFORM ml.mudar_touch_point('{"acao":"ligar","nome":"avx.email"}');
  ALTER TABLE ml.avx_emails ADD CONSTRAINT teste_quebra CHECK (false);
  ASSERT pg_temp.manda(pg_temp.email(90, 'ana#exemplo.com', 'sac#avxautomacao.com.br', 'Oi')) = '500 falha', 'levantou erro';
END
$t$;
ROLLBACK;
