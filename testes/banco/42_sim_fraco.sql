-- Teste: o sim fraco (DEC-154). O sim forte confirma nos 15 minutos; o fraco, só se o "Pode?" foi a última mensagem
-- dela ao Jean; depois de outra resposta do 17 ou de um aviso do 30 pelo WhatsApp, ela pergunta de novo e a ordem
-- continua esperando. O aviso por e-mail não conta. A reação de joinha só vale na mensagem do "Pode?" (DEC-155).
-- Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  -- O "Pode?" foi a última: o fraco confirma.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true);
  r := ml.confirmar_ultima_ordem(false);
  ASSERT r->>'ok' = 'true', 'o fraco não confirmou logo depois do Pode: ' || r::text;

  -- Depois do "Pode?", outra resposta do 17: o fraco pergunta de novo, e a ordem continua esperando.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true);
  PERFORM ml.anotar_ao_jean(false);
  r := ml.confirmar_ultima_ordem(false);
  ASSERT r->>'motivo' = 'perguntar_de_novo' AND r->>'comando' = 'desligar_parar_tudo', 'o fraco confirmou depois de outra mensagem: ' || r::text;
  ASSERT (SELECT usada_em IS NULL AND NOT descartada FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1), 'a ordem não ficou esperando';
  -- A pergunta de novo conta como o "Pode?": o fraco agora confirma.
  PERFORM ml.anotar_ao_jean(true);
  ASSERT ml.confirmar_ultima_ordem(false)->>'ok' = 'true', 'o fraco não confirmou depois da pergunta de novo';

  -- Depois do "Pode?", um aviso do 30 pelo WhatsApp: o fraco pergunta de novo; o forte confirma.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true);
  -- (Na transação do teste o relógio não anda: a ordem e o "Pode?" vão para trás.)
  UPDATE ml.ordens_pendentes SET criada_em = now() - interval '2 minutes' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  UPDATE ml.ultima_ao_jean SET em = now() - interval '1 minute';
  INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('recado', 'email', now());
  ASSERT ml.confirmar_ultima_ordem(false)->>'ok' = 'true', 'o aviso por e-mail contou como mensagem no WhatsApp';
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true);
  -- (Na transação do teste o relógio não anda: a ordem e o "Pode?" vão para trás.)
  UPDATE ml.ordens_pendentes SET criada_em = now() - interval '2 minutes' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  UPDATE ml.ultima_ao_jean SET em = now() - interval '1 minute';
  INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('recado', 'whatsapp', now());
  ASSERT ml.confirmar_ultima_ordem(false)->>'motivo' = 'perguntar_de_novo', 'o fraco confirmou depois de um aviso';
  ASSERT ml.confirmar_ultima_ordem(true)->>'ok' = 'true', 'o forte não confirmou';

  -- O "Pode?" de uma ordem de antes não vale para a ordem nova; e sem parâmetro, o sim é forte (o 17 de antes).
  PERFORM ml.anotar_ao_jean(true);
  UPDATE ml.ultima_ao_jean SET em = now() - interval '1 minute';
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  ASSERT ml.confirmar_ultima_ordem(false)->>'motivo' = 'perguntar_de_novo', 'o Pode de antes valeu para a ordem nova';
  ASSERT ml.confirmar_ultima_ordem()->>'ok' = 'true', 'sem parâmetro não confirmou';

  -- A reação de joinha (DEC-155) só vale na mensagem do "Pode?": a outra mensagem, pergunta de novo.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}');
  PERFORM ml.anotar_ao_jean(true, 'ID-DO-PODE');
  r := ml.confirmar_ultima_ordem(false, 'ID-DE-OUTRA');
  ASSERT r->>'motivo' = 'perguntar_de_novo', 'a reação a outra mensagem confirmou: ' || r::text;
  PERFORM ml.anotar_ao_jean(true, 'ID-DA-PERGUNTA');
  ASSERT ml.confirmar_ultima_ordem(false, 'ID-DO-PODE')->>'motivo' = 'perguntar_de_novo', 'a reação ao Pode antigo confirmou';
  ASSERT ml.confirmar_ultima_ordem(false, 'ID-DA-PERGUNTA')->>'ok' = 'true', 'a reação ao Pode não confirmou';
END
$t$;
ROLLBACK;
