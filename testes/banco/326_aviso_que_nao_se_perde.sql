-- Dados inventados. Teste: o lembrete, a reunião vencida e o que pedia o resumo do dia não se perdem se algo parar depois da marca, e
-- a falha do workflow que os manda avisa o Jean (DEC-582, trava 167); sql/326. As consultas são as mesmas do 52 e do 09.
BEGIN;
CREATE FUNCTION pg_temp.pega(p_em interval, OUT ev text, OUT det text, OUT mi bigint) LANGUAGE sql AS $f$ SELECT evento, detalhe, missao_id FROM ml.avisos_da_rodada(now() + p_em) $f$;
CREATE FUNCTION pg_temp.limpa() RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.alarmes_guardados; UPDATE ml.estado_geral SET numero_no_ar = true WHERE id $f$;
DO $t$
DECLARE p record; q record; ev text; n bigint; w text;
  c_zap CONSTANT jsonb := '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}';
  c_mail CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": false}';
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- 1. Cada aviso: marcado e na fila juntos, um canal só (não é alarme), a queda no meio volta, o confirmado não repete.
  FOR ev, w IN VALUES ('lembrete', 'Ligar para o contador, às 15h?'), ('reuniao_vencida', 'Fulana pediu uma reunião amanhã'), ('correcao_vencida', 'c-0a1b2c3d') LOOP
    PERFORM pg_temp.limpa();
    ASSERT ml.por_na_fila(ev, w), ev || ' não entrou na fila';
    p := pg_temp.pega('20 seconds'); ASSERT p.ev = ev AND substring(p.det FROM 8)::jsonb->1->>'d' = w, ev || ' não saiu: ' || COALESCE(p.det, 'nada');
    -- O que o "Ver o canal" do 30 pergunta: vai agora, pelo WhatsApp, e não volta à fila.
    ASSERT ml.rota_com_fila(p.ev, p.det) = c_zap, ev || ' foi por ' || ml.rota_com_fila(p.ev, p.det)::text;
    ASSERT (SELECT count(*) FROM ml.falhas_a_avisar) = 1, ev || ' entrou duas vezes';
    -- Ninguém respondeu (o n8n parou): volta em 10 minutos, só por e-mail, porque o WhatsApp pode ter saído.
    q := pg_temp.pega('11 minutes'); ASSERT q.ev = ev AND ml.rota_com_fila(q.ev, q.det) = c_mail, ev || ' se perdeu na queda';
    ASSERT ml.falhas_avisadas(q.det) = 1; ASSERT (pg_temp.pega('3 days')).ev IS NULL, ev || ' repetiu depois de confirmado';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes_guardados), ev || ' virou alarme guardado';
  END LOOP;
  -- Com o número fora, vão pelo e-mail de reserva.
  PERFORM pg_temp.limpa(); UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM ml.por_na_fila('lembrete', 'x'); p := pg_temp.pega('20 seconds');
  ASSERT ml.rota_com_fila(p.ev, p.det) = c_mail AND NOT EXISTS (SELECT 1 FROM ml.alarmes_guardados), 'o lembrete com o número fora';
  ASSERT NOT ml.por_na_fila(NULL, NULL) AND NOT ml.por_na_fila('', 'x'), 'a linha vazia entrou';
  -- O lembrete tem hora: passa na frente dos comuns e não espera 1 minuto entre um e outro.
  PERFORM pg_temp.limpa(); PERFORM ml.por_na_fila('reuniao_vencida', 'a'); PERFORM ml.por_na_fila('lembrete', 'b'); PERFORM ml.por_na_fila('lembrete', 'c');
  p := pg_temp.pega('20 seconds'); ASSERT p.ev = 'lembrete', 'o lembrete esperou'; PERFORM ml.falhas_avisadas(p.det);
  p := pg_temp.pega('40 seconds'); ASSERT p.ev = 'lembrete', 'o segundo lembrete esperou'; PERFORM ml.falhas_avisadas(p.det); ASSERT (pg_temp.pega('1 minute')).ev = 'reuniao_vencida', 'o comum se perdeu';

  -- 2. O 52 inteiro: a marca e a fila na mesma gravação; se a gravação cai, nada fica marcado.
  PERFORM pg_temp.limpa(); INSERT INTO ml.lembretes (texto, quando) VALUES ('Pagar o boleto', now() - interval '1 minute');
  BEGIN
    SELECT count(*) FILTER (WHERE ml.por_na_fila('lembrete', x.l->>'texto')) INTO n FROM jsonb_array_elements(ml.lembretes_devidos()) x(l);
    ASSERT n = 1, 'o 52 não pôs na fila'; RAISE EXCEPTION USING ERRCODE = 'P0099';
  EXCEPTION WHEN SQLSTATE 'P0099' THEN NULL; END;
  ASSERT EXISTS (SELECT 1 FROM ml.lembretes WHERE texto = 'Pagar o boleto' AND dado_em IS NULL) AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar), 'a queda deixou o lembrete marcado sem aviso';
  SELECT count(*) FILTER (WHERE ml.por_na_fila('lembrete', x.l->>'texto')) INTO n FROM jsonb_array_elements(ml.lembretes_devidos()) x(l);
  ASSERT n = 1 AND (SELECT count(*) FROM ml.falhas_a_avisar WHERE detalhe = 'Pagar o boleto') = 1, 'o lembrete não voltou';
  SELECT count(*) FILTER (WHERE ml.por_na_fila('lembrete', x.l->>'texto')) INTO n FROM jsonb_array_elements(ml.lembretes_devidos()) x(l); ASSERT n = 0, 'o lembrete saiu duas vezes';

  -- 3. A falha de quem só existe para avisar o Jean avisa o Jean.
  FOREACH w IN ARRAY ARRAY['09 - Sistema - Ler a agenda', '31 - Avisos - Resumo', '52 - Secretária - Lembrar o Jean'] LOOP
    ASSERT ml.efeito_da_falha(w || ' (Erro) no nó Ver o que chegou') = 'aviso' AND ml.efeito_da_falha(w || ' (Erro) no nó Anotar que rodou bem') IS NULL, w || ' falha calado';
    DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; PERFORM ml.registrar_falha(w, 'Ver o que chegou', 'Erro');
    ASSERT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE evento = 'falha' AND detalhe LIKE left(w, 2) || '%'), w || ' só foi ao registro técnico';
  END LOOP;
END
$t$;
ROLLBACK;
