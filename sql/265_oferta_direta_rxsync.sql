-- 265_oferta_direta_rxsync.sql — A prospecção fria da RXSync por oferta direta: as aberturas novas de dentistas e
-- psicólogas, valendo já, e a resposta que explica e oferece o teste (DEC-516, trava 151; muda em parte a trava 126).
-- Quem usa: o 20 (a ml.de_quem), o 04 (a ml.conferir_troca), o 78 (a ml.lote_do_dia, pela ml.abertura_do_nicho), o 74, o 76 e o 83 (a ml.abertura_vale, a
--   ml.totais_das_frentes e a ml.contatos_medidos), o 10 (a ml.guardar_roteiro reconhece a versão), o 21 (a
--   ml.oferta_direta_da_conversa) e o 24 (a regra nao_vende_cedo).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, UPDATE pelo nome da regra; a versão nova do
--   roteiro e a troca da fila só na primeira vez). Apaga dado: não. Nada sai, nada é solto e nada liga: a mensagem que
--   estava na fila, retida ou segurada continua no mesmo estado, só com o texto novo.
-- O que é: a ordem do Jean de 22/12/2026 (47 receberam a abertura por pergunta, e nenhum se interessou).
--   1. a ml.roteiros ganha a aprovada_em: o Jean aprovou o texto exato daquela versão, e a ml.abertura_do_nicho não espera
--      ela sair numa prospecção. Só um sql/ grava essa coluna; todo outro roteiro continua esperando (trava 126);
--   2. a ml.abertura_vale aceita a oferta direta só palavra por palavra (a A e a B aprovadas, com a saudação da hora): ela
--      cita "assistente virtual" (o produto, não a Maria); o resto continua recusado;
--   3. a versão nova dos roteiros "clínicas odontológicas" e "profissionais de saúde que atendem sozinhos", com as
--      objeções respondidas com fato e as frases por momento; as prospecções abertas passam a responder por ela;
--   4. as aberturas antigas dos dois nichos que ainda não saíram ficam com o texto novo, metade A e metade B;
--   5. a regra nao_vende_cedo da Revisora não vale na prospecção fria da RXSync;
--   6. a conta da Analista e os totais da Diretora separam quem recebeu a abertura nova;
--   7. o fato da agenda: só o Reservio conecta direto. A frase que dizia que o Google Agenda conecta é trocada nos roteiros
--      e nas missões da RXSync que não acabaram;
--   8. a resposta fixa diz "da RXSync" e "da AVX", também quando a missão traz só o nome;
--   9. a troca do número não avisa a prospecção que a cerca pausada segura (DEC-518).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A versão com o texto aprovado ----------
ALTER TABLE ml.roteiros ADD COLUMN IF NOT EXISTS aprovada_em timestamptz;
COMMENT ON COLUMN ml.roteiros.aprovada_em IS 'Quando passou a valer a versão cujo texto exato das aberturas o Jean aprovou por PR (DEC-516, trava 151): ela vale sem esperar sair numa prospecção. Só um sql/ grava; vazio, a espera de sempre (trava 126).';

