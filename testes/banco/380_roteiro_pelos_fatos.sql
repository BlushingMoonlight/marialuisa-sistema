-- Teste do sql/380 (DEC-636; trava 143): os dois roteiros da RXSync ganham a versão com marcador a partir da mais nova do banco, com a missão aberta junto
-- e nada na fila; a IA lê o fato publicado, na resposta e no retorno; a frase que sai sem a IA não sai sem o fato. Pessoas e fatos inventados; as
-- objeções são as do sql/265.
BEGIN;
CREATE TEMP TABLE t380 (k text PRIMARY KEY, v bigint, t text) ON COMMIT DROP;
INSERT INTO t380 (k, t) VALUES ('antes', $a$Como conduzir. A pessoa respondeu qualquer coisa, a próxima mensagem já diz o que é, o que resolve e oferece o teste de 7 dias. Nada de repetir a pergunta nem de fazer pergunta de diagnóstico antes de explicar. No máximo uma pergunta, só a que leva ao próximo passo.
O que é isso, como funciona. Uma assistente virtual da RXSync que responde o WhatsApp do consultório enquanto a pessoa atende, à noite e nos picos, passa valor e horário, marca na agenda e encaminha à equipe do consultório o que for clínico. Oferecer o teste.
Qual site. É o rxsync.com.br, e o teste começa em https://rxsync.com.br/contratar.html
Quanto custa. O Essencial é R$ 299 por mês, sem fidelidade, depois de 7 dias grátis sem cartão. Oferecer o teste.
Como fica a agenda. A agenda da RXSync vem em todos os planos, e a assistente marca nela. Só o Reservio conecta direto com a assistente. Do Google Agenda, do Outlook ou do Calendário do Mac dá para trazer a agenda por um arquivo, sem ligar a conta. Com outro sistema que tenha página de agendamento, ela manda ao paciente o link da própria clínica.
Já uso outro sistema. Não precisa trocar. Dizer como a assistente trabalha com ele, pelo que está em agenda. Se já usa outra assistente de WhatsApp, dizer que dá para comparar nos 7 dias grátis, sem falar mal da outra.
Já tenho secretária. A assistente não tira o lugar dela, cuida do que chega fora do horário e quando a recepção está ocupada, e a recepção acompanha tudo e assume qualquer conversa quando quiser.
É robô? Se a pergunta é sobre a assistente, é uma assistente virtual, uma IA, que se apresenta assim ao paciente e passa para a equipe o que for clínico. Se é sobre quem escreve, dizer que é uma assistente virtual, uma IA, da RXSync, e seguir.
Não tenho tempo. A Maria ajuda a configurar por ali mesmo. Quem prefere receber tudo pronto tem a implantação completa, opcional, R$ 999 uma vez só.
Manda informação. Dizer o que é e o que resolve em duas frases e mandar o link https://rxsync.com.br/contratar.html, em que a pessoa cria a conta do teste grátis. Os planos e os preços estão no rxsync.com.br
Não tenho interesse. Agradecer, deixar a porta aberta e parar, sem nenhuma pergunta.$a$),
  ('depois', $a$Como conduzir. A pessoa respondeu qualquer coisa, a próxima mensagem já diz o que é, o que resolve e oferece o teste grátis. Nada de repetir a pergunta nem de fazer pergunta de diagnóstico antes de explicar. No máximo uma pergunta, só a que leva ao próximo passo.
O que é isso, como funciona. Uma assistente virtual da RXSync que responde o WhatsApp do consultório enquanto a pessoa atende, à noite e nos picos, passa valor e horário, marca na agenda e encaminha à equipe do consultório o que for clínico. Oferecer o teste.
Qual site. É o {{fato:endereco}}, e o teste começa em {{fato:link_teste}}
Quanto custa. O Essencial é {{preco:essencial.mensal}} por mês, sem fidelidade, depois de {{fato:teste_curto}}. Oferecer o teste.
Como fica a agenda. A agenda da RXSync vem em todos os planos, e a assistente marca nela. Só o Reservio conecta direto com a assistente. Do Google Agenda, do Outlook ou do Calendário do Mac dá para trazer a agenda por um arquivo, sem ligar a conta. Com outro sistema, responder pelo que está em já uso outro sistema.
Já uso outro sistema. {{fato:outros_sistemas}}. Se já usa outra assistente de WhatsApp, dizer que dá para comparar no teste grátis, sem falar mal da outra.
Já tenho secretária. A assistente não tira o lugar dela, cuida do que chega fora do horário e quando a recepção está ocupada, e a recepção acompanha tudo e assume qualquer conversa quando quiser.
É robô? Se a pergunta é sobre a assistente, é uma assistente virtual, uma IA, que se apresenta assim ao paciente e passa para a equipe o que for clínico. Se é sobre quem escreve, dizer que é uma assistente virtual, uma IA, da RXSync, e seguir.
Não tenho tempo. A Maria ajuda a configurar por ali mesmo. Quem prefere receber tudo pronto tem a implantação completa, opcional, {{preco:implantacao}} uma vez só.
Manda informação. Dizer o que é e o que resolve em duas frases e mandar o link {{fato:link_teste}}, em que a pessoa cria a conta do teste grátis. Os planos e os preços estão no {{fato:endereco}}
Não tenho interesse. Agradecer, deixar a porta aberta e parar, sem nenhuma pergunta.$a$),
  ('cumprimento', 'Oi! A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. Dá pra testar 7 dias grátis, sem cartão, e eu te ajudo a configurar. Te mando o link?');
