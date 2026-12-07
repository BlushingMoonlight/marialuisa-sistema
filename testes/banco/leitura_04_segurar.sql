-- Teste: o ml_leitura (o 18, a "Segurar a conversa") só segura a conversa pela ml.segurar_conversa: não solta, não manda
-- nem muda nada por outro caminho (DEC-323, trava 104). Roda como o ml_leitura. Dados inventados.
DO $t$
BEGIN
  ASSERT ml.segurar_conversa('999999999')->>'motivo' = 'nao_achei', 'o ml_leitura não chegou à segurar_conversa';
  ASSERT ml.segurar_conversa('abc; DELETE FROM ml.contatos')->>'motivo' = 'contato_invalido', 'aceitou um contato que não é número';
  BEGIN PERFORM ml.comando_pausar_missao(1, 'retomar', false, '{}', NULL); ASSERT false, 'o ml_leitura soltou a conversa';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.pausar_contato(1, 'jean'); ASSERT false, 'o ml_leitura pausou por outro caminho';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.enfileirar_resposta(1, 'oi', 'texto'); ASSERT false, 'o ml_leitura pôs mensagem na fila';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.soltar_conversas(1, '{}'); ASSERT false, 'o ml_leitura soltou a conversa por outro caminho';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE ml.contatos SET segurada_em = NULL; ASSERT false, 'o ml_leitura limpou a conversa segurada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE ml.contatos SET pausado_em = NULL; ASSERT false, 'o ml_leitura mudou os contatos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE ml.mensagens SET estado = 'na_fila' WHERE false; ASSERT false, 'o ml_leitura mudou as mensagens';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
