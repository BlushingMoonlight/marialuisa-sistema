-- 291_recado_do_jean_responde.sql — O recado do Jean responde ao que a pessoa escreveu antes dele, e a IA não responde por cima
-- (DEC-544, que muda em parte a DEC-271; trava 159).
-- Quem usa: o 22 (ml.fila_para_enviar), o 21 (ml.contexto_da_resposta), o 05 (ml.retomar_sem_resposta_ia), o 17
--   (ml.confirmar_ultima_ordem) e o 10 (ml.criar_missao_pelo_comando).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só marca como conferidos os recados de antes do Merge, para nenhum acordar agora.
-- O que é:
--   1. O recado guarda até quando o Jean tinha visto a conversa (ml.lotes.visto_ate): no WhatsApp, a hora da ordem, e não a do
--      "pode"; no Projeto, sem essa hora, 2 minutos antes de o recado entrar; à mão pelo aparelho, a própria hora.
--   2. A mensagem até essa hora conta como respondida: o 21 não a responde, e a resposta da IA que ainda estava na fila sai dela.
--   3. Quando o recado termina (saiu, falhou ou ficou preso 2 horas), a ml.conferir_recados_do_jean olha a última mensagem da pessoa: se
--      nenhum recado dele a respondeu, chama a IA uma vez, com o recado já na conversa. Com vários recados, vale o último conferido.
--   4. Enquanto a IA não pode escrever (a conversa segurada ou pausada, a missão pausada), a conferência espera, sem perder nada.
--   5. A mensagem de mais de 24 horas, ou com uma automática depois dela, não é respondida sozinha: o Jean é avisado. O recado preso é retido, com o aviso.
--   6. A ordem do Jean para a IA responder (o "libera") passa. A abertura com resposta automática (DEC-515) não muda.
--   7. Nunca duas respostas: a releitura do 22 (ml.reler_quentes) deixa para a conferência a mensagem que ela vai olhar; e, para
--      qualquer caso que ninguém pensou, a ml.gravar_resposta não grava a segunda resposta da IA à mesma mensagem.
--   A tabela de casos está na DEC-544, e é o teste.
-- Funções recriadas a partir da última versão: fila_para_enviar (270), contexto_da_resposta (052), retomar_sem_resposta_ia (050),
--   confirmar_ultima_ordem (256), criar_missao_pelo_comando (266), aviso_da_retida (279), reler_quentes (120), gravar_resposta (272) e quem_responde (147).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que aconteceu com o recado do Jean ----------
ALTER TABLE ml.lotes ADD COLUMN IF NOT EXISTS visto_ate timestamptz;
COMMENT ON COLUMN ml.lotes.visto_ate IS 'No recado do Jean pelo WhatsApp, a hora da ordem (ml.ordens_pendentes.criada_em): o que chegou depois dela, ele não tinha visto ao ditar. Vazio nos outros caminhos (DEC-544).';

CREATE OR REPLACE FUNCTION ml.situacao_do_recado(p_recado bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O recado do Jean, pela regra da trava 159: nem a correção que a Maria escreveu, nem a confirmação ou a recusa de um horário.
  SELECT CASE
      WHEN EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = o.id OR p.parte_de = o.id)
                     AND (p.estado = 'descartada' OR (p.estado = 'retida' AND p.motivo IS DISTINCT FROM 'envio_incerto'))) THEN 'falhou'
      WHEN EXISTS (SELECT 1 FROM ml.mensagens p WHERE (p.id = o.id OR p.parte_de = o.id) AND p.estado = 'na_fila') THEN 'saindo'
      ELSE 'saiu' END
  FROM ml.mensagens o JOIN ml.lotes l ON l.id = o.lote_id
  WHERE o.id = p_recado AND o.direcao = 'saida' AND o.parte_de IS NULL AND NOT o.retorno AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado
    AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)
    AND NOT EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = l.id OR rs.lote_recusa_id = l.id);