-- As duas aberturas aprovadas, palavra por palavra. A saudação do começo pode ser a da hora do envio (DEC-515).
CREATE OR REPLACE FUNCTION ml.oferta_direta_texto(p_versao text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_versao
    WHEN 'a' THEN 'Oi, bom dia! Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. São 7 dias grátis, sem cartão, e eu te ajudo a configurar por aqui. Quer testar?'
    WHEN 'b' THEN 'Oi, bom dia! Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. São 7 dias grátis, sem cartão, e eu te ajudo a configurar por aqui. Depois é R$ 299 por mês, sem fidelidade. Quer testar?'
  END;
$fn$;
COMMENT ON FUNCTION ml.oferta_direta_texto(text) IS 'A abertura por oferta direta da RXSync, a A ou a B, como o Jean aprovou em 22/12/2026 (DEC-516, trava 151). Um balão só.';
REVOKE ALL ON FUNCTION ml.oferta_direta_texto(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.oferta_direta(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE regexp_replace(btrim(COALESCE(p_texto, '')), '^Oi, (boa tarde|boa noite)!', 'Oi, bom dia!')
    WHEN ml.oferta_direta_texto('a') THEN 'a' WHEN ml.oferta_direta_texto('b') THEN 'b' END;
$fn$;
COMMENT ON FUNCTION ml.oferta_direta(text) IS 'O texto é a oferta direta aprovada da RXSync, inteira (a ou b), com qualquer saudação da hora? Senão, nada (DEC-516, trava 151).';
REVOKE ALL ON FUNCTION ml.oferta_direta(text) FROM PUBLIC;

-- ---------- 2. A abertura que vale ----------
-- A do sql/240 com a oferta direta aprovada; o resto é igual.
CREATE OR REPLACE FUNCTION ml.abertura_vale(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := btrim(COALESCE(p_texto, ''));
BEGIN
  -- A oferta direta da RXSync que o Jean aprovou palavra por palavra (DEC-516): só ela, inteira, passa pelas regras abaixo.
  IF ml.oferta_direta(p_texto) IS NOT NULL THEN RETURN NULL; END IF;
  IF t = '' OR length(t) > 300 THEN RETURN 'abertura_tamanho'; END IF;
  IF array_length(regexp_split_to_array(t, E'\n'), 1) > 3 THEN RETURN 'abertura_linhas'; END IF;
  IF length(t) - length(replace(t, '?', '')) <> 1 THEN RETURN 'abertura_pergunta'; END IF;
  -- Os emojis da trava 6 e os símbolos que o WhatsApp mostra como emoji (setas, relógio, estrela, marca registrada).
  IF t ~ '[\U0001F000-\U0001FAFF\u2190-\u21FF\u2300-\u23FF\u2460-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299\uFE0F\u200D\u00A9\u00AE\u2122]' THEN
    RETURN 'abertura_emoji';
  END IF;
  IF t ~* '(https?://|www\.)' THEN RETURN 'abertura_link'; END IF;
  -- "IA" só em maiúsculas (ou "I.A."): "eu ia perguntar" não é a IA.
  IF t ~ '(\mIA\M|\mI\.A\.?)' OR t ~* '(intelig[eê]ncia artificial|\mrob[oô]|assistente virtual|\mjean\M)' THEN RETURN 'abertura_cita_ia'; END IF;
  -- Para fora, um nome só: a Maria (DEC-314, DEC-484, trava 144).
  IF t ~* '\mMaria\s+Lu[ií][sz]a\M' THEN RETURN 'abertura_nome'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.abertura_vale(text) IS 'A abertura que a cerca aceita (DEC-214, DEC-484): 1 a 3 linhas, até 300 letras, uma pergunta, sem emoji, link, IA nem o Jean, e só com o nome "Maria" (nunca "Maria Luísa"); ou a oferta direta da RXSync, palavra por palavra (DEC-516). Devolve o motivo da recusa ou nada.';
REVOKE ALL ON FUNCTION ml.abertura_vale(text) FROM PUBLIC;

-- A do sql/194 com a versão de texto aprovado valendo já; o resto é igual.
CREATE OR REPLACE FUNCTION ml.abertura_do_nicho(p_nicho text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t ml.testes_li; ro ml.roteiros;
BEGIN
  SELECT * INTO t FROM ml.testes_li WHERE nicho = p_nicho;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT r.* INTO ro FROM ml.roteiros r
  WHERE r.negocio = t.negocio
    AND (CASE WHEN t.roteiro_nicho IS NOT NULL THEN r.nicho = t.roteiro_nicho ELSE ml.chave_do_nicho(r.nicho) = t.nicho END)
  ORDER BY r.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- Testada: a versão que vale já saiu pelo menos uma vez, numa primeira mensagem enviada; ou o Jean aprovou o texto
  -- exato dela por PR (aprovada_em, DEC-516), e ela vale sem essa espera.
  IF ro.aprovada_em IS NULL AND NOT EXISTS (SELECT 1 FROM ml.missoes mi JOIN ml.lotes l ON l.missao_id = mi.id AND l.tipo = 'primeiro'
                 JOIN ml.mensagens m ON m.lote_id = l.id AND m.estado = 'enviada'
                 WHERE mi.roteiro_id = ro.id) THEN
    RETURN NULL;
  END IF;
  IF ml.abertura_vale(ro.abertura_a) IS NOT NULL OR (ro.abertura_b IS NOT NULL AND ml.abertura_vale(ro.abertura_b) IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  RETURN jsonb_build_object('roteiro_id', ro.id, 'nicho', ro.nicho, 'versao', ro.versao,
    'abertura_a', ro.abertura_a, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes, 'quando_chamar', ro.quando_chamar);
END
$fn$;
COMMENT ON FUNCTION ml.abertura_do_nicho(text) IS 'A abertura testada do nicho (DEC-418, trava 126): o roteiro que vale do nicho, no negócio dele, só se já saiu numa primeira mensagem ou se o Jean aprovou o texto exato por PR (aprovada_em, DEC-516), e se as aberturas passam na ml.abertura_vale; senão, nada (o nicho não recebe abordagem). Uma abertura de um nicho nunca vai a outro.';
REVOKE ALL ON FUNCTION ml.abertura_do_nicho(text) FROM PUBLIC;

-- ---------- 3. A conversa que responde pela oferta direta ----------
-- A prospecção fria da RXSync: a Maria escreveu primeiro a quem não pediu contato. Quem chegou pelo site e a AVX, não.
CREATE OR REPLACE FUNCTION ml.oferta_direta_da_conversa(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.contato_a_frio(p_contato)
     AND EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.id = p_contato AND mi.negocio = 'rxsync' AND COALESCE(k.marca, 'rxsync') = 'rxsync');
$fn$;
COMMENT ON FUNCTION ml.oferta_direta_da_conversa(bigint) IS 'Workflow 21: esta conversa é da prospecção fria da RXSync, e a resposta já explica e oferece o teste (DEC-516, trava 151); nunca a AVX nem quem chegou pelo site.';
REVOKE ALL ON FUNCTION ml.oferta_direta_da_conversa(bigint) FROM PUBLIC;

-- ---------- 4. A regra da Revisora ----------
UPDATE ml.revisora_regras SET texto = 'Se a pessoa só cumprimentou ou ainda não respondeu à pergunta da abertura, a mensagem não explica o produto. Exceção, sempre sim: na RXSync, se ela escreveu primeiro a quem não pediu contato, a resposta a uma pessoa já explica e oferece o teste. A robô de atendimento, nunca explica.'
WHERE regra = 'nao_vende_cedo';

-- ---------- 5. A conta só de quem recebeu a abertura nova ----------
CREATE OR REPLACE FUNCTION ml.abertura_nova_desde(p_frente bigint)
RETURNS timestamptz
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT max(r.aprovada_em) FROM ml.frentes f
  JOIN ml.testes_li t ON t.nicho = f.nicho
  JOIN ml.roteiros r ON r.negocio = f.negocio
    AND (CASE WHEN t.roteiro_nicho IS NOT NULL THEN r.nicho = t.roteiro_nicho ELSE ml.chave_do_nicho(r.nicho) = t.nicho END)
  WHERE f.id = p_frente;
$fn$;
COMMENT ON FUNCTION ml.abertura_nova_desde(bigint) IS 'Desde quando a frente usa a abertura de texto aprovado (DEC-516); nada, se o nicho não tem uma.';
REVOKE ALL ON FUNCTION ml.abertura_nova_desde(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.contatos_medidos(p_frente bigint, p_desde timestamptz)
RETURNS TABLE(contato_id bigint, primeira_em timestamptz, respondeu boolean, saiu boolean)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id, min(COALESCE(m.enviada_em, m.criada_em)),
    EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL)
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac),
    EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
  FROM ml.contatos k
  JOIN ml.missoes mi ON mi.id = k.missao_id
  JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada'
  WHERE mi.frente_id = p_frente
  GROUP BY k.id, k.numero_hmac
  HAVING min(COALESCE(m.enviada_em, m.criada_em)) < now() - interval '3 days'
     AND min(COALESCE(m.enviada_em, m.criada_em)) >= GREATEST(COALESCE(p_desde, '-infinity'::timestamptz),
                                                              -- Só quem recebeu a abertura aprovada que vale (DEC-516).
                                                              COALESCE(ml.abertura_nova_desde(p_frente), '-infinity'::timestamptz));
$fn$;
COMMENT ON FUNCTION ml.contatos_medidos(bigint, timestamptz) IS 'A Analista (DEC-280): os contatos da frente com a primeira mensagem há mais de 3 dias, desde uma hora, com a resposta e o pedido para sair; só números. A entrada automática da empresa não conta como resposta (DEC-492); com uma abertura de texto aprovado, só os que vieram depois dela (DEC-516).';
REVOKE ALL ON FUNCTION ml.contatos_medidos(bigint, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.totais_das_frentes()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH k AS (
    SELECT mi.frente_id, k.id, k.numero_hmac, mi.id AS missao_id,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada') AS recebeu,
      (SELECT min(m.enviada_em) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada') AS primeira_em,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.automatica IS NULL) AS respondeu
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE mi.frente_id IS NOT NULL)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio,
    'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta, 'meta_por', COALESCE(f.meta_por, 'partida'),
    'contatos', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu),
    'respostas', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu AND k.respondeu),
    -- A abertura trocada por texto aprovado (DEC-516): desde quando vale e só quem a recebeu, para a frente não ser
    -- julgada pela abertura que saiu.
    'abertura_nova', (SELECT jsonb_build_object('desde', to_char(d.em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'),
                        'contatos', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.primeira_em >= d.em),
                        'respostas', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.primeira_em >= d.em AND k.respondeu))
                      FROM (SELECT ml.abertura_nova_desde(f.id) AS em) d WHERE d.em IS NOT NULL),
    'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                   WHERE ml.ordem_da_etapa(r.etapa) >= 3
                     AND (r.contato_id IN (SELECT k.id FROM k WHERE k.frente_id = f.id)
                          OR r.missao_origem_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id))),
    'pedidos_para_sair', (SELECT count(DISTINCT b.numero_hmac) FROM k JOIN ml.bloqueios b ON b.numero_hmac = k.numero_hmac
                          WHERE k.frente_id = f.id),
    'gasto_reais', (SELECT round(COALESCE(sum(x.custo_reais), 0), 2) FROM ml.diario x
                    WHERE x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id)),
    'leads_prontos', (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
                        AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL)
    ) ORDER BY f.id), '[]')
  FROM ml.frentes f WHERE f.estado <> 'fora';