-- As versões 1 e 2 dos dois nichos (o das psicólogas sem frases), um nicho de outro negócio e as missões de cada estado.
INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes) SELECT 'rxsync', n, 1, 'Oi, abertura velha?', 'Quanto custa. R$ 299, versão velha.'
FROM unnest(ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos']) n;
INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, frases_por_momento)
SELECT 'rxsync', n, 2, 'Oi, a A?', 'Oi, a B?', (SELECT t FROM t380 WHERE k = 'antes'), 'Quando pedir o link.', 'a pesquisa',
  CASE WHEN n LIKE 'clínicas%' THEN jsonb_build_object('cumprimento', (SELECT t FROM t380 WHERE k = 'cumprimento'), 'robo', 'Queria falar com quem cuida do WhatsApp.') END
FROM unnest(ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos']) n;
INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes) VALUES ('avx', 'clínicas odontológicas', 1, 'Oi?', 'Quanto custa. R$ 299.');
INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id)
SELECT 'prospeccao', 'rxsync', e, 'Teste 380 ' || e || ' v' || r.versao, 'teste', 'a RXSync', true, 'rxsync', 4, r.id
FROM ml.roteiros r, unnest(ARRAY['em_andamento', 'pausada', 'encerrada']) e WHERE r.negocio = 'rxsync' AND r.nicho = 'clínicas odontológicas';
INSERT INTO t380 (k, v) SELECT 'fila', count(*) FROM ml.mensagens;
\ir ../../sql/380_roteiro_pelos_fatos.sql
\ir ../../sql/380_roteiro_pelos_fatos.sql
DO $t$
DECLARE a ml.roteiros; b ml.roteiros; v text; antes text := (SELECT t FROM t380 WHERE k = 'antes');
BEGIN
  SELECT * INTO a FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' ORDER BY versao DESC LIMIT 1;
  SELECT * INTO b FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'profissionais de saúde que atendem sozinhos' ORDER BY versao DESC LIMIT 1;
  ASSERT a.versao = 3 AND b.versao = 3 AND a.objecoes = b.objecoes AND (SELECT count(*) FROM ml.roteiros WHERE negocio = 'avx' AND nicho = a.nicho) = 1, 'uma versão nova em cada nicho, uma vez só';
  ASSERT a.abertura_a = 'Oi, a A?' AND a.abertura_b = 'Oi, a B?' AND a.quando_chamar = 'Quando pedir o link.' AND a.pesquisa = 'a pesquisa', 'o resto vem da versão mais nova';
  ASSERT a.objecoes = (SELECT t FROM t380 WHERE k = 'depois'), 'a versão nova, palavra por palavra: ' || a.objecoes;
  ASSERT a.objecoes !~* 'R\$|https?:|[0-9]+ dias|rxsync\.com' AND b.frases_por_momento IS NULL AND a.frases_por_momento->>'robo' = 'Queria falar com quem cuida do WhatsApp.', 'sobrou fato escrito, ou as frases mudaram';
  ASSERT (SELECT objecoes = antes FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = a.nicho AND versao = 2), 'a versão de antes fica guardada';
  -- O que a IA lê: com o publicado de hoje, os mesmos valores de antes; o outro sistema é o fato.
  v := ml.com_os_fatos('rxsync', a.objecoes);
  ASSERT v LIKE '%Qual site. É o rxsync.com.br, e o teste começa em https://rxsync.com.br/contratar.html%' AND v LIKE '%O Essencial é R$ 299 por mês, sem fidelidade, depois de 7 dias grátis, sem cartão. Oferecer o teste.%'
     AND v LIKE '%opcional, R$ 999 uma vez só.%' AND v LIKE '%Já uso outro sistema. Os outros sistemas inventados não sincronizam. Se já usa outra%' AND v NOT LIKE '%Não precisa trocar%' AND NOT ml.tem_marcador(v), 'a leitura: ' || v;
  ASSERT ml.com_os_fatos('rxsync', a.frases_por_momento->>'cumprimento') = (SELECT t FROM t380 WHERE k = 'cumprimento'), 'o cumprimento sai igual ao aprovado';
  ASSERT cardinality(string_to_array(v, E'\n')) = cardinality(string_to_array(antes, E'\n')), 'as mesmas objeções';
  -- As missões: só a aberta que usava a trocada, no mesmo estado. Nada na fila.
  ASSERT (SELECT bool_and((mi.roteiro_id = a.id) = (mi.estado <> 'encerrada' AND mi.objetivo LIKE '%v2')) AND count(*) FILTER (WHERE mi.objetivo LIKE '%' || mi.estado || '%') = 6
          FROM ml.missoes mi WHERE mi.objetivo LIKE 'Teste 380%'), 'as missões';
  ASSERT (SELECT count(*) FROM ml.mensagens) = (SELECT t380.v FROM t380 WHERE k = 'fila'), 'mexeu na fila';
