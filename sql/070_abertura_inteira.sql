-- 070_abertura_inteira.sql — A abertura da prospecção sai inteira, num balão só (DEC-234, substitui a parte da DEC-195
-- que a separava em duas), e a pergunta da abertura que ficou de fora na missão 6 vai na próxima resposta.
--
-- Quem usa: o workflow 22 (a fila, pela ml.fila_para_enviar, que chama a ml.separar_abertura) e o 21 (o "Ler o
--   contexto" lê a ml.pergunta_da_abertura_que_ficou, e o "Montar o pedido" põe a pergunta no pedido à IA).
-- Pode rodar de novo: sim. CREATE OR REPLACE; o UPDATE só pega a mensagem que ainda está "recebida".
-- O que é:
--   - ml.separar_abertura: não separa mais. A abertura com quebra de linha sai como o Jean aprovou, num balão só, com a
--     saudação e a pergunta (como na missão 5). Separada, a pessoa respondia à saudação antes de a pergunta sair, e a
--     pergunta era descartada (ml.parte_pode_sair, "respondeu_a_primeira"): a abertura ficava cortada.
--   - ml.pergunta_da_abertura_que_ficou(contato): o texto da pergunta da abertura que foi descartada porque a pessoa
--     respondeu antes, enquanto nenhuma mensagem dela saiu depois; senão, NULL. O 21 pede à IA que faça essa pergunta,
--     uma vez, como continuação natural, sem cumprimentar nem se apresentar de novo.
--   - A mensagem que ficou sem resposta (o 21 falhou, DEC-234) volta para a espera da IA (sem_resposta_ia): quando o
--     Jean retomar a missão, o 05 manda o 21 responder, como em toda mensagem que esperou. Só a última mensagem de cada
--     contato com a pergunta da abertura descartada e nenhuma saída depois dela; na missão 6, os dois contatos.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A abertura sai inteira (DEC-234): nada é separado. A função fica para a ml.fila_para_enviar, que a chama.
  SELECT false;
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: não separa mais; a abertura da prospecção sai inteira, num balão só, como o Jean aprovou (DEC-234, substitui a abertura em duas da DEC-195).';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;

-- A pergunta da abertura que não saiu: a parte 2 descartada porque a pessoa respondeu à saudação, e nenhuma mensagem
-- dela saiu depois (a primeira resposta que sair já leva a pergunta; depois disso, nunca mais).
CREATE OR REPLACE FUNCTION ml.pergunta_da_abertura_que_ficou(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.texto FROM ml.mensagens p
    JOIN ml.mensagens a ON a.id = p.parte_de AND a.estado = 'enviada' AND a.lote_id IS NOT NULL
  WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.lote_id IS NOT NULL AND NOT p.retorno
    AND p.estado = 'descartada' AND p.motivo = 'respondeu_a_primeira'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida'
                      AND s.estado = 'enviada' AND s.id > p.id)
  ORDER BY p.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) IS 'Workflow 21: a pergunta da abertura descartada porque a pessoa respondeu à saudação, até a primeira mensagem dela sair depois; o 21 pede à IA que a faça uma vez, sem repetir a saudação (DEC-234).';
REVOKE ALL ON FUNCTION ml.pergunta_da_abertura_que_ficou(bigint) FROM PUBLIC;

-- A última mensagem de quem ficou com a abertura cortada e não recebeu resposta volta para a espera da IA: o 05 a manda
-- ao 21 quando a missão estiver em andamento (DEC-145), uma vez por rodada, até 3 tentativas.
UPDATE ml.mensagens m SET estado = 'sem_resposta_ia', tentativas = 0
WHERE m.direcao = 'entrada' AND m.estado = 'recebida'
  AND ml.pergunta_da_abertura_que_ficou(m.contato_id) IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id)
  AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id
                    AND s.estado IN ('na_fila', 'enviada'));
