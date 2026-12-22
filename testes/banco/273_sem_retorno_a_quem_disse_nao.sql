-- Teste: quem disse não, disse que está satisfeito com o que já usa ou que é número errado não tem retorno marcado, em
-- nenhum caminho (sql/273; DEC-524; travas 150 e 157): a etapa do CRM, o relógio depois de uma mensagem nossa, a retomada
-- do site, a despedida da Maria e a limpeza do Merge; o que o Jean marcou e o interesse de novo ficam. Dados inventados.
BEGIN;
DO $t$
DECLARE v text;
BEGIN
  FOREACH v IN ARRAY ARRAY['Estamos satisfeitos com o que usamos', 'Já temos uma IA e estamos muito satisfeitas', 'Utilizamos outro programa para isso e estamos satisfeitos',
      'Boa tarde! Já usamos outro sistema, estamos bem servidos', 'Estou satisfeita com o sistema atual, obrigada', 'Não tenho interesse'] LOOP
    ASSERT ml.disse_sem_interesse(v), 'o não claro não foi visto: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não estamos satisfeitos com o sistema atual', 'Já temos outro sistema mas não estamos satisfeitos', 'Estamos satisfeitos, mas quanto custa?',
      'Já temos sistema', 'Temos secretária', 'Ainda não estou satisfeita, me explica como funciona', 'Estamos satisfeitos com o teste, quero assinar', 'mas e'] LOOP
    ASSERT NOT ml.disse_sem_interesse(v), 'contou como o não claro: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Se um dia quiserem ver outra opção para o WhatsApp, me chama por aqui', 'Se mudar de ideia, é só me chamar'] LOOP
    ASSERT ml.ela_se_despediu(v), 'a despedida não foi vista: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Qualquer coisa me chama', 'Se quiser testar, me chama', 'Se um dia a recepção faltar, quem responde?', 'Se um dia falta a secretária, ela responde'] LOOP
    ASSERT NOT ml.ela_se_despediu(v), 'contou como despedida: ' || v;
  END LOOP;
END
$t$;