$fn$;
COMMENT ON FUNCTION ml.situacao_do_recado(bigint) IS 'O recado do Jean inteiro, com os balões: saiu, saindo ou falhou (algum balão não saiu); vazio se não é recado dele. O envio incerto conta como saiu: pode ter saído, e o Jean é avisado (DEC-544).';
REVOKE ALL ON FUNCTION ml.situacao_do_recado(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_conversa(p_contato bigint, p_outro bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_contato = p_outro OR EXISTS (SELECT 1 FROM ml.contatos a JOIN ml.contatos b ON b.numero_hmac = a.numero_hmac AND b.marca = a.marca
                                        WHERE a.id = p_contato AND b.id = p_outro);
$fn$;
COMMENT ON FUNCTION ml.mesma_conversa(bigint, bigint) IS 'Os dois contatos são o mesmo número na mesma marca, em qualquer missão (como na trava 159; DEC-544).';
REVOKE ALL ON FUNCTION ml.mesma_conversa(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.jean_ja_respondeu(p_entrada bigint, p_fora bigint DEFAULT NULL)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Vale até quando o Jean tinha visto a conversa, e não a hora do "pode" nem a do balão: o que chegou depois, ele não viu.
  -- A ordem das letras é a que vale: "saiu" vence "saindo", que vence "depois".
  SELECT max(CASE WHEN s.id > e.id AND e.criada_em <= COALESCE(s.visto_ate, s.criada_em - CASE WHEN s.motivo = 'do_aparelho' THEN interval '0' ELSE interval '2 minutes' END)
                       AND s.situacao <> 'falhou' THEN s.situacao
                  -- Também o que falhou, até a conferência: só ela chama a IA, uma vez.
                  -- E os balões por conferir, também para a mensagem que chegou depois deles: seguram o 21, e a conferência a devolve.
                  WHEN s.baloes_conferidos_em IS NULL AND (s.id > e.id OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = s.id)) THEN 'depois' END)
  FROM ml.mensagens e CROSS JOIN LATERAL (
    SELECT o.id, o.criada_em, o.motivo, o.baloes_conferidos_em, l.visto_ate, ml.situacao_do_recado(o.id) AS situacao
    FROM ml.contatos ke JOIN ml.contatos kr ON kr.id = ke.id OR (kr.numero_hmac = ke.numero_hmac AND kr.marca = ke.marca)
         JOIN ml.mensagens o ON o.contato_id = kr.id AND o.direcao = 'saida' AND o.lote_id IS NOT NULL AND o.parte_de IS NULL
                            AND o.id IS DISTINCT FROM p_fora
         JOIN ml.lotes l ON l.id = o.lote_id
    WHERE ke.id = e.contato_id
      -- O Jean mandou a IA responder depois do recado (o "libera", com ou sem orientação, já usado ou não): a ordem dele vale.
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = e.contato_id AND x.estado IN ('liberada', 'usada')
                        AND x.liberada_em >= o.criada_em AND x.liberada_em >= e.criada_em)) s
  WHERE e.id = p_entrada AND e.direcao = 'entrada' AND s.situacao IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.jean_ja_respondeu(bigint, bigint) IS 'A mensagem da pessoa e o recado do Jean que veio depois dela: saiu (respondida), saindo (o recado está na fila), depois (ele não a tinha visto, ou o recado falhou, e a conferência ainda não olhou) ou vazio (nenhum, já conferido, ou o Jean mandou a IA responder). O p_fora deixa um recado de fora da conta (DEC-544, trava 159).';
REVOKE ALL ON FUNCTION ml.jean_ja_respondeu(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resposta_da_ia(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND m.direcao = 'saida' AND m.lote_id IS NULL AND m.tipo = 'texto'
                   AND m.parte_de IS NULL AND NOT m.retorno AND m.iniciativa IS NULL AND m.chamada_em IS NULL
                   -- O que o Jean soltou e o que leva as palavras dele também são dele.
                   AND NOT m.liberada_pelo_jean AND NOT m.palavras_do_jean
                   -- A que ela escreveu, ou soltou, pela ordem do Jean numa escalada (o "libera"): a escalada é gasta na mesma gravação.
                   AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = m.contato_id AND x.estado = 'usada'
                                     AND x.liberada_em IS NOT NULL AND x.usada_em = m.criada_em));
$fn$;
COMMENT ON FUNCTION ml.resposta_da_ia(bigint) IS 'A resposta que a IA escreveu a quem escreveu: nem lote, retorno, iniciativa, chat do site, resposta fixa ou o que é do Jean (DEC-544).';
REVOKE ALL ON FUNCTION ml.resposta_da_ia(bigint) FROM PUBLIC;

-- Os recados de antes deste arquivo ficam como estavam (os em balões que saíram seguem a conferência de sempre).
UPDATE ml.mensagens x SET baloes_conferidos_em = now()
WHERE x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.baloes_conferidos_em IS NULL AND x.estado <> 'na_fila'
  AND x.criada_em < now() - interval '1 minute'
  AND (ml.situacao_do_recado(x.id) = 'falhou'
       OR (ml.situacao_do_recado(x.id) = 'saiu' AND (x.criada_em < now() - interval '1 day' OR NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id))));

