-- Teste: o resultado da troca de modelo, e do "só testar", fica no registro técnico e na "Ler estado", sem e-mail nem WhatsApp (sql/361, DEC-626; era
-- pelos dois canais, DEC-341; travas 63 e 83). Dados inventados.
BEGIN;
DO $t$
DECLARE d text;
BEGIN
  PERFORM ml.marcar_numero(true);
  FOREACH d IN ARRAY ARRAY['troca 3 maria passou 22 de 22', 'troca 3 maria falhou 21 de 22',
    'troca 3 maria falhou 0 de 22 (ia_sem_resposta)', 'troca 4 revisora passou 2 de 2 teste',
    'troca 4 revisora falhou 1 de 2 teste'] LOOP
    ASSERT ml.rota_com_fila('troca_modelo', d) = '{"canal": "email", "nos_dois": false, "so_registro": true}'::jsonb, format('%s saiu', d);
    ASSERT ml.desviar_tecnico('troca_modelo', d), d; ASSERT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE evento = 'troca_modelo' AND detalhe = d AND resolvido_em IS NULL), format('%s fora do registro', d);
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE evento = 'troca_modelo'), 'a troca entrou na fila do Jean';
  -- Nada mais vai pelos dois canais: a ml.aviso_nos_dois só diz se a falha pode ter deixado alguém para trás.
  ASSERT NOT ml.aviso_nos_dois('troca_modelo', 'troca 3 maria passou 22 de 22') AND NOT ml.aviso_nos_dois('troca_falhou', NULL) AND NOT ml.aviso_nos_dois(NULL, NULL), 'os dois canais';
  ASSERT ml.canal_do_aviso('recado', NULL) = 'whatsapp', 'o recado saiu do WhatsApp';
END
$t$;
ROLLBACK;
