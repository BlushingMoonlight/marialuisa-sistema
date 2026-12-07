-- Teste: o aviso de IA e o assunto em dois balões, com uma apresentação só (sql/113, DEC-314, trava 96). Com o aviso
-- ligado, o primeiro balão é a saudação e o aviso, e o segundo é só o assunto, sem saudação, sem o nome da pessoa e
-- sem se apresentar de novo; para fora, um nome só (a Maria) e a marca no feminino (a RXSync, a AVX); a trava 35
-- compara com o texto aprovado; a versão antiga fica fora da comparação com e sem o aviso (Q-132). Dados inventados.
BEGIN;
DO $t$
DECLARE
  m bigint; ma bigint; j integer; lt bigint; la bigint; lr bigint; k bigint; ka bigint; x bigint; r jsonb; b text[];
  aviso_rx text := 'Oi, tudo bem? Aqui é a Maria, assistente virtual da RXSync.';
  aviso_avx text := 'Oi, tudo bem? Aqui é a Maria, assistente virtual da AVX.';
  assunto text := 'Vi que você começou um cadastro no nosso site umas semanas atrás e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?';
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'a AVX', false) RETURNING id INTO ma;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (ma, 'primeiro', true) RETURNING id INTO la;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'recado', true) RETURNING id INTO lr;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  SELECT m, 'pessoa', 'Pessoa Inventada ' || i, '5511900' || lpad(i::text, 6, '0'), encode(sha256(('aviso116-' || i)::bytea), 'hex'),
         'pesquisa', 'teste', 'teste', true FROM generate_series(1, 8) i;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (ma, 'empresa', 'Construtora Inventada', '5548900' || '000116', encode(sha256('aviso116-avx'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO ka;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.aviso_ia';

  -- 1. O caso de produção (com um nome inventado): duas apresentações, dois nomes e a marca no masculino viram o aviso
  -- e o assunto, só.
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 1');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  ASSERT ml.separar_abertura(x), 'não separou';
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY[aviso_rx, assunto], 'os balões: ' || array_to_string(b, ' | ');
  ASSERT (SELECT aviso_ia AND NOT aviso_ia_antigo FROM ml.mensagens WHERE id = x), 'a marca do aviso';
  ASSERT (SELECT texto_aprovado FROM ml.mensagens WHERE id = x) = 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto,
    'o texto aprovado não ficou guardado';
  -- A trava 35 ainda reconhece a mesma mensagem aprovada.
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)),
                              'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto) = 'ja_na_fila', 'a trava 35 não reconheceu';

  -- 2. A abertura em linhas (a saudação com o nome, a apresentação, a pergunta): o aviso e a pergunta.
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 2');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', E'Boa tarde, Dra. Ana!\nAqui é a Maria Luísa do RXSync\ncomo vcs atendem o WhatsApp da clínica hoje?', 'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY[aviso_rx, 'Como vcs atendem o WhatsApp da clínica hoje?'], 'em linhas: ' || array_to_string(b, ' | ');

  -- 3. Outras saudações e apresentações ("Oi Fulana", "tudo bem com você?", "Sou a Maria, assistente virtual da RXSync"),
  -- e o assunto que começa no mesmo balão da saudação.
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 3');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi Fulana, tudo bem com você? Sou a Maria, assistente virtual da RXSync. Sobre o cadastro que você começou no site, posso ajudar?',
         'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY[aviso_rx, 'Sobre o cadastro que você começou no site, posso ajudar?'], 'outras saudações: ' || array_to_string(b, ' | ');

  -- 4. A conferência geral, para as três: um aviso só, o segundo balão sem saudação nem apresentação, um nome só e a
  -- marca no feminino em todos.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens p JOIN ml.mensagens h ON h.id = p.parte_de
                     WHERE h.lote_id = lt AND (p.texto ~* '^\s*(oi|oie|olá|ola|opa|bom dia|boa tarde|boa noite)\M'
                                               OR p.texto ~* '\m(aqui é|sou|meu nome é|me chamo)\s+(a\s+)?maria\M'
                                               OR p.texto ~* '^\s*tudo bem')),
    'um balão depois do aviso tem saudação ou apresentação';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens p LEFT JOIN ml.mensagens h ON h.id = p.parte_de
                     WHERE COALESCE(h.lote_id, p.lote_id) = lt AND (p.texto ~ 'Maria\s+Lu[ií][sz]a' OR p.texto ~ '\m(o|do|no|pelo|ao|num|O|Do|No|Pelo|Ao)\s+RXSync\M')),
    'o nome ou o gênero da marca mudou';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE lote_id = lt AND parte_de IS NULL AND aviso_ia AND texto = aviso_rx) = 3, 'o aviso não abriu as três';

  -- 5. A abertura que era só a saudação: sai só o aviso, sem um segundo "oi".
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 4');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, tudo bem?', 'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x;
  ASSERT ml.separar_abertura(x), 'a saudação só não trocou pelo aviso';
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = x) = aviso_rx AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de = x),
    'a saudação só: ' || (SELECT texto FROM ml.mensagens WHERE id = x);

  -- 6. A AVX, com o aviso dela ligado: "assistente virtual da AVX".
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.aviso_ia';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT ka, numero_hmac, la, 'saida', 'Olá, tudo bem? Sou a Maria Luísa, do AVX. Vocês estão com algum imóvel em obra ou reforma agora?', 'texto', 'na_fila'
  FROM ml.contatos WHERE id = ka RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY[aviso_avx, 'Vocês estão com algum imóvel em obra ou reforma agora?'], 'a AVX: ' || array_to_string(b, ' | ');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.aviso_ia';

  -- 7. Com o aviso desligado: a abertura sai como foi aprovada, com a saudação, mas com um nome só e a marca no feminino.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.aviso_ia';
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 5');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', E'Oi, tudo bem? Aqui é a Maria Luísa, do RXSync.\ncomo vcs atendem o WhatsApp da clínica hoje?', 'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY['Oi, tudo bem? Aqui é a Maria, da RXSync.', 'como vcs atendem o WhatsApp da clínica hoje?'], 'desligado: ' || array_to_string(b, ' | ');
  ASSERT NOT (SELECT aviso_ia FROM ml.mensagens WHERE id = x), 'marcou o aviso desligado';
  -- Num balão só, também (e a fila lê o texto de novo).
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 6');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, aqui é a Maria Luísa, do RXSync, tudo bem?', 'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x;
  ASSERT ml.separar_abertura(x), 'o balão só mudou sem avisar a fila';
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = x) = 'Oi, aqui é a Maria, da RXSync, tudo bem?', 'o balão só: ' || (SELECT texto FROM ml.mensagens WHERE id = x);

  -- 8. O recado do Jean sai como ele aprovou.
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 7');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lr, 'saida', 'Oi, aqui é o Jean, do RXSync', 'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = x) = 'Oi, aqui é o Jean, do RXSync', 'mexeu no recado do Jean';

  -- 8b. As formas que escapavam (revisão do DEC-314): o nome sem vírgula ou em minúscula, o "como vai?", a apresentação
  -- com "trabalho na"; o produto AVX-... fica no masculino; o nome de uma contato "Maria Luísa" não muda; o assunto que
  -- começa com uma palavra com maiúscula e vírgula não perde nada; o "iPhone" no começo fica como está.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.aviso_ia';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Carla Inventada', '5511902' || '000001', encode(sha256('aviso116-carla'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO k;
  FOR j IN 1 .. 7 LOOP
    DELETE FROM ml.mensagens WHERE contato_id = k;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    SELECT k, numero_hmac, lt, 'saida', (ARRAY[
             'Oi Carla tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto,
             'oi, carla, tudo bem? Aqui é a Maria Luísa do RXSync. ' || assunto,
             'Oi, Carla! Como vai? Aqui é a Maria, da RXSync. ' || assunto,
             'Olá, Carla Inventada, como vai você? Meu nome é Maria Luísa e trabalho na RXSync. ' || assunto,
             'Oi, tudo bem? Sexta, às 10h, fica bom pra uma conversa rápida?',
             'Oi, tudo bem? iPhone ou Android, qual a clínica usa?',
             'Oi, tudo bem? Aqui é a Maria, da RXSync. Falei com a Maria Luísa da recepção semana passada, lembra?'])[j],
           'texto', 'na_fila' FROM ml.contatos WHERE id = k RETURNING id INTO x;
    ASSERT ml.separar_abertura(x), 'não separou o ' || j;
    b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
    ASSERT b = ARRAY[aviso_rx, (ARRAY[assunto, assunto, assunto, assunto, 'Sexta, às 10h, fica bom pra uma conversa rápida?',
                               'iPhone ou Android, qual a clínica usa?', 'Falei com a Maria Luísa da recepção semana passada, lembra?'])[j]],
      'a forma ' || j || ': ' || array_to_string(b, ' | ') || ' estado ' || (SELECT estado || '/' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = x);
  END LOOP;
  ASSERT ml.nome_e_marca('Na AVX, o AVX-Touchpad e o AVX-IP vêm no AVX-Pro-Server, pelo AVX-Socket.')
         = 'Na AVX, o AVX-Touchpad e o AVX-IP vêm no AVX-Pro-Server, pelo AVX-Socket.', 'o produto da AVX virou feminino';
  ASSERT ml.nome_e_marca('Mando pro RXSync o pedido deste RXSync, num RXSync novo, ao RXSync. Num AVX.')
         = 'Mando pra RXSync o pedido desta RXSync, numa RXSync novo, à RXSync. Numa AVX.', 'pro, deste, num e ao';
  ASSERT ml.nome_e_marca('Oi, Maria Luísa! Aqui é a Maria Luísa, do RXSync. Sou Maria Luísa.')
         = 'Oi, Maria Luísa! Aqui é a Maria, da RXSync. Sou Maria.', 'o nome de uma contato mudou ou o dela ficou';
  -- A guarda: o que a regra não reconheceu e ainda se apresenta fica retido (apresentacao_repetida), não sai.
  DELETE FROM ml.mensagens WHERE contato_id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi! Tudo em ordem por aí? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  ASSERT ml.separar_abertura(x), 'a guarda não avisou a fila';
  ASSERT (SELECT estado = 'retida' AND motivo = 'apresentacao_repetida' AND NOT aviso_ia FROM ml.mensagens WHERE id = x)
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de = x), 'a apresentação repetida não ficou retida';
  ASSERT (SELECT texto_aprovado FROM ml.mensagens WHERE id = x) = 'Oi! Tudo em ordem por aí? Aqui é a Maria Luísa, do RXSync. ' || assunto,
    'a retida perdeu o texto aprovado';
  DELETE FROM ml.mensagens WHERE contato_id = k;

  -- 9. A versão antiga: a que já saiu fica marcada, e o balão dela que falta perde a apresentação; a que não saiu volta
  -- inteira e sai no formato novo.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.aviso_ia';
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 8');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em, aviso_ia)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, aqui é a Maria, a assistente virtual da RXSync', 'texto', 'enviada', now(), true
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'texto', 'na_fila', x FROM ml.contatos WHERE id = k;
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 4');
  DELETE FROM ml.mensagens WHERE contato_id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, aviso_ia)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, aqui é a Maria, a assistente virtual da RXSync', 'texto', 'na_fila', true FROM ml.contatos WHERE id = k RETURNING id INTO lr;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'texto', 'na_fila', lr FROM ml.contatos WHERE id = k;
  -- A que saiu pela metade, em linhas (a saudação, a apresentação, o assunto, cada uma num balão que falta): os vazios
  -- são apagados, e o assunto sai (não é descartado junto).
  k := (SELECT id FROM ml.contatos WHERE nome = 'Pessoa Inventada 7');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em, aviso_ia)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, aqui é a Maria, a assistente virtual da RXSync', 'texto', 'enviada', now(), true
  FROM ml.contatos WHERE id = k RETURNING id INTO ma;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de)
  SELECT k, numero_hmac, lt, 'saida', t, 'texto', 'na_fila', ma
  FROM ml.contatos, unnest(ARRAY['Oi, Fulana, tudo bem?', 'Aqui é a Maria Luísa, do RXSync.', assunto]) WITH ORDINALITY u(t, o)
  WHERE id = k ORDER BY o;
  r := ml.acertar_aviso_antigo();
  ASSERT (r->>'marcadas')::int = 2 AND (r->>'voltaram')::int = 1, 'o acerto: ' || r::text;
  ASSERT (SELECT aviso_ia_antigo FROM ml.mensagens WHERE id = x), 'a antiga que saiu não ficou marcada';
  ASSERT ARRAY(SELECT texto || '/' || estado FROM ml.mensagens WHERE parte_de = ma ORDER BY id) = ARRAY[assunto || '/na_fila'],
    'a que saiu pela metade: ' || array_to_string(ARRAY(SELECT texto || '/' || estado FROM ml.mensagens WHERE parte_de = ma ORDER BY id), ' | ');
  ASSERT (SELECT texto FROM ml.mensagens WHERE parte_de = x) = assunto, 'o balão que faltava: ' || (SELECT texto FROM ml.mensagens WHERE parte_de = x);
  ASSERT (SELECT texto = 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto AND NOT aviso_ia FROM ml.mensagens WHERE id = lr)
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de = lr), 'a antiga que não saiu não voltou inteira';
  ASSERT ml.separar_abertura(lr), 'a que voltou não separou';
  ASSERT ARRAY(SELECT texto FROM ml.mensagens WHERE id = lr OR parte_de = lr ORDER BY id) = ARRAY[aviso_rx, assunto], 'a que voltou saiu errada';
  ASSERT ml.acertar_aviso_antigo() = '{"marcadas": 0, "voltaram": 0}'::jsonb, 'o acerto rodou duas vezes';

  -- 10. A comparação com e sem o aviso (Q-132) e a medição dos 60 dias não contam a versão antiga, e os 14 dias contam
  -- depois da última dela.
  DELETE FROM ml.mensagens WHERE lote_id IN (lt, la);
  UPDATE ml.touch_points SET ligado = true, mudado_em = now() - interval '30 days' WHERE nome = 'rxsync.aviso_ia';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  SELECT m, 'empresa', 'Clínica Inventada ' || i, '5511901' || lpad(i::text, 6, '0'), encode(sha256(('aviso116c-' || i)::bytea), 'hex'),
         'pesquisa', 'teste', 'teste', true FROM generate_series(1, 85) i;
  -- 40 sem o aviso, há 40 dias (10 responderam); 5 na versão antiga, há 16 dias (nenhuma respondeu); 40 no formato novo,
  -- há 10 dias (9 responderam).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, lote_id, aviso_ia, aviso_ia_antigo)
  SELECT c.id, c.numero_hmac, 'saida', 'Mensagem inventada.', 'enviada',
         CASE WHEN i <= 40 THEN now() - interval '40 days' WHEN i <= 45 THEN now() - interval '16 days' ELSE now() - interval '10 days' END,
         lt, i > 40, i BETWEEN 41 AND 45
  FROM ml.contatos c JOIN generate_series(1, 85) i ON c.numero_hmac = encode(sha256(('aviso116c-' || i)::bytea), 'hex');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  SELECT h.contato_id, h.numero_hmac, 'entrada', 'Resposta inventada.', 'recebida', h.enviada_em + interval '1 day'
  FROM ml.mensagens h JOIN ml.contatos c ON c.id = h.contato_id
  WHERE h.lote_id = lt AND c.nome IN (SELECT 'Clínica Inventada ' || i FROM generate_series(1, 10) i UNION ALL SELECT 'Clínica Inventada ' || i FROM generate_series(46, 54) i);
  r := ml.comparar_aviso_ia();
  ASSERT jsonb_array_length(r) = 1 AND (r->0->'com'->>'enviadas')::int = 40 AND (r->0->'com'->>'responderam')::int = 9
         AND (r->0->'sem'->>'enviadas')::int = 40 AND (r->0->>'queda')::int = 10 AND (r->0->>'dias')::int BETWEEN 15 AND 17,
    'a comparação contou a versão antiga: ' || r::text;
  r := ml.medir_aviso_ia();
  ASSERT (r->'rxsync com o aviso'->>'enviadas')::int = 40 AND (r->'rxsync sem o aviso'->>'enviadas')::int = 40, 'a medição: ' || r::text;
  -- A versão antiga mais recente (há 5 dias): a conta dos 14 dias recomeça.
  UPDATE ml.mensagens SET enviada_em = now() - interval '5 days' WHERE aviso_ia_antigo;
  ASSERT ml.comparar_aviso_ia() = '[]'::jsonb, 'comparou antes de 14 dias do formato novo';
END
$t$;
ROLLBACK;