-- ---------- 1b. A conferência do recado, uma vez, quando ele termina ----------
CREATE OR REPLACE FUNCTION ml.ia_pode_escrever(p_entrada bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
         OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
         OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'nao'
    -- O "libera" de agora há pouco, ainda não usado: a IA está escrevendo pela ordem do Jean. Passados 5 minutos, ela falhou, e a
    -- conferência segue, com a orientação dele.
    WHEN k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR mi.estado = 'pausada'
         OR EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada' AND x.liberada_em > now() - interval '5 minutes') THEN 'espera'
    WHEN e.depois_da_missao OR (mi.estado = 'em_andamento' AND k.ativo) THEN 'sim'
    WHEN mi.estado = 'encerrada' OR NOT k.ativo THEN 'nao'
    ELSE 'espera' END
  FROM ml.mensagens e JOIN ml.contatos k ON k.id = e.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE e.id = p_entrada;
$fn$;
COMMENT ON FUNCTION ml.ia_pode_escrever(bigint) IS 'O 21 responderia a esta mensagem agora: sim, espera (a conversa segurada ou pausada, a missão pausada, o "libera" em curso) ou nao (saiu, bloqueado, missão encerrada) (DEC-544).';
REVOKE ALL ON FUNCTION ml.ia_pode_escrever(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_recados_do_jean()
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE h ml.mensagens; e ml.mensagens; k ml.contatos; v_preso boolean; v_troca boolean; v_auto boolean; v_fila bigint[]; v_pode text; v_feitas bigint[] := '{}';
BEGIN
  -- 1 minuto depois de escrito, para a resposta que a IA já estava escrevendo chegar à fila.
  FOR h IN SELECT x.* FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
           WHERE l.tipo = 'recado' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno AND x.baloes_conferidos_em IS NULL
             AND x.criada_em < now() - interval '1 minute' AND ml.situacao_do_recado(x.id) IS NOT NULL
             AND ((x.estado <> 'na_fila' AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila'))
                  -- O preso: a fila tentou de novo depois de 2 horas, e ele não saiu nem está saindo. Com tudo parado, ele só espera.
                  OR (x.estado = 'na_fila' AND x.tentou_em > x.criada_em + interval '2 hours' AND x.tentou_em <> 'infinity'::timestamptz
                      AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes')))
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    v_preso := h.estado = 'na_fila';
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A última mensagem da pessoa, fora a que a resposta fixa atendeu e a automática.
    SELECT x.* INTO e FROM ml.mensagens x WHERE x.direcao = 'entrada' AND ml.mesma_conversa(x.contato_id, h.contato_id)
      AND NOT ml.tratada_pela_fixa(x.id) AND x.automatica IS NULL ORDER BY x.id DESC LIMIT 1;
    CONTINUE WHEN NOT FOUND OR e.id = ANY (v_feitas);
    -- A que chegou depois do recado de um balão só é do 21, que não esperou por ele.
    CONTINUE WHEN e.id > h.id AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id);
    -- Um recado que o Jean escreveu depois de ver a mensagem a respondeu; e, com outro recado ainda por conferir, é ele que decide.
    CONTINUE WHEN ml.jean_ja_respondeu(e.id, CASE WHEN v_preso THEN h.id END) IS NOT NULL;
    -- As respostas que a IA escreveu e que ainda não começaram a sair.
    v_fila := ARRAY(SELECT x.id FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.id > e.id AND x.estado = 'na_fila' AND ml.resposta_da_ia(x.id)
                      AND x.tentou_em IS DISTINCT FROM 'infinity'::timestamptz AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes'));
    -- Já respondida: a resposta dela que saiu, está saindo, ou é do Jean (a que ele soltou, as palavras dele), e a correção.
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'saida' AND x.id > e.id
                            AND (x.estado IN ('na_fila', 'enviada') OR (x.estado = 'retida' AND x.motivo = 'envio_incerto')) AND x.tipo <> 'fixa' AND NOT x.retorno AND x.iniciativa IS NULL
                            AND CASE WHEN x.lote_id IS NULL THEN NOT COALESCE(x.parte_de, x.id) = ANY (v_fila)
                                     ELSE EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = x.lote_id) END);
    v_pode := ml.ia_pode_escrever(e.id);
    CONTINUE WHEN v_pode = 'nao';
    IF v_pode = 'espera' THEN
      UPDATE ml.mensagens SET baloes_conferidos_em = NULL WHERE id = h.id;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = e.contato_id;
    -- Com uma automática depois da pergunta, o 21 não escreve outra resposta (ele só responde à mais nova).
    v_auto := EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = e.contato_id AND x.direcao = 'entrada' AND x.id > e.id AND x.automatica IS NOT NULL);
    -- Nesse caso, ou com mais de 24 horas, e sem resposta escrita, ninguém fica calado: o Jean é avisado e decide.
    IF cardinality(v_fila) = 0 AND (v_auto OR e.criada_em < now() - interval '24 hours') THEN
      RETURN QUERY SELECT h.id, 'conferir_resposta'::text, NULL::text, NULL::text,
        'a última mensagem de ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ' ficou sem resposta, e o seu recado não respondeu a ela',
        k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    -- O recado preso não sai mais por cima da resposta: fica retido, e o Jean é avisado, com o "pode".
    IF v_preso THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = CASE WHEN id = h.id THEN 'recado_preso' ELSE 'parte_retida' END
      WHERE (id = h.id OR parte_de = h.id) AND estado = 'na_fila';
      RETURN QUERY SELECT h.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(h.id, 'recado_preso'),
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, NULL::bigint;
    END IF;
    -- A resposta que ela já tinha na fila foi escrita sem ler o recado: se algo dele saiu, ela dá lugar a outra; se nada
    -- saiu, ou se o 21 não escreveria outra, ela vale.
    v_troca := EXISTS (SELECT 1 FROM ml.mensagens o JOIN ml.mensagens p ON p.id = o.id OR p.parte_de = o.id
                       WHERE o.id > e.id AND o.parte_de IS NULL AND ml.mesma_conversa(o.contato_id, e.contato_id)
                         AND (p.estado = 'enviada' OR (p.estado = 'retida' AND p.motivo = 'envio_incerto')) AND ml.situacao_do_recado(o.id) IS NOT NULL);
    IF cardinality(v_fila) > 0 AND (v_auto OR NOT v_troca) THEN
      UPDATE ml.mensagens SET reler = false WHERE id = ANY (v_fila) OR parte_de = ANY (v_fila);
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
    -- A que a IA não conseguiu responder antes é respondida por aqui, e o 05 não a chama também.
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = e.id AND estado = 'sem_resposta_ia';
    v_feitas := v_feitas || e.id;
    RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_do_recado'::text, k.missao_id, k.id, e.id;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_recados_do_jean() IS 'O 22, pela ml.fila_para_enviar: cada recado do Jean é conferido uma vez quando termina, e a última mensagem da pessoa que nenhum recado dele respondeu vai à IA (DEC-544, trava 159; a tabela de casos na DEC).';
REVOKE ALL ON FUNCTION ml.conferir_recados_do_jean() FROM PUBLIC;

-- ---------- 2. A fila (o 22) ----------
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
  v_jean boolean;
  v_saiu text;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  -- Os recados do Jean têm a conferência deles (DEC-544).
  RETURN QUERY SELECT * FROM ml.conferir_recados_do_jean();
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             -- A abertura em que só chegou resposta automática também o segurou (DEC-515).
             AND (EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
                  OR ml.abertura_com_automatica(x.contato_id) = x.id)
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
             AND ml.situacao_do_recado(x.id) IS NULL                               -- os do Jean, a conferência de cima
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL);
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             -- A resposta ao lead quente que ainda vai ser relida não sai por aqui (DEC-324): a ml.reler_quentes, que
             -- roda antes, solta ou tira; e nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND NOT x.reler
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    -- A resposta da IA que ainda não começou a sair, quando o Jean escreveu um recado depois da mensagem que ela responde (DEC-544):
    -- espera o recado; se ele saiu, ela sai da fila, com as partes dela; se ele não saiu, ela segue. A que responde ao que o Jean não
    -- tinha visto também espera: a ml.conferir_recados_do_jean a troca pela que lê o recado.
    IF ml.resposta_da_ia(m.id) THEN
      v_saiu := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                        AND e.id < m.id AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
      IF v_saiu = 'saiu' THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu' WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      END IF;
      CONTINUE WHEN v_saiu IS NOT NULL;
    END IF;
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- A saudação do começo segue a hora do envio (DEC-515): a abertura escrita de manhã que sai à tarde diz "boa tarde".
    -- O recado do Jean, o que ele soltou e a resposta com as palavras dele (trava 127) saem como ele escreveu.
    -- A abertura que ele soltou é texto do roteiro, não dele: também segue a hora (DEC-521).
    IF (NOT v_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'primeiro'))
       AND NOT m.palavras_do_jean AND m.parte_de IS NULL AND m.tipo = 'texto' THEN
      v_texto := ml.saudacao_da_hora(m.texto, now());
      IF v_texto IS DISTINCT FROM m.texto THEN
        UPDATE ml.mensagens SET texto = v_texto, texto_aprovado = CASE WHEN m.lote_id IS NULL THEN texto_aprovado ELSE COALESCE(texto_aprovado, m.texto) END
        WHERE id = m.id;
        m.texto := v_texto;
      END IF;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