END
$t$;

-- A resposta e a frase sem a IA, com o fato, com o fato trocado e sem ele.
DO $t$
DECLARE m bigint; k bigint; msg bigint; r jsonb; i int; a ml.roteiros; v text;
  casos CONSTANT text[] := ARRAY['com', 'sem_fato', 'sem_preco', 'trocado'];
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'Manual de teste.', repeat('a', 40)) ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto;
  SELECT * INTO a FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' ORDER BY versao DESC LIMIT 1;
  SELECT id INTO m FROM ml.missoes WHERE objetivo = 'Teste 380 em_andamento v2';
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  FOR i IN 1..4 LOOP
    IF casos[i] = 'sem_fato' THEN UPDATE ml.conhecimento SET fatos = fatos - 'teste_curto' WHERE marca = 'rxsync' AND atual;
    ELSIF casos[i] = 'sem_preco' THEN UPDATE ml.roteiros SET frases_por_momento = '{"cumprimento": "Oi! É {{preco:nao.existe}} por mês. Quer testar?"}' WHERE id = a.id;
    ELSIF casos[i] = 'trocado' THEN
      UPDATE ml.roteiros SET frases_por_momento = a.frases_por_momento WHERE id = a.id;
      UPDATE ml.conhecimento SET fatos = fatos || '{"teste_curto": "14 dias grátis, sem cartão", "link_teste": "https://rxsync.com.br/comecar"}' WHERE marca = 'rxsync' AND atual;
    END IF;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca)
    VALUES (m, 'empresa', 'Clínica Inventada ' || i, '5511934563' || '80' || i, repeat(i::text, 64), 'pesquisa', 'teste', 'teste', 'respondeu', 'rxsync') RETURNING id INTO k;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat(i::text, 64), 'entrada', 'Oi, boa tarde!', 'recebida') RETURNING id INTO msg;
    r := ml.contexto_da_resposta(msg, NULL);
    v := r->'roteiro'->>'objecoes';
    ASSERT v IS NOT NULL, casos[i] || ', sem o roteiro: ' || r::text;
    ASSERT v !~ '[{}]' AND (casos[i] LIKE 'sem%') = (v LIKE '%depois de (sem esta informação agora, veja com a equipe).%') AND (casos[i] = 'trocado') = (v LIKE '%14 dias grátis%https://rxsync.com.br/comecar%'), casos[i] || ': ' || v;
    r := ml.frase_do_roteiro_na_retida(k, msg, 0);
    IF casos[i] IN ('sem_fato', 'sem_preco') THEN
      ASSERT r IS NULL AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida')
         AND NOT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas WHERE contato_id = k), casos[i] || ', e a frase saiu: ' || r::text;
    ELSE
      ASSERT (SELECT texto = ml.sem_assistente_virtual(r->>'frase') AND texto LIKE CASE casos[i] WHEN 'com' THEN '%testar 7 dias grátis, sem cartão, e eu%' ELSE '%testar 14 dias grátis, sem cartão, e eu%' END
              FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'), casos[i] || ', a frase: ' || COALESCE(r::text, 'nenhuma');
    END IF;
  END LOOP;
  -- A mesma frase, com o fato trocado depois, não vai de novo à mesma pessoa, nem noutro dia.
  UPDATE ml.frases_do_roteiro_saidas SET em = now() - interval '3 days' WHERE contato_id = k;
  UPDATE ml.conhecimento SET fatos = fatos || '{"teste_curto": "21 dias grátis"}' WHERE marca = 'rxsync' AND atual;
  ASSERT ml.frase_do_roteiro_na_retida(k, msg, 0) IS NULL, 'a mesma frase duas vezes';
END
$t$;

-- O retorno lê igual.
ALTER FUNCTION ml.retorno_vale(bigint) RENAME TO retorno_vale_de_verdade;
CREATE FUNCTION ml.retorno_vale(p_relacao bigint) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
DO $t$
DECLARE k bigint; rel bigint; r jsonb;
BEGIN
  UPDATE ml.conhecimento SET fatos = fatos || '{"teste_curto": "14 dias grátis, sem cartão"}' WHERE marca = 'rxsync' AND atual;
  SELECT id INTO k FROM ml.contatos WHERE nome = 'Clínica Inventada 4';
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id)
  VALUES ((SELECT pessoa_id FROM ml.contatos WHERE id = k), (SELECT min(chave) FROM ml.tipos_crm WHERE negocio = 'rxsync'), k)
  ON CONFLICT DO NOTHING;
  SELECT x.id INTO rel FROM ml.relacoes x WHERE x.contato_id = k LIMIT 1;
  r := ml.contexto_do_retorno(rel);
  ASSERT r->'roteiro'->>'objecoes' LIKE '%14 dias grátis%' AND r->'roteiro'->>'objecoes' !~ '[{}]' AND r IS NOT NULL, 'o retorno: ' || r::text;
