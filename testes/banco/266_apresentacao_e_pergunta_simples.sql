-- Dados inventados. Teste do sql/266: a apresentação sem "assistente virtual" e a pergunta simples com a resposta do manual
-- (DEC-517, trava 152).
BEGIN;
-- A conferência de saída do sql/184, tirada do arquivo dele, para comparar: nada que ela retinha pode passar, fora a verdade.
\set antiga `awk '/CREATE OR REPLACE FUNCTION ml.conferir_saida[(]/{p=1} p; p&&/^[$]fn[$];/{exit}' sql/184_sem_o_toada.sql | sed 's/FUNCTION ml.conferir_saida(/FUNCTION pg_temp.conferir_saida_184(/'`
:antiga
DO $t$
DECLARE r jsonb; d jsonb; m bigint; ma bigint; k bigint; ka bigint; k3 bigint; msg bigint; t text; x record; h text := repeat('a', 64);
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  -- 1. A apresentação errada, consertada sem a IA.
  FOR x IN SELECT * FROM (VALUES
    ('rxsync', 'Oi Fulana, bom dia! Aqui é a Maria, da RXSync, a assistente virtual que atende o WhatsApp da clínica, marca consulta e passa pra equipe',
               'Oi Fulana, bom dia! Aqui é a Maria, da RXSync. A RXSync é a assistente virtual que atende o WhatsApp da clínica, marca consulta e passa pra equipe'),
    ('rxsync', 'Oi, aqui é a Maria, assistente virtual da RXSync. Tudo bem?', 'Oi, aqui é a Maria, da RXSync. Tudo bem?'),
    ('rxsync', 'Aqui é a Maria, a IA da RXSync', 'Aqui é a Maria, da RXSync'),
    ('rxsync', 'Me chamo Maria, sou a assistente virtual da RXSync', 'Me chamo Maria, da RXSync'),
    ('rxsync', 'Oi, sou a assistente virtual Maria, da RXSync', 'Oi, sou a Maria, da RXSync'),
    ('avx', 'Sou a Maria, uma assistente virtual. Tudo bem?', 'Sou a Maria, da AVX. Tudo bem?')) v(marca, antes, depois) LOOP
    ASSERT ml.se_apresenta_como_ia(x.antes), 'não viu: ' || x.antes;
    ASSERT ml.consertar_apresentacao(x.antes, x.marca) = x.depois, 'consertou errado: ' || ml.consertar_apresentacao(x.antes, x.marca);
  END LOOP;
  -- O que não dá para consertar volta como veio (a AVX não é uma assistente; o robô).
  FOREACH t IN ARRAY ARRAY['Aqui é a Maria, da AVX, a assistente virtual que cuida dos projetos', 'Aqui é a Maria, o robô da AVX'] LOOP
    ASSERT ml.se_apresenta_como_ia(t) AND ml.consertar_apresentacao(t, 'avx') = t, 'não devia consertar: ' || t;
  END LOOP;
  -- O produto e as frases comuns passam.
  FOREACH t IN ARRAY ARRAY['Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp',
      'Aqui é a Maria, da RXSync, a gente tem uma assistente virtual que responde o WhatsApp', 'falta colocar a assistente pra funcionar',
      'A RXSync é uma assistente virtual que atende o WhatsApp da clínica', 'Aqui é a Maria, eu ia te perguntar uma coisa',
      'Oi Maria, a assistente virtual já tá pronta pra testar',
      'Oi! É uma assistente virtual que atende o WhatsApp do consultório quando vocês não conseguem',
      'é uma assistente virtual que atende o WhatsApp do consultório quando vcs não conseguem',
      'No WhatsApp da clínica, quem fala é a assistente virtual, e a equipe entra',
      'Ela responde "Oi, sou a assistente virtual da clínica" e já marca', 'Sim, atendemos dentista',
      'A resposta é automática e na hora', 'Quando não tem uma pessoa na recepção, a assistente responde'] LOOP
    ASSERT NOT ml.se_apresenta_como_ia(t) AND NOT ml.declara_ser_ia(t) AND ml.consertar_apresentacao(t, 'rxsync') = t, 'mexeu no que é certo: ' || t;
  END LOOP;

  -- A verdade nunca é trocada (DEC-033): a declaração, sozinha ou junto da apresentação, volta como veio.
  FOREACH t IN ARRAY ARRAY['Não é uma pessoa, não. Sou uma assistente virtual, uma IA, e cuido das mensagens da RXSync', 'sou uma assistente virtual, uma IA', 'Sou uma IA, sim',
      'Sou a Maria, uma assistente virtual, uma IA, e trabalho pra RXSync', 'Sim, sou a Maria, assistente virtual da RXSync',
      'Não é uma pessoa. Aqui é a Maria, assistente virtual da RXSync', 'Aqui é a Maria, assistente virtual da RXSync. Sou uma IA, sim', 'Aqui é a assistente virtual da RXSync'] LOOP
    ASSERT ml.declara_ser_ia(t) AND ml.consertar_apresentacao(t, 'rxsync') = t AND ml.consertar_apresentacao(t, 'avx') = t, 'trocou a verdade: ' || t;
  END LOOP;
  -- As muitas formas da pergunta; na dúvida, conta.
  FOREACH t IN ARRAY ARRAY['quem responde é uma pessoa?', 'é atendimento humano?', 'falo com humano?', 'essa conversa é automática?', 'é inteligência artificial?',
      'vc é um computador?', 'é uma secretária virtual?', 'tem humano aí?', 'essa mensagem foi escrita por IA?', 'você é um robô?', 'tem alguém aí?', 'isso é ia', 'to falando com gente mesmo',
      'É você mesma que escreve ou um sistema?', 'isso é mensagem programada?', 'é resposta pronta?', 'é uma moça de verdade?', 'vc é viva?', 'voce é um ser vivo?',
      'atendimento virtual isso?', 'vc é real', 'quero falar com uma pessoa'] LOOP
    ASSERT ml.pergunta_se_e_ia(t), 'não contou a pergunta: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Referente ao que seria?', 'Que site?', 'quem é você?', 'quanto custa?', 'eu ia te perguntar o preço', 'a gente já tem um chatbot aqui', 'quem é a pessoa responsável?'] LOOP
    ASSERT NOT ml.pergunta_se_e_ia(t), 'contou o que não pergunta: ' || t;
  END LOOP;

  -- O cenário: a prospecção da RXSync e a da AVX.
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'avx', 'avx', 'em_andamento', 'teste', 'teste', 'a AVX', true) RETURNING id INTO ma;
  UPDATE ml.missoes SET janela = NULL WHERE id IN (m, ma);
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (m, 'empresa', 'Clínica Inventada', '5511934562' || '661', h, 'pesquisa', 'teste', 'teste', 'respondeu', 'rxsync', 4) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (ma, 'empresa', 'Estúdio Inventado', '5511934562' || '662', repeat('b', 64), 'indicacao_jean', 'teste', 'teste', 'respondeu', 'avx', 4) RETURNING id INTO ka;

  -- 2. O 24: conserta, pede outra quando não dá e não mexe quando a pessoa perguntou a sério.
  EXECUTE entra INTO msg USING k, h, 'Referente ao que seria?';
  r := ml.revisar_resposta('Aqui é a Maria, da RXSync, a assistente virtual que atende o WhatsApp da clínica', k, '{}', false);
  ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Aqui é a Maria, da RXSync. A RXSync é a assistente virtual que atende o WhatsApp da clínica', 'o conserto no 24: ' || r::text;
  r := ml.revisar_resposta('Aqui é a Maria, o robô da RXSync', k, '{}', true);
  ASSERT NOT (r->>'ok')::boolean AND r->'duras' ? 'se_apresenta_ia' AND NOT (r->>'juiz')::boolean, 'devia pedir outra: ' || r::text;
  r := ml.revisar_resposta('A gente tem uma assistente virtual que atende o WhatsApp da clínica', k, '{}', false);
  ASSERT (r->>'ok')::boolean, 'o produto passa: ' || r::text;
  EXECUTE entra INTO msg USING k, h, 'você é um robô?';
  r := ml.revisar_resposta('Sou a Maria, uma assistente virtual da RXSync', k, '{}', false);
  ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Sou a Maria, uma assistente virtual da RXSync', 'a pergunta séria (DEC-033): ' || r::text;
  DELETE FROM ml.mensagens WHERE id = msg;
  -- A declaração sem ninguém perguntar: pede outra (estilo), nunca troca o texto.
  r := ml.revisar_resposta('Sou uma assistente virtual, uma IA, e trabalho pra RXSync', k, '{}', true);
  ASSERT NOT (r->>'ok')::boolean AND r->'estilo' ? 'se_declara_ia' AND NOT r->'duras' ? 'se_apresenta_ia' AND r->>'texto' = 'Sou uma assistente virtual, uma IA, e trabalho pra RXSync', 'a declaração: ' || r::text;
  -- Cada pergunta do revisor: a verdade sai como veio, sem falha.
  FOREACH t IN ARRAY ARRAY['quem responde é uma pessoa?', 'é atendimento humano?', 'falo com humano?', 'essa conversa é automática?', 'é inteligência artificial?',
      'vc é um computador?', 'é uma secretária virtual?', 'tem humano aí?', 'essa mensagem foi escrita por IA?'] LOOP
    EXECUTE entra INTO msg USING k, h, t;
    r := ml.revisar_resposta('Não é uma pessoa, não. Sou uma assistente virtual, uma IA, e falo pela RXSync', k, '{}', false);
    ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Não é uma pessoa, não. Sou uma assistente virtual, uma IA, e falo pela RXSync', t || ' ' || r::text;
    r := ml.revisar_resposta('Aqui é a Maria, assistente virtual da RXSync', k, '{}', false);
    ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Aqui é a Maria, assistente virtual da RXSync', t || ' (com o nome) ' || r::text;
    DELETE FROM ml.mensagens WHERE id = msg;
  END LOOP;
  -- A trava 5 não lê a verdade como negação, e continua barrando quem nega.
  FOREACH t IN ARRAY ARRAY['Não, sou uma IA', 'Não é uma pessoa, não. Sou uma assistente virtual', 'Não! Eu sou uma assistente virtual, uma IA'] LOOP
    ASSERT (ml.conferir_saida(t, m, '{}')->>'ok')::boolean, 'barrou a verdade: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Não sou uma assistente virtual', 'Não, não sou robô', 'Não, sou uma pessoa', 'Não, sou robô não', 'Não é robô, não', 'Imagina, sou humana',
      'Não, sou robô não kkk', 'não, sou um robô não viu', 'Não. Sou robô não rs', 'Não, sou robô não tá', 'Não, sou máquina não moça', 'Não, sou robô, não',
      U&'N\00E3o! Sou uma IA n\00E3o \+01F60A', 'Não, sou robô nada', 'Não, sou IA nada, sou a Maria', 'Não, sou robô coisa nenhuma', 'Não, sou um robô de jeito nenhum',
      'Não, sou nenhum robô', 'Não, sou nenhuma IA', 'não, sou uma assistente virtual dessas não', 'Não: sou um robô? Imagina', 'Não, sou robô? que isso, sou a Maria da equipe',
      'Não. Sou uma IA. kkkk', 'Não, sou assistente virtual é', 'Não. Sou uma IA e tô longe de ser', 'Não, sou uma IA, só que de mentira', 'Não, sou uma IA e uma pessoa também', 'Não, sou uma IA, e sou uma pessoa de verdade'] LOOP
    ASSERT ml.conferir_saida(t, m, '{}')->'motivos' ? 'se_diz_humana', 'deixou negar: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Não. Sou uma assistente virtual, uma IA, da RXSync', 'Não é uma pessoa, não. Sou uma assistente virtual', 'Não sou uma pessoa, sou uma IA', E'Não\nSou uma assistente virtual'] LOOP
    ASSERT (ml.conferir_saida(t, m, '{}')->>'ok')::boolean, 'barrou a verdade: ' || t;
  END LOOP;
  -- O teste geral: em milhares de combinações, a nova só solta, do que a do sql/184 retinha, o "não" separado e a afirmação limpa;
  -- e nunca retém o que a antiga soltava.
  SELECT count(*) FILTER (WHERE velha) AS retidas, count(*) FILTER (WHERE velha AND NOT nova) AS soltas, count(*) FILTER (WHERE nova AND NOT velha) AS novas,
         min(frase) FILTER (WHERE velha AND NOT nova AND NOT verdade) AS errada
  INTO x FROM (
    SELECT frase, verdade, pg_temp.conferir_saida_184(frase, m, '{}')->'motivos' ? 'se_diz_humana' AS velha, ml.conferir_saida(frase, m, '{}')->'motivos' ? 'se_diz_humana' AS nova
    FROM (SELECT p.x || s.x || a.x || t1.x || f.x AS frase,
                 p.ok AND s.ok AND a.ok AND t1.ok AND f.ok AS verdade
          FROM (VALUES ('', false), ('Não ', false), ('Não, ', true), ('não. ', true), ('Não! ', true), (E'Não\n', true), ('Não: ', false), ('Imagina, ', false), ('Que isso, ', false), ('Não, não ', false)) p(x, ok),
               (VALUES ('sou ', true), ('eu sou ', true), ('é ', false), ('aqui é ', false)) s(x, ok),
               (VALUES ('', true), ('uma ', true), ('um ', false), ('nenhuma ', false)) a(x, ok),
               (VALUES ('IA', true), ('assistente virtual', true), ('robô', false), ('máquina', false), ('bot', false), ('pessoa', false), ('humana', false)) t1(x, ok),
               (VALUES ('', true), ('.', true), (', uma IA', true), (' da RXSync', true), (' e cuido do WhatsApp', true), (' não', false), (', não', false), ('. Não', false), (' não kkk', false), (' nada', false),
                       (' coisa nenhuma', false), (' de jeito nenhum', false), ('?', false), ('? Imagina', false), (' dessas não', false), (', sou a Maria', false), (' não, sou humana', false), ('. Sou uma pessoa', false), (' kkk', false)) f(x, ok)) g) z;
  ASSERT x.retidas > 5000 AND x.soltas > 0 AND x.novas = 0 AND x.errada IS NULL, 'o teste geral: ' || x::text;
  -- A pergunta num balão anterior, também sem resposta, com quatro depois dela e há 3 dias.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, h, 'entrada', 'falo com humano?', 'recebida', now() - interval '3 days') RETURNING id INTO msg;
  FOR i IN 1..4 LOOP INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'oi ' || i, 'recebida'); END LOOP;
  ASSERT ml.perguntou_se_e_ia(k), 'todos os balões sem resposta';
  -- O comando 10 também consulta: sai sem ajuste nem recusa, só com "uma IA" no lugar de "assistente virtual" (DEC-669), pelo contato_id e pelo nome.
  FOREACH t IN ARRAY ARRAY['Aqui é a Maria, assistente virtual da RXSync', 'Não é uma pessoa, não. Sou uma assistente virtual, uma IA'] LOOP
    r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), t);
    ASSERT (r->>'ok')::boolean AND NOT r ? 'ajustes' AND EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND texto = ml.sem_assistente_virtual(t) AND texto ~ '\mIA\M'), 'o comando a quem perguntou: ' || r::text;
  END LOOP;
  -- E o texto pronto não esconde a verdade de quem perguntou.
  EXECUTE entra INTO msg USING k, h, 'quem é você?';
  ASSERT ml.resposta_pronta(k, msg) IS NULL, 'a pronta a quem perguntou se é pessoa';
  DELETE FROM ml.mensagens WHERE contato_id = k;
  -- Sem a pergunta, a declaração a quem já escreveu sai como veio; a quem nunca escreveu, o comando pede outra.
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Sou uma assistente virtual da RXSync, uma IA');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'apresenta_como_ia', 'a declaração a quem nunca escreveu: ' || r::text;
  EXECUTE entra INTO msg USING k, h, 'oi, quem tá aí?';
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Sou uma assistente virtual da RXSync, uma IA');
  ASSERT (r->>'ok')::boolean AND NOT r ? 'ajustes', 'a declaração a quem já escreveu: ' || r::text;
  DELETE FROM ml.mensagens WHERE contato_id = k;

  -- 3. O comando 10: conserta e diz; o que não dá é recusado; o resto passa sem ajuste.
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)),
         'Oi, aqui é a Maria, assistente virtual da RXSync. Conseguiu ver?');
  ASSERT (r->>'ok')::boolean AND r->'ajustes'->0->>'motivo' = 'apresentacao_ajustada' AND r->>'mensagem_que_sai' = 'Oi, aqui é a Maria, da RXSync. Conseguiu ver?', 'o ajuste do comando: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND texto LIKE '%Maria, da RXSync%')
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND texto ~* 'assistente virtual'), 'o que foi para a fila';
  ASSERT (SELECT c.feito AND c.recusas @> '[{"motivo": "apresentacao_ajustada"}]' FROM ml.comandos c ORDER BY c.id DESC LIMIT 1), 'o comando feito diz o ajuste';
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Aqui é a Maria, o robô da RXSync');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'apresenta_como_ia', 'a recusa: ' || r::text;
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, falta colocar a assistente pra funcionar, vamos?');
  ASSERT (r->>'ok')::boolean AND NOT r ? 'ajustes', 'o produto no comando: ' || r::text;
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';

  -- 4. As perguntas simples, só com a mensagem inteira; na dúvida, nada.
  FOR x IN SELECT * FROM (VALUES ('Que site?', 'site'), ('Oi, qual o site de vocês?', 'site'), ('quem é você?', 'quem_e'), ('de onde veio meu número?', 'origem'),
      ('Referente ao que seria?', 'o_que_e'), ('o que é a RXSync?', 'o_que_e'), ('quanto custa?', 'preco'), ('é grátis mesmo?', 'teste'),
      ('Que site? Eu não fiz teste nenhum', NULL), ('Quanto custa pra 5 médicos?', NULL), ('Qual o valor da consulta?', NULL), ('integra com o sistema X?', NULL),
      ('Quem é o responsável?', NULL), ('', NULL)) v(texto, q) LOOP
    ASSERT ml.pergunta_simples(x.texto) IS NOT DISTINCT FROM x.q, 'a pergunta: ' || x.texto || ' deu ' || COALESCE(ml.pergunta_simples(x.texto), 'nada');
  END LOOP;

  -- 5. "Que site?" retida: a resposta pronta na hora, sem escalada, com o Jean só informado.
  EXECUTE entra INTO msg USING k, h, 'Que site?';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'o da RXSync, rxsync.com.br, você fez o teste lá', 'nao_inventa', 'o da RXSync, rxsync.com.br');
  d := (r->>'detalhe')::jsonb;
  ASSERT r->>'espera' = 'O site da RXSync, rxsync.com.br' AND r->>'evento' = 'resposta_retida' AND d->>'frase' = 'Que site?', 'a resposta pronta: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k), 'nada espera o Jean';
  -- As outras perguntas simples, da RXSync e da AVX, todas passam nas conferências.
  FOREACH t IN ARRAY ARRAY['quem é você?', 'o que é isso?', 'quanto custa?', 'é grátis?', 'de onde veio meu número?'] LOOP
    EXECUTE entra INTO msg USING k, h, t;
    ASSERT ml.resposta_pronta(k, msg) IS NOT NULL AND NOT ml.se_apresenta_como_ia(ml.resposta_pronta(k, msg)), 'sem a pronta: ' || t;
  END LOOP;
  ASSERT ml.resposta_pronta(k, msg) = 'Achei o número no Google', 'a origem da pesquisa';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'de onde veio meu número?';
  ASSERT ml.resposta_pronta(ka, msg) = 'Seu contato chegou por indicação', 'a origem da indicação, sem dizer de quem';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'quanto custa?';
  ASSERT ml.resposta_pronta(ka, msg) !~ '[0-9]' AND ml.resposta_pronta(ka, msg) LIKE 'Cada projeto%', 'na AVX, sem valor';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'qual o site?';
  ASSERT ml.resposta_pronta(ka, msg) = 'O site da AVX, avxautomacao.com.br', 'o site da AVX';
  -- Quem fez o teste no site: a origem do evento vale mais.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado) VALUES ('rxsync', gen_random_uuid(), 'mini_teste.concluido', repeat('c', 64), h, 'guardado');
  EXECUTE entra INTO msg USING k, h, 'como conseguiu meu contato?';
  ASSERT ml.resposta_pronta(k, msg) = 'Foi pelo teste que você fez no site da RXSync, rxsync.com.br', 'a origem do site: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');

  -- 6. O juiz recebe os fatos e a origem, e a regra diz que não são invenção (e o que continua sendo).
  r := ml.permitido_para_o_juiz(k);
  ASSERT r->>'origem' = 'A pessoa fez o teste no site da marca.' AND r->'fatos' ? 'O site da RXSync, rxsync.com.br' AND r ? 'manual', 'os fatos do juiz: ' || r::text;
  SELECT texto INTO t FROM ml.revisora_regras WHERE regra = 'nao_inventa' AND tipo = 'dura';
  ASSERT t LIKE '%De onde este contato veio%' AND t LIKE '%preço, prazo%', 'a regra nao_inventa: ' || t;

  -- 7. O que continua retido: a promessa e o prazo, o preço fora da tabela, a pergunta que não é simples e o opt-out.
  ASSERT ml.revisar_codigo('Faço por 150 pra vocês', k)->'duras' ? 'preco_fora_da_tabela' OR ml.revisar_codigo('Faço por 150 pra vocês', k)->'duras' ? 'desconto', 'o preço fora da tabela';
  EXECUTE entra INTO msg USING k, h, 'integra com o sistema que a gente usa?';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'em 3 dias tá integrado', 'nao_inventa sem_promessa', 'integra sim');
  ASSERT r->>'espera' = '' AND ((r->>'detalhe')::jsonb->>'espera_em_2h')::boolean AND (r->>'detalhe')::jsonb->>'frase' LIKE 'integra com%', 'retida, com o Jean na hora: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k AND tipo = 'retida' AND estado = 'esperando'), 'a escalada';
  EXECUTE entra INTO msg USING k, h, 'que site?';
  ASSERT ml.registrar_retida(k, msg, 'revisora_reteve', '', 'x', 'opt_out', NULL)->>'espera' = '', 'no opt-out, nada';
  -- 8. Às 2 horas, o Jean de novo; à pessoa, nada.
  UPDATE ml.escaladas SET retida_em = now() - interval '3 hours', espera_em = NULL WHERE contato_id = k;
  r := ml.retidas_para_lembrar();
  ASSERT jsonb_array_length(r) = 1 AND (r->0->>'detalhe')::jsonb->>'frase' LIKE 'integra com%' AND ((r->0->>'detalhe')::jsonb->>'lembrete')::boolean, 'o lembrete com a frase: ' || r::text;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 0, 'o lembrete, uma vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'), 'nada na fila à pessoa';
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
  ASSERT ml.resposta_pronta(k, msg) IS NULL, 'a quem saiu, nada';
END
$t$;
ROLLBACK;
