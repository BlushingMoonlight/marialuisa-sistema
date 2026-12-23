-- Teste: a agenda de papel em foto (sql/336; DEC-596; trava 172). Dados inventados.
-- A marca que abre e a de quem já tinha recebido o pedido; a foto, o PDF e a legenda que não ficam no banco; um aviso por leva, pela fila do
-- envio confirmado, só com as quantidades; a resposta que diz que lançou não sai; a promessa que só o aviso à clínica fecha; e nada solto.
BEGIN;
DO $t$
DECLARE
  mp bigint; k bigint[] := '{}'; h text[]; pes bigint[] := '{}'; v bigint; m bigint; l bigint; e bigint; r jsonb; d jsonb; q record; i integer; n integer; t text;
  c_pede constant text := 'Essa parte a gente faz pra você. Me manda aqui as fotos das páginas com as consultas já marcadas de janeiro em diante, que a equipe lança no painel';
  c_so constant text := 'Só deixa pra conectar o WhatsApp depois que elas estiverem lá, assim a assistente não oferece um horário que já é de alguém';
  c_promete constant text := 'Assim que estiver tudo lá, eu te aviso pra gente conectar o WhatsApp';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  mp := ml.missao_permanente('rxsync');
  FOR i IN 1..6 LOOP
    h[i] := encode(sha256(convert_to('agenda336' || i, 'UTF8')), 'hex');
    INSERT INTO ml.pessoas (nome, numero_hmac, tipo, origem, origem_detalhe, base_legal) VALUES ('Pessoa Inventada ' || i, h[i], 'pessoa', 'site', 'Inventado', 'consentimento') RETURNING id INTO v;
    pes := pes || v;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio, pessoa_id)
    VALUES (mp, 'pessoa', 'Pessoa Inventada ' || i, '551193336' || '00' || lpad(i::text, 2, '0'), h[i], 'site', 'Inventado', 'consentimento', 'lead', CASE WHEN i = 6 THEN 'avx' ELSE 'rxsync' END, 2, v) RETURNING id INTO v;
    k := k || v;
  END LOOP;

  -- ---------- O que cada frase diz, com as do caso ----------
  FOREACH t IN ARRAY ARRAY[
    'Te aviso quando der pra conectar',
    'Primeiro a equipe lança, aí a gente conecta',
    'Já passei tudo pra equipe lançar no painel',
    'Pra conectar, você lê o QR code',
    'Seu acesso já está pronto',
    'O passo a passo está no painel, em Ajuda',
    'Assim que estiver tudo lá, eu te aviso pra gente conectar o WhatsApp',
    'Só deixa pra conectar o WhatsApp depois que elas estiverem lá, assim a assistente não oferece um horário que já é de alguém',
    'Recebi as fotos, obrigada! A equipe lança no painel e eu te aviso',
    'Acabei de receber as fotos, obrigada',
    'Acabou de chegar aqui, já passo pra equipe',
    'Acabaram de chegar as fotos das páginas',
    'A equipe ainda não terminou',
    'A equipe ainda não terminou de lançar as consultas',
    'Chegou tudo aqui. A equipe ainda está lançando, só depois a gente conecta o WhatsApp',
    'Recebi tudo certinho',
    'Recebi, está tudo aqui',
    'A equipe está vendo as páginas',
    'As fotos já estão com a equipe',
    'Recebi todas, já passei pra equipe',
    'Você já cadastrou os médicos?',
    'Você já cadastrou as consultas no painel?',
    'Ainda falta a equipe lançar, depois te aviso',
    'Ainda não dá pra conectar, a equipe está com isso',
    'Já estou passando pra equipe',
    'Recebi as páginas, a equipe já está lançando',
    'A equipe vai lançar tudo hoje',
    'Já pedi pra equipe colocar tudo no painel',
    'Vou passar tudo pra equipe e te aviso quando estiver pronto',
    'As fotos já foram pra equipe',
    'Já encaminhei todas as fotos pra equipe'] LOOP
    ASSERT NOT ml.agenda_no_texto(t) && ARRAY['lancou', 'conectar'], 'não segura: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'As consultas foram cadastradas',
    'Já cadastramos seus pacientes',
    'Já colocamos tudo lá',
    'Sua agenda já está atualizada',
    'Pode fazer a conexão do WhatsApp',
    'A equipe já terminou',
    'Já lançamos tudo no painel',
    'Está tudo pronto',
    'As consultas já estão lá',
    'Pode conectar o WhatsApp',
    'Agora é só conectar o WhatsApp da clínica',
    'Recebi! Quando quiser, conecta o WhatsApp',
    'A equipe já lançou',
    'Acabamos de lançar as consultas',
    'Já passamos as consultas pro painel',
    'Lançamento feito, pode conectar',
    'Já dá pra conectar o WhatsApp',
    'Tudo certo com a agenda, já pode conectar',
    'A equipe já terminou de passar tudo',
    'Prontinho, tudo lançado',
    'As páginas já estão todas no sistema',
    'Já tá tudo no painel'] LOOP
    ASSERT ml.agenda_no_texto(t) && ARRAY['lancou', 'conectar'], 'segura: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'Lancei a agenda',
    'lancei a agenda do contato 37',
    'A agenda foi lançada no painel',
    'Terminei de lançar a agenda',
    'Lançamos todas as consultas no painel. Pode conectar o WhatsApp',
    'As consultas de janeiro já estão no painel. Agora é só conectar o WhatsApp',
    'Diga que a agenda já está lançada e que pode conectar.'] LOOP
    ASSERT 'lancou_a_agenda' = ANY (ml.agenda_no_texto(t)), 'confirma: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'Faltou a página do dia 15, pode mandar? Aí a gente já conecta o WhatsApp',
    'Pode conectar o WhatsApp',
    'Lancei metade da agenda',
    'Ainda não lancei a agenda',
    'Lancei a nota fiscal',
    'Mandei a proposta por e-mail',
    'Os médicos e os horários já estão no painel. Pra assistente entrar no ar, só falta conectar o WhatsApp da clínica',
    'Vou lançar a agenda amanhã'] LOOP
    ASSERT NOT 'lancou_a_agenda' = ANY (ml.agenda_no_texto(t)), 'não confirma: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'Essa parte a gente faz pra você. Me manda aqui as fotos das páginas com as consultas já marcadas de janeiro em diante, que a equipe lança no painel',
    'Se tiver consulta de janeiro só no papel, me manda a foto das páginas antes, pra não marcar em cima',
    'Se as consultas do papel forem muitas, é só mandar as fotos das páginas aqui que a equipe lança',
    'Se forem muitas, me manda aqui as fotos das páginas que a gente lança pra você',
    'Depois, quando puder, me manda aqui mesmo as fotos das páginas com as consultas já marcadas, antes de conectar seu WhatsApp no painel',
    'É só fotografar e me mandar',
    'É só fotografar as páginas e me mandar aqui',
    'Pode mandar as fotos da agenda por aqui',
    'Me envia as fotos do caderno',
    'Me encaminha a foto das páginas'] LOOP
    ASSERT 'pede' = ANY (ml.agenda_no_texto(t)), 'pede: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY[
    'Quer que eu te mande um PDF com a apresentação da agenda?',
    'Pode me mandar uma foto do que aparece na agenda?',
    'Quando o paciente manda uma foto, ela responde e a consulta fica na agenda',
    'Então não envie fotos da agenda por aqui',
    'Me manda um print da tela da agenda com o erro',
    'Por enquanto, não precisa mandar fotos da agenda',
    'Combinado. Quando ela te mandar, é só encaminhar aqui que a equipe lança no painel',
    'Me manda uma foto da fachada',
    'Se um paciente me mandar foto da agenda, eu respondo'] LOOP
    ASSERT NOT 'pede' = ANY (ml.agenda_no_texto(t)), 'não pede: ' || t || ' ' || ml.agenda_no_texto(t)::text;
  END LOOP;

  -- ---------- Abre só com o que saiu ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', c_pede, 'texto', 'na_fila') RETURNING id INTO m;
  ASSERT NOT ml.espera_a_agenda(k[1]), 'a mensagem na fila abriu a marca';
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT ml.espera_a_agenda(k[1]), 'o pedido que saiu não abriu a marca';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES
    (k[1], h[1], 'saida', c_so, 'texto', 'enviada', now()), (k[6], h[6], 'saida', 'Me manda as fotos das páginas do papel?', 'texto', 'enviada', now()),
    (k[2], h[2], 'saida', 'Me manda um print da tela da agenda com o erro', 'texto', 'enviada', now()),
    (k[2], h[2], 'saida', 'Isso não está confirmado, então não envie fotos da agenda por aqui', 'texto', 'enviada', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Te mando a foto das páginas da agenda', 'recebida');
  ASSERT ml.espera_a_agenda(k[1]) AND NOT ml.espera_a_agenda(k[2]) AND NOT ml.espera_a_agenda(k[6]), 'abriu para quem não devia, ou fechou com o "só depois"';

  -- ---------- 3. A promessa literal ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', c_promete, 'texto', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = m) = 'na_fila', 'a promessa literal foi segurada';
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  SELECT * INTO q FROM ml.promessas WHERE contato_id = k[1];
  ASSERT q.tipo = 'agenda' AND q.prometido = c_promete AND q.prazo_em = 'infinity' AND q.fechada_em IS NULL, 'a promessa: ' || COALESCE(row_to_json(q)::text, 'nada');
  d := ml.promessas_para_o_projeto(true);
  ASSERT (SELECT x->>'espera' = 'as fotos da agenda' AND NOT x ? 'prazo' AND NOT (x->>'vencida')::boolean FROM jsonb_array_elements(d->'lista') x WHERE (x->>'contato_id')::bigint = k[1]), 'na Ler estado: ' || d::text;

  -- ---------- 1. Chegam as fotos: uma leva, um aviso ----------
  FOR i IN 1..4 LOOP
    r := ml.receber_e_atender(h[1], h[1], false, CASE WHEN i = 2 THEN 'Paciente Beltrana Inventada, 9h, 11 90000-1111' ELSE '' END, 'foto', ARRAY[repeat('a', 64)], '5511933360001', 'x');
    ASSERT r->>'acao' = 'ia' AND (r->>'sem_imagem')::boolean, 'a foto da agenda: ' || r::text;
  END LOOP;
  r := ml.receber_e_atender(h[1], h[1], false, '', 'pdf', '{}', '5511933360001', 'x');
  ASSERT r->>'acao' = 'ia' AND (r->>'sem_imagem')::boolean, 'o PDF da agenda: ' || r::text;
  ASSERT (SELECT array_agg(x.texto ORDER BY x.id) FROM ml.mensagens x WHERE x.contato_id = k[1] AND x.direcao = 'entrada')
    = ARRAY['[1 foto recebida para a agenda, sem abrir]', '[1 foto recebida para a agenda, sem abrir; veio com um texto, que a equipe lê]', '[1 foto recebida para a agenda, sem abrir]',
            '[1 foto recebida para a agenda, sem abrir]', '[1 PDF recebido para a agenda, sem abrir]'], 'o que ficou na conversa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fotos_da_vez), 'a imagem ficou no banco';
  ASSERT ml.avisar_arquivos(now()) = 0, 'avisou com a leva ainda chegando';
  ASSERT ml.avisar_arquivos(now() + interval '46 seconds') = 1, 'não avisou depois da leva';
  ASSERT ml.avisar_arquivos(now() + interval '5 minutes') = 0, 'a mesma leva avisou duas vezes';
  SELECT * INTO q FROM ml.falhas_a_avisar WHERE evento = 'arquivos_recebidos';
  d := q.detalhe::jsonb;
  ASSERT (d->>'fotos')::int = 4 AND (d->>'pdfs')::int = 1 AND (d->>'com_texto')::int = 1 AND (d->>'agenda')::boolean AND (d->>'contato')::bigint = k[1] AND d->>'nome' LIKE 'Pessoa Inventada%', 'o detalhe: ' || d::text;
  ASSERT q.detalhe !~* 'beltrana|90000|9h', 'a legenda foi ao aviso';
  SELECT x.detalhe, x.evento INTO q FROM ml.avisos_da_rodada(now() + interval '1 hour') x;
  ASSERT q.evento = 'arquivos_recebidos' AND q.detalhe LIKE 'juntas [%', 'a fila do envio confirmado: ' || COALESCE(q.evento, 'nada');
  ASSERT (SELECT dito_em IS NULL FROM ml.falhas_a_avisar WHERE evento = 'arquivos_recebidos'), 'contou como dito antes de sair';
  PERFORM ml.falhas_avisadas(q.detalhe);
  ASSERT (SELECT dito_em IS NOT NULL FROM ml.falhas_a_avisar WHERE evento = 'arquivos_recebidos'), 'a confirmação não fechou o aviso';
  -- Mais uma foto depois: outro aviso, com o total.
  PERFORM ml.receber_e_atender(h[1], h[1], false, '', 'foto', '{}', '5511933360001', 'x');
  ASSERT ml.avisar_arquivos(now() + interval '46 seconds') = 1, 'a leva seguinte não avisou';
  ASSERT (SELECT (x.detalhe::jsonb->>'fotos')::int = 1 AND (x.detalhe::jsonb->>'total')::int = 6 FROM ml.falhas_a_avisar x WHERE x.evento = 'arquivos_recebidos' AND x.dito_em IS NULL), 'o total da segunda leva';
  ASSERT (SELECT prazo_em = ml.prazo_da_promessa(now()) FROM ml.promessas WHERE contato_id = k[1]), 'com as fotos, a promessa ganha prazo';
  -- Nenhuma imagem e nenhuma legenda, diga ela o que disser.
  FOREACH t IN ARRAY ARRAY['Apareceu esse erro no painel', 'A tela com a mensagem da Beltrana Inventada', 'código da paciente', 'Seu número está errado'] LOOP
    r := ml.receber_e_atender(h[1], h[1], false, t, 'foto', '{}', '5511933360001', 'x');
    ASSERT r->>'acao' = 'ia' AND (r->>'sem_imagem')::boolean AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k[1] AND texto = t), 'a legenda ou a imagem passou: ' || t;
  END LOOP;
  -- Quem não espera a agenda: a foto como sempre, sem aviso; o documento só avisa.
  r := ml.receber_e_atender(h[2], h[2], false, 'olha isso', 'foto', '{}', '5511933360002', 'x');
  ASSERT r->>'acao' = 'ia' AND NOT r ? 'sem_imagem' AND NOT EXISTS (SELECT 1 FROM ml.arquivos_a_avisar WHERE contato_id = k[2]), 'a foto de quem não espera';
  n := (SELECT count(*) FROM ml.mensagens WHERE contato_id = k[2]);
  r := ml.receber_e_atender(h[2], h[2], false, 'segue', 'documento', '{}', '5511933360002', 'x');
  ASSERT r = '{"acao": "nada"}' AND (SELECT count(*) FROM ml.mensagens WHERE contato_id = k[2]) = n AND (SELECT documentos = 1 AND NOT agenda FROM ml.arquivos_a_avisar WHERE contato_id = k[2]), 'o documento de quem não espera';
  -- De um número de fora e num grupo, nada.
  ASSERT ml.receber_e_atender(repeat('b', 64), repeat('b', 64), false, '', 'pdf', '{}', '5511933360099', 'x') = '{"acao": "nada"}', 'o PDF de fora';
  -- O pedido para sair na legenda vale, e não vira aviso de arquivo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[5], h[5], 'saida', c_pede, 'texto', 'enviada', now());
  PERFORM ml.receber_e_atender(h[5], h[5], false, 'não quero mais receber mensagens', 'foto', '{}', '5511933360005', 'x');
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h[5]) AND NOT ml.espera_a_agenda(k[5]), 'o pedido para sair na legenda';
  PERFORM ml.avisar_arquivos(now() + interval '46 seconds');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.evento = 'arquivos_recebidos' AND (x.detalhe::jsonb->>'contato')::bigint = k[5])
     AND NOT EXISTS (SELECT 1 FROM ml.arquivos_a_avisar), 'avisou de quem pediu para sair, ou a leva ficou';

  -- ---------- 2. Só confirma que recebeu ----------
  FOREACH t IN ARRAY ARRAY['Recebi as fotos, obrigada! A equipe lança no painel e eu te aviso', 'Recebi, obrigada', 'Chegou tudo aqui. A equipe ainda está lançando, só depois a gente conecta o WhatsApp', c_promete] LOOP
    ASSERT NOT ml.agenda_sem_confirmar(k[1], t) AND NOT COALESCE((ml.conferir_resposta_na_saida(k[1], t)->'problemas') ? 'agenda_sem_confirmar', false), 'segurou a confirmação: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Já lançamos tudo no painel', 'Está tudo pronto', 'As consultas já estão lá', 'Pode conectar o WhatsApp', 'Agora é só conectar o WhatsApp da clínica', 'Recebi! Quando quiser, conecta o WhatsApp', 'A equipe já lançou'] LOOP
    ASSERT (ml.conferir_resposta_na_saida(k[1], t)->>'ok')::boolean IS FALSE AND ml.conferir_resposta_na_saida(k[1], t)->'problemas' ? 'agenda_sem_confirmar', 'deixou passar: ' || t;
    ASSERT NOT COALESCE((ml.conferir_resposta_na_saida(k[2], t)->'problemas') ? 'agenda_sem_confirmar', false), 'segurou quem não espera: ' || t;
    -- Por qualquer outro caminho, não entra na fila.
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', t, 'fixa', 'na_fila') RETURNING id INTO m;
    ASSERT (SELECT estado = 'descartada' AND motivo = 'agenda_sem_confirmar' FROM ml.mensagens WHERE id = m), 'entrou na fila: ' || t;
  END LOOP;

  -- A retida por isso: a escalada e o aviso na hora, e a clínica ouve a espera curta, também na prospecção.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[1], h[1], 'entrada', 'Já posso conectar?', 'recebida') RETURNING id INTO m;
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'geral.avisos_de_negocio';
  r := ml.registrar_retida(k[1], m, 'saida_retida', 'agenda_sem_confirmar', 'Já lançamos tudo, pode conectar', 'agenda_sem_confirmar', '');
  d := (r->>'detalhe')::jsonb;
  ASSERT r->>'evento' = 'resposta_retida' AND r->>'espera' <> '' AND (d->>'espera')::boolean AND NOT (d->>'espera_em_2h')::boolean AND d->>'motivo' = 'agenda_sem_confirmar', 'a retida: ' || r::text;
  ASSERT NOT ml.aviso_para_o_resumo('resposta_retida', mp, r->>'detalhe') AND NOT ml.agenda_sem_confirmar(k[1], r->>'espera'), 'a retida foi ao resumo, ou a espera foi segurada';
  UPDATE ml.missoes SET papel = 'prospeccao' WHERE id = mp;
  ASSERT ml.contato_na_prospeccao(k[1]), 'o contato de teste não está na prospecção';
  r := ml.registrar_retida(k[1], m, 'saida_retida', 'agenda_sem_confirmar', 'Já lançamos tudo, pode conectar', 'agenda_sem_confirmar', '');
  ASSERT r->>'espera' <> '' AND NOT ((r->>'detalhe')::jsonb->>'espera_em_2h')::boolean, 'na prospecção, a clínica ficou calada: ' || r::text;
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now() - interval '1 day' WHERE contato_id = k[1];
  -- Soltar a retida por engano, ou dizer só "pode conectar", não confirma.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, liberada_pelo_jean) VALUES (k[1], h[1], 'saida', 'Já lançamos tudo no painel, pode conectar', 'texto', 'na_fila', true) RETURNING id INTO m;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = m) = 'na_fila', 'a que o Jean soltou não saiu';
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT ml.espera_a_agenda(k[1]), 'soltar a retida fechou a marca';

  -- ---------- 3. O que não fecha a promessa ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', 'Recebi, obrigada', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (mp, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k[1], h[1], l, 'saida', 'Feliz Natal pra você e pra equipe', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  FOREACH t IN ARRAY ARRAY['Faltou a página do dia 15, pode mandar? Aí a gente já conecta o WhatsApp', 'Pode conectar o WhatsApp'] LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k[1], h[1], l, 'saida', t, 'texto', 'na_fila') RETURNING id INTO m;
    PERFORM ml.marcar_enviada(m, NULL, NULL);
    ASSERT ml.espera_a_agenda(k[1]) AND (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'agenda'), 'fechou com: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Quem decide é a sócia', 'Falei com ela e resolvi a senha', 'Mandei a proposta por e-mail', 'Ainda não lancei a agenda', 'Lancei metade da agenda'] LOOP
    r := ml.anotar_no_crm(jsonb_build_object('acao', 'nota', 'contato_id', k[1]::text, 'nota', t));
    ASSERT (r->>'ok')::boolean AND NOT r ? 'agenda_confirmada', 'a nota: ' || r::text;
  END LOOP;
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'agenda') AND ml.espera_a_agenda(k[1]), 'fechou com outro assunto';

  -- ---------- O Jean confirma: a trava solta, a promessa espera o aviso à clínica ----------
  r := ml.anotar_no_crm(jsonb_build_object('acao', 'nota', 'contato_id', k[1]::text, 'nota', 'Lancei a agenda do contato 37'));
  ASSERT (r->>'ok')::boolean AND (r->>'agenda_confirmada')::boolean, 'a frase do Jean: ' || r::text;
  ASSERT NOT ml.espera_a_agenda(k[1]) AND NOT ml.agenda_sem_confirmar(k[1], 'Já lançamos tudo, pode conectar o WhatsApp'), 'a trava não soltou';
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'agenda'), 'fechou antes de a clínica saber';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k[1], h[1], l, 'saida', 'As consultas de janeiro já estão no painel. Agora é só conectar o WhatsApp', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT fechada_por = 'recado' FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'agenda'), 'o recado que avisa não fechou';
  -- Pedida de novo: abre outra vez, e a mesma frase do Jean vale de novo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[1], h[1], 'saida', c_pede, 'texto', 'enviada', now());
  ASSERT ml.espera_a_agenda(k[1]) AND (SELECT recebidas = 0 FROM ml.agendas_em_foto WHERE contato_id = k[1]), 'o pedido novo não abriu';
  ASSERT (ml.anotar_no_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', pes[1]::text, 'nota', 'Lancei a agenda do contato 37'))->>'agenda_confirmada')::boolean, 'a mesma frase não valeu de novo';

  -- ---------- Quem já tinha recebido o pedido; e o recado sozinho fecha as duas ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES
    (k[3], h[3], 'saida', c_pede, 'texto', 'enviada', now() - interval '14 hours'), (k[3], h[3], 'saida', c_so, 'texto', 'enviada', now() - interval '14 hours'),
    (k[3], h[3], 'saida', 'Então fico esperando as fotos. Pode mandar aos poucos, no seu tempo', 'texto', 'enviada', now() - interval '13 hours'),
    (k[3], h[3], 'saida', 'Combinado. Quando ela te mandar, é só encaminhar aqui que a equipe lança no painel', 'texto', 'enviada', now() - interval '12 hours'),
    (k[3], h[3], 'saida', c_promete, 'texto', 'enviada', now() - interval '12 hours'),
    (k[4], h[4], 'saida', c_pede, 'texto', 'enviada', now() - interval '5 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em) VALUES (k[4], h[4], l, 'saida', 'Já está tudo no painel, pode conectar o WhatsApp', 'texto', 'enviada', now() - interval '4 days');
  DELETE FROM ml.agendas_em_foto WHERE contato_id IN (k[3], k[4]);
  -- Como o sql/276 a deixou antes deste arquivo: um retorno, já com o prazo.
  UPDATE ml.promessas SET tipo = 'retorno', prazo_em = now() - interval '1 hour' WHERE contato_id = k[3];
  n := (SELECT count(*) FROM ml.falhas_a_avisar) + (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila');
  i := ml.abrir_agendas_pedidas();
  ASSERT i = 1 AND ml.espera_a_agenda(k[3]) AND NOT ml.espera_a_agenda(k[4]), 'a marca de quem já tinha recebido o pedido';
  ASSERT (SELECT count(*) = 1 AND bool_and(tipo = 'agenda' AND prazo_em = 'infinity' AND prometido = c_promete) FROM ml.promessas WHERE contato_id = k[3] AND fechada_em IS NULL), 'a promessa dele';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.arquivos_a_avisar WHERE contato_id = k[3]) AND n = (SELECT count(*) FROM ml.falhas_a_avisar) + (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila'), 'a publicação criou aviso ou mensagem';
  ASSERT ml.abrir_agendas_pedidas() = 0, 'a segunda vez abriu de novo';
  -- O recado do Jean já basta: confirma e avisa de uma vez.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k[3], h[3], l, 'saida', 'Lançamos todas as consultas no painel. Pode conectar o WhatsApp', 'texto', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = m) = 'na_fila', 'o recado do Jean foi segurado';
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT NOT ml.espera_a_agenda(k[3]) AND (SELECT fechada_por = 'recado' FROM ml.promessas WHERE contato_id = k[3] AND tipo = 'agenda'), 'o recado sozinho não fechou as duas';
  ASSERT ml.abrir_agendas_pedidas() = 0 AND NOT ml.espera_a_agenda(k[3]), 'a que fechou reabriu';

  -- A orientação do Jean na escalada também vale: a resposta escrita com ela sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[4], h[4], 'saida', c_pede, 'texto', 'enviada', now());
  ASSERT ml.agenda_sem_confirmar(k[4], 'Pode conectar o WhatsApp'), 'não segurou o k4';
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k[4], 'perguntar', 'excecao', 'liberada', 'Diga que pode conectar depois.', now()) RETURNING id INTO e;
  ASSERT ml.agenda_sem_confirmar(k[4], 'Pode conectar o WhatsApp'), 'a orientação sem dizer que lançou soltou a trava';
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e;
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k[4], 'perguntar', 'excecao', 'liberada', 'Diga que a agenda já está lançada e que pode conectar.', now()) RETURNING id INTO e;
  ASSERT NOT ml.agenda_sem_confirmar(k[4], 'Já lançamos tudo, pode conectar o WhatsApp'), 'a orientação do Jean não valeu';
END $t$;
ROLLBACK;