DO $t$
DECLARE
  todo jsonb := '{"dias":[1,2,3,4,5,6,7]}'; m bigint; l bigint; lr bigint; i integer; h text[]; k bigint[] := '{}'; r bigint[] := '{}'; v bigint; e bigint; x jsonb; rt bigint; rc bigint;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false, ia_parada = false WHERE id;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, todo, 1, false) RETURNING id INTO m;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'recado', true, now()) RETURNING id INTO lr;
  -- 1: a relação em lead e o contato no "não"; 2: satisfeito, com a IA no "respondeu"; 3: número errado; 4: a despedida
  -- dela; 5: o interessado; 6: o "não atende"; 7: o que o Jean parou; 8 a 11: o de antes do Merge; 12: a mensagem nova.
  FOR i IN 1..12 LOOP
    h[i] := encode(sha256(convert_to('nao273-' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (m, 'empresa', 'Clínica Inventada ' || i, '55119342730' || lpad(i::text, 2, '0'), h[i], 'pesquisa', 'Inventado', 'Inventada', 'contatado', 'rxsync', 4) RETURNING id INTO v;
    k := k || v;
    IF i < 12 THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, criada_em, enviada_em)
      VALUES (v, h[i], l, 'saida', 'Uma abertura inventada.', 'enviada', now() - interval '2 days', now() - interval '2 days');
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (v, h[i], 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '1 day');
      UPDATE ml.contatos SET estado = 'respondeu' WHERE id = v;
      SELECT id INTO v FROM ml.relacoes WHERE contato_id = v AND tipo = 'venda_rxsync';
      r := r || v;
      ASSERT (SELECT retorno_em IS NOT NULL FROM ml.relacoes WHERE id = v), 'o teste não tem o retorno marcado';
    END IF;
  END LOOP;

  -- ---------- 1. O lead no CRM que disse não ----------
  UPDATE ml.relacoes SET etapa = 'lead' WHERE id = r[1];
  v := ml.enfileirar_resposta(k[1], 'Um retorno inventado.', 'texto');
  UPDATE ml.mensagens SET retorno = true WHERE id = v;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k[1];   -- por qualquer caminho, sem a ml.gravar_resposta
  ASSERT (SELECT retornos_parados AND retorno_em IS NULL AND parados_pelo_nao_em IS NOT NULL AND etapa = 'lead' FROM ml.relacoes WHERE id = r[1]), 'o lead que disse não ficou com o retorno';
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = v), 'o retorno que estava na fila sairia';
  -- O relógio depois de uma mensagem nossa: a resposta que se despede, o recado do Jean.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k[1], h[1], 'saida', 'Tudo bem, obrigada.', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, enviada_em) VALUES (k[1], h[1], lr, 'saida', 'Um recado inventado.', 'enviada', now());
  PERFORM ml.ajustar_acompanhamento(r[1]);
  ASSERT (SELECT retorno_em IS NULL FROM ml.relacoes WHERE id = r[1]), 'uma mensagem nossa marcou o retorno de novo';
  -- O Jean manda voltar: a ordem dele vale.
  UPDATE ml.relacoes SET retornos_parados = false WHERE id = r[1];
  PERFORM ml.ajustar_acompanhamento(r[1]);
  ASSERT (SELECT retorno_em IS NOT NULL AND parados_pelo_nao_em IS NULL FROM ml.relacoes WHERE id = r[1]), 'o "voltar retornos" do Jean não voltou';

  -- ---------- 2. Satisfeito com o que já usa, com a IA no "respondeu" ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Já temos uma IA e estamos muito satisfeitas', 'recebida') RETURNING id INTO e;
  x := ml.gravar_resposta(e, k[2], 'Que bom, obrigada por me contar.', '', '', '', 'respondeu');
  ASSERT (x->>'ok')::boolean AND (SELECT estado = 'sem_interesse' FROM ml.contatos WHERE id = k[2])
     AND (SELECT retorno_em IS NULL AND retornos_parados FROM ml.relacoes WHERE id = r[2]), 'a satisfeita ficou com o retorno';
  -- Mostrou interesse depois: o relógio volta.
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k[2];
  ASSERT (SELECT retorno_em IS NOT NULL AND NOT retornos_parados AND parados_pelo_nao_em IS NULL FROM ml.relacoes WHERE id = r[2]), 'o interesse de novo não devolveu os retornos';

  -- ---------- 3. O número errado (a saída) e o "não atende" ----------
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[3], 'rxsync', 'mini_teste.concluido', now() - interval '1 hour', now(), 'ativa', 0, now() + interval '1 day') RETURNING id INTO rt;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[3], 'rxsync', 'whatsapp.caiu', now() - interval '1 hour', now(), 'ativa', 0, now() + interval '1 day') RETURNING id INTO rc;
  PERFORM ml.registrar_saida(h[3], NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE (id = r[3] OR contato_id = k[3]) AND retorno_em IS NOT NULL), 'o número errado ficou com o retorno';
  ASSERT (SELECT estado = 'parada' FROM ml.retomadas WHERE id = rt), 'a retomada do número errado continua';
  UPDATE ml.contatos SET estado = 'nao_atende' WHERE id = k[6];
  ASSERT (SELECT retorno_em IS NULL FROM ml.relacoes WHERE id = r[6]), 'o "não atende" ficou com o retorno';

  -- ---------- 4. A despedida dela ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT k[g], h[g], 'saida', 'Se um dia quiserem ver outra opção, me chama por aqui', 'enviada', now() FROM unnest(ARRAY[4, 5]) g WHERE g = 4;
  ASSERT (SELECT retorno_em IS NULL AND retornos_parados AND etapa = 'conversando' FROM ml.relacoes WHERE id = r[4]), 'a despedida dela seria desdita por um retorno';
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k[5];
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k[5], h[5], 'saida', 'Se um dia quiserem ver outra opção, me chama por aqui', 'enviada', now());
  ASSERT (SELECT retorno_em IS NOT NULL FROM ml.relacoes WHERE id = r[5]), 'a despedida parou os retornos de quem está interessado';

  -- ---------- 5. A retomada do site ----------
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k[5];
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[5], 'rxsync', 'ficha.iniciada', now() - interval '1 hour', now(), 'esperando', 0, now());
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k[5]), 'o evento de antes do "não" abriu a retomada';
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
  VALUES (k[5], 'rxsync', 'ficha.iniciada', now() + interval '1 minute', now(), 'esperando', 0, now());
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k[5]), 'quem começou o cadastro depois do "não" ficou de fora';

  -- ---------- 6. O que o Jean parou continua parado ----------
  UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_jean_em = now() WHERE id = r[7];
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k[7];
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k[7];
  ASSERT (SELECT retornos_parados AND parados_pelo_jean_em IS NOT NULL FROM ml.relacoes WHERE id = r[7]), 'o interesse soltou o que o Jean parou';

  -- ---------- 7. A mensagem nossa a quem já disse não ao negócio, sem relação ainda ----------
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (h[12], 'rxsync', now() + interval '1 month');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, enviada_em) VALUES (k[12], h[12], lr, 'saida', 'Um recado inventado.', 'enviada', now());
  ASSERT (SELECT retorno_em IS NULL AND retornos_parados FROM ml.relacoes WHERE contato_id = k[12]), 'a relação nova de quem disse não nasceu com o retorno';

  -- ---------- 8. O que já estava assim antes do Merge ----------
  ALTER TABLE ml.contatos DISABLE TRIGGER zz_nao_para_os_retornos;
  ALTER TABLE ml.contatos DISABLE TRIGGER crm_etapa;
  ALTER TABLE ml.mensagens DISABLE TRIGGER zz_parar_na_despedida;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id IN (k[8], k[9]);
  UPDATE ml.relacoes SET etapa = 'lead' WHERE id = r[8];
  UPDATE ml.relacoes SET etapa = 'lead', etapa_por = 'jean' WHERE id = r[9];   -- o Jean já o pôs como lead, à mão
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[10], h[10], 'entrada', 'Estamos satisfeitos com o que usamos', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k[11], h[11], 'saida', 'Se um dia mudarem de ideia, é só chamar', 'enviada', now());
  ALTER TABLE ml.contatos ENABLE TRIGGER zz_nao_para_os_retornos;
  ALTER TABLE ml.contatos ENABLE TRIGGER crm_etapa;
  ALTER TABLE ml.mensagens ENABLE TRIGGER zz_parar_na_despedida;
  ASSERT (SELECT count(*) = 4 FROM ml.relacoes WHERE id IN (r[8], r[9], r[10], r[11]) AND retorno_em IS NOT NULL), 'o teste não montou o antes';
  CREATE TEMP TABLE antes273 ON COMMIT DROP AS SELECT r[8] AS lead_dela, r[9] AS lead_do_jean, r[10] AS satisfeita, r[11] AS despedida, k[10] AS contato_satisfeito, (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') AS saidas;
END
$t$;
-- O arquivo de novo, como no Merge.
\i sql/273_sem_retorno_a_quem_disse_nao.sql
DO $t$
DECLARE a record;
BEGIN
  SELECT * INTO a FROM antes273;
  ASSERT (SELECT count(*) = 3 FROM ml.relacoes WHERE id IN (a.lead_dela, a.satisfeita, a.despedida) AND retorno_em IS NULL AND retornos_parados), 'o Merge deixou retorno marcado para quem disse não';
  ASSERT (SELECT etapa = 'lead' FROM ml.relacoes WHERE id = a.lead_dela), 'o Merge rebaixou o lead';
  ASSERT (SELECT retorno_em IS NOT NULL AND NOT retornos_parados FROM ml.relacoes WHERE id = a.lead_do_jean), 'o Merge parou o lead que o Jean marcou';
  ASSERT (SELECT estado = 'sem_interesse' FROM ml.contatos WHERE id = a.contato_satisfeito), 'a satisfeita continua em "respondeu"';
  ASSERT (SELECT count(*) = a.saidas FROM ml.mensagens WHERE direcao = 'saida'), 'o Merge pôs mensagem na fila';
END
$t$;
ROLLBACK;
