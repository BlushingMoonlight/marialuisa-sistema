-- Teste: a falha que pode perder um lead vai ao WhatsApp do Jean e ao e-mail, uma vez por falha aberta e com lembrete
-- (sql/263, DEC-514; a exceção da trava 83). As outras falhas continuam só por e-mail. Dados inventados.
BEGIN;
DO $t$
DECLARE w text; e text; r jsonb; x record; n int; d text;
BEGIN
  PERFORM ml.marcar_numero(true);
  FOREACH w IN ARRAY ARRAY['22 - Conversas - Enviar', '90 - API - Receber eventos', '93 - API - Trabalhar eventos',
    '95 - API - Ficha do site da AVX', '98 - API - Chat do site da AVX'] LOOP
    FOREACH e IN ARRAY ARRAY['falha', 'falha_continua', 'falha_voltou'] LOOP
      ASSERT ml.canal_do_aviso(e, w || ' (NodeOperationError) no nó Um nó') = 'whatsapp' AND ml.aviso_nos_dois(e, w || ' (NodeOperationError)'),
        format('%s do %s fora do WhatsApp', e, w);
    END LOOP;
  END LOOP;
  -- As outras falhas e os outros alarmes não mudam (trava 83). O 92 e o 94 saíram da lista: não deixam lead para trás (DEC-525).
  ASSERT ml.canal_do_aviso('falha', '92 - API - Consultar leads (Erro)') = 'email' AND ml.canal_do_aviso('falha', '94 - API - Avisar a saída (Erro)') = 'email', 'o 92 ou o 94 foi ao WhatsApp';
  ASSERT ml.canal_do_aviso('falha', '91 - API - Receber conhecimento (Erro)') = 'email', 'a falha do 91 foi ao WhatsApp';
  ASSERT ml.canal_do_aviso('falha', '02 - Sistema - Limpeza (Erro) 90 - ') = 'email', 'a falha do 02 foi ao WhatsApp';
  ASSERT ml.canal_do_aviso('ia_reserva', '90 - API - Receber eventos') = 'email', 'outro alarme foi ao WhatsApp';
  ASSERT ml.aviso_nos_dois('troca_modelo', 'troca 3 maria passou 22 de 22') AND NOT ml.aviso_nos_dois(NULL, NULL), 'a troca de modelo mudou';
  -- Com o geral.avisos_de_negocio ligado (como em produção), a resposta inteira do nó "Ver o canal" do 30: a falha da lista
  -- fechada vai ao registro técnico e sai nos dois canais; a outra falha técnica, só por e-mail; a volta fecha o registro.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  FOREACH e IN ARRAY ARRAY['falha', 'falha_continua', 'falha_voltou'] LOOP
    FOREACH w IN ARRAY ARRAY['90 - API - Receber eventos', '12 - Comandos - Pausar missão'] LOOP
      d := w || ' (NodeOperationError) no nó Um nó';
      SELECT ml.canal_do_aviso(e, d) AS canal, ml.aviso_nos_dois(e, d) AS nos_dois, ml.aviso_vai_agora(e, NULL) AS agora, ml.desviar_tecnico(e, d) AS tecnico INTO x;
      ASSERT x.agora AND x.tecnico AND x.nos_dois = (w LIKE '90%') AND x.canal = CASE WHEN w LIKE '90%' THEN 'whatsapp' ELSE 'email' END,
        format('ligado, %s do %s: %s', e, w, x);
    END LOOP;
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'a volta não fechou o registro técnico';
  -- Uma vez por falha aberta, e o lembrete depois de 6 horas, se ela se repetir.
  r := ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', 'NodeOperationError');
  ASSERT (r->>'nova')::boolean, 'a primeira falha não avisou';
  FOR n IN 1..3 LOOP
    ASSERT NOT (ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', 'NodeOperationError')->>'nova')::boolean, 'a falha repetida avisou de novo';
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento LIKE 'falha%'), 'o lembrete saiu antes da hora';
  UPDATE ml.falhas SET primeira_em = now() - interval '6 hours', ultima_em = now() - interval '1 minute' WHERE id = (r->>'id')::bigint;
  SELECT * INTO x FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_continua';
  ASSERT x.detalhe LIKE '90 - API%' AND ml.canal_do_aviso(x.evento, x.detalhe) = 'whatsapp', 'o lembrete não vai ao WhatsApp: ' || COALESCE(x.detalhe, 'nenhum');
  -- Com o número fora do ar, o e-mail.
  PERFORM ml.marcar_numero(false);
  ASSERT ml.canal_do_aviso('falha', '90 - API - Receber eventos (Erro)') = 'email', 'com o número fora, não caiu no e-mail';
END
$t$;
ROLLBACK;
