-- 330_fim_da_espera_do_lead_quente.sql — Os restos da espera e da releitura do lead quente, que acabaram na DEC-346 (DEC-587; trava 105).
-- Quem usa: o 22 (ml.reler_quentes e ml.fila_para_enviar) e o 17 (ml.soltar_mensagem).
-- Pode rodar de novo: sim.
-- Apaga dado: não. As colunas reler e reler_desde das mensagens ficam sem uso, com o comentário que diz isso: nenhuma função as lê nem grava.
-- O que é: saem a ml.lead_quente (só um teste a usava), a ml.esperas_das_retidas (devolvia sempre 0, sem quem a chamasse), o laço da releitura na
--   ml.reler_quentes, que nunca achava nada, e o uso das duas colunas. A ml.reler_quentes fica: ela avisa o Jean das perguntas antigas e responde à
--   conversa solta. A ml.esperar_o_lead_quente também fica por enquanto: o 21 só deixa de a chamar na publicação deste PR, depois do SQL. Ela sai
--   no sql/332.
-- Funções recriadas a partir da última versão: reler_quentes (304), conferir_recados_do_jean (328), fila_para_enviar (319), soltar_mensagem (155).
-- Sai de propósito: reler_quentes — o laço da releitura não tinha mais o que reler.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.reler_quentes()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE k ml.contatos; v_jean text; v_lib boolean;
BEGIN
  -- As perguntas que esperam o Jean, num aviso só (DEC-557).
  RETURN QUERY SELECT * FROM ml.perguntas_para_avisar();
  FOR k IN SELECT * FROM ml.contatos x WHERE x.responder_ao_soltar IS NOT NULL AND x.segurada_em IS NULL
             ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    -- O "libera" do Jean que ainda não virou resposta (DEC-551): o "vou confirmar" de antes não conta como resposta, e, com um
    -- recado dele por terminar, a mensagem espera a conferência em vez de se perder.
    v_lib := EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'liberada');
    v_jean := ml.jean_ja_respondeu(k.responder_ao_soltar);
    CONTINUE WHEN v_lib AND v_jean IN ('saindo', 'depois');
    UPDATE ml.contatos SET responder_ao_soltar = NULL, relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = k.id)
    WHERE id = k.id;
    -- A que um recado do Jean respondeu, ou que a conferência dele vai olhar, não volta por aqui (DEC-544).
    IF v_jean IS NULL AND (v_lib OR NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                     AND s.id > k.responder_ao_soltar AND s.estado IN ('na_fila', 'enviada'))) THEN
      -- Os recados que já terminaram contam como conferidos: a mensagem volta à IA por aqui, e não duas vezes (DEC-544).
      UPDATE ml.mensagens x SET baloes_conferidos_em = now()
      WHERE x.contato_id = k.id AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND x.estado <> 'na_fila' AND x.baloes_conferidos_em IS NULL AND ml.situacao_do_recado(x.id) IS NOT NULL;
      -- Com uma automática da empresa por último, o 21 não escreveria a resposta liberada: o Jean é avisado (DEC-551).
      IF v_lib AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'entrada' AND y.id >= k.responder_ao_soltar AND y.automatica IS NOT NULL) THEN
        PERFORM ml.guardar_para_o_jean((SELECT COALESCE(max(y.id), k.responder_ao_soltar) FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'entrada'
          AND y.automatica IS NULL AND NOT ml.tratada_pela_fixa(y.id)), 'automatica');
        CONTINUE;
      END IF;
      RETURN QUERY SELECT k.responder_ao_soltar, 'reescrever'::text, NULL::text, NULL::text, 'conversa_solta'::text,
        k.missao_id, k.id, k.responder_ao_soltar;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.reler_quentes() IS 'Workflow 22, antes da fila: as perguntas que esperam o Jean, num aviso só (DEC-557), e a conversa solta pelo "retomar", que volta ao 21 (DEC-323, DEC-551). O nome é o de antes: a releitura do lead quente saiu (DEC-346, DEC-587).';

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
           -- O lote primeiro (DEC-584): sem ele, a conferência de baixo rodava para cada mensagem que já saiu, a cada 20 segundos.
           WHERE x.lote_id IS NOT NULL AND l.tipo = 'recado' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno AND x.baloes_conferidos_em IS NULL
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
      -- Junto com as outras, num aviso só (DEC-557).
      PERFORM ml.guardar_para_o_jean(e.id, CASE WHEN v_auto THEN 'automatica' ELSE 'velha' END);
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
    CONTINUE WHEN cardinality(v_fila) > 0 AND (v_auto OR NOT v_troca);
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = ANY (v_fila) OR parte_de = ANY (v_fila)) AND estado = 'na_fila';
    -- A que a IA não conseguiu responder antes é respondida por aqui, e o 05 não a chama também.
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = e.id AND estado = 'sem_resposta_ia';
    v_feitas := v_feitas || e.id;
    RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_do_recado'::text, k.missao_id, k.id, e.id;
  END LOOP;
END
$fn$;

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
             -- Nada sai ao contato segurado, menos o recado do Jean (DEC-323).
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
    -- Pode ser a mesma clínica de outro número, que já está mais adiante (DEC-574): na dúvida, não sai, e o Jean decide.
    IF ml.duvida_da_clinica(m.id) THEN v_venda := v_venda || 'duvida_da_clinica'::text; END IF;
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

CREATE OR REPLACE FUNCTION ml.soltar_mensagem(p_missao bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_cab bigint; n integer;
BEGIN
  IF p_mensagem IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id = p_mensagem AND x.direcao = 'saida' AND (p_missao IS NULL OR k.missao_id = p_missao)
  FOR UPDATE OF x;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  v_cab := COALESCE(m.parte_de, m.id);
  -- Quem saiu não recebe, nem com o "pode" (DEC-371): o motivo volta, e o 17 diz em frase de gente. A retida fica.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_bloqueado');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_nao_responder');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = m.contato_id AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_saiu');
  END IF;
  -- Os limites que ficam: o "sou uma pessoa" (DEC-033) e o emoji (trava 6) não saem nem soltos.
  -- A conversa segurada se solta inteira, com o "soltar_conversa".
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND x.motivo = 'segurada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_segurada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_sai_assim');
  END IF;
  -- A conversa andou: o contato escreveu depois da retida, e a resposta nova já leu o que ele disse. A velha não sai
  -- (nada em dobro nem fora de ordem, DEC-346); vira substituída.
  IF m.lote_id IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                     AND e.criada_em > (SELECT c.criada_em FROM ml.mensagens c WHERE c.id = v_cab)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_andou');
  END IF;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, liberada_pelo_jean = true, tentou_em = NULL, enviando_em = NULL,
                          sai_depois_de = NULL
  WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_esta_retida'); END IF;
  RETURN jsonb_build_object('ok', true, 'soltas', n, 'mensagem_id', v_cab, 'contato_id', m.contato_id);
END
$fn$;

DROP FUNCTION IF EXISTS ml.lead_quente(bigint);
DROP FUNCTION IF EXISTS ml.esperas_das_retidas();
-- As duas colunas ficam: apagar dado em produção pede o ok do Jean.
COMMENT ON COLUMN ml.mensagens.reler IS 'Sem uso desde a DEC-587: era a marca da releitura do lead quente, que acabou na DEC-346. Nada lê nem grava; sai só com o ok do Jean.';
COMMENT ON COLUMN ml.mensagens.reler_desde IS 'Sem uso desde a DEC-587: era a mensagem com que a releitura do lead quente comparava. Nada lê nem grava; sai só com o ok do Jean.';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
