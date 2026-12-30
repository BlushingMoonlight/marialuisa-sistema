-- 175_encerrar_missao_6.sql — A missão 6 (a prospecção dos consultórios de Blumenau) foi teste: encerra, sem mensagem
-- a ninguém (DEC-390, decisão do Jean de 11/12/2026).
-- O que é: encerra a missão 6 pela ml.encerrar_missao (a mesma do comando "encerrar" do workflow 12), sem o
-- agradecimento: a fila dela é descartada e os contatos dela ficam inativos. A mensagem retida, que só sairia com o
-- "pode" do Jean, também é descartada. Só a missão com este número e este objetivo; noutro banco (o de teste), nada muda.
-- Quem usa: ninguém depois do Merge; o resultado aparece na "Ler estado" (a missão 6 encerrada).
-- Apaga dado: não (a missão e as conversas ficam; a fila dela é descartada, com o motivo missao_encerrada).
-- Pode rodar de novo: sim (a missão já encerrada não muda).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM ml.missoes WHERE id = 6 AND papel = 'prospeccao' AND estado <> 'encerrada'
               AND objetivo LIKE 'Prospectar profissionais de saúde que atendem sozinhos em Bl%') THEN
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'missao_encerrada'
    FROM ml.contatos k WHERE m.contato_id = k.id AND k.missao_id = 6 AND m.direcao = 'saida' AND m.estado = 'retida';
    PERFORM ml.encerrar_missao(6, 'encerrar', false, NULL);
  END IF;
END
$do$;
