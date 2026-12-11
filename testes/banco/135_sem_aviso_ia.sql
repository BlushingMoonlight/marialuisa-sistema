-- Teste: o aviso de IA saiu inteiro (sql/135, DEC-347). A primeira mensagem de prospecção sai sem o balão "assistente
-- virtual", também com o touch point marcado à força; para fora, um nome só (a Maria) e a marca no feminino (DEC-314,
-- que fica); a trava 35 compara com o texto aprovado; o painel e o resumo da semana não medem nem comparam o aviso; as
-- funções só dele não existem; o limite de nunca negar ser IA (DEC-033) continua. Dados inventados.
BEGIN;
DO $t$
DECLARE
  m bigint; ma bigint; lt bigint; la bigint; k bigint; ka bigint; x bigint; b text[];
  assunto text := 'Vi que você começou um cadastro no nosso site umas semanas atrás e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?';
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'a AVX', false) RETURNING id INTO ma;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (m, 'primeiro', true) RETURNING id INTO lt;
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (ma, 'primeiro', true) RETURNING id INTO la;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'pessoa', 'Pessoa Inventada', '5511900' || '000135', encode(sha256('sem-aviso-135'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (ma, 'empresa', 'Construtora Inventada', '5548900' || '000135', encode(sha256('sem-aviso-135-avx'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', true)
  RETURNING id INTO ka;

  -- 1. Os touch points do aviso saíram: desligados, não construídos, e o comando não os liga.
  ASSERT (SELECT bool_and(NOT ligado AND NOT construido) FROM ml.touch_points WHERE nome IN ('rxsync.aviso_ia', 'avx.aviso_ia')), 'o aviso de IA ainda liga';
  ASSERT (ml.mudar_touch_point('{"acao": "ligar", "nome": "avx.aviso_ia"}')->>'motivo') = 'ainda_nao_construido', 'o comando ligou o aviso da AVX';
  -- Marcado à força, nada muda.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.aviso_ia', 'avx.aviso_ia');

  -- 2. O caso de produção (com um nome inventado): a primeira mensagem sai como foi aprovada, com o nome e a marca
  -- acertados, sem o balão do aviso e sem citar a IA.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k, numero_hmac, lt, 'saida', 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'texto', 'na_fila'
  FROM ml.contatos WHERE id = k RETURNING id INTO x;
  PERFORM ml.separar_abertura(x);
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY['Oi, Fulana, tudo bem? Aqui é a Maria, da RXSync. ' || assunto], 'a primeira mensagem: ' || array_to_string(b, ' | ');
  ASSERT NOT (SELECT aviso_ia FROM ml.mensagens WHERE id = x), 'marcou o aviso';
  ASSERT (SELECT texto_aprovado FROM ml.mensagens WHERE id = x) = 'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto, 'o texto aprovado';
  -- A trava 35 ainda reconhece a mesma mensagem aprovada.
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)),
                              'Oi, Fulana, tudo bem? Aqui é a Maria Luísa, do RXSync. ' || assunto) = 'ja_na_fila', 'a trava 35 não reconheceu';
  DELETE FROM ml.mensagens WHERE id = x OR parte_de = x;

  -- 3. Em linhas, um balão por linha, na ordem, sem o aviso na frente (a AVX também).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT ka, numero_hmac, la, 'saida', E'Boa tarde!\nAqui é a Maria Luísa, do AVX\nVocês estão com alguma obra para este ano?', 'texto', 'na_fila'
  FROM ml.contatos WHERE id = ka RETURNING id INTO x;
  ASSERT ml.separar_abertura(x), 'não separou';
  b := ARRAY(SELECT texto FROM ml.mensagens WHERE id = x OR parte_de = x ORDER BY id);
  ASSERT b = ARRAY['Boa tarde!', 'Aqui é a Maria, da AVX', 'Vocês estão com alguma obra para este ano?'], 'em linhas: ' || array_to_string(b, ' | ');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE (id = x OR parte_de = x) AND (texto ~* 'assistente virtual' OR estado = 'retida')), 'citou a IA ou reteve';

  -- 4. O painel e o resumo da semana não medem nem comparam o aviso; as funções dele saíram.
  ASSERT NOT (ml.painel_touch_points() ? 'aviso_ia'), 'o painel mede o aviso';
  ASSERT NOT (ml.resumo_da_semana(current_date) ? 'aviso_ia'), 'o resumo compara o aviso';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                     WHERE n.nspname = 'ml' AND p.proname IN ('texto_aviso_ia', 'abertura_sem_saudacao', 'apresenta_de_novo', 'medir_aviso_ia',
                                                               'taxa_das_primeiras', 'comparar_aviso_ia', 'acertar_aviso_antigo')),
    'sobrou função do aviso de IA';

  -- 5. O limite fica (DEC-033): a mensagem em que ela diria ser uma pessoa continua retida.
  ASSERT NOT (ml.conferir_saida('Sou uma pessoa de verdade, não sou robô', m, ARRAY['', ''])->>'ok')::boolean, 'o "sou uma pessoa" passou';
END
$t$;
ROLLBACK;