$fn$;
COMMENT ON FUNCTION ml.totais_das_frentes() IS 'Workflow 76: os totais de cada frente para a Diretora (DEC-207, DEC-217, DEC-243): a meta da frente e quem a pôs (DEC-288), contatos, respostas, resultados, pedidos para sair, gasto e leads prontos; nenhuma conversa, nome nem número. A entrada automática da empresa não conta como resposta (DEC-492); com a abertura trocada por texto aprovado, também quantos a receberam e responderam (DEC-516).';
REVOKE ALL ON FUNCTION ml.totais_das_frentes() FROM PUBLIC;

-- ---------- 6. A versão nova dos dois roteiros, as prospecções abertas e a fila ----------
DO $do$
DECLARE n record; ant ml.roteiros; v_novo bigint; v_chaves text[]; v_mis bigint[]; v_fila integer; v_msgs bigint[];
BEGIN
  FOR n IN SELECT * FROM (VALUES ('dentistas', 'clínicas odontológicas'),
                                 ('psicologas', 'profissionais de saúde que atendem sozinhos')) x(nicho, roteiro) LOOP
    v_chaves := ARRAY[n.nicho, ml.chave_do_nicho(n.roteiro)];
    -- O roteiro que o nicho usa hoje (o do sql/206); sem ele no banco (o de teste, vazio), nada entra.
    SELECT r.* INTO ant FROM ml.roteiros r
    WHERE r.negocio = 'rxsync'
      AND r.nicho = COALESCE((SELECT t.roteiro_nicho FROM ml.testes_li t WHERE t.nicho = n.nicho AND t.negocio = 'rxsync'), r.nicho)
      AND ml.chave_do_nicho(r.nicho) = ANY (v_chaves)
    ORDER BY r.id DESC LIMIT 1;
    CONTINUE WHEN NOT FOUND;
    -- De novo: a oferta direta já entrou neste nicho, e uma versão mais nova pode ter vindo depois dela.
    CONTINUE WHEN EXISTS (SELECT 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND r.nicho = ant.nicho AND r.aprovada_em IS NOT NULL);
    INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo, frases_por_momento, aprovada_em)
    VALUES ('rxsync', ant.nicho, (SELECT max(r.versao) + 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND r.nicho = ant.nicho),
      ml.oferta_direta_texto('a'), ml.oferta_direta_texto('b'),
      'Como conduzir. A pessoa respondeu qualquer coisa, a próxima mensagem já diz o que é, o que resolve e oferece o teste de 7 dias. Nada de repetir a pergunta nem de fazer pergunta de diagnóstico antes de explicar. No máximo uma pergunta, só a que leva ao próximo passo.
O que é isso, como funciona. Uma assistente virtual da RXSync que responde o WhatsApp do consultório enquanto a pessoa atende, à noite e nos picos, passa valor e horário, marca na agenda e encaminha à equipe do consultório o que for clínico. Oferecer o teste.
Qual site. É o rxsync.com.br, e o teste começa em https://rxsync.com.br/contratar.html
Quanto custa. O Essencial é R$ 299 por mês, sem fidelidade, depois de 7 dias grátis sem cartão. Oferecer o teste.
Como fica a agenda. A agenda da RXSync vem em todos os planos, e a assistente marca nela. Só o Reservio conecta direto com a assistente. Do Google Agenda, do Outlook ou do Calendário do Mac dá para trazer a agenda por um arquivo, sem ligar a conta. Com outro sistema que tenha página de agendamento, ela manda ao paciente o link da própria clínica.
Já uso outro sistema. Não precisa trocar. Dizer como a assistente trabalha com ele, pelo que está em agenda. Se já usa outra assistente de WhatsApp, dizer que dá para comparar nos 7 dias grátis, sem falar mal da outra.
Já tenho secretária. A assistente não tira o lugar dela, cuida do que chega fora do horário e quando a recepção está ocupada, e a recepção acompanha tudo e assume qualquer conversa quando quiser.
É robô? Se a pergunta é sobre a assistente, é uma assistente virtual, uma IA, que se apresenta assim ao paciente e passa para a equipe o que for clínico. Se é sobre quem escreve, dizer que é uma assistente virtual, uma IA, da RXSync, e seguir.
Não tenho tempo. A Maria ajuda a configurar por ali mesmo. Quem prefere receber tudo pronto tem a implantação completa, opcional, R$ 999 uma vez só.
Manda informação. Dizer o que é e o que resolve em duas frases e mandar o link https://rxsync.com.br/contratar.html, em que a pessoa cria a conta do teste grátis. Os planos e os preços estão no rxsync.com.br
Não tenho interesse. Agradecer, deixar a porta aberta e parar, sem nenhuma pergunta.',
      'Quando a pessoa topar o teste, pedir o link, perguntar como começa ou pedir para falar com a equipe; também quando pedir desconto ou qualquer coisa fora da tabela. Chamar é só o aviso, a conversa segue.',
      ant.pesquisa, 'a oferta direta no lugar da pergunta, 47 receberam e nenhum se interessou (DEC-516)',
      '{
  "cumprimento": "Oi! A gente tem uma assistente virtual que responde o WhatsApp do consultório enquanto você atende, passa valor e já marca o horário. Dá pra testar 7 dias grátis, sem cartão, e eu te ajudo a configurar. Te mando o link?",
  "nao_e_comigo": "Obrigada por avisar. Com quem eu falo sobre isso, e qual o melhor horário?",
  "robo": "Aqui é a Maria, da RXSync. Não é pra marcar consulta, queria falar com quem cuida do WhatsApp do consultório. Você consegue me encaminhar?"
}'::jsonb, now())
    RETURNING id INTO v_novo;
    -- As prospecções abertas destes nichos (também as pausadas) respondem pela versão nova.
    SELECT array_agg(mi.id) INTO v_mis FROM ml.missoes mi JOIN ml.roteiros r ON r.id = mi.roteiro_id
    WHERE mi.papel = 'prospeccao' AND mi.negocio = 'rxsync' AND mi.estado <> 'encerrada' AND NOT mi.permanente
      AND ml.chave_do_nicho(r.nicho) = ANY (v_chaves);
    UPDATE ml.missoes SET roteiro_id = v_novo WHERE id = ANY (v_mis);
    -- A abertura antiga que ainda não saiu (na fila, retida ou segurada) fica com o texto novo, no mesmo estado, com o
    -- mesmo motivo e no mesmo lote, metade com a A e metade com a B. Fora: a que está saindo agora, a que talvez já tenha
    -- saído (envio incerto) e a primeira mensagem a quem a empresa indicou.
    SELECT array_agg(x.id) INTO v_msgs
    FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id AND l.tipo = 'primeiro' JOIN ml.contatos k ON k.id = x.contato_id
    WHERE k.missao_id = ANY (v_mis) AND k.origem IN ('pesquisa', 'indicacao_jean') AND x.direcao = 'saida' AND x.tipo = 'texto'
      AND x.parte_de IS NULL AND NOT x.retorno AND x.texto IS NOT NULL AND x.estado IN ('na_fila', 'retida')
      AND COALESCE(x.motivo, '') <> 'envio_incerto'
      AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
    WITH lista AS (SELECT x.id, x.contato_id, CASE WHEN row_number() OVER (ORDER BY x.contato_id, x.id) % 2 = 1 THEN 'a' ELSE 'b' END AS v
                   FROM ml.mensagens x WHERE x.id = ANY (v_msgs)),
    versao AS (UPDATE ml.contatos k SET versao = lista.v FROM lista WHERE k.id = lista.contato_id RETURNING k.id)
    UPDATE ml.mensagens x SET texto = ml.oferta_direta_texto(lista.v),
      texto_aprovado = CASE WHEN x.texto_aprovado IS NOT NULL THEN ml.oferta_direta_texto(lista.v) END
    FROM lista WHERE x.id = lista.id;
    GET DIAGNOSTICS v_fila = ROW_COUNT;
    -- A abertura antiga já partida em balões, sem nenhum enviado: os outros balões dela saem, e fica o texto novo inteiro.
    UPDATE ml.mensagens p SET estado = 'descartada', motivo = 'substituida'
    WHERE p.parte_de = ANY (v_msgs) AND p.estado IN ('na_fila', 'retida');
    -- A escolha da Analista era de uma abertura antiga, e a análise aberta olhava para ela.
    UPDATE ml.frentes SET abertura_escolhida = NULL WHERE nicho = n.nicho AND negocio = 'rxsync' AND abertura_escolhida IS NOT NULL;
    UPDATE ml.analises a SET estado = 'recusada', motivo = 'roteiro_mudou', feita_em = COALESCE(a.feita_em, now())
    FROM ml.frentes f WHERE f.id = a.frente_id AND f.nicho = n.nicho AND f.negocio = 'rxsync' AND a.estado IN ('sinal', 'pedido');
    RAISE NOTICE 'nicho %: o roteiro %, % prospecções abertas e % aberturas por sair com o texto novo',
      n.nicho, v_novo, COALESCE(cardinality(v_mis), 0), v_fila;
  END LOOP;
