-- 380_roteiro_pelos_fatos.sql — O roteiro da RXSync diz o que ela publicou: o preço, o link, os dias do teste e a resposta a quem usa outro sistema
-- (DEC-636, travado; trava 143; ADR 0026 do documento Padrões da operação).
-- Quem usa: o 21 (a ml.contexto_da_resposta e, no retorno, a ml.contexto_do_retorno; e a ml.registrar_retida, pela frase do roteiro).
-- Pode rodar de novo: sim (o nicho que já tem uma versão com marcador fica como está). Apaga dado: não; a versão de antes continua guardada.
-- Muda dado: uma versão nova em dois nichos, e a missão aberta que usava a trocada passa para ela, no mesmo estado. Nenhuma mensagem nasce, muda,
-- sai ou é solta, nenhuma missão é retomada e nada liga.
-- O que é:
--   1. As objeções vão à IA com o {{fato:...}} e o {{preco:...}} já trocados pela ml.com_os_fatos. A tabela guarda o marcador: a leitura do estado e a
--      próxima lista o mostram como está escrito, para quem edita não gravar o fato por cima.
--   2. A frase por momento, que sai sem a IA, também: faltou o fato, ela não sai, e vale a espera de sempre.
--   3. Os roteiros "clínicas odontológicas" e "profissionais de saúde que atendem sozinhos" ganham uma versão com os marcadores, a partir da mais
--      nova que estiver no banco. Só trechos conhecidos mudam; se sobrar um preço, um link ou os dias escritos, este arquivo falha inteiro.
-- Função recriada a partir da última versão: contexto_da_resposta (375), contexto_do_retorno (343), frase_do_roteiro_na_retida (244).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As objeções, na resposta e no retorno ----------
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql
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
  -- A pergunta (ou o "libera" dela) de mais de 24 horas: ela não responde sozinha, e o Jean decide (DEC-557). Vale por qualquer caminho.
  -- O aviso é guardado aqui mesmo, e não num nó do 21: quem para a resposta guarda o aviso.
  IF p_mensagem IS NOT NULL AND ml.pergunta_velha(m.id) THEN
    PERFORM ml.guardar_para_o_jean(m.id, 'velha');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pergunta_velha');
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
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa. O marcador das objeções vira o que a marca publicou (DEC-636).
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ml.com_os_fatos(ro.negocio, ro.objecoes),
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
    -- A ordem dos planos da RXSync (DEC-132), pelo preço e sem o nome deles (DEC-633), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do mais caro para o mais barato' ELSE 'do mais barato para o mais caro' END END,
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

CREATE OR REPLACE FUNCTION ml.contexto_do_retorno(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text; v_neg text; v_prev integer;
BEGIN
  IF NOT ml.retorno_vale(p_relacao) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_neg := (SELECT t.negocio FROM ml.tipos_crm t WHERE t.chave = r.tipo);
  v_prev := COALESCE(mi.retornos, 2);
  v_manual := COALESCE(ml.ler_manual(CASE WHEN mi.papel = 'secretaria' THEN 'prospeccao' ELSE mi.papel END), '')
           || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
           || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(v_neg, ''), '[^a-z0-9_]', '_', 'g')), '');
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- O mesmo formato da ml.contexto_da_resposta, para o 21 (modo retorno) montar o pedido como sempre, com a prospecção.
  RETURN jsonb_build_object('ok', true, 'relacao_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', v_neg,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', mi.estado = 'encerrada',
    'retorno', jsonb_build_object('numero', r.retornos_feitos + 1, 'ultimo', r.retornos_feitos + 1 >= CASE WHEN ml.tem_tres_retornos(r.id) THEN ml.retornos_maximos(r.id) ELSE v_prev END,
      'de', CASE WHEN ml.tem_tres_retornos(r.id) THEN 3 END, 'etapa', r.etapa,
      'motivo', CASE WHEN r.etapa = 'proposta_enviada' AND r.retornos_feitos = 0 THEN 'proposta'
                     WHEN r.etapa = 'agora_nao' AND r.retornos_feitos = 0 THEN 'agora_nao' ELSE 'sumiu' END),
    'manual', v_manual,
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ml.com_os_fatos(ro.negocio, ro.objecoes), 'quando_chamar', ro.quando_chamar,
                  'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, 'saiu', true)
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado = 'enviada')
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