-- ---------- 3. O 21, por qualquer caminho ----------
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
  v_depois boolean := false;
  v_acomp  boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    -- O Jean escreveu um recado depois desta mensagem (DEC-544): ele já respondeu, está respondendo, ou não a tinha visto, e a fila
    -- chama o 21 quando o recado sair. Se ele não sair, a fila devolve a mensagem.
    IF ml.jean_ja_respondeu(m.id) IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'jean_respondeu'); END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    v_depois := m.depois_da_missao;
    -- O acompanhamento aberto (DEC-184): a conversa segue como na missão, com o manual dela.
    v_acomp := v_depois AND ml.acompanhamento_aberto(k.id) IS NOT NULL;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178) responde fora dela: a conversa é a da missão, e as regras do 21 são outras.
  IF k.estado = 'saiu' OR (NOT v_depois AND (NOT k.ativo OR mi.estado <> 'em_andamento')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  -- Na secretária, quem chegou por indicação para a AVX ou o RXSync (DEC-141): o manual de vendas e o do negócio.
  ELSIF mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || k.negocio_interesse), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- Depois da missão (DEC-178): se ela já respondeu uma vez a quem voltou, a próxima só passa ao Jean.
    'depois_da_missao', v_depois AND NOT v_acomp,
    'ja_respondeu_depois', v_depois AND NOT v_acomp AND ml.ja_respondeu_depois(k.id),
    -- O acompanhamento depois da missão (DEC-184): ela conversa como na missão, até um fim.
    'acompanhamento', v_acomp,
    'missao_encerrada', mi.estado = 'encerrada',
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    -- O negócio de quem chegou por indicação (avx ou rxsync, um valor fixo) vai no contato (DEC-141).
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    -- Quem volta (DEC-140): na secretária, as conversas anteriores deste número noutras missões, nos 6 meses de guarda
    -- (ml.historico_do_numero). Texto de terceiro, como a conversa.
    'antes', CASE WHEN mi.papel = 'secretaria' THEN ml.historico_do_numero(k.numero_hmac, k.id) END,
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

-- ---------- 4. A mensagem que ficou sem resposta da IA (o 05) ----------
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
                   AND NOT ml.tratada_pela_fixa(x.id))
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
      -- a que espera o recado do Jean sair não gasta a tentativa (DEC-544)
      AND ml.jean_ja_respondeu(m.id) IS NULL
      -- a de quem voltou depois da missão também (DEC-178), menos com a missão pausada
      AND (mi.estado = 'em_andamento' OR (m.depois_da_missao AND mi.estado <> 'pausada'))
    RETURNING m.id, m.contato_id;
END
$fn$;

