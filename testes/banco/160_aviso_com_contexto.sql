-- Teste: o contexto dos avisos ao Jean (sql/160, DEC-375, trava 111) e o aviso da resposta sem dobra (sql/161,
-- DEC-376). A pessoa que voltou com outro número é achada pelo final e pelo nome, e o contexto diz que já era
-- conhecida, desde quando, o que aconteceu e que o número mudou, sem texto de conversa nem o número; a pessoa nova não é
-- conhecida; dois contatos com o mesmo final e nome, nada; o contato da secretária não avisa a resposta; o índice por
-- data existe. Nomes inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('contexto160a', 'UTF8')), 'hex');
  h1b text := encode(sha256(convert_to('contexto160b', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('contexto160c', 'UTF8')), 'hex');
  r jsonb; m bigint; k1 bigint; k2 bigint; ms bigint; ks bigint; p bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Lorena Inventada','numero','11 3456-' || '7160','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Novata Inventada','numero','11 3456-' || '7161','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  UPDATE ml.contatos SET marca = 'rxsync' WHERE missao_id = m;
  INSERT INTO ml.empresas (nome) VALUES ('Clínica Exemplo 160') RETURNING id INTO p;
  -- A ficha do CRM (o criar_missao já fez a pessoa): a empresa e o começo, na semana passada.
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h1, 'Lorena Inventada', 'pessoa', 'site', 's', 'b') ON CONFLICT (numero_hmac) DO NOTHING;
  UPDATE ml.pessoas SET empresa_id = p, criada_em = now() - interval '8 days' WHERE numero_hmac = h1 RETURNING id INTO p;
  UPDATE ml.contatos SET pessoa_id = p WHERE id = k1;
  -- A semana passada: ela escreveu e conversou.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'saida', 'Oi', 'enviada', now() - interval '8 days'),
         (k1, h1, 'entrada', 'Texto secreto inventado', 'recebida', now() - interval '8 days' + interval '1 hour');
  -- Volta com outro número: o gatilho marca a troca.
  UPDATE ml.contatos SET numero = '1134560' || '7162', numero_hmac = h1b WHERE id = k1;
  ASSERT (SELECT numero_trocado_em IS NOT NULL FROM ml.contatos WHERE id = k1), 'a troca do número não ficou marcada';

  -- O lead novo sem um evento do site daquele número na última hora: nada (não chuta pelo final e pelo nome).
  ASSERT ml.contexto_do_aviso('lead_novo', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text) IS NULL,
         'o lead novo achou sem o evento do site';
  -- O lead novo de quem voltou: o evento do site do número novo, o final e o primeiro nome.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado)
  VALUES ('rxsync', gen_random_uuid(), 'ficha.iniciada', h1b, h1b, 'trabalhado');
  r := ml.contexto_do_aviso('lead_novo', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162', 'entrada', 'cadastro')::text);
  -- O "quando" é a última mensagem (a entrada, 1 hora depois da saída): conta da mesma hora, para não depender do
  -- relógio (entre 23h e meia-noite de Brasília, a hora a mais já é o dia seguinte).
  ASSERT (r->>'conhecida')::boolean AND r->>'ultima' = 'conversou' AND r->>'quando' = ml.quando_foi(now() - interval '8 days' + interval '1 hour')
         AND r->>'desde' = ml.quando_foi(now() - interval '8 days') AND r->>'desde' ~ '^em [0-9]{2}/[0-9]{2}' AND (r->>'outro_numero')::boolean AND NOT r ? 'empresa',
         'o contexto de quem voltou: ' || r::text;
  ASSERT r::text NOT LIKE '%secreto%' AND r::text NOT LIKE '%3456%' AND r::text NOT LIKE '%7162%', 'o contexto levou texto ou número: ' || r::text;
  -- Pelo número do contato e pela escalada, o mesmo.
  ASSERT ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k1)::text)->>'ultima' = 'conversou', 'pelo contato';
  -- Sem o nome, sem a marca conhecida, ou sem a missão nos avisos de conversa: nada.
  ASSERT ml.contexto_do_aviso('lead_novo', '', jsonb_build_object('marca', 'RXSync', 'final', '7162')::text) IS NULL, 'achou só pelo final';
  ASSERT ml.contexto_do_aviso('lead_novo', '', jsonb_build_object('marca', 'Outra', 'nome', 'Lorena', 'final', '7162')::text) IS NULL, 'achou sem a marca';
  ASSERT ml.contexto_do_aviso('lead', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text) IS NULL, 'achou sem a missão';
  -- O CRM vence a conversa: a reunião marcada.
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, aberta, criada_em) VALUES (p, 'venda_rxsync', 'reuniao_marcada', true, now() - interval '3 days')
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET etapa = 'reuniao_marcada', aberta = true, criada_em = now() - interval '3 days';
  ASSERT ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text)->>'ultima' = 'reuniao_marcada',
         'a etapa do CRM';
  -- Com a relação no negócio do contato, a empresa do CRM entra (DEC-378).
  ASSERT ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text)->>'empresa' = 'Clínica Exemplo 160',
         'a empresa com a relação no mesmo negócio';
  -- A pessoa nova: não é conhecida.
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161')::text);
  ASSERT NOT (r->>'conhecida')::boolean AND NOT r ? 'ultima' AND NOT r ? 'outro_numero', 'a pessoa nova: ' || r::text;
  -- Dois contatos com o mesmo final e o mesmo nome: nada (não chuta). O nome diferente: nada.
  UPDATE ml.contatos SET nome = 'Lorena Outra', numero = '1199990' || '7162' WHERE id = k2;
  ASSERT ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text) IS NULL, 'chutou entre dois';
  UPDATE ml.contatos SET nome = 'Novata Inventada', numero = '1134560' || '7161' WHERE id = k2;
  ASSERT ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Outra', 'final', '7162')::text) IS NULL, 'achou pelo final sem o nome';
  -- Quem não veio do site (a indicação do Jean) e só tem a ficha antiga: "que eu já conhecia", nunca "passou pelo site".
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, criada_em) SELECT pe.id, 'venda_rxsync', 'lead', now() - interval '5 days' FROM ml.pessoas pe WHERE pe.numero_hmac = h2
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET etapa = 'lead', criada_em = now() - interval '5 days';
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161')::text);
  ASSERT r->>'ultima' = 'conhecida', 'quem não veio do site: ' || r::text;
  -- O evento de fora da lista, o detalhe que não é JSON e o esquecido: nada.
  ASSERT ml.contexto_do_aviso('falha', '', '{}') IS NULL AND ml.contexto_do_aviso('lead', '', 'não é json') IS NULL, 'fora da lista';
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k1;
  ASSERT ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k1)::text) IS NULL, 'o esquecido';
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = k1;
  -- A data, nunca "ontem" (DEC-425).
  ASSERT ml.quando_foi(now()) = 'hoje' AND ml.quando_foi(timestamptz '2026-12-14 10:00-03', timestamptz '2026-12-15 10:00-03') = 'em 14/12'
         AND ml.quando_foi(timestamptz '2026-11-05 10:00-03', timestamptz '2026-12-15 10:00-03') = 'em 05/11', 'o quando';

  -- A outra marca não entra (trava 82): a pessoa é cliente da AVX, e o aviso da RXSync não diz isso nem conta a data de lá.
  UPDATE ml.relacoes SET criada_em = now() - interval '1 minute', etapa = 'lead' WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k2);
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, aberta, criada_em) SELECT pessoa_id, 'venda_avx', 'ganho', true, now() - interval '60 days'
  FROM ml.contatos WHERE id = k2;
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161')::text);
  ASSERT NOT (r->>'conhecida')::boolean AND NOT r ? 'ultima' AND NOT r ? 'desde', 'a relação da AVX entrou no aviso da RXSync: ' || r::text;
  UPDATE ml.relacoes SET etapa = 'reuniao_marcada', criada_em = now() - interval '60 days' WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k2) AND tipo = 'venda_avx';
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161')::text);
  ASSERT r::text NOT LIKE '%reuniao%' AND NOT (r->>'conhecida')::boolean, 'a reunião da AVX entrou no aviso da RXSync: ' || r::text;
  DELETE FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k2) AND tipo = 'venda_avx';

  -- O cadastro parado, avisado 2 horas depois: quem chegou na mesma visita não "voltou" (o antes conta da hora do evento).
  UPDATE ml.relacoes SET criada_em = now() - interval '2 hours' WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k2);
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado, recebido_em)
  VALUES ('rxsync', gen_random_uuid(), 'ficha.iniciada', h2, h2, 'trabalhado', now() - interval '2 hours' - interval '1 minute');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, estado, avisada_em)
  VALUES (k2, 'rxsync', 'ficha.iniciada', now() - interval '2 hours', now(), 'ativa', now());
  r := ml.contexto_do_aviso('retomada', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161', 'gatilho', 'ficha.iniciada')::text);
  ASSERT r IS NOT NULL AND NOT (r->>'conhecida')::boolean, 'o cadastro parado chamou de conhecida quem chegou na mesma visita: ' || COALESCE(r::text, 'nada');
  -- A mesma pessoa, com uma visita de 3 dias antes na RXSync: aí sim, conhecida.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado, recebido_em)
  VALUES ('rxsync', gen_random_uuid(), 'formulario.enviado', h2, h2, 'trabalhado', now() - interval '3 days');
  r := ml.contexto_do_aviso('retomada', '', jsonb_build_object('marca', 'RXSync', 'nome', 'Novata', 'final', '7161', 'gatilho', 'ficha.iniciada')::text);
  ASSERT (r->>'conhecida')::boolean AND r->>'desde' = ml.quando_foi(now() - interval '3 days'), 'a visita de antes: ' || r::text;
  DELETE FROM ml.retomadas WHERE contato_id = k2;

  -- 2. O contato da secretária não avisa a resposta (ele já avisa pelo recado): a mesma resposta, noutra missão, avisa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'saida', 'Oi', 'enviada', now() - interval '3 hours'), (k2, h2, 'entrada', 'texto inventado', 'recebida', now() - interval '1 minute');
  UPDATE ml.missoes SET papel = 'secretaria' WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2), 'a secretária avisou em dobro';
  UPDATE ml.missoes SET papel = 'orcamento' WHERE id = m;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2), 'fora da secretária não avisou';
  -- O grupo também não avisa.
  UPDATE ml.contatos SET resposta_avisada_em = NULL, tipo = 'grupo', numero = '1203630' || '12345678-160@g.us' WHERE id = k2;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2), 'o grupo avisou';
  -- A empresa ligada numa prospecção da AVX, e a pessoa chega pela RXSync (DEC-378, trava 82): com relação nos dois
  -- negócios, o banco não diz qual ligou a empresa, e ela fica de fora nos dois avisos, no primeiro e nos de depois.
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, criada_em) VALUES (p, 'venda_avx', 'contatado', now() - interval '60 days')
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET criada_em = now() - interval '60 days';
  UPDATE ml.relacoes SET criada_em = now() WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'RXSync', 'nome', 'Lorena', 'final', '7162')::text);
  ASSERT NOT r ? 'empresa' AND r::text NOT LIKE '%Clínica Exemplo%', 'a empresa da AVX entrou no primeiro aviso da RXSync: ' || r::text;
  -- O aviso de conversa do dia seguinte, com a relação da RXSync já antiga (e uma de dois anos atrás): nada.
  UPDATE ml.relacoes SET criada_em = now() - interval '2 years' WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  r := ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k1)::text);
  ASSERT NOT r ? 'empresa', 'a empresa da AVX entrou num aviso de conversa da RXSync: ' || r::text;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k1;
  r := ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'AVX', 'nome', 'Lorena', 'final', '7162')::text);
  ASSERT NOT r ? 'empresa', 'a empresa na dúvida entrou no aviso da AVX: ' || r::text;
  -- Só com a relação da AVX, o aviso da AVX tem a empresa; o da RXSync, não.
  DELETE FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  ASSERT ml.contexto_do_aviso('lead', m::text, jsonb_build_object('marca', 'AVX', 'nome', 'Lorena', 'final', '7162')::text)->>'empresa' = 'Clínica Exemplo 160',
         'a empresa no aviso da AVX, só com a relação de lá';
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = k1;
  ASSERT NOT ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k1)::text) ? 'empresa', 'a empresa da AVX sem relação na RXSync';
  -- O índice por data das mensagens de entrada.
  ASSERT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'ml' AND indexname = 'mensagens_entrada_por_data'), 'sem o índice';
END
$t$;
ROLLBACK;