-- ---------- 2. A frase que sai sem a IA ----------
CREATE OR REPLACE FUNCTION ml.frase_do_roteiro_na_retida(p_contato bigint, p_mensagem bigint, p_escalada bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; mi ml.missoes; ro ml.roteiros; v_texto text; v_momento text; v_frase text; v_hash text; v_fila bigint;
        v_saida bigint; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF p_contato IS NULL OR p_mensagem IS NULL OR p_escalada IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- A lista "Números que ela não responde" antes de tudo.
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' OR mi.roteiro_id IS NULL THEN RETURN NULL; END IF;
  -- Pode sair algo a este contato? (o opt-out, quem saiu, o esquecido, o bloqueado, a conversa segurada, o "parar tudo")
  IF k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL OR k.segurada_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR COALESCE((SELECT parado FROM ml.estado_geral LIMIT 1), false) THEN
    RETURN NULL;
  END IF;
  -- A última mensagem da pessoa é a desta resposta.
  IF EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k.id AND direcao = 'entrada' AND id > p_mensagem) THEN RETURN NULL; END IF;
  SELECT texto INTO v_texto FROM ml.mensagens WHERE id = p_mensagem AND contato_id = k.id AND direcao = 'entrada';
  v_momento := ml.momento_da_mensagem(v_texto);
  IF v_momento IS NULL THEN RETURN NULL; END IF;
  -- O robô (DEC-370, DEC-373, DEC-424): a resposta automática de ausência ou de saudação não recebe nada, e o segundo
  -- robô seguido também não; o "Gravar a resposta" do 21 (a ml.marcar_so_robo) descartaria a frase na mesma execução, e
  -- o aviso do 30 já teria dito que ela foi para a fila. A frase do robô vai só ao primeiro menu ou formulário.
  IF ml.entrada_automatica(k.id, false) IS NOT NULL
     OR (k.so_robo_em IS NOT NULL AND k.robo_seguidas >= 1 AND k.robo_ultima_entrada IS DISTINCT FROM p_mensagem) THEN
    RETURN NULL;
  END IF;
  -- O roteiro aprovado da missão, na marca desta conversa.
  SELECT * INTO ro FROM ml.roteiros WHERE id = mi.roteiro_id;
  IF NOT FOUND OR ro.negocio IS DISTINCT FROM COALESCE(k.marca, mi.negocio) THEN RETURN NULL; END IF;
  v_frase := NULLIF(btrim(COALESCE(ro.frases_por_momento->>v_momento, '')), '');
  IF v_frase IS NULL THEN RETURN NULL; END IF;
  -- O marcador vira o que a marca publicou; faltou o fato ou o preço, ou sobrou chave, a frase não sai (DEC-636).
  v_frase := ml.com_os_fatos(ro.negocio, v_frase);
  IF ml.tem_marcador(v_frase) THEN RETURN NULL; END IF;
  v_hash := md5(v_frase);
  -- Duas retidas do mesmo contato ao mesmo tempo: uma de cada vez, e a conferência abaixo vê a outra.
  PERFORM pg_advisory_xact_lock(hashtextextended('frase_do_roteiro:' || k.id, 0));
  -- Uma vez: a mesma frase nunca duas vezes ao contato (nem com o fato trocado, na mesma versão), e no máximo uma por conversa por dia.
  IF EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas s WHERE s.contato_id = k.id
               AND (s.frase_hash = v_hash OR (s.roteiro_id = ro.id AND s.momento = v_momento) OR (s.em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)) THEN
    RETURN NULL;
  END IF;
  -- Na janela da missão e no horário do contato.
  IF NOT (ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())) THEN RETURN NULL; END IF;
  -- Como está escrita, com o fato publicado; o 22 confere a saída de sempre.
  -- A marca primeiro (ON CONFLICT DO NOTHING): se outra retida já levou a mesma frase, esta não manda nada.
  INSERT INTO ml.frases_do_roteiro_saidas (contato_id, escalada_id, roteiro_id, momento, frase_hash)
  VALUES (k.id, p_escalada, ro.id, v_momento, v_hash)
  ON CONFLICT (contato_id, frase_hash) DO NOTHING
  RETURNING id INTO v_saida;
  IF v_saida IS NULL THEN RETURN NULL; END IF;
  v_fila := ml.enfileirar_resposta(k.id, v_frase, 'texto');
  UPDATE ml.frases_do_roteiro_saidas SET mensagem_id = v_fila WHERE id = v_saida;
  UPDATE ml.escaladas SET estado = 'usada', liberada_em = now(), usada_em = now(), frase_roteiro_em = now(), espera_em = now()
  WHERE id = p_escalada AND estado = 'esperando';
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('n8n', 'enviar', 'maria', 'contato', k.missao_id, ml.apelido_do_contato(k.id), 'frase_do_roteiro', v_momento);
  RETURN jsonb_build_object('frase', v_frase, 'momento', v_momento, 'na_fila', v_fila);