-- ---------- 5. A hora da ordem, do 17 ao recado ----------
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem(p_forte boolean DEFAULT true, p_reacao_a text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida', 'comando', o.comando);
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  -- O texto que vai a público (DEC-507): qualquer sim só vale se o texto mostrado foi a última mensagem dela ao Jean.
  -- Depois de outra mensagem (o áudio que ela não entendeu, uma recusa, um aviso), a ordem cai, e ela mostra de novo.
  IF o.comando = 'publicar_resposta_oficial' AND NOT ml.pode_foi_a_ultima(o.criada_em) THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'mostrar_de_novo', 'resposta_id', o.campos->'resposta_id');
  END IF;
  -- O esquecer não tem volta: só o sim forte escrito ("pode", "manda", "sim", "confirmo") o confirma; o sim fraco e o
  -- joinha, digitado ou como reação, nunca, nem logo depois do "Pode?". Ela pede o "pode", e a ordem continua esperando
  -- (DEC-171).
  IF o.comando = 'esquecer' AND (NOT COALESCE(p_forte, true) OR p_reacao_a IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'so_sim_forte');
  END IF;
  -- O sim fraco ("ok", "beleza", "certo", "show", o joinha) só confirma se o "Pode?" desta ordem foi a última mensagem
  -- dela ao Jean; senão ela pergunta de novo, e a ordem continua esperando (DEC-154, DEC-155).
  -- A reação de joinha só vale na própria mensagem do "Pode?" (DEC-155): a outra mensagem, ela pergunta de novo.
  IF (NOT COALESCE(p_forte, true) AND NOT ml.pode_foi_a_ultima(o.criada_em))
     OR (p_reacao_a IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.msg_id = p_reacao_a)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  -- A missão e o recado levam a hora da ordem (DEC-544): o que chegou entre ela e o "pode", o Jean não tinha visto.
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos',
    CASE WHEN o.comando = 'criar_missao' AND jsonb_typeof(o.campos->'briefing') = 'object'
         THEN jsonb_set(o.campos, '{briefing,ordem_em}', to_jsonb(o.criada_em)) ELSE o.campos END);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.criar_missao_pelo_comando(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_msg text := p_mensagem; v_br jsonb; v_ordem text := p_briefing->>'ordem_em'; v_b text; v_marca text; v_aj jsonb; v_id text; v_antes bigint;
        v_alvos bigint[]; v_perguntou boolean; v_escreveu boolean;
BEGIN
  -- A hora da ordem (DEC-544) vai só ao recado, no fim: o briefing segue sem ela.
  p_briefing := p_briefing - 'ordem_em'; v_br := p_briefing;
  v_b := p_briefing->'roteiro'->>'abertura_b';
  IF ml.se_apresenta_como_ia(p_mensagem) OR ml.se_apresenta_como_ia(v_b) OR ml.declara_ser_ia(p_mensagem) OR ml.declara_ser_ia(v_b) THEN
    -- A marca: a do negócio, a que o texto cita, a do contato ou a da missão de origem.
    v_marca := CASE
      WHEN lower(btrim(p_briefing->>'negocio')) IN ('rxsync', 'avx') THEN lower(btrim(p_briefing->>'negocio'))
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mrxsync\M' THEN 'rxsync'
      WHEN concat_ws(' ', p_mensagem, v_b) ~* '\mavx\M' THEN 'avx' END;
    -- Quem recebe, pelo número no banco, pelo número de telefone ou, no recado pelo nome, por todos com esse nome (na dúvida,
    -- basta um ter perguntado).
    IF jsonb_typeof(p_contatos) = 'array' THEN
      v_alvos := ARRAY(SELECT DISTINCT k.id FROM jsonb_array_elements(p_contatos) c JOIN ml.contatos k ON
          k.id = CASE WHEN c->>'contato_id' ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
          OR k.numero_hmac = NULLIF(c->>'numero_hmac', '')
          OR (COALESCE(c->>'contato_id', '') = '' AND COALESCE(c->>'numero_hmac', '') = '' AND length(btrim(COALESCE(c->>'nome', ''))) >= 2
              AND ' ' || ml.simplificar(k.nome) || ' ' LIKE '% ' || replace(replace(ml.simplificar(btrim(c->>'nome')), '%', ''), '_', '') || ' %')
        WHERE jsonb_typeof(c) = 'object');
      v_id := p_contatos->0->>'contato_id';
      IF v_marca IS NULL AND v_id ~ '^[0-9]{1,18}$' THEN v_marca := ml.marca_do_contato(v_id::bigint); END IF;
    END IF;
    IF v_marca IS NULL AND p_briefing->>'origem' ~ '^[0-9]{1,18}$' THEN
      SELECT mi.marca INTO v_marca FROM ml.missoes mi WHERE mi.id = (p_briefing->>'origem')::bigint;
    END IF;
    v_perguntou := EXISTS (SELECT 1 FROM unnest(COALESCE(v_alvos, '{}')) a WHERE ml.perguntou_se_e_ia(a));
    IF v_marca IN ('rxsync', 'avx') AND NOT v_perguntou THEN
      v_escreveu := EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = ANY (COALESCE(v_alvos, '{}')) AND m.direcao = 'entrada');
      v_msg := ml.consertar_apresentacao(p_mensagem, v_marca);
      IF ml.se_apresenta_como_ia(v_b) THEN
        v_b := ml.consertar_apresentacao(v_b, v_marca);
        v_br := jsonb_set(p_briefing, '{roteiro,abertura_b}', to_jsonb(v_b));
      END IF;
      IF EXISTS (SELECT 1 FROM unnest(ARRAY[v_msg, v_b]) t
                 WHERE CASE WHEN ml.declara_ser_ia(t) THEN NOT v_escreveu ELSE ml.se_apresenta_como_ia(t) END) THEN
        RETURN ml.recusar_comando('criar_missao', NULL, 'apresenta_como_ia')
          || jsonb_build_object('explicacao', 'a mensagem apresenta a Maria como assistente virtual sem ninguém ter perguntado; escreva "Aqui é a Maria, da ' || CASE v_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END || '" e fale do produto noutra frase');
      END IF;
      IF v_msg IS DISTINCT FROM p_mensagem OR v_br IS DISTINCT FROM p_briefing THEN
        v_aj := jsonb_build_array(jsonb_build_object('motivo', 'apresentacao_ajustada',
                  'explicacao', 'tirei o "assistente virtual" da apresentação da Maria, e o resto da mensagem ficou como veio'));
      END IF;
    END IF;
  END IF;
  v_antes := (SELECT max(id) FROM ml.comandos);
  r := ml.comando_criar_missao(v_br, p_contatos, v_msg);
  IF (r->>'ok')::boolean IS TRUE AND r->>'lote_id' IS NOT NULL AND v_ordem ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]{8,15}[+-][0-9:]{2,5}$' THEN
    -- O "pode" vale 15 minutos: uma hora de fora disso não conta.
    UPDATE ml.lotes SET visto_ate = v_ordem::timestamptz
    WHERE id = (r->>'lote_id')::bigint AND tipo = 'recado' AND v_ordem::timestamptz BETWEEN now() - interval '1 hour' AND now();
  END IF;
  IF v_aj IS NOT NULL AND (r->>'ok')::boolean IS TRUE THEN
    -- No comando feito, para a "Ler estado" e o 17 dizerem (a transação só vê o dela).
    UPDATE ml.comandos c SET recusas = COALESCE(c.recusas, '[]'::jsonb) || v_aj
    WHERE c.id = (SELECT max(x.id) FROM ml.comandos x WHERE x.comando = 'criar_missao' AND x.feito AND x.id > COALESCE(v_antes, 0) AND x.quando = now());
    r := r || jsonb_build_object('ajustes', v_aj, 'mensagem_que_sai', v_msg);
  END IF;
  RETURN r;
