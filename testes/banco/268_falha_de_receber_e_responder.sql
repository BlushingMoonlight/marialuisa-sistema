-- Teste: a falha do 20 (receber) e a do 21 (responder) vão ao WhatsApp do Jean e ao e-mail, uma vez por falha aberta e com
-- lembrete, e a chave do registro técnico reconhece qualquer tipo de erro (sql/268, DEC-519; a exceção da trava 83).
-- Dados inventados.
BEGIN;
DO $t$
DECLARE w text; e text; t text; r jsonb; x record; n int;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  -- A lista é fechada: os vizinhos e o número no meio do texto não entram.
  FOREACH t IN ARRAY ARRAY['23 - Conversas - Inventado (Erro)', '2 - Outro (Erro)', '02 - Sistema - Limpeza (Erro) no nó 20 - x', '200 - Outro (Erro)'] LOOP
    ASSERT ml.canal_do_aviso('falha', t) = 'email' AND NOT ml.aviso_nos_dois('falha', t), t || ' foi ao WhatsApp';
  END LOOP;
  ASSERT ml.canal_do_aviso('ia_reserva', '21 - Conversas - Responder') = 'email', 'outro alarme foi ao WhatsApp';

  -- O caminho inteiro, como o 01 e o 30 fazem, com o registro técnico ligado e os tipos de erro do n8n.
  FOREACH w IN ARRAY ARRAY['20 - Conversas - Receber mensagem', '21 - Conversas - Responder', '17 - Comandos - Ordens do Jean (WhatsApp)'] LOOP
    FOREACH t IN ARRAY ARRAY['NodeOperationError', 'NodeApiError:500', 'Erro', 'Error:ECONNRESET', 'timeout'] LOOP
      r := ml.registrar_falha(w, 'Perguntar à IA (06)', t);
      ASSERT (r->>'nova')::boolean, 'a primeira falha não avisou';
      e := w || ' (' || t || ') no nó Perguntar à IA (06)';
      ASSERT ml.canal_do_aviso('falha', e) = CASE WHEN w LIKE '17%' THEN 'email' ELSE 'whatsapp' END AND ml.aviso_nos_dois('falha', e) = (w NOT LIKE '17%'), 'o canal de ' || e;
      -- Desde a DEC-540, a ml.registrar_falha já grava no registro técnico.
      ASSERT EXISTS (SELECT 1 FROM ml.registro_tecnico q WHERE q.chave = ml.chave_da_falha(e) AND q.vezes = 1), 'fora do registro técnico: ' || e;
      -- Sem laço: o 20 e o 21 que falham de novo (também com o eco do próprio aviso ao Jean) só somam.
      FOR n IN 1..5 LOOP
        ASSERT NOT (ml.registrar_falha(w, 'Perguntar à IA (06)', t)->>'nova')::boolean, 'a falha repetida avisou de novo: ' || e;
      END LOOP;
    END LOOP;
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento LIKE 'falha%'), 'o lembrete saiu antes da hora';
  -- O lembrete soma na mesma linha, uma por workflow e tipo, também com parênteses no nome do workflow e do nó.
  UPDATE ml.falhas SET primeira_em = now() - interval '6 hours', ultima_em = now() - interval '1 minute' WHERE resolvida_em IS NULL;
  n := 0;
  FOR x IN SELECT * FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_continua' LOOP
    n := n + 1; PERFORM ml.desviar_tecnico(x.evento, x.detalhe);
    ASSERT ml.canal_do_aviso(x.evento, x.detalhe) = CASE WHEN x.detalhe LIKE '17%' THEN 'email' ELSE 'whatsapp' END, 'o canal do lembrete: ' || x.detalhe;
  END LOOP;
  ASSERT n = 15, 'os lembretes: ' || n;
  ASSERT (SELECT count(*) = 15 AND bool_and(vezes = 2) FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'o lembrete abriu outra linha';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento LIKE 'falha%'), 'dois lembretes seguidos';
  -- A volta fecha só a linha dela, também depois do lembrete.
  UPDATE ml.falhas SET sucessos_seguidos = 3 WHERE resolvida_em IS NULL AND workflow_nome LIKE '17%' AND tipo = 'NodeApiError:500';
  SELECT * INTO x FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou';
  PERFORM ml.desviar_tecnico(x.evento, x.detalhe);
  ASSERT (SELECT count(*) = 14 FROM ml.registro_tecnico WHERE resolvido_em IS NULL)
    AND NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave = 'falha:17 - Comandos - Ordens do Jean (WhatsApp) (NodeApiError:500)'), 'a volta não fechou só a dela';
  -- Com o número dela fora do ar, o e-mail.
  PERFORM ml.marcar_numero(false);
  ASSERT ml.canal_do_aviso('falha', '20 - Conversas - Receber mensagem (Erro)') = 'email', 'com o número fora, não caiu no e-mail';
  ASSERT ml.chave_da_falha('sem formato') = 'falha:sem formato' AND ml.chave_da_falha(NULL) = 'falha:', 'o detalhe fora do formato';
END
$t$;
-- As linhas abertas pela chave antiga, com o próprio sql/268 rodando de novo: a falha ainda aberta fica com uma linha só,
-- na chave certa; a que já voltou se resolve; a linha certa não muda.
DELETE FROM ml.registro_tecnico; DELETE FROM ml.falhas;
SELECT ml.registrar_falha('21 - Conversas - Responder', 'Um nó', 'NodeOperationError');
DELETE FROM ml.registro_tecnico;
INSERT INTO ml.registro_tecnico (chave, evento, detalhe, ultima_em)
SELECT 'falha:' || d, ev, d, now() - q FROM (VALUES
  ('21 - Conversas - Responder (NodeOperationError) no nó Um nó', 'falha', interval '7 hours'),
  ('21 - Conversas - Responder (NodeOperationError) 3 vezes, no nó Um nó', 'falha_continua', interval '1 hour'),
  ('90 - API - Receber eventos (NodeApiError:500) 30 vezes, no nó Um nó', 'falha_continua', interval '1 day'),
  ('22 - Conversas - Enviar (rede)', 'falha', interval '1 day')) v(d, ev, q);
\ir ../../sql/268_falha_de_receber_e_responder.sql
DO $t$
BEGIN
  ASSERT (SELECT array_agg(chave ORDER BY chave) FROM ml.registro_tecnico WHERE resolvido_em IS NULL)
    = ARRAY['falha:21 - Conversas - Responder (NodeOperationError)', 'falha:22 - Conversas - Enviar (rede)'], 'o acerto das linhas antigas';
  ASSERT (SELECT evento = 'falha_continua' FROM ml.registro_tecnico WHERE resolvido_em IS NULL AND chave LIKE 'falha:21%'), 'não ficou a linha mais nova';
END
$t$;
ROLLBACK;
