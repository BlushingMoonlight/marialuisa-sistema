-- 392_tentativa_da_conversa_parada.sql — A mensagem que esperava a IA não gasta as 3 tentativas com a conversa pausada ou segurada (DEC-653).
-- Quem usa: o 05 (de hora em hora), pela ml.retomar_sem_resposta_ia.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato e nada liga.
-- O que é: com a conversa pausada ou segurada, o 21 para antes de perguntar à IA. O 05 o chamava assim mesmo, e cada chamada contava. Depois de 3 horas, a
-- mensagem ficava sem tentativa: se a IA falhasse de novo quando a conversa voltasse, ninguém mais a respondia.
-- Função recriada a partir da última versão: retomar_sem_resposta_ia (304).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.retomar_sem_resposta_ia()
RETURNS TABLE (mensagem_id bigint, contato_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  UPDATE ml.mensagens m SET estado = 'recebida'
  WHERE m.estado = 'sem_resposta_ia'
    AND (EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
                   -- com as duas esperando, a de antes fica até a mais nova ter resposta: esta pode ser só uma automática (DEC-557)
                   AND x.estado <> 'sem_resposta_ia' AND NOT ml.tratada_pela_fixa(x.id))
         -- o Jean já respondeu por recado (DEC-544)
         OR ml.jean_ja_respondeu(m.id) = 'saiu'
         -- o contato saiu ou a missão terminou: não há o que responder, e a mensagem sai da espera; a missão pausada
         -- guarda a mensagem para quando voltar (DEC-145)
         OR NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                        WHERE k.id = m.contato_id AND k.estado <> 'saiu'
                          AND ((k.ativo AND mi.estado IN ('em_andamento', 'pausada')) OR m.depois_da_missao)));
  -- Até 3 tentativas por mensagem: o que a IA recusa sempre (a imagem ruim, a recusa) não volta toda hora (DEC-145); a
  -- que passou disso fica para o Jean ver no Projeto.
  RETURN QUERY UPDATE ml.mensagens m SET tentativas = m.tentativas + 1
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.estado = 'sem_resposta_ia' AND k.id = m.contato_id AND m.tentativas < 3
      -- com a conversa pausada ou segurada, o 21 para antes da IA: a tentativa não se gasta, e a mensagem espera (DEC-653)
      AND k.pausado_em IS NULL AND k.segurada_em IS NULL
      -- a mais nova responde pelas duas
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id AND NOT ml.tratada_pela_fixa(x.id))
      -- a que espera o recado do Jean sair não gasta a tentativa (DEC-544)
      AND ml.jean_ja_respondeu(m.id) IS NULL
      -- a de quem voltou depois da missão também (DEC-178), menos com a missão pausada
      AND (mi.estado = 'em_andamento' OR (m.depois_da_missao AND mi.estado <> 'pausada'))
    RETURNING m.id, m.contato_id;
END
$fn$;