END
$fn$;

-- ---------- 6. O aviso do recado preso ----------
CREATE OR REPLACE FUNCTION ml.aviso_da_retida(p_mensagem bigint, p_motivo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; k ml.contatos; v_cab bigint; v_txt text; v_msg text; v_resp text := ''; v_pode boolean := false;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND THEN RETURN p_motivo; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  v_cab := COALESCE(m.parte_de, m.id);
  SELECT string_agg(x.texto, ' / ' ORDER BY x.id) INTO v_msg FROM ml.mensagens x WHERE x.id = v_cab OR x.parte_de = v_cab;
  -- O motivo em palavras de gente (DEC-346).
  v_txt := CASE p_motivo
    WHEN 'preco_fora_da_tabela' THEN 'porque citava um preço que não está na tabela nem no que você disse'
    WHEN 'desconto' THEN 'porque oferecia um desconto ou uma condição que você não disse'
    WHEN 'valor_na_avx' THEN 'porque dizia um valor da AVX'
    WHEN 'comissao_por_escrito' THEN 'porque falava de comissão por escrito'
    WHEN 'claim_proibido' THEN 'porque tinha uma frase que a marca não diz'
    WHEN 'promessa_de_resultado' THEN 'porque prometia um resultado com número'
    WHEN 'numero_sem_fonte' THEN 'porque citava um número sem fonte'
    WHEN 'fechar_ou_pagar' THEN 'porque falava de fechar ou de pagamento'
    WHEN 'se_diz_humana' THEN 'porque dizia que eu sou uma pessoa, e isso eu não digo'
    WHEN 'emoji' THEN 'porque tinha emoji'
    WHEN 'dado_do_jean' THEN 'porque tinha um dado seu'
    WHEN 'cnpj_ou_cpf' THEN 'porque tinha um CPF ou um CNPJ'
    WHEN 'cita_o_jean' THEN 'porque citava o seu nome numa conversa da marca'
    WHEN 'marcador' THEN 'porque tinha um campo por preencher'
    WHEN 'link_fora_do_arquivo' THEN 'porque tinha um link que não está no conhecimento'
    WHEN 'outra_marca' THEN 'porque falava de outra marca'
    WHEN 'nome_fora_do_dado' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'nome_fora_do_em_nome_de' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'data_fora_do_dado' THEN 'porque tinha uma data que não confere'
    WHEN 'apresentacao_repetida' THEN 'porque eu me apresentaria duas vezes'
    WHEN 'resposta_velha' THEN 'porque era o resto de uma resposta antiga'
    WHEN 'iniciativa_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'chamada_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'recado_preso' THEN 'porque o seu recado ficou 2 horas sem conseguir sair, e eu vou responder à pessoa enquanto isso'
    WHEN 'situacao_desmente' THEN 'porque falava da situação da clínica, e a RXSync não confirma isso agora'
    ELSE 'porque a conferência segurou (' || COALESCE(p_motivo, 'sem motivo') || ')' END;
  -- O recado do Jean que ficou retido não responde à pessoa: a conferência a devolve à IA (DEC-544).
  IF p_motivo <> 'recado_preso' AND ml.situacao_do_recado(v_cab) IS NOT NULL THEN
    v_resp := '. Se a pessoa estiver esperando uma resposta, eu respondo a ela enquanto isso';
  END IF;
  -- O "pode" solta o que pode sair: não o "sou uma pessoa" nem o emoji (os limites ficam), nem o que já ficou velho.
  IF NOT ml.nao_se_solta(p_motivo)
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo))
     AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida') THEN
    v_pode := ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('missao_id', k.missao_id::text, 'mensagem_id', v_cab::text));
  END IF;
  RETURN 'para ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ', ' || v_txt
    || '. A mensagem era esta, ' || COALESCE(ml.texto_do_aviso(v_msg, 300), '(vazia)') || v_resp
    || CASE WHEN v_pode THEN '. Se puder sair assim, me responda pode'
            WHEN ml.nao_se_solta(p_motivo) THEN '. Essa não sai assim'
            ELSE '. Pelo Projeto, ela sai com o comando de pausa, a ação soltar_mensagem, mensagem ' || v_cab END;
END
$fn$;

