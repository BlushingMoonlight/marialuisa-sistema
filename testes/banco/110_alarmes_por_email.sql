-- Teste: o alarme do sistema nunca vai ao WhatsApp do Jean (DEC-300, travas 12 e 83). Com o número dela no ar, com o
-- parar tudo e com o geral.avisos_de_negocio de qualquer jeito, a ia_reserva, a falha e o número caído vão por e-mail;
-- o que vem de uma pessoa (o recado, o lead) segue pelo WhatsApp com o número no ar. Dados inventados.
BEGIN;
DO $t$
DECLARE ev text;
BEGIN
  PERFORM ml.marcar_numero(true);
  FOREACH ev IN ARRAY ARRAY['falha', 'falha_continua', 'falha_voltou', 'comandos_demais', 'ia_claude_falhou', 'ia_reserva',
    'ia_voltou', 'ia_parada', 'ia_destravou', 'teto_do_dia', 'teto_do_mes', 'numero_caiu', 'numero_voltou', 'numero_trocado',
    'troca_falhou', 'fora_do_ar', 'agenda_sem_ler', 'audio_sem_arquivo', 'envio_incerto', 'parecer_nao_saiu'] LOOP
    ASSERT ml.canal_do_aviso(ev) = 'email', format('o alarme %s foi ao WhatsApp com o número no ar', ev);
  END LOOP;
  -- Toda a lista técnica da trava 83 é alarme do sistema.
  FOREACH ev IN ARRAY ARRAY['falha', 'falha_continua', 'falha_voltou', 'ia_claude_falhou', 'ia_reserva', 'ia_voltou',
    'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo'] LOOP
    ASSERT ml.aviso_e_tecnico(ev) AND ml.aviso_do_sistema(ev), format('o técnico %s fora da lista do sistema', ev);
  END LOOP;
  FOREACH ev IN ARRAY ARRAY['recado', 'recado_urgente', 'lembrete', 'lead', 'lead_novo', 'quer_fechar', 'precisa_do_jean',
    'pergunta_ao_jean', 'resumo_dia'] LOOP
    ASSERT ml.canal_do_aviso(ev) = 'whatsapp', format('o aviso %s não foi ao WhatsApp com o número no ar', ev);
  END LOOP;
  -- O parar tudo não muda: o alarme continua no e-mail, o recado continua no WhatsApp.
  PERFORM ml.parar_tudo(true);
  ASSERT ml.canal_do_aviso('ia_reserva') = 'email', 'o parar tudo levou o alarme ao WhatsApp';
  ASSERT ml.canal_do_aviso('recado') = 'whatsapp', 'o parar tudo segurou o recado';
  -- O número fora do ar: tudo por e-mail, como antes.
  PERFORM ml.marcar_numero(false);
  ASSERT ml.canal_do_aviso('recado') = 'email', 'o recado foi ao WhatsApp com o número fora do ar';
  ASSERT ml.canal_do_aviso('ia_reserva') = 'email', 'o alarme saiu do e-mail com o número fora do ar';
  -- O evento vazio ou desconhecido não é alarme: segue o canal de sempre.
  ASSERT ml.canal_do_aviso(NULL) = ml.canal_do_aviso(), 'o evento vazio mudou o canal';
END
$t$;
ROLLBACK;