END
$t$;

-- O texto que o arquivo não conhece: ele falha inteiro e nada muda.
INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes) VALUES ('rxsync', 'clínicas odontológicas', 9, 'Oi?', 'Quanto custa. Sai por R$ 300.');
DO $t$
DECLARE v_n bigint := (SELECT count(*) FROM ml.roteiros);
BEGIN
  -- Sem as versões com marcador, o arquivo volta a olhar o nicho.
  UPDATE ml.missoes SET roteiro_id = NULL WHERE objetivo LIKE 'Teste 380%';
  DELETE FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' AND versao = 3;
  PERFORM set_config('teste380.n', (v_n - 1)::text, true);
END
$t$;
SAVEPOINT s2;
\set ON_ERROR_STOP off
\ir ../../sql/380_roteiro_pelos_fatos.sql
ROLLBACK TO SAVEPOINT s2;
\set ON_ERROR_STOP on
SELECT set_config('teste380.erro', :'LAST_ERROR_MESSAGE', true) \g /dev/null
DO $t$
BEGIN
  ASSERT current_setting('teste380.erro') LIKE 'o roteiro "clínicas odontológicas", versão 9,%Nada mudou.', 'não recusou: ' || current_setting('teste380.erro');
  ASSERT (SELECT count(*) FROM ml.roteiros)::text = current_setting('teste380.n') AND NOT EXISTS (SELECT 1 FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' AND versao > 9), 'gravou por cima do texto que não conhece';
END
$t$;
-- O mesmo com o valor em "reais" e com os dias em semanas: o arquivo olha o trecho que sobrou, e não só o "R$" e os "dias".
UPDATE ml.roteiros SET objecoes = 'Quanto custa. Sai por 300 reais.' WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' AND versao = 9;
SAVEPOINT s3;
\set ON_ERROR_STOP off
\ir ../../sql/380_roteiro_pelos_fatos.sql
ROLLBACK TO SAVEPOINT s3;
\set ON_ERROR_STOP on
SELECT set_config('teste380.erro', :'LAST_ERROR_MESSAGE', true) \g /dev/null
DO $t$ BEGIN ASSERT current_setting('teste380.erro') LIKE 'o roteiro "clínicas odontológicas", versão 9,%Nada mudou.', 'não recusou "Quanto custa. Sai por 300 reais.": ' || current_setting('teste380.erro'); END $t$;
SELECT set_config('teste380.erro', '', true) \g /dev/null
UPDATE ml.roteiros SET objecoes = 'Quer testar. É uma semana grátis.' WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' AND versao = 9;
SAVEPOINT s3;
\set ON_ERROR_STOP off
\ir ../../sql/380_roteiro_pelos_fatos.sql
ROLLBACK TO SAVEPOINT s3;
\set ON_ERROR_STOP on
SELECT set_config('teste380.erro', :'LAST_ERROR_MESSAGE', true) \g /dev/null
DO $t$ BEGIN ASSERT current_setting('teste380.erro') LIKE 'o roteiro "clínicas odontológicas", versão 9,%Nada mudou.', 'não recusou "Quer testar. É uma semana grátis.": ' || current_setting('teste380.erro'); END $t$;
SELECT set_config('teste380.erro', '', true) \g /dev/null
UPDATE ml.roteiros SET objecoes = 'Quer testar. O teste de 2 semanas é grátis.' WHERE negocio = 'rxsync' AND nicho = 'clínicas odontológicas' AND versao = 9;
SAVEPOINT s3;
\set ON_ERROR_STOP off
\ir ../../sql/380_roteiro_pelos_fatos.sql
ROLLBACK TO SAVEPOINT s3;
\set ON_ERROR_STOP on
SELECT set_config('teste380.erro', :'LAST_ERROR_MESSAGE', true) \g /dev/null
DO $t$ BEGIN ASSERT current_setting('teste380.erro') LIKE 'o roteiro "clínicas odontológicas", versão 9,%Nada mudou.', 'não recusou "Quer testar. O teste de 2 semanas é grátis.": ' || current_setting('teste380.erro'); END $t$;
SELECT set_config('teste380.erro', '', true) \g /dev/null
ROLLBACK;