-- ---------- 7. Nunca duas respostas ----------
CREATE OR REPLACE FUNCTION ml.reler_quentes()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; k ml.contatos; v_andou boolean; v_entrada bigint; v_jean text;
BEGIN
  FOR k IN SELECT * FROM ml.contatos x WHERE x.responder_ao_soltar IS NOT NULL AND x.segurada_em IS NULL
             ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    UPDATE ml.contatos SET responder_ao_soltar = NULL, relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = k.id)
    WHERE id = k.id;
    -- A que um recado do Jean respondeu, ou que a conferência dele vai olhar, não volta por aqui (DEC-544).
    IF ml.jean_ja_respondeu(k.responder_ao_soltar) IS NULL AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                     AND s.id > k.responder_ao_soltar AND s.estado IN ('na_fila', 'enviada')) THEN
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      RETURN QUERY SELECT k.responder_ao_soltar, 'reescrever'::text, NULL::text, NULL::text, 'conversa_solta'::text,
        k.missao_id, k.id, k.responder_ao_soltar;
    END IF;
  END LOOP;
  FOR m IN SELECT * FROM ml.mensagens x WHERE x.reler AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now()) ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    IF m.lote_id IS NOT NULL THEN
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Com um recado do Jean depois da mensagem dela (DEC-544): respondida, esta sai da fila; por conferir, a conferência decide.
    v_jean := ml.jean_ja_respondeu((SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                      AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL));
    IF v_jean = 'saiu' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'jean_respondeu', reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
    CONTINUE WHEN v_jean IS NOT NULL;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada';
    v_andou := EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                         AND e.id > COALESCE(m.reler_desde, m.id))
            OR EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.lotes l ON l.id = s.lote_id
                       WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND l.tipo = 'recado' AND l.liberado
                         AND s.id > GREATEST(COALESCE(m.reler_desde, m.id), COALESCE(k.relido_ate, 0))
                         AND s.estado IN ('na_fila', 'enviada'));
    IF v_andou THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'conversa_andou', reler = false
      WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      -- O recado até aqui já vai estar no pedido novo: não conta de novo (senão, o 21 reescreveria sem fim).
      UPDATE ml.contatos SET relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = m.contato_id)
      WHERE id = m.contato_id;
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      IF v_entrada IS NOT NULL THEN
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, 'conversa_andou'::text,
          k.missao_id, m.contato_id, v_entrada;
      END IF;
    ELSE
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.ia_ja_respondeu(p_entrada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Uma resposta depois desta mensagem, que o 21 só escreve à mais nova. Não contam os balões dela, o retorno, a iniciativa (os
  -- textos aprovados), o chat do site, a resposta fixa, a frase do roteiro da retida nem o que ela escreveu antes de um "libera" (o
  -- "vou confirmar com a equipe"): a resposta que o Jean liberou nunca se perde por causa dele. As palavras do Jean contam, e o envio
  -- incerto também: pode ter saído, e o Jean já é avisado (DEC-525).
  SELECT EXISTS (SELECT 1 FROM ml.mensagens e JOIN ml.mensagens s ON s.contato_id = e.contato_id AND s.id > e.id
                 WHERE e.id = p_entrada AND (s.estado IN ('na_fila', 'enviada') OR (s.estado = 'retida' AND s.motivo = 'envio_incerto')) AND s.direcao = 'saida' AND s.lote_id IS NULL AND s.tipo = 'texto'
                   AND s.parte_de IS NULL AND NOT s.retorno AND s.iniciativa IS NULL AND s.chamada_em IS NULL
                   AND NOT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas f WHERE f.mensagem_id = s.id)
                   AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = e.contato_id
                                     AND (x.estado = 'liberada' OR (x.estado = 'usada' AND x.liberada_em > s.criada_em))));