END
$do$;

-- ---------- 7. O fato da agenda: só o Reservio conecta direto ----------
-- A frase que diz ou sugere que o Google Agenda, o Outlook ou o Calendário do Mac se conectam vira o fato certo. A que já
-- fala do arquivo ou diz que não conecta fica.
CREATE OR REPLACE FUNCTION ml.corrigir_agenda_do_google(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := p_texto; f text; v_ja boolean := false;
  CERTA constant text := 'Só o Reservio conecta direto com a assistente. Do Google Agenda, do Outlook ou do Calendário do Mac dá para trazer a agenda por um arquivo, sem ligar a conta';
BEGIN
  IF t IS NULL OR t !~* '(google agenda|agenda d[ao] google|google calendar|outlook|calend[aá]rio do (mac|iphone))' THEN RETURN t; END IF;
  FOR f IN SELECT btrim(x[1], E' \t,;') FROM regexp_matches(t, '[^.!?;\n]+', 'g') x LOOP
    CONTINUE WHEN f !~* '(google agenda|agenda d[ao] google|google calendar|outlook|calend[aá]rio do (mac|iphone))'
               OR f ~* '(arquivo|\mics\M|import|export|n[aã]o (se )?(conecta|integra|liga))';
    t := replace(t, f, CASE WHEN v_ja THEN 'A agenda da RXSync vem em todos os planos' ELSE CERTA END);
    v_ja := true;
  END LOOP;
  RETURN t;
END
$fn$;
COMMENT ON FUNCTION ml.corrigir_agenda_do_google(text) IS 'Troca a frase que diz que o Google Agenda, o Outlook ou o Calendário do Mac se conectam pelo fato certo: só o Reservio conecta direto; os outros entram por arquivo (DEC-516).';
REVOKE ALL ON FUNCTION ml.corrigir_agenda_do_google(text) FROM PUBLIC;

UPDATE ml.roteiros SET objecoes = ml.corrigir_agenda_do_google(objecoes)
WHERE negocio = 'rxsync' AND objecoes IS DISTINCT FROM ml.corrigir_agenda_do_google(objecoes);
UPDATE ml.missoes mi SET objetivo = left(ml.corrigir_agenda_do_google(mi.objetivo), 2000),
  pode_dizer = ARRAY(SELECT ml.corrigir_agenda_do_google(x) FROM unnest(mi.pode_dizer) WITH ORDINALITY u(x, o) ORDER BY o)
WHERE mi.estado <> 'encerrada' AND (mi.negocio = 'rxsync' OR mi.marca = 'rxsync')
  AND (mi.objetivo IS DISTINCT FROM ml.corrigir_agenda_do_google(mi.objetivo)
       OR EXISTS (SELECT 1 FROM unnest(mi.pode_dizer) x WHERE x IS DISTINCT FROM ml.corrigir_agenda_do_google(x)));

-- ---------- 8. "Da RXSync" e "da AVX" ----------
-- A do sql/031, com as duas marcas no feminino também sem o artigo na missão.
CREATE OR REPLACE FUNCTION ml.de_quem(p_nome text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_nome ~* '^a ' THEN 'da ' || substr(p_nome, 3) WHEN p_nome ~* '^o ' THEN 'do ' || substr(p_nome, 3)
              WHEN p_nome ~* '^as ' THEN 'das ' || substr(p_nome, 4) WHEN p_nome ~* '^os ' THEN 'dos ' || substr(p_nome, 4)
              WHEN p_nome ~* '^(rxsync|avx)\M' THEN 'da ' || p_nome
              ELSE 'de ' || COALESCE(p_nome, '') END;
$fn$;
COMMENT ON FUNCTION ml.de_quem(text) IS 'As respostas fixas: "da AVX", "do Jean", com o artigo de quem a missão diz (DEC-146); a RXSync e a AVX, "da" também sem o artigo (DEC-516).';
REVOKE ALL ON FUNCTION ml.de_quem(text) FROM PUBLIC;

-- ---------- 9. A troca do número com a cerca pausada ----------
-- A do sql/108 sem a missão que a cerca segura (pausada_pela, DEC-518); o resto é igual.
CREATE OR REPLACE FUNCTION ml.conferir_troca(p_estado text, p_dono text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t ml.trocas_de_numero; n integer := 0;
  v_dono text := CASE WHEN p_dono ~ '^[0-9a-f]{64}$' THEN p_dono END;
BEGIN
  PERFORM 1 FROM ml.estado_geral WHERE id FOR UPDATE;
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF NOT FOUND THEN
    IF p_estado = 'open' AND v_dono IS NOT NULL THEN
      UPDATE ml.estado_geral SET dono_hmac = v_dono WHERE id AND dono_hmac IS DISTINCT FROM v_dono;
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id, 'motivo', 'desligado');
  END IF;
  IF t.pedida_em <= now() - interval '30 minutes' THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id);
  END IF;
  IF p_estado = 'fechado' THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = fechado_seguidos + 1,
      desconectou_em = CASE WHEN fechado_seguidos + 1 >= 2 THEN COALESCE(desconectou_em, now()) ELSE desconectou_em END
    WHERE id = t.id RETURNING * INTO t;
    IF t.fechado_seguidos = 2 THEN RETURN jsonb_build_object('acao', 'desconectou', 'troca_id', t.id); END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF p_estado IS DISTINCT FROM 'open' THEN RETURN jsonb_build_object('acao', 'nada'); END IF;
  -- Conectada: com os dois donos conhecidos, só outro dono é o número novo; sem eles, só depois de desconectar.
  IF (v_dono IS NOT NULL AND t.dono_antigo IS NOT NULL AND v_dono = t.dono_antigo)
     OR ((v_dono IS NULL OR t.dono_antigo IS NULL) AND t.desconectou_em IS NULL) THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = 0 WHERE id = t.id AND fechado_seguidos <> 0;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  UPDATE ml.estado_geral SET instancia_ativa = 'principal', numero_no_ar = true, numero_conferido_em = now(),
    dono_hmac = COALESCE(v_dono, dono_hmac) WHERE id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k.id, k.numero_hmac, NULL, 'saida', ml.texto_do_numero_novo(), 'fixa', 'na_fila'
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.tipo <> 'grupo' AND k.pausado_em IS NULL AND k.estado <> 'saiu'
    AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento'
    -- Na missão da empresa com a cerca pausada, ela só responde: o aviso seria iniciativa dela (DEC-518).
    AND mi.pausada_pela IS NULL
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em > now() - interval '7 days')
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac);
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE ml.trocas_de_numero SET estado = 'feita', acabou_em = now(), avisos = n WHERE id = t.id;
  RETURN jsonb_build_object('acao', 'feita', 'troca_id', t.id, 'avisos', n);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_troca(text, text) IS 'Workflow 04: anota o dono da instância (o HMAC, nunca o número) e, com a troca aberta, confere que outro dono conectou (sem o dono, a instância desconectada duas vezes seguidas e depois conectada): as conversas em andamento recebem o aviso do número novo, na fila, menos as da prospecção que a cerca pausada segura (DEC-518); sem trocar em 30 minutos, nada muda (seção 7.9, trava 78, DEC-307).';
REVOKE ALL ON FUNCTION ml.conferir_troca(text, text) FROM PUBLIC;
