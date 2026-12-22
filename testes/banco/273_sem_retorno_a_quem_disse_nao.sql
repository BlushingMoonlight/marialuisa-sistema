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
  FOREACH v IN ARRAY ARRAY['Qualquer coisa me chama', 'Se quiser testar, me chama', 'Se um dia a recepção faltar, quem responde?', 'Se um dia falta a secretária, ela responde',
      'Combinado, te chamo amanhã. Se mudar de ideia, é só me chamar', 'Volto a falar em janeiro. Se mudarem de ideia, me chamem'] LOOP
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

  -- Quem pediu para ser chamado depois espera o retorno, mesmo com o fecho dela.
  UPDATE ml.relacoes SET retornos_parados = false WHERE id = r[4];
  PERFORM ml.ajustar_acompanhamento(r[4]);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'Me chama amanhã que eu vejo com calma', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k[4], h[4], 'saida', 'Tá bom. Se mudar de ideia, é só me chamar', 'enviada', now());
  ASSERT (SELECT retorno_em IS NOT NULL AND NOT retornos_parados FROM ml.relacoes WHERE id = r[4]), 'a despedida parou o retorno de quem pediu para ser chamado';

  FOREACH x IN ARRAY ARRAY['"Vou falar com meu sócio"', '"Preciso ver isso com a doutora"', '"Vamos pensar melhor e te aviso"']::jsonb[] LOOP
    ASSERT ml.ficou_de_decidir(x #>> '{}'), 'quem ficou de decidir não foi visto: ' || x::text;
  END LOOP;
  FOREACH x IN ARRAY ARRAY['"Até o momento não"', '"Estamos satisfeitos"', '"Não vou falar com ninguém"', '"Obrigada"', '"Quero ver"']::jsonb[] LOOP
    ASSERT NOT ml.ficou_de_decidir(x #>> '{}'), 'contou como quem ficou de decidir: ' || x::text;
  END LOOP;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT k[4], h[4], 'entrada', y, 'recebida' FROM unnest(ARRAY['Oi', 'Certo', 'Vou falar com meu sócio']) y;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (k[4], h[4], 'saida', 'Tá bom. Se mudar de ideia, é só me chamar', 'enviada', now());
  ASSERT (SELECT retorno_em IS NOT NULL AND NOT retornos_parados FROM ml.relacoes WHERE id = r[4]), 'a despedida parou o retorno de quem foi falar com o sócio';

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
-- ---------- 9. O pedido depois do "não", e a volta que a IA ainda não leu ----------
DO $t$
DECLARE m bigint; i integer; h text; k bigint[] := '{}'; r bigint[] := '{}'; v bigint; e bigint; x jsonb; v_dia date := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 20;
BEGIN
  -- O dia útil comum, longe dos dias sem iniciativa (o teste 270 cuida deles).
  SELECT max(id) INTO m FROM ml.missoes WHERE papel = 'prospeccao' AND marca = 'rxsync';
  -- 1: perdido que pede uma data, com o "agora não" da IA; 2: o mesmo, com a IA no "respondeu"; 3: o lead; 4: o perdido do
  -- Jean; 5: volta com interesse; 6: volta que a IA desmente; 7: sem interesse e sem data; 8: só pediu a resposta.
  FOR i IN 1..8 LOOP
    h := encode(sha256(convert_to('nao273b-' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, so_responder)
    VALUES (m, 'empresa', 'Clínica Inventada B' || i, '551193427310' || i, h, 'pesquisa', 'Inventado', 'Inventada', 'contatado', 'rxsync', 4, i = 8) RETURNING id INTO v;
    k := k || v;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (v, h, 'entrada', 'Uma resposta inventada.', 'recebida');
    SELECT id INTO v FROM ml.relacoes WHERE contato_id = v;
    r := r || v;
    IF i = 3 THEN UPDATE ml.relacoes SET etapa = 'lead' WHERE id = v; END IF;
    UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k[i];
    IF i = 4 THEN UPDATE ml.relacoes SET etapa_por = 'jean' WHERE id = v; END IF;
    ASSERT (SELECT retornos_parados AND retorno_em IS NULL AND etapa = CASE WHEN i = 3 THEN 'lead' ELSE 'perdido' END FROM ml.relacoes WHERE id = v), 'o antes do caso ' || i;
  END LOOP;
  FOR i IN 1..4 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
    SELECT id, numero_hmac, 'entrada', 'Me chama em janeiro', 'recebida' FROM ml.contatos WHERE id = k[i] RETURNING id INTO e;
    x := ml.gravar_resposta(e, k[i], 'Combinado, te chamo em janeiro', '', to_char(v_dia, 'YYYY-MM-DD'), '', CASE WHEN i = 2 THEN 'respondeu' ELSE 'agora_nao' END);
    IF i = 2 THEN x := ml.anotar_retorno_pedido(e, k[i], to_char(v_dia, 'YYYY-MM-DD')); END IF;
    ASSERT (x->>'ok')::boolean, 'a resposta do caso ' || i || ': ' || x::text;
  END LOOP;
  FOR i IN 1..3 LOOP
    ASSERT (SELECT etapa = CASE WHEN i = 3 THEN 'lead' ELSE 'agora_nao' END AND motivo_perda IS NULL AND aberta AND NOT retornos_parados AND volta_em = v_dia
              AND retorno_em = (v_dia + time '10:00') AT TIME ZONE 'America/Sao_Paulo' FROM ml.relacoes WHERE id = r[i]),
      'quem disse não e pediu a data (' || i || '): ' || (SELECT row_to_json(y)::text FROM ml.relacoes y WHERE id = r[i]);
    ASSERT (SELECT estado = 'agora_nao' FROM ml.contatos WHERE id = k[i]), 'o contato do caso ' || i;
  END LOOP;
  ASSERT (SELECT etapa = 'perdido' AND etapa_por = 'jean' AND retorno_em IS NULL FROM ml.relacoes WHERE id = r[4]), 'o pedido mexeu no perdido do Jean';
  -- O "não" sem data continua sem retorno, também com o "agora não" da IA.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Agora não', 'recebida' FROM ml.contatos WHERE id = k[7] RETURNING id INTO e;
  PERFORM ml.gravar_resposta(e, k[7], 'Tudo bem, obrigada', '', '', '', 'agora_nao');
  ASSERT (SELECT retorno_em IS NULL FROM ml.relacoes WHERE id = r[7]), 'o "agora não" sem data marcou um retorno';
  -- Quem só pediu a resposta: o pedido guardado e a relação andam juntos.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Me chama em janeiro', 'recebida' FROM ml.contatos WHERE id = k[8] RETURNING id INTO e;
  x := ml.anotar_retorno_pedido(e, k[8], to_char(v_dia, 'YYYY-MM-DD'));
  ASSERT (x->>'ok')::boolean AND ml.retorno_pedido_aberto(k[8]) IS NOT NULL AND (SELECT etapa = 'agora_nao' AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = r[8]), 'o pedido de quem só pediu a resposta: ' || x::text;

  -- A volta com interesse (DEC-523): os retornos só voltam quando a IA confirma.
  FOR i IN 5..6 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Quanto custa?', 'recebida' FROM ml.contatos WHERE id = k[i] RETURNING id INTO e;
    ASSERT (SELECT etapa = 'lead' AND retornos_parados AND retorno_em IS NULL AND antes_da_volta IS NOT NULL FROM ml.relacoes WHERE id = r[i]), 'os retornos voltaram antes de a IA ler';
    PERFORM ml.gravar_resposta(e, k[i], 'Uma resposta inventada.', '', '', '', CASE WHEN i = 5 THEN 'interessado' ELSE 'sem_interesse' END);
  END LOOP;
  ASSERT (SELECT etapa = 'lead' AND NOT retornos_parados AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = r[5]), 'a IA confirmou, e os retornos não voltaram';
  ASSERT (SELECT etapa = 'perdido' AND retornos_parados AND retorno_em IS NULL FROM ml.relacoes WHERE id = r[6]), 'a volta desmentida ficou com o retorno';

  -- "Quero ver agora", de quem tinha pedido uma data: ela sai, no "agora não" (1) e no lead (3).
  FOR i IN 1..3 BY 2 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', 'Pode me mostrar agora', 'recebida' FROM ml.contatos WHERE id = k[i] RETURNING id INTO e;
    PERFORM ml.gravar_resposta(e, k[i], 'Claro, te mostro.', '', '', '', 'interessado');
    ASSERT (SELECT volta_em IS NULL AND retorno_em < now() + interval '10 days' AND NOT retornos_parados FROM ml.relacoes WHERE id = r[i]),
      'a data pedida ficou depois do interesse (' || i || '): ' || (SELECT row_to_json(y)::text FROM ml.relacoes y WHERE id = r[i]);
  END LOOP;

  -- O número é o da assistente da clínica (DEC-531): nem o interesse, nem o pedido de um dia soltam os retornos.
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id IN (k[2], k[5]);
  UPDATE ml.relacoes SET retornos_parados = true, parados_pela_assistente_em = now(), etapa = 'perdido', etapa_por = 'ela', aberta = false WHERE id IN (r[2], r[5]);
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k[5];
  PERFORM ml.parar_pelo_nao(k[5], 'interessado');
  PERFORM ml.reabrir_pelo_pedido(k[2], v_dia);
  ASSERT (SELECT bool_and(retornos_parados AND parados_pela_assistente_em IS NOT NULL AND parados_pelo_nao_em IS NULL) FROM ml.relacoes WHERE id IN (r[2], r[5])),
    'os retornos do número da assistente se soltaram: ' || (SELECT string_agg(row_to_json(y)::text, ' ') FROM ml.relacoes y WHERE id IN (r[2], r[5]));
  ASSERT (SELECT etapa = 'agora_nao' AND volta_em = v_dia FROM ml.relacoes WHERE id = r[2]) AND NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) q WHERE q.relacao_id IN (r[2], r[5]) AND q.acao = 'retorno'),
    'o pedido se perdeu, ou o retorno sairia para a assistente';
END
$t$;

-- ---------- 10. O que veio depois do "não", para a limpeza do Merge ----------
-- 1: o Jean mandou os retornos voltarem depois; 2: ele mandou antes; 3: a despedida a quem pediu para ser chamado; 4: o mini
-- teste de depois do "não"; 5: o de antes.
DO $t$
DECLARE m bigint; i integer; h text; v bigint; rl bigint;
BEGIN
  SELECT max(id) INTO m FROM ml.missoes WHERE papel = 'prospeccao' AND marca = 'rxsync';
  CREATE TEMP TABLE limpa273 (i integer, contato bigint, relacao bigint, retomada bigint) ON COMMIT DROP;
  ALTER TABLE ml.contatos DISABLE TRIGGER zz_nao_para_os_retornos;
  ALTER TABLE ml.contatos DISABLE TRIGGER crm_etapa;
  ALTER TABLE ml.mensagens DISABLE TRIGGER zz_parar_na_despedida;
  FOR i IN 1..5 LOOP
    h := encode(sha256(convert_to('nao273c-' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (m, 'empresa', 'Clínica Inventada C' || i, '551193427320' || i, h, 'pesquisa', 'Inventado', 'Inventada', 'contatado', 'rxsync', 4) RETURNING id INTO v;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (v, h, 'entrada', CASE WHEN i = 3 THEN 'Me chama amanhã' ELSE 'Uma resposta inventada.' END, 'recebida', now() - interval '3 days');
    SELECT id INTO rl FROM ml.relacoes WHERE contato_id = v;
    INSERT INTO limpa273 VALUES (i, v, rl, NULL);
    IF i = 3 THEN
      UPDATE ml.contatos SET estado = 'respondeu' WHERE id = v;
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) VALUES (v, h, 'saida', 'Se mudar de ideia, é só me chamar', 'enviada', now());
    ELSE
      UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = v;
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (h, 'rxsync', now() - interval '2 days' + interval '6 months');
      UPDATE ml.relacoes SET etapa = 'lead' WHERE id = rl;
      PERFORM ml.ajustar_acompanhamento(rl);
    END IF;
    IF i <= 2 THEN
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto, quando)
      SELECT pessoa_id, id, 'jean', 'jean_contou', 'O Jean pediu: os retornos voltam', now() - CASE i WHEN 1 THEN interval '1 day' ELSE interval '5 days' END FROM ml.relacoes WHERE id = rl;
    ELSIF i >= 4 THEN
      INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, passo, proximo_em)
      VALUES (v, 'rxsync', 'mini_teste.concluido', now() - CASE i WHEN 4 THEN interval '1 day' ELSE interval '4 days' END, now(), 'ativa', 0, now() + interval '1 day') RETURNING id INTO rl;
      UPDATE limpa273 l SET retomada = rl WHERE l.contato = v;
    END IF;
  END LOOP;
  ALTER TABLE ml.contatos ENABLE TRIGGER zz_nao_para_os_retornos;
  ALTER TABLE ml.contatos ENABLE TRIGGER crm_etapa;
  ALTER TABLE ml.mensagens ENABLE TRIGGER zz_parar_na_despedida;
  ASSERT (SELECT bool_and(r.retorno_em IS NOT NULL) FROM limpa273 l JOIN ml.relacoes r ON r.id = l.relacao), 'o teste não montou os retornos de antes';
  -- As saídas de agora, com os casos de cima.
  UPDATE antes273 SET saidas = (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida');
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
  ASSERT (SELECT retorno_em IS NOT NULL AND NOT retornos_parados FROM ml.relacoes r JOIN limpa273 l ON l.relacao = r.id WHERE l.i = 1), 'o Merge parou o que o Jean mandou voltar depois do "não"';
  ASSERT (SELECT retorno_em IS NULL AND retornos_parados FROM ml.relacoes r JOIN limpa273 l ON l.relacao = r.id WHERE l.i = 2), 'a ordem de antes do "não" segurou a limpeza';
  ASSERT (SELECT retorno_em IS NOT NULL FROM ml.relacoes r JOIN limpa273 l ON l.relacao = r.id WHERE l.i = 3), 'o Merge parou o retorno de quem pediu para ser chamado';
  ASSERT (SELECT estado = 'ativa' FROM ml.retomadas t JOIN limpa273 l ON l.retomada = t.id WHERE l.i = 4), 'o Merge parou a retomada do mini teste de depois do "não"';
  ASSERT (SELECT estado = 'parada' FROM ml.retomadas t JOIN limpa273 l ON l.retomada = t.id WHERE l.i = 5), 'a retomada de antes do "não" continua';
  ASSERT (SELECT count(*) = a.saidas FROM ml.mensagens WHERE direcao = 'saida'), 'o Merge pôs mensagem na fila';
END
$t$;
ROLLBACK;