END
$fn$;
COMMENT ON FUNCTION ml.frase_do_roteiro_na_retida(bigint, bigint, bigint) IS 'Depois da segunda retenção da Revisora na prospecção (DEC-491, trava 143): a frase aprovada do roteiro para o momento reconhecido sem a IA vai à fila como está escrita, com o marcador trocado pelo que a marca publicou (DEC-636), uma vez, na janela; a escalada fica respondida por ela. Sem momento, sem frase ou sem o fato, nada (a seção 6.1).';
COMMENT ON COLUMN ml.roteiros.objecoes IS 'As objeções do nicho e como responder a cada uma. O que o negócio publica entra pelo marcador, trocado na leitura (DEC-636).';
COMMENT ON COLUMN ml.roteiros.frases_por_momento IS 'As frases que saem depois da segunda retenção da Revisora, por momento (cumprimento, nao_e_comigo, robo), aprovadas pelo Jean nesta versão; saem como estão escritas, com o marcador trocado pelo publicado; sem o fato, não saem (DEC-491, DEC-636, trava 143). Vazio: nada sai.';

-- ---------- 3. A versão nova dos dois roteiros ----------
DO $do$
DECLARE v_nicho text; ant ml.roteiros; p record; v_obj text; v_fra text; v_novo bigint; v_n integer;
BEGIN
  FOREACH v_nicho IN ARRAY ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos'] LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND r.nicho = v_nicho AND concat_ws(' ', r.objecoes, r.frases_por_momento) ~ '\{\{(fato|preco):');
    SELECT * INTO ant FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND r.nicho = v_nicho ORDER BY r.versao DESC LIMIT 1;
    CONTINUE WHEN NOT FOUND;
    v_obj := ant.objecoes;
    FOR p IN SELECT * FROM (VALUES
      ('o teste de [0-9]+ dias', 'o teste grátis'),
      ('É o [a-z0-9.]+, e o teste começa em https://[^\s,]+', 'É o {{fato:endereco}}, e o teste começa em {{fato:link_teste}}'),
      ('O Essencial é R\$ ?[0-9.,]+ por mês', 'O Essencial é {{preco:essencial.mensal}} por mês'),
      ('depois de [0-9]+ dias [^.\n]*\.', 'depois de {{fato:teste_curto}}.'),
      ('Com outro sistema que tenha página de agendamento, [^.\n]*\.', 'Com outro sistema, responder pelo que está em já uso outro sistema.'),
      ('Já uso outro sistema\. Não precisa trocar\. [^.\n]*\.', 'Já uso outro sistema. {{fato:outros_sistemas}}.'),
      ('dá para comparar nos [0-9]+ dias [^,\n]*,', 'dá para comparar no teste grátis,'),
      ('opcional, R\$ ?[0-9.,]+ uma vez', 'opcional, {{preco:implantacao}} uma vez'),
      ('mandar o link https://[^\s,]+', 'mandar o link {{fato:link_teste}}'),
      ('os preços estão no [a-z0-9.]+', 'os preços estão no {{fato:endereco}}')) x(de, para) LOOP
      v_obj := regexp_replace(v_obj, p.de, p.para, 'g');
    END LOOP;
    -- As frases por momento: só os dias do teste, no cumprimento. O roteiro sem frases continua sem.
    v_fra := regexp_replace(ant.frases_por_momento::text, 'Dá pra testar [0-9]+ dias [^?"]*, e eu', 'Dá pra testar {{fato:teste_curto}}, e eu');
    IF concat_ws(' ', v_obj, v_fra) ~* 'R\$|https?://|[0-9]+ dias|\.com\.br|[0-9] ?(mil )?rea(l|is)\M|\msemanas?( de teste)? (gr[aá]tis|gratuitas?|de graça)|(gr[aá]tis|teste) (de|por) ([0-9]+|uma|duas) semanas?' THEN
      RAISE EXCEPTION 'o roteiro "%", versão %, tem um preço, um link ou os dias do teste num trecho que este arquivo não conhece. Nada mudou.', v_nicho, ant.versao;
    END IF;
    CONTINUE WHEN v_obj IS NOT DISTINCT FROM ant.objecoes AND v_fra IS NOT DISTINCT FROM ant.frases_por_momento::text;
    INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo, frases_por_momento)
    VALUES (ant.negocio, ant.nicho, ant.versao + 1, ant.abertura_a, ant.abertura_b, v_obj, ant.quando_chamar, ant.pesquisa,
            'o preço, o link, os dias do teste e a resposta a quem usa outro sistema vêm do que a RXSync publicou (DEC-636)', v_fra::jsonb)
    RETURNING id INTO v_novo;
    -- A missão aberta que usava a versão trocada responde pela nova; o estado dela, a fila e as mensagens ficam como estão.
    UPDATE ml.missoes SET roteiro_id = v_novo WHERE roteiro_id = ant.id AND estado <> 'encerrada';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    RAISE NOTICE 'roteiro "%": da versão % para a %, com % missão(ões) aberta(s)', v_nicho, ant.versao, ant.versao + 1, v_n;
  END LOOP;
END
$do$;
