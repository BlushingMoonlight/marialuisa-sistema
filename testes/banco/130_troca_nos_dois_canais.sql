-- Teste: o resultado da troca de modelo vai pelo WhatsApp do Jean e também por e-mail (sql/129, DEC-341; travas 63 e
-- 83). Com o número dela no ar, a troca e o "só testar", passou ou falhou, têm o canal WhatsApp e o "nos dois" (o 30
-- manda o e-mail depois); com o número fora do ar, só o e-mail. Os outros alarmes continuam só por e-mail. Dados
-- inventados.
BEGIN;
DO $t$
DECLARE d text;
BEGIN
  PERFORM ml.marcar_numero(true);
  FOREACH d IN ARRAY ARRAY['troca 3 maria passou 22 de 22', 'troca 3 maria falhou 21 de 22',
    'troca 3 maria falhou 0 de 22 (ia_sem_resposta)', 'troca 4 supervisora passou 2 de 2 teste',
    'troca 4 supervisora falhou 1 de 2 teste'] LOOP
    ASSERT ml.aviso_nos_dois('troca_modelo', d), format('%s fora dos dois canais', d);
    ASSERT ml.canal_do_aviso('troca_modelo', d) = 'whatsapp', format('%s não foi ao WhatsApp com o número no ar', d);
  END LOOP;
  -- A troca que falhou continua sendo alarme do sistema: o e-mail sai sempre.
  ASSERT ml.aviso_do_sistema('troca_modelo', 'troca 3 maria falhou 21 de 22'), 'a troca que falhou deixou de ser alarme';
  -- Só o resultado da troca: os outros alarmes e avisos não mudam.
  ASSERT NOT ml.aviso_nos_dois('troca_falhou', NULL), 'a troca do número nos dois canais';
  ASSERT NOT ml.aviso_nos_dois('plano', 'plano 7 semana 2 falhou (sem_resposta)'), 'o plano nos dois canais';
  ASSERT NOT ml.aviso_nos_dois('troca_modelo', 'troca 3 maria testando'), 'um detalhe sem resultado nos dois canais';
  ASSERT NOT ml.aviso_nos_dois(NULL, NULL), 'o evento vazio nos dois canais';
  ASSERT ml.canal_do_aviso('ia_reserva', NULL) = 'email', 'o alarme foi ao WhatsApp';
  ASSERT ml.canal_do_aviso('plano', 'plano 7 semana 2 falhou (sem_resposta)') = 'email', 'o plano que falhou foi ao WhatsApp';
  ASSERT ml.canal_do_aviso('recado', NULL) = 'whatsapp', 'o recado saiu do WhatsApp';
  -- Com o número fora do ar, só o e-mail.
  PERFORM ml.marcar_numero(false);
  ASSERT ml.canal_do_aviso('troca_modelo', 'troca 3 maria falhou 21 de 22') = 'email', 'a troca foi ao WhatsApp com o número fora do ar';
  ASSERT ml.canal_do_aviso('troca_modelo', 'troca 3 maria passou 22 de 22') = 'email', 'a troca que passou foi ao WhatsApp com o número fora do ar';
END
$t$;
ROLLBACK;