$fn$;
COMMENT ON FUNCTION ml.ia_ja_respondeu(bigint) IS 'A IA já respondeu a esta mensagem, e a resposta está na fila, saiu ou pode ter saído; o que ela escreveu antes de um "libera" do Jean não conta (DEC-544).';
REVOKE ALL ON FUNCTION ml.ia_ja_respondeu(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text, p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
  v_acomp  jsonb;
  v_nao    boolean := false;
  v_claro  boolean := false;
  v_precisa boolean := false;
  v_repetida boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem trouxe uma necessidade concreta não vira perdido (DEC-523, trava 156): o "sem interesse" da IA vale como pergunta
  -- ao Jean, e a relação fica em lead. O "não" claro da pessoa não passa na ml.necessidade_aberta.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND p_estado = 'sem_interesse' AND ml.e_contato_de_venda(k.id)
     AND ml.necessidade_aberta(k.id, p_mensagem) IS NOT NULL THEN
    p_estado := 'precisa_do_jean';
    v_precisa := true;
  END IF;
  -- Nunca duas respostas à mesma mensagem (DEC-544): se a IA já respondeu a ela, a segunda não entra. A trocada já saiu da fila antes; a
  -- ordem do Jean (o "libera") passa. Se a recusada pedia o Jean, só o texto cai: o estado e o aviso seguem.
  IF p_mensagem IS NOT NULL AND v_texto IS NOT NULL AND ml.ia_ja_respondeu(p_mensagem) THEN
    IF COALESCE(p_estado, '') NOT IN ('precisa_do_jean', 'quer_fechar', 'lead') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_respondida'); END IF;
    v_texto := NULL;
    v_repetida := true;
  END IF;
  -- Depois do "não tenho interesse" (DEC-515, trava 150): ela agradece e para, sem outra pergunta. Vale quando a IA marca,
  -- quando a pessoa acabou de dizer com clareza e enquanto o contato estiver em "sem interesse": aí ela responde ao que a
  -- pessoa perguntar, sem perguntar de volta, e o contato não volta a "respondeu". O interesse de novo e o recado do Jean
  -- depois do "não" devolvem a conversa de sempre.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND COALESCE(p_estado, '') NOT IN ('interessado', 'lead') THEN
    v_nao := k.estado = 'sem_interesse' AND NOT ml.recado_depois_do_nao(k.id);
    -- O que a pessoa escreveu desde a última mensagem que saiu, até a que está sendo respondida: o "não" vale se depois dele
    -- só veio cortesia ("Não tenho interesse", "Obrigada").
    v_claro := mi.papel = 'prospeccao' AND EXISTS (
      SELECT 1 FROM (SELECT string_agg(e.texto, '. ') OVER (ORDER BY e.id ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS sobra
                     FROM ml.mensagens e
                     WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <= p_mensagem
                       AND (e.id = p_mensagem OR e.criada_em > COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o
                              WHERE o.contato_id = k.id AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz))) y
      WHERE ml.disse_sem_interesse(y.sobra));
    IF v_nao OR v_claro OR p_estado = 'sem_interesse' THEN v_texto := ml.sem_pergunta_no_nao(v_texto); END IF;
    -- O "não" claro com a IA no "respondeu" (ou sem estado) vale como o "sem interesse" dela: o estado, os 6 meses e os
    -- retornos parados. O que ela marcar além disso (agora não, precisa do Jean, quer fechar) continua valendo.
    IF v_claro AND COALESCE(p_estado, '') IN ('', 'respondeu') THEN p_estado := 'sem_interesse';
    ELSIF v_nao AND p_estado = 'respondeu' THEN p_estado := NULL; END IF;
  END IF;
  -- Quem volta depois da missão (DEC-178): só a resposta curta e, se a pessoa trouxe algo novo, o aviso ao Jean. Nada
  -- de preço, estado, recado nem ficha: a missão acabou.
  IF mi.id IS NOT NULL AND p_mensagem IS NOT NULL AND k.estado <> 'saiu'
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = k.id AND e.direcao = 'entrada' AND e.depois_da_missao) THEN
    -- O acompanhamento aberto, ou quem volta mostrando interesse num negócio, segue como na missão (DEC-184).
    IF ml.acompanhamento_aberto(k.id) IS NOT NULL
       OR (p_estado IN ('interessado', 'lead') AND COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(k.id)), false)) THEN
      v_acomp := ml.gravar_acompanhamento(p_mensagem, k.id, v_texto, p_prazo, p_estado);
      IF (v_acomp->>'ok')::boolean THEN
        PERFORM ml.parar_pelo_nao(k.id, p_estado);
        IF v_precisa THEN PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead'); END IF;
        PERFORM ml.fechar_volta(k.id, p_estado);
        IF v_acomp->>'aviso' IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_acomp := v_acomp || jsonb_build_object('aviso', 'lead'); END IF;
      END IF;
      RETURN v_acomp;
    END IF;
    RETURN ml.gravar_depois_da_missao(p_mensagem, k.id, v_texto, p_estado);
  END IF;
  IF mi.id IS NULL OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  -- Na prospecção, o prazo é a data do "agora não" (DEC-189), e não vai aos campos; o preço e as condições, sim.
  IF mi.papel = 'prospeccao' THEN v_prazo := NULL; END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean', 'agora_nao'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse', 'agora_nao'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  -- O "agora não" com a data que a pessoa deu (DEC-189): ela volta na data.
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' AND p_estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
  -- O "não" para os retornos também de quem já era lead no CRM, e o interesse de novo os devolve (DEC-515).
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' THEN PERFORM ml.parar_pelo_nao(k.id, p_estado); END IF;
  -- O contato que espera o Jean e mostra interesse de novo: o estado dele fica, e a relação perdida por ela volta a lead.
  IF p_mensagem IS NOT NULL AND ml.e_contato_de_venda(k.id)
     AND (v_precisa OR (p_estado IN ('interessado', 'lead') AND ml.perdida_por_ela(k.id))) THEN
    PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead');
  END IF;
  -- A IA leu a mensagem de quem voltou: o "sem interesse" desfaz a volta, sem aviso; o interesse confirma.
  IF p_mensagem IS NOT NULL THEN PERFORM ml.fechar_volta(k.id, p_estado); END IF;
  IF p_mensagem IS NOT NULL AND v_aviso IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_aviso := 'lead'; END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  -- Sem o "ok", o material, a reserva e a resposta fixa da repetida não entram; o aviso vai.
  IF v_repetida THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_respondida', 'missao_id', mi.id, 'aviso', v_aviso); END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.quem_responde(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; n ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mensagem_invalida'); END IF;
  -- Os balões de um envio ainda saindo (DEC-271): a resposta espera o último; a fila chama o 21 depois dele.
  IF ml.baloes_saindo(m.contato_id) THEN RETURN jsonb_build_object('responder', false, 'motivo', 'baloes_saindo'); END IF;
  -- O áudio que chegou antes e ainda está na transcrição (DEC-357): esta execução não responde; a do áudio, quando a
  -- linha dele entrar, responde por tudo, lendo a conversa inteira. A mensagem fica sem resposta da IA, e o 05 a pega
  -- se o áudio nunca entrar (a ml.retomar_sem_resposta_ia a solta quando chega uma mais nova). Vale por 3 minutos.
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = m.contato_id AND k.audio_chegou_em > now() - interval '3 minutes') THEN
    UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = m.id AND estado = 'recebida';
    RETURN jsonb_build_object('responder', false, 'motivo', 'audio_na_transcricao');
  END IF;
  -- A mais nova que a IA responde: a que recebeu a resposta fixa (a saída, o "é IA?", o fechar) já foi atendida, e não
  -- tira a vez da anterior (DEC-145).
  SELECT * INTO n FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND NOT ml.tratada_pela_fixa(x.id) ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova'); END IF;
  -- A IA já respondeu a ela (DEC-544): esta execução para aqui, antes de o 21 tirar da fila o resto da resposta que está saindo.
  IF ml.ia_ja_respondeu(n.id) THEN RETURN jsonb_build_object('responder', false, 'motivo', 'ja_respondida'); END IF;
  IF n.id = m.id THEN
    IF m.tipo <> 'foto' AND EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                AND f.tipo = 'foto' AND f.id < m.id AND f.criada_em >= m.criada_em - interval '6 seconds'
                AND NOT ml.tratada_pela_fixa(f.id)) THEN
      RETURN jsonb_build_object('responder', false, 'motivo', 'a_foto_responde');
    END IF;
    RETURN jsonb_build_object('responder', true, 'mensagem_id', m.id, 'com_imagem', m.tipo = 'foto');
  END IF;
  IF m.tipo = 'foto' AND n.criada_em <= m.criada_em + interval '6 seconds'
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                       AND f.tipo = 'foto' AND f.id > m.id) THEN
    RETURN jsonb_build_object('responder', true, 'mensagem_id', n.id, 'com_imagem', true);
  END IF;
  RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova');
END
$fn$;
