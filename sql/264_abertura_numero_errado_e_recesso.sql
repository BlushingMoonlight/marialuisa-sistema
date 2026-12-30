-- 264_abertura_numero_errado_e_recesso.sql — A abertura inteira com resposta automática no meio, o número errado e o
-- "não" que encerram, a saudação na hora do envio e o recesso com data (DEC-515; travas 129, 149 e 150).
-- Quem usa: o 20 (a ml.receber_mensagem), o 21 (a ml.quem_responde, pela ml.baloes_saindo; a ml.entrada_automatica, no "É
-- resposta automática?"; a ml.gravar_resposta), o 22 (a ml.fila_para_enviar e a ml.parte_pode_sair) e o 93 (a
-- ml.respostas_para_avisar). Nenhum nó de banco muda.
-- Pode rodar de novo: sim (CREATE OR REPLACE e ADD COLUMN IF NOT EXISTS). Apaga dado: não. Nenhum contato de antes muda.
-- O que é:
--   1. A pergunta da abertura se perdia: qualquer mensagem depois do primeiro balão descartava o segundo, também a
--      saudação automática que o WhatsApp da empresa manda em segundos. Agora a automática não tira os balões; a resposta
--      espera o último, e aí a IA lê a conversa inteira, uma vez. A pessoa que escreve no meio continua como na DEC-346.
--   2. "Número errado" vale como o opt-out, e o "não tenho interesse" sai sem pergunta e para os retornos também do lead.
--   3. A saudação do começo (bom dia, boa tarde, boa noite) segue a hora do envio, e não a hora em que foi escrita.
--   4. A empresa que avisa o recesso com a data da volta fica em "agora não" até a data, sem IA e sem escalada.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS parados_pelo_nao_em timestamptz;
COMMENT ON COLUMN ml.relacoes.parados_pelo_nao_em IS 'Quando os retornos pararam porque a pessoa disse que não tem interesse, mesmo já sendo lead (DEC-515, trava 150); sai se ela voltar a mostrar interesse.';

-- ---------- 1. A resposta automática no meio da abertura ----------
-- O texto sem maiúscula, sem acento e com um espaço só.
CREATE OR REPLACE FUNCTION ml.texto_plano(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(translate(lower(btrim(COALESCE(p_texto, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '\s+', ' ', 'g');
$fn$;
COMMENT ON FUNCTION ml.texto_plano(text) IS 'O texto em minúsculas, sem acento e com um espaço só, para as regras de texto (DEC-515).';
REVOKE ALL ON FUNCTION ml.texto_plano(text) FROM PUBLIC;

-- "Número errado", "é engano", "não é daqui, errou o número". A frase inteira tem de ser isso (DEC-515, trava 150), porque o
-- bloqueio é para sempre: uma cortesia, o número errado dito com clareza e, no máximo, o porquê ("aqui não é clínica").
-- Qualquer sobra ("número errado não, é aqui mesmo", "número errado na conta"), pergunta ou outro número é dúvida: não é
-- número errado, e a mensagem vai à IA, que marca a saída com o pediu_para_sair.
CREATE OR REPLACE FUNCTION ml.numero_errado(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT length(s) <= 160 AND strpos(COALESCE(p_texto, ''), '?') = 0 AND COALESCE(p_texto, '') !~ '[0-9][0-9 .()-]{6,}[0-9]'
     -- O "não" só no começo e seguido de pontuação ("Não, é engano"); colado, ele nega ("Não é engano").
     AND s ~ ('^((' || cortesia || '|nao ,|acho que|acredito que|creio que|' || porque || ') )*(' || errado || ') ((' || cortesia || '|mesmo|' || porque || '|' || errado || ') )*$')
  FROM (SELECT ltrim(btrim(regexp_replace(regexp_replace(regexp_replace(ml.texto_plano(replace(COALESCE(p_texto, ''), E'\n', ', ')),
                 '[.,;:!()–—-]+', ' , ', 'g'), '[^a-z0-9,]+', ' ', 'g'), ' (, )+', ' , ', 'g')), ', ') || ' ' AS s,
               ',|oi+|ola|opa|bom dia|boa tarde|boa noite|tudo bem|desculp[ae]r?|me desculp[ae]|sinto muito|lamento|moc[ao]|senhora?|amig[oa]|maria|querid[oa]|(muito )?obrigad[oa]|por favor|viu|ta|ok|infelizmente|mas|pois|e que' AS cortesia,
               '((esse|este|aqui|esse numero|este numero|esse telefone|este telefone|esse contato|este contato|esse whatsapp|este whatsapp) )?nao ((e|eh) (mais )?(daqui|aqui|(a |uma |da |de |de uma |de nenhuma |nenhuma )?(clinica|consultorio|empresa|loja|escritorio))|tem (nenhuma |uma )?(clinica|consultorio|empresa))( (aqui|nao))?'
               || '|((aqui|esse|este|esse numero|este numero|esse telefone|este telefone) )?(e|eh) (um |uma )?((numero|telefone|celular) )?(particular|pessoal|residencia|residencial|casa de familia)' AS porque,
               '((e|eh|foi|deve ser|deve ter sido|isso e|isso foi|esse e|este e|aqui e) )?(o |um )?numero errado'
               || '|((voce|voces|vc|vcs|a senhora|o senhor) )?(esta|estao|ta|tao|ligou|ligaram|chamou|chamaram|mandou|mandaram|escreveu)( mensagem)? (com|no|pro|pra|para|para o|com o|pra o) (numero|contato|telefone) errado'
               || '|((voce|voces|vc|vcs|a senhora|o senhor) )?(errou|erraram) (o|de) (numero|contato|telefone)'
               || '|(esse|este) (numero|contato|telefone) (esta|ta) errado'
               || '|(esse|este) (numero|contato|telefone|whatsapp) nao (e|eh) (mais )?(da|de|do|dessa|desta|desse|deste|de uma|de nenhuma) (clinica|consultorio|empresa|loja|escritorio)'
               || '|((e|eh|foi|deve ser|deve ter sido|isso e|isso foi) )?(um )?engano( (seu|de voces))?' AS errado) x;
$fn$;
COMMENT ON FUNCTION ml.numero_errado(text) IS 'A pessoa diz, com clareza, que é número errado ou engano (DEC-515, trava 150): a frase inteira é só isso, sem negação, sem pergunta, sem outro número e sem outro assunto; na dúvida, não, e a IA decide pelo pediu_para_sair.';
REVOKE ALL ON FUNCTION ml.numero_errado(text) FROM PUBLIC;

-- O que só uma pessoa que leu a abertura escreve: a saída, a queixa, o interesse ou o não, o número errado, a pergunta.
-- Diferente da ml.texto_de_pessoa, a primeira pessoa sozinha não conta: a saudação do consultório é escrita assim ("eu sou
-- a psicóloga"). As palavras vão pela raiz, e as que a saudação também usa ("para cancelar consultas", "não aceitamos
-- convênio", "não envie áudio", "se já possui cadastro"), só com o que as torna de pessoa.
CREATE OR REPLACE FUNCTION ml.pessoa_leu_a_abertura(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- As perguntas prontas da saudação saem antes da procura do "?".
  SELECT strpos(regexp_replace(t, '((como|em que) (posso|podemos) (te |lhe )?(ajudar|ser uteis?|ser util)|tudo bem|tudo bom|como (voce )?esta|como vai)( (voce|hoje))?\s*\?', '', 'g'), '?') > 0
      OR t ~ ('\m(interess\w*|quero|queremos|pode mandar|sair|remov\w*|descadastr\w*|pare|parar|para de|nao (quero|queremos|preciso|precisamos|tenho|temos)'
              || '|(ja|a gente|nos) (tenho|temos|tem|uso|usamos|usa)|dispens\w*|numero errado|engano|robo|inteligencia artificial'
              || '|maria,? (nao|sim|obrigad[oa]))\M')
      -- A queixa e o pedido para sair da lista.
      OR t ~ ('\m(propagandas?|publicidade|spam|telemarketing|procon|anatel|indesejad\w*|perturb\w*|importun\w*|incomod(ar|e|em|a|ando|ad[oa])|suspend(a|am|e|er)|enche(r|ndo) o saco|reclamac(ao|oes) contra|insist(a|am|ir|indo|encia)'
              || '|remoc\w*|bloque\w*|denunci(ar|arei|ei|o|amos|e)|parem|para com|chega de|ja chega|em paz|medidas (legais|judiciais|cabiveis)|solicito|exijo|recuso'
              || '|(e|eh|parece|deve ser) (um |uma )?(golpe|fraude|mentira|bot|ia|maquina)'
              || '|me (exclu|tir|retir|risqu)(a|am|e|em|ar|ir|i)'
              || '|(exclu(a|am|i|ir|sao)|(tir|retir|apag|delet|elimin|cancel)(a|e|em|ar|o|am)( (imediatamente|logo|ja|agora))?|apagu(e|em)|risqu(e|em)|esquec(e|a|am)|retirada)'
              || '( (o|a|os|as|de|do|da|dos|das|meu|minha|meus|minhas|nosso|nossa|nossos|nossas|este|esse|esta|essa|estes|esses|deste|desse|desta|dessa))+'
              || ' (numero|contato|telefone|celular|cadastro|nome|dados|lista|base|whats\w*|zap|envios?|mensage\w*|recebimento|inscricao|banco)'
              || '|(sem|nao (dei|tinha|tem|demos)) (a )?(minha |nossa )?(autorizacao|permissao|consentimento)|nao autoriz\w*'
              || '|nao (me|nos) (mand|envi|cham|procur|escrev|contat)\w*|nao me lig\w*'
              || '|nao (mand|envi)(a|e|em|ar) (mais( (nada|mensage\w*|isso))?\s*([.,!]|$)|nada|isso|ofertas?|(mensage\w* )?(para|pra) (mim|meu|este numero|esse numero))'
              || '|nao (fac|escrev|mand|envi|entr|cham|procur|lig|contat)\w* mais(?! (de|do|da|que)\M)|(?<!nao )deix(e|em|a|ar) de (me |nos )?(enviar|mandar|escrever|ligar|chamar|procurar|insistir|fazer contato)'
              || '|(prefiro|preferimos|prefeririamos|gostaria|gostariamos) que ((voce|voces|vc|vcs) )?nao'
              || '|(numero|telefone|celular|whats\w*|zap|contato)( (e|eh))? (pessoal|particular|residencial))\M')
      -- De onde veio o número, quem é ela, a dúvida sem o "?".
      OR t ~ ('\m(quem (e|eh|sao|seria) (voce|voces|vc|vcs|tu|essa|esse|a senhora|o senhor|maria)|quem (fala|esta falando|ta falando)\s*[.!]*$'
              || '|(consegui(u|ram)|peg(ou|aram)|arrum(ou|aram)|obte(ve|m)|obtiveram|ach(ou|aram)|tir(ou|aram)|pass(ou|aram)|deu|deram|dei|forneceu)'
              || ' (o |a |esse |este )?(meu |minha |nosso |nossa )?(numero|contato|telefone|celular|whats\w*|zap)'
              || '|quanto (custa|fica|sai|cobra\w*)|me expli(ca|que)|pode me (mandar|enviar|explicar|passar)|pode explicar)\M')
      -- O que já tem, o não educado, quem decide.
      OR t ~ ('\m(ja (possuo|possuimos|utiliz(o|amos)|contrat(ei|amos)|trabalho com|contamos com|sou client\w*|somos client\w*|(da|dou|damos) conta|resolv(i|emos))|a gente (ja )?(possui|utiliza|contratou)'
              || '|(possuo|possuimos|temos|uso|usamos|utilizo|utilizamos|contratei|contratamos) (um |uma |o |a |nosso |nossa |outro |outra )*(sistema|solucao|ferramenta|chatbot|software|programa|fornecedor|agencia)'
              || '|(estou|estamos) (muito |bem )?(satisfeit|servid)\w*|esta (muito )?bem servid\w*|nao,? (muito )?obrigad[oa]'
              || '|nao (desejo|desejamos|gosto|gostei|gostamos|gostaria|gostariamos|uso|usamos|utilizo|utilizamos|pedi|pedimos|solicitei|solicitamos|conheco|entendi|sou|vou|vamos (querer|precisar))'
              || '|nao vejo (necessidade|motivo|sentido)|ninguem (responde|atende|cuida)|(esse numero |este numero )?aqui nao (e|eh) (a |uma |nenhuma )?(clinica|consultorio|empresa)|nunca (pedi|pedimos|dei|demos|solicitei|autorizei)|nao (e|eh) (comigo|daqui|aqui)|comigo nao|tem que (ver|falar) com'
              || '|quem (responde|atende|cuida)\M.{0,40}\m(e|eh|sou|somos)|sou eu|vou (ver|pensar|perguntar|mostrar|passar|analisar|conversar|bloquear|acionar|processar))\M')
      -- O agradecimento seguido de "mas" ou "porém"; menos o da saudação ("agradecemos o contato, mas estamos em recesso").
      OR t ~ ('\m(obrigad[oa]s?|agradeco|agradecemos)\M[^.!?]{0,60}\m(mas|porem|so que|no entanto|contudo|entretanto)\M'
              || '(?!.{0,80}(estamos (fora|em |ausent|fechad|com )|no momento|horario|expediente|recesso|ferias|plantao|retorn|respond|volta(mos|remos)|atend|aguard))')
      OR ml.numero_errado(p_texto)
      OR (ml.conferir_entrada(p_texto)->>'sair')::boolean
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.pessoa_leu_a_abertura(text) IS 'O texto responde à abertura, como só uma pessoa faz (a saída, o interesse, o não, o número errado, a pergunta): nunca é tratado como a resposta automática da abertura (DEC-515, trava 129).';
REVOKE ALL ON FUNCTION ml.pessoa_leu_a_abertura(text) FROM PUBLIC;

-- Rápido demais para uma pessoa: um texto de 40 letras ou mais, em até 30 segundos do balão, mais comprido do que dá para
-- escrever nesse tempo (5 segundos para ver e abrir a conversa, e 5 letras por segundo, o ritmo de quem digita muito
-- rápido no celular).
CREATE OR REPLACE FUNCTION ml.rapido_demais(p_texto text, p_segundos numeric)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_segundos >= 0 AND p_segundos <= 30 AND length(btrim(COALESCE(p_texto, ''))) >= GREATEST(40, 5 * (p_segundos - 5));
$fn$;
COMMENT ON FUNCTION ml.rapido_demais(text, numeric) IS 'O texto chegou antes de uma pessoa conseguir ler e escrever (DEC-515, trava 129): 40 letras ou mais, em até 30 segundos, a mais de 5 letras por segundo.';
REVOKE ALL ON FUNCTION ml.rapido_demais(text, numeric) FROM PUBLIC;

-- O que a saudação pronta de empresa traz: as boas-vindas, o agradecimento pelo contato, a volta prometida, o pedido para
-- deixar a mensagem, o menu, o horário, o atendimento, a apresentação. O texto rápido sem nada disso é de pessoa (colou,
-- ditou), mesmo que a ml.pessoa_leu_a_abertura não conheça a frase: na dúvida, é pessoa.
CREATE OR REPLACE FUNCTION ml.cara_de_saudacao(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('\m(bem ?-? ?vind[oa]s?|agradecemos|obrigad[oa]s? (por|pel[oa])|recebemos|(assim|logo) que (possivel|puder\w*|pudermos|der)|em (breve|instantes)'
              || '|aguarde|(retornamos|retornaremos|retornarei|responderemos|responderei|te (respondo|retorno)|entraremos em contato)|respostas? automatica|mensagem automatica'
              || '|deix(e|ar) (aqui )?(o |a |seu|sua)\w*|(informe|digite|escolha|selecione|acesse|confira|clique|escreva)|horarios?|atendimentos?|atendemos|funcionamento|expediente|plantao'
              || '|(como|em que) (posso|podemos) (te |lhe )?(ajudar|ser)|posso (te |lhe )?ajudar|tempo de resposta|assistente virtual|agend(ar|amento|amentos|e)|consultas?|catalogo|solicitacoes|sera atendid[oa]|[0-9]{1,2}h'
              || '|(eu )?sou (a|o) \w+|aqui (e|eh|quem fala e) (a|o|da|do)|(voce|vc) (esta falando|entrou em contato|ligou)|recesso|ferias)\M')
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.cara_de_saudacao(text) IS 'O texto traz o que a saudação pronta de empresa traz (as boas-vindas, o agradecimento, a volta prometida, o menu, o horário, a apresentação): sem isso, o texto rápido demais é de uma pessoa que colou ou ditou (DEC-515, trava 129).';
REVOKE ALL ON FUNCTION ml.cara_de_saudacao(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.automatica_da_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT e.automatica IS NOT NULL
        OR (NOT ml.pessoa_leu_a_abertura(e.texto)
            AND (ml.resposta_automatica(e.texto) IS NOT NULL
                 OR (ml.cara_de_saudacao(e.texto) AND ml.rapido_demais(e.texto, extract(epoch FROM e.criada_em - h.enviada_em)::numeric))
                 -- A segunda mensagem da mesma saudação, até 3 segundos depois da primeira.
                 OR EXISTS (SELECT 1 FROM ml.mensagens o
                            WHERE o.contato_id = e.contato_id AND o.direcao = 'entrada' AND o.id < e.id AND o.tipo = 'texto'
                              AND o.criada_em >= h.enviada_em AND o.criada_em > e.criada_em - interval '3 seconds'
                              AND NOT ml.pessoa_leu_a_abertura(o.texto) AND ml.cara_de_saudacao(o.texto)
                              AND ml.rapido_demais(o.texto, extract(epoch FROM o.criada_em - h.enviada_em)::numeric))))
    FROM ml.mensagens e
    -- O primeiro balão da abertura (ou da rodada nova) que saiu até 5 minutos antes; o recado do Jean, nunca.
    CROSS JOIN LATERAL (SELECT x.enviada_em FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
                        WHERE x.contato_id = e.contato_id AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL
                          AND NOT x.retorno AND l.tipo IN ('primeiro', 'retomada') AND x.enviada_em <= e.criada_em
                          AND x.enviada_em > e.criada_em - interval '5 minutes'
                        ORDER BY x.enviada_em DESC LIMIT 1) h
    WHERE e.id = p_mensagem AND e.direcao = 'entrada' AND e.tipo = 'texto'), false);
$fn$;
COMMENT ON FUNCTION ml.automatica_da_abertura(bigint) IS 'A mensagem é a resposta automática da empresa à abertura (DEC-515, trava 129)? Até 5 minutos depois do primeiro balão, sem nada que responda à abertura, e com o texto pronto ou com cara de saudação e rápida demais para uma pessoa; na dúvida, é pessoa.';
REVOKE ALL ON FUNCTION ml.automatica_da_abertura(bigint) FROM PUBLIC;

-- A abertura em que só chegou resposta automática e que ainda espera a vez da resposta: o id do primeiro balão.
CREATE OR REPLACE FUNCTION ml.abertura_com_automatica(p_contato bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT h.id
  FROM (SELECT x.* FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
        WHERE x.contato_id = p_contato AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL
          AND NOT x.retorno AND l.tipo IN ('primeiro', 'retomada')
        ORDER BY x.id DESC LIMIT 1) h
  WHERE h.baloes_conferidos_em IS NULL AND h.enviada_em > now() - interval '2 hours'
    -- Os balões ainda saindo, ou a automática que chegou antes do último e ainda não foi lida pela IA.
    AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id
                  AND (p.estado = 'na_fila'
                       OR (p.estado = 'enviada' AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato
                             AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.criada_em >= h.enviada_em AND e.criada_em <= p.enviada_em))))
    AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada'
                  AND e.automatica IS NULL AND e.criada_em >= h.enviada_em)
    -- Uma pessoa escreveu: segue a DEC-346 (os balões param e a resposta sai na hora).
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada'
                      AND e.criada_em >= h.enviada_em AND NOT ml.automatica_da_abertura(e.id));
$fn$;
COMMENT ON FUNCTION ml.abertura_com_automatica(bigint) IS 'A abertura do contato em que só chegou resposta automática, com balões por sair ou com a automática ainda não lida pela IA (DEC-515): o primeiro balão, ou nada; enquanto isso, o 21 espera e a fila o chama uma vez depois do último.';
REVOKE ALL ON FUNCTION ml.abertura_com_automatica(bigint) FROM PUBLIC;

-- A do sql/134, com a abertura em que só chegou resposta automática.
CREATE OR REPLACE FUNCTION ml.baloes_saindo(p_contato bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Só o recado do Jean segura a resposta enquanto sai (DEC-346): os balões dela são cancelados quando o contato
  -- responde (ml.tirar_respostas_na_fila), e a resposta sai na hora.
  SELECT EXISTS (SELECT 1 FROM ml.mensagens p JOIN ml.mensagens h ON h.id = p.parte_de JOIN ml.lotes l ON l.id = p.lote_id
                 WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.estado = 'na_fila' AND l.tipo = 'recado'
                   AND NOT p.retorno AND p.criada_em > now() - interval '2 hours'
                   AND (h.estado = 'enviada' OR h.enviando_em > now() - interval '5 minutes'))
      OR EXISTS (SELECT 1 FROM ml.mensagens h JOIN ml.lotes l ON l.id = h.lote_id
                 WHERE h.contato_id = p_contato AND h.direcao = 'saida' AND l.tipo = 'recado' AND h.parte_de IS NULL
                   AND NOT h.retorno AND h.estado = 'enviada' AND h.baloes_conferidos_em IS NULL
                   AND h.enviada_em > now() - interval '1 day'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id))
      -- A resposta automática no meio da abertura (DEC-515): os balões dela seguem, e a resposta espera o último.
      OR ml.abertura_com_automatica(p_contato) IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.baloes_saindo(bigint) IS 'Os balões de um envio ainda saindo (DEC-271, DEC-346): o recado do Jean e, desde a DEC-515, a abertura em que só chegou resposta automática; a resposta espera o último, e a fila chama o 21 uma vez depois dele.';
REVOKE ALL ON FUNCTION ml.baloes_saindo(bigint) FROM PUBLIC;

-- A do sql/134, sem contar a resposta automática da abertura.
CREATE OR REPLACE FUNCTION ml.parte_pode_sair(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; a ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.parte_de IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO a FROM ml.mensagens p
  WHERE (p.id = m.parte_de OR p.parte_de = m.parte_de) AND p.id < m.id ORDER BY p.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF a.estado IN ('descartada', 'retida') THEN RETURN 'parte_sem_a_anterior'; END IF;
  IF a.estado <> 'enviada' THEN RETURN 'esperar'; END IF;
  a.enviada_em := COALESCE(a.enviada_em, a.criada_em);
  -- O contato escreveu depois da anterior: o resto dela (os balões da abertura, da rodada nova, as partes da resposta)
  -- não sai, e a resposta seguinte lê o que ele disse (DEC-346; o retorno já era assim). O recado do Jean e o material
  -- que ela prometeu ("te mando a apresentação") saem inteiros.
  IF m.tipo <> 'material' AND (m.retorno OR NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'))
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                   AND e.criada_em >= a.enviada_em
                   -- A resposta automática da empresa não é a pessoa (DEC-515, trava 129): a pergunta da abertura sai.
                   AND NOT ml.automatica_da_abertura(e.id)) THEN
    RETURN 'respondeu_a_primeira';
  END IF;
  IF (m.lote_id IS NOT NULL OR m.retorno) AND a.enviada_em < now() - interval '2 hours' THEN RETURN 'parte_velha'; END IF;
  IF a.enviada_em > now() - ml.intervalo_entre_partes(m.texto, m.id) THEN RETURN 'esperar'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parte_pode_sair(bigint) IS 'A parte (o balão) pode sair agora? Nada, sim; esperar; ou o motivo para descartar. A pessoa que escreve no meio tira o resto (DEC-346); a resposta automática, nunca, na abertura (DEC-515).';
REVOKE ALL ON FUNCTION ml.parte_pode_sair(bigint) FROM PUBLIC;

-- A do sql/196, com o texto rápido demais na abertura.
CREATE OR REPLACE FUNCTION ml.entrada_automatica(p_contato bigint, p_humano boolean DEFAULT false)
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O texto pronto ou, na abertura, o que chegou antes de uma pessoa conseguir escrever (DEC-515).
  SELECT COALESCE(ml.resposta_automatica(e.texto), CASE WHEN ml.automatica_da_abertura(e.id) THEN 'saudacao' END)
  FROM (SELECT x.* FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' ORDER BY x.id DESC LIMIT 1) e
  WHERE NOT COALESCE(p_humano, false)
    AND (EXISTS (SELECT 1 FROM ml.mensagens s
                 WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada'
                   AND s.enviada_em <= e.criada_em AND s.enviada_em > e.criada_em - interval '5 minutes')
         OR (EXISTS (SELECT 1 FROM ml.mensagens s
                     WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.enviada_em <= e.criada_em)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens o
                             WHERE o.contato_id = p_contato AND o.direcao = 'entrada' AND o.id <> e.id AND o.criada_em <= e.criada_em)));
$fn$;
COMMENT ON FUNCTION ml.entrada_automatica(bigint, boolean) IS 'A última mensagem do contato é a resposta automática da empresa (DEC-424, trava 129)? O texto pronto, a hora e nenhum sinal de pessoa da IA; na abertura, também o texto rápido demais para uma pessoa (DEC-515).';
REVOKE ALL ON FUNCTION ml.entrada_automatica(bigint, boolean) FROM PUBLIC;

-- A do sql/251, com a automática da abertura.
CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]'; v_por jsonb; v_motivo text; g ml.estado_geral; v_teto boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  -- 1. Quem respondeu depois de pelo menos 1 hora sem escrever (DEC-353), agora com o porquê, quando ela não responde.
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      -- A resposta automática da empresa não é resposta (DEC-500, trava 129): a marcada pelo 21 nunca conta; a que tem o
      -- texto pronto espera 3 minutos, o tempo de o 21 conferir (o silêncio e a conferência antes da IA).
      AND m.automatica IS NULL
      AND (ml.resposta_automatica(m.texto) IS NULL OR m.criada_em < now() - interval '3 minutes')
      -- A que chegou rápido demais na abertura espera 5 (DEC-515): o 21 só a confere depois do último balão.
      AND (m.criada_em < now() - interval '5 minutes' OR NOT ml.automatica_da_abertura(m.id))
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.automatica IS NULL
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    -- O porquê já foi dito: a mesma mensagem não vira um segundo aviso pela parte 2.
    UPDATE ml.contatos SET resposta_avisada_em = now(),
      sem_resposta_avisada_em = CASE WHEN v_por IS NOT NULL THEN now() ELSE sem_resposta_avisada_em END
    WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  -- 2. A mensagem que ficou sem resposta (DEC-419): a "sem resposta da IA" (a IA que falhou ou a missão pausada) e a do
  -- contato pausado ou da conversa segurada, que ninguém responde, depois de 1 minuto. Uma vez por contato a cada hora.
  -- Fica de fora: a IA parada e o teto de verba (já avisam o Jean, uma vez, e o 05 responde quando voltarem), o áudio
  -- ainda na transcrição (a resposta vem com ele), a mensagem que a resposta fixa atendeu, a que já tem resposta, a que
  -- abriu a escalada que espera ou veio antes dela (o aviso da escalada já saiu), quem saiu, o grupo, a lista do não, os
  -- bloqueados e os contatos das missões da empresa de agentes (a empresa tem os alarmes dela).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_teto := COALESCE((SELECT vb.cortada IS NOT NULL FROM ml.verba vb WHERE vb.id), false);
  FOR x IN
    SELECT DISTINCT ON (k.id) k.id, k.missao_id, k.marca, k.nome, k.numero, m.estado AS estado_msg
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.tipo <> 'grupo'
      AND (k.sem_resposta_avisada_em IS NULL OR (k.sem_resposta_avisada_em < m.criada_em AND k.sem_resposta_avisada_em < now() - interval '1 hour'))
      AND NOT ml.tratada_pela_fixa(m.id)
      AND m.id > COALESCE((SELECT max(e.mensagem_id) FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando'), 0)
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id
                      AND s.estado IN ('na_fila', 'enviada', 'enviando'))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND ((m.estado = 'sem_resposta_ia' AND NOT COALESCE(g.ia_parada, false) AND NOT v_teto
            AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes'))
           OR (m.estado = 'recebida' AND m.criada_em < now() - interval '1 minute'
               AND (k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL)))
    ORDER BY k.id, m.id DESC
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    v_motivo := COALESCE(v_por->>'parada', CASE WHEN x.estado_msg = 'sem_resposta_ia' THEN 'erro_da_ia' END);
    CONTINUE WHEN v_motivo IS NULL;
    UPDATE ml.contatos SET sem_resposta_avisada_em = now(), resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id, 'sem_resposta', true, 'parada', v_motivo)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.respostas_para_avisar() IS 'Workflow 93, a cada minuto, ao 30 como "contato_respondeu": quem respondeu à Maria depois de pelo menos 1 hora sem escrever, uma vez por resposta, nunca pela resposta automática da empresa (DEC-500, DEC-515), e quem ficou sem resposta, com o porquê.';
REVOKE ALL ON FUNCTION ml.respostas_para_avisar() FROM PUBLIC;

-- ---------- 2. O número errado e o "não tenho interesse" ----------
-- Só a quem ela escreveu numa missão (a prospecção, o orçamento): quem escreveu ao número dela por engano não é bloqueado.
CREATE OR REPLACE FUNCTION ml.ela_escreveu_primeiro(p_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.numero_hmac = p_hmac AND mi.papel IN ('prospeccao', 'orcamento')
                   AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                                 AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id < s.id)));
$fn$;
COMMENT ON FUNCTION ml.ela_escreveu_primeiro(text) IS 'A Maria escreveu primeiro a este número numa missão de prospecção ou de orçamento (DEC-515, trava 150): só aí o "número errado" vale como a saída.';
REVOKE ALL ON FUNCTION ml.ela_escreveu_primeiro(text) FROM PUBLIC;

-- A resposta ao "não tenho interesse" sem pergunta: sai a frase inteira com "?" (as reticências não separam a frase) e a
-- pergunta sem o "?" ("só por curiosidade", "me conta", "o que vocês usam hoje"). O "se mudar alguma coisa, me conta por
-- aqui" e a resposta a quem perguntou ficam. O balão que ficar vazio não sai; se todos ficarem, sai o agradecimento de sempre.
CREATE OR REPLACE FUNCTION ml.sem_pergunta_no_nao(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_balao text; v_linha text; v_frase text; t text; v_l text; v_b text; v_tudo text[] := '{}'; v_tirou boolean := false;
BEGIN
  IF COALESCE(btrim(p_texto), '') = '' THEN RETURN p_texto; END IF;
  FOR v_balao IN SELECT x FROM regexp_split_to_table(p_texto, '\n[ \t]*\n[ \t\n]*') WITH ORDINALITY q(x, o) ORDER BY o LOOP
    v_b := NULL;
    FOR v_linha IN SELECT x FROM regexp_split_to_table(v_balao, '\n') WITH ORDINALITY q(x, o) ORDER BY o LOOP
      v_l := NULL;
      -- Uma frase acaba num "!" ou "?" (com as reticências junto) ou num ponto só, seguido de espaço; "Dra." não acaba.
      FOR v_frase IN SELECT btrim(x) FROM regexp_split_to_table(regexp_replace(v_linha,
                       '([.!?…]*[!?][.!?…]*|(?<![.…]|\m[Dd]r|\m[Dd]ra|\m[Ss]r|\m[Ss]ra)\.)\s+', '\1' || chr(2), 'g'), chr(2)) WITH ORDINALITY q(x, o) ORDER BY o LOOP
        t := btrim(regexp_replace(ml.texto_plano(v_frase), '[^a-z0-9,]+', ' ', 'g'));
        CONTINUE WHEN t = '';
        -- O "?" de dentro de um link não é pergunta.
        IF strpos(regexp_replace(v_frase, '(https?://|www\.)\S*[^[:space:]?.!,]', '', 'gi'), '?') > 0
           OR t ~ '\m(por|de) curiosidade\M'
           OR (t ~ '\m(me (conta|conte|diz|diga)|pode me (contar|dizer))\M' AND t !~ '\m(se|quando|caso|qualquer|quiser|precisar)\M.*\mme (conta|conte|diz|diga)\M')
           OR t ~ ('(^|, ?)((e|mas|entao|hoje|agora|ai|so|ah) )*(com )?o que (e que )?((voces|vcs|voce|vc|a clinica|ai|hoje) )*(usa\w*|utiliza\w*|ficaram|ficou|acabaram|acabou|estao usando|esta usando)( (usando|ficando|utilizando|escolhendo))?( com)?( hoje)?$')
           OR t ~ '\m(voces|vcs|voce|vc|a clinica) (hoje )?(acabaram|acabou|ficaram|ficou|usam|usa|estao usando|esta usando)\M.{0,20}\mo que( hoje| (pra|para)\M.*)?$' THEN
          v_tirou := true;
        ELSE
          v_l := concat_ws(' ', v_l, v_frase);
        END IF;
      END LOOP;
      v_b := concat_ws(E'\n', v_b, v_l);
    END LOOP;
    IF COALESCE(v_b, '') <> '' THEN v_tudo := v_tudo || v_b; END IF;
  END LOOP;
  IF NOT v_tirou THEN RETURN p_texto; END IF;
  RETURN COALESCE(NULLIF(array_to_string(v_tudo, E'\n\n'), ''), 'Tudo bem, obrigada por responder. Se mudar alguma coisa, me chama por aqui');
END
$fn$;
COMMENT ON FUNCTION ml.sem_pergunta_no_nao(text) IS 'A resposta ao "não tenho interesse" sem pergunta (DEC-515, trava 150): tira a frase com "?", também depois de reticências, e a pergunta sem o "?"; o balão vazio não sai, e, sem nenhum, fica o agradecimento.';
REVOKE ALL ON FUNCTION ml.sem_pergunta_no_nao(text) FROM PUBLIC;

-- A pessoa disse com clareza que não tem interesse: como no número errado, a mensagem inteira tem de ser isso, porque encerra
-- a conversa por 6 meses. Uma cortesia, o "não tenho interesse" e, no máximo, "no momento" ou "já temos sistema". Com objeto
-- ("no plano anual"), outro assunto, pergunta, "por enquanto", data ou outra pessoa ("minha sócia não tem"), vale o que a IA marcar.
CREATE OR REPLACE FUNCTION ml.disse_sem_interesse(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT strpos(COALESCE(p_texto, ''), '?') = 0
     AND s ~ ('^((' || cortesia || '|nao ,|' || porque || ') )*(' || recusa || ') ((' || cortesia || '|nao|' || porque || '|' || recusa || ') )*$')
  FROM (SELECT ltrim(btrim(regexp_replace(regexp_replace(regexp_replace(ml.texto_plano(replace(COALESCE(p_texto, ''), E'\n', ', ')),
                 '[.,;:!()–—-]+', ' , ', 'g'), '[^a-z0-9,]+', ' ', 'g'), ' (, )+', ' , ', 'g')), ', ') || ' ' AS s,
               ',|oi+|ola|opa|bom dia|boa tarde|boa noite|tudo bem|desculp[ae]|moc[ao]|senhora?|amig[oa]|maria|querid[oa]|(muito )?obrigad[oa]( (pelo contato|pela mensagem|pela atencao|por perguntar|mesmo))?'
               || '|(eu )?agradec(o|emos)( (o|pelo) contato)?|valeu|viu|ta|ok|infelizmente|bom trabalho|boa sorte|bom dia para voces|abracos?|att' AS cortesia,
               'no momento( nao)?|(eu |nos )?ja (temos|tenho|usamos|uso) (um |uma |o |nosso |outro )?(sistema|solucao|ferramenta|fornecedor)( (aqui|proprio))?' AS porque,
               '(eu |nos |a gente |aqui )?(nao (tenho|temos|estou com|estamos com|ha)|(a gente )nao tem|sem) (mais )?(nenhum |qualquer )?interesse( (nenhum|algum|mesmo))?'
               || '|(eu |nos )?nao (estou|estamos|to|fiquei|ficamos) (mais )?interessad[oa]s?|(isso )?nao (me |nos )interessa' AS recusa) x;
$fn$;
COMMENT ON FUNCTION ml.disse_sem_interesse(text) IS 'A pessoa diz com clareza que não tem interesse (DEC-515, trava 150): a mensagem inteira é só isso, com cortesia, "no momento" ou "já temos sistema"; com objeto, outro assunto, pergunta, prazo ou outra pessoa, não, e vale o estado que a IA marcar.';
REVOKE ALL ON FUNCTION ml.disse_sem_interesse(text) FROM PUBLIC;

-- O Jean escreveu à pessoa (o recado) depois do "não" dela: a conversa é a que ele reabriu, e segue como sempre.
CREATE OR REPLACE FUNCTION ml.recado_depois_do_nao(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
      JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada'
      JOIN ml.lotes l ON l.id = m.lote_id AND l.tipo = 'recado'
    WHERE k.id = p_contato AND m.enviada_em >= COALESCE(
      (SELECT max(r.parados_pelo_nao_em) FROM ml.relacoes r WHERE r.contato_id = k.id OR (k.pessoa_id IS NOT NULL AND r.pessoa_id = k.pessoa_id)),
      (SELECT max(n.ate) - interval '6 months' FROM ml.sem_interesse n WHERE n.numero_hmac = k.numero_hmac AND n.negocio = COALESCE(mi.negocio, k.marca)),
      '-infinity'::timestamptz));
$fn$;
COMMENT ON FUNCTION ml.recado_depois_do_nao(bigint) IS 'O recado do Jean saiu depois do "não tenho interesse" da pessoa (DEC-515): a resposta a ele segue como sempre, sem a limpeza das perguntas.';
REVOKE ALL ON FUNCTION ml.recado_depois_do_nao(bigint) FROM PUBLIC;

-- O "não" para os retornos de todas as etapas (o lead continua lead no CRM: só o Jean tira); o interesse de novo devolve os
-- que o "não" parou, nunca os que o Jean ou o robô pararam.
CREATE OR REPLACE FUNCTION ml.parar_pelo_nao(p_contato bigint, p_estado text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tipo text; r record;
BEGIN
  IF COALESCE(p_estado, '') NOT IN ('sem_interesse', 'interessado', 'lead') THEN RETURN; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF p_estado = 'sem_interesse' THEN
    UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_nao_em = now(), parados_por_robo_em = NULL, retorno_em = NULL
    WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo;
    UPDATE ml.retornos_pedidos SET cancelado_em = now() WHERE contato_id = k.id AND cancelado_em IS NULL AND mensagem_id IS NULL;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'sem_interesse'
    WHERE contato_id = k.id AND direcao = 'saida' AND estado IN ('na_fila', 'retida') AND (retorno OR iniciativa = 'retomada');
    RETURN;
  END IF;
  FOR r IN UPDATE ml.relacoes SET retornos_parados = (parados_pelo_jean_em IS NOT NULL), parados_pelo_nao_em = NULL
           WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo
             AND parados_pelo_nao_em IS NOT NULL
           RETURNING id, retornos_parados AS parados LOOP
    IF NOT r.parados THEN PERFORM ml.agendar_retorno(r.id); END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.parar_pelo_nao(bigint, text) IS 'O "não tenho interesse" para os retornos e tira da fila o retorno e a retomada, também de quem já era lead (DEC-515, trava 150); o interesse de novo devolve os que o "não" parou, nunca os que o Jean parou.';
REVOKE ALL ON FUNCTION ml.parar_pelo_nao(bigint, text) FROM PUBLIC;

-- A mais recente, com o "não" sem pergunta e sem retorno.
CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text, p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
  v_acomp  jsonb;
  v_nao    boolean := false;
  v_claro  boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Depois do "não tenho interesse" (DEC-515, trava 150): ela agradece e para, sem outra pergunta. Vale quando a IA marca,
  -- quando a pessoa acabou de dizer com clareza e enquanto o contato estiver em "sem interesse": aí ela responde ao que a
  -- pessoa perguntar, sem perguntar de volta, e o contato não volta a "respondeu". O interesse de novo e o recado do Jean
  -- depois do "não" devolvem a conversa de sempre.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND COALESCE(p_estado, '') NOT IN ('interessado', 'lead') THEN
    v_nao := k.estado = 'sem_interesse' AND NOT ml.recado_depois_do_nao(k.id);
    -- O que a pessoa escreveu desde a última mensagem que saiu, até a que está sendo respondida: o "não" vale se depois dele
    -- só veio cortesia ("Não tenho interesse", "Obrigada").
    v_claro := mi.papel = 'prospeccao' AND EXISTS (
      SELECT 1 FROM (SELECT string_agg(e.texto, '. ') OVER (ORDER BY e.id ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS sobra
                     FROM ml.mensagens e
                     WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <= p_mensagem
                       AND (e.id = p_mensagem OR e.criada_em > COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o
                              WHERE o.contato_id = k.id AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz))) y
      WHERE ml.disse_sem_interesse(y.sobra));
    IF v_nao OR v_claro OR p_estado = 'sem_interesse' THEN v_texto := ml.sem_pergunta_no_nao(v_texto); END IF;
    -- O "não" claro com a IA no "respondeu" (ou sem estado) vale como o "sem interesse" dela: o estado, os 6 meses e os
    -- retornos parados. O que ela marcar além disso (agora não, precisa do Jean, quer fechar) continua valendo.
    IF v_claro AND COALESCE(p_estado, '') IN ('', 'respondeu') THEN p_estado := 'sem_interesse';
    ELSIF v_nao AND p_estado = 'respondeu' THEN p_estado := NULL; END IF;
  END IF;
  -- Quem volta depois da missão (DEC-178): só a resposta curta e, se a pessoa trouxe algo novo, o aviso ao Jean. Nada
  -- de preço, estado, recado nem ficha: a missão acabou.
  IF mi.id IS NOT NULL AND p_mensagem IS NOT NULL AND k.estado <> 'saiu'
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = k.id AND e.direcao = 'entrada' AND e.depois_da_missao) THEN
    -- O acompanhamento aberto, ou quem volta mostrando interesse num negócio, segue como na missão (DEC-184).
    IF ml.acompanhamento_aberto(k.id) IS NOT NULL
       OR (p_estado IN ('interessado', 'lead') AND COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(k.id)), false)) THEN
      v_acomp := ml.gravar_acompanhamento(p_mensagem, k.id, v_texto, p_prazo, p_estado);
      IF (v_acomp->>'ok')::boolean THEN PERFORM ml.parar_pelo_nao(k.id, p_estado); END IF;
      RETURN v_acomp;
    END IF;
    RETURN ml.gravar_depois_da_missao(p_mensagem, k.id, v_texto, p_estado);
  END IF;
  IF mi.id IS NULL OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  -- Na prospecção, o prazo é a data do "agora não" (DEC-189), e não vai aos campos; o preço e as condições, sim.
  IF mi.papel = 'prospeccao' THEN v_prazo := NULL; END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean', 'agora_nao'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse', 'agora_nao'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  -- O "agora não" com a data que a pessoa deu (DEC-189): ela volta na data.
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' AND p_estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
  -- O "não" para os retornos também de quem já era lead no CRM, e o interesse de novo os devolve (DEC-515).
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' THEN PERFORM ml.parar_pelo_nao(k.id, p_estado); END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'O 21 grava a resposta da IA: a fila, os campos claros e o estado, só o que vale (travas 9 e 10); depois do "não tenho interesse", sem pergunta e sem retorno (DEC-515, trava 150).';
REVOKE ALL ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) FROM PUBLIC;

-- ---------- 3. A saudação na hora do envio ----------
-- Só a do começo ("Bom dia! Sou a...", "Oi, boa tarde."): até o meio-dia, bom dia; até as 18h, boa tarde; depois, boa noite.
CREATE OR REPLACE FUNCTION ml.saudacao_da_hora(p_texto text, p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN g[2] IS NULL OR lower(g[2]) = certa THEN p_texto
              ELSE g[1] || CASE WHEN left(g[2], 1) = upper(left(g[2], 1)) THEN upper(left(certa, 1)) || substr(certa, 2) ELSE certa END
                   || substr(p_texto, length(g[1]) + length(g[2]) + 1) END
  FROM (SELECT regexp_match(p_texto, '^(\s*(?:(?:oi|ol[áa]|opa|oie)[,.! ]+)?)(bom dia|boa tarde|boa noite)\M', 'i') AS g,
               CASE WHEN extract(hour FROM p_quando AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia'
                    WHEN extract(hour FROM p_quando AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END AS certa) x;
$fn$;
COMMENT ON FUNCTION ml.saudacao_da_hora(text, timestamptz) IS 'O texto com a saudação do começo (bom dia, boa tarde, boa noite) na hora dada, no horário de Brasília (DEC-515); o resto fica igual.';
REVOKE ALL ON FUNCTION ml.saudacao_da_hora(text, timestamptz) FROM PUBLIC;

-- A mais recente, com a saudação e a abertura em que só chegou resposta automática.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
  v_jean boolean;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             -- A abertura em que só chegou resposta automática também o segurou (DEC-515).
             AND (EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
                  OR ml.abertura_com_automatica(x.contato_id) = x.id)
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL);
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             -- A resposta ao lead quente que ainda vai ser relida não sai por aqui (DEC-324): a ml.reler_quentes, que
             -- roda antes, solta ou tira; e nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND NOT x.reler
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- A saudação do começo segue a hora do envio (DEC-515): a abertura escrita de manhã que sai à tarde diz "boa tarde".
    -- O recado do Jean, o que ele soltou e a resposta com as palavras dele (trava 127) saem como ele escreveu.
    IF NOT v_jean AND NOT m.palavras_do_jean AND m.parte_de IS NULL AND m.tipo = 'texto' THEN
      v_texto := ml.saudacao_da_hora(m.texto, now());
      IF v_texto IS DISTINCT FROM m.texto THEN
        UPDATE ml.mensagens SET texto = v_texto, texto_aprovado = CASE WHEN m.lote_id IS NULL THEN texto_aprovado ELSE COALESCE(texto_aprovado, m.texto) END
        WHERE id = m.id;
        m.texto := v_texto;
      END IF;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'O 22 a cada minuto: o que sai agora, com a ordem, as travas e as conferências; a resposta automática no meio da abertura não tira os balões, e a saudação segue a hora do envio (DEC-515).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

-- ---------- 4. O recesso com data de volta ----------
-- A data em que a empresa volta, ou nada: "recesso", "férias" ou "fechados", com a volta ("retornamos dia 11/01/27", "com
-- retorno no dia 04/01/2027", "voltamos em 6 de janeiro") ou, sem ela, o fim ("até 05/01", a volta é o dia seguinte).
CREATE OR REPLACE FUNCTION ml.volta_do_recesso(p_texto text, p_hoje date)
RETURNS date
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := ml.texto_plano(p_texto); g text[]; v_dia integer; v_mes integer; v_ano integer; v date; v_mais integer := 0;
  c_data CONSTANT text := '(?:dia |o dia )?([0-9]{1,2}) ?(?:/|-|\.|de ) ?([0-9]{1,2}|janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)(?: ?(?:/|-|\.|de ) ?([0-9]{4}|[0-9]{2}))?\M'
    -- "Em 1-2 dias úteis" e "em 24/48 horas" são prazo, e não data.
    || '(?! ?(?:dias?|uteis|horas?|hs?|hrs|minutos?|min|semanas?|meses)\M)';
BEGIN
  IF t !~ '\m(recesso|ferias|estaremos fechad[oa]s|estamos fechad[oa]s|estaremos ausentes)\M' THEN RETURN NULL; END IF;
  g := regexp_match(t, '\m(?:retorn\w*|volt\w*|reabr\w*|retom\w*)\M[^0-9]{0,60}?\m' || c_data);
  IF g IS NULL THEN
    g := regexp_match(t, '\m(?:recesso|ferias|fechad[oa]s|ausentes)\M.{0,60}?\mate (?:o )?' || c_data);
    v_mais := 1;
  END IF;
  IF g IS NULL THEN RETURN NULL; END IF;
  v_dia := g[1]::integer;
  v_mes := CASE WHEN g[2] ~ '^[0-9]' THEN g[2]::integer
                ELSE array_position(ARRAY['janeiro','fevereiro','marco','abril','maio','junho','julho','agosto','setembro','outubro','novembro','dezembro'], g[2]) END;
  v_ano := CASE WHEN g[3] IS NULL THEN extract(year FROM p_hoje)::integer WHEN length(g[3]) = 2 THEN 2000 + g[3]::integer ELSE g[3]::integer END;
  BEGIN
    v := make_date(v_ano, v_mes, v_dia);
    IF g[3] IS NULL AND v < p_hoje - 60 THEN v := make_date(v_ano + 1, v_mes, v_dia); END IF;
  EXCEPTION WHEN others THEN RETURN NULL;
  END;
  RETURN v + v_mais;
END
$fn$;
COMMENT ON FUNCTION ml.volta_do_recesso(text, date) IS 'O dia em que a empresa em recesso ou férias volta, pelo texto dela (DEC-515, trava 149); sem o recesso ou sem a data, nada.';
REVOKE ALL ON FUNCTION ml.volta_do_recesso(text, date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.anotar_recesso(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.mensagens; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_volta date;
BEGIN
  SELECT * INTO e FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada' AND tipo = 'texto' AND contato_id IS NOT NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  -- Só o aviso pronto (80 letras ou mais, nada que responda à abertura), até 5 minutos depois de uma mensagem dela ou como a
  -- primeira do contato depois da abertura (a regra da hora da trava 129). A frase curta de uma pessoa vai à IA, que marca
  -- o "agora não" com a data (DEC-189).
  IF length(btrim(COALESCE(e.texto, ''))) < 80 OR ml.pessoa_leu_a_abertura(e.texto) THEN RETURN false; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = e.contato_id AND s.direcao = 'saida' AND s.estado = 'enviada'
                   AND s.enviada_em <= e.criada_em
                   AND (s.enviada_em > e.criada_em - interval '5 minutes'
                        OR NOT EXISTS (SELECT 1 FROM ml.mensagens o WHERE o.contato_id = e.contato_id AND o.direcao = 'entrada' AND o.id < e.id))) THEN
    RETURN false;
  END IF;
  v_volta := ml.volta_do_recesso(e.texto, v_hoje);
  -- O mesmo limite do "agora não" com data (150 dias, DEC-189).
  IF v_volta IS NULL OR v_volta <= v_hoje OR v_volta > v_hoje + 150 THEN RETURN false; END IF;
  -- Quem é lead, quer fechar ou espera o Jean não é rebaixado: segue como sempre.
  IF EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.id = e.contato_id AND k.pessoa_id = r.pessoa_id
             WHERE r.tipo = ml.tipo_do_contato(k.id)
               AND (r.etapa NOT IN ('contatado', 'conversando', 'interessado', 'agora_nao') OR (r.etapa = 'agora_nao' AND r.etapa_por = 'jean'))) THEN
    RETURN false;
  END IF;
  PERFORM ml.aplicar_estado_de_venda(e.contato_id, 'agora_nao', to_char(v_volta, 'YYYY-MM-DD'));
  IF (SELECT k.estado FROM ml.contatos k WHERE k.id = e.contato_id) IS DISTINCT FROM 'agora_nao' THEN RETURN false; END IF;
  UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = e.id;
  -- Os retornos que um robô parou voltam: a volta combinada é um retorno.
  PERFORM ml.desmarcar_so_robo(e.contato_id, true);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_recesso(bigint) IS 'O aviso pronto de recesso com a data da volta (DEC-515, trava 149): "agora não" até a data, a entrada marcada como automática, sem IA, sem resposta e sem escalada; verdadeiro se valeu.';
REVOKE ALL ON FUNCTION ml.anotar_recesso(bigint) FROM PUBLIC;

-- A do sql/050 com as mudanças de depois, mais o número errado e o recesso.
CREATE OR REPLACE FUNCTION ml.receber_mensagem(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text, p_tipo text, p_citados text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_pessoa text := CASE WHEN p_hmac_pessoa ~ '^[0-9a-f]{64}$' THEN p_hmac_pessoa END;
  v_tipo   text := CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END;
  v_texto  text := NULLIF(left(btrim(COALESCE(p_texto, '')), 20000), '');
  c        jsonb;
  k        ml.contatos;
  mi       ml.missoes;
  v_msg    bigint;
  v_fixa   text;
  v_novo   boolean;
  v_depois bigint;
BEGIN
  IF COALESCE(p_hmac_conversa, '') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'conversa sem número'; END IF;
  -- Num grupo, sem o telefone de quem escreveu, não dá para conferir a lista nem o opt-out da pessoa: não vai à IA, não
  -- guarda o texto, e o Jean fica sabendo uma vez por dia por grupo (DEC-083).
  IF p_grupo AND v_pessoa IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, p_hmac_conversa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_sem_numero');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_pessoa := COALESCE(v_pessoa, p_hmac_conversa);
  c := CASE WHEN v_texto IS NULL THEN '{}'::jsonb ELSE ml.conferir_entrada(v_texto) END;

  -- A lista dos que ela não responde (trava 28): nada vai à IA, nada é guardado; o pedido de saída vale em silêncio.
  IF ml.registrar_ignorado(v_pessoa) THEN
    IF (c->>'sair')::boolean THEN PERFORM ml.registrar_saida(v_pessoa); END IF;
    RETURN jsonb_build_object('acao', 'ignorar');
  END IF;

  SELECT * INTO k FROM ml.contatos WHERE numero_hmac = p_hmac_conversa AND ativo;
  -- O contato da secretária com ela pausada ou encerrada: como quem escreve de fora (DEC-110).
  IF k.id IS NOT NULL AND EXISTS (SELECT 1 FROM ml.missoes x WHERE x.id = k.missao_id AND x.papel = 'secretaria' AND x.estado <> 'em_andamento') THEN
    k := NULL;
  END IF;

  -- O opt-out, de qualquer número (trava 1). No grupo, bloqueia a pessoa e para de escrever no grupo (trava 21).
  IF (c->>'sair')::boolean THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa, CASE WHEN p_grupo THEN k.id END);
    -- Confirma uma vez só: depois, silêncio (o fluxo, seção 4).
    IF v_novo AND NOT p_grupo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O número errado (DEC-515, trava 150): a quem ela escreveu numa missão e responde que é engano vale como o opt-out, com
  -- a confirmação fixa de sempre: encerra a conversa, cancela os retornos e as retomadas, e nada novo abre com o número.
  IF NOT p_grupo AND ml.numero_errado(v_texto) AND ml.ela_escreveu_primeiro(p_hmac_conversa) THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa);
    IF v_pessoa <> p_hmac_conversa THEN PERFORM ml.registrar_saida(p_hmac_conversa); END IF;
    IF v_novo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- Quem já conversou com ela numa missão de orçamento ou de prospecção e não está mais nela (a missão acabou, ou ele
  -- saiu como "não atende") não cai na secretária (DEC-178): ela responde uma vez, curto, dentro do assunto da missão;
  -- a cortesia depois não tem resposta, e o assunto novo vai ao Jean.
  IF k.id IS NULL AND NOT p_grupo THEN
    v_depois := ml.contato_depois_da_missao(p_hmac_conversa);
    IF v_depois IS NOT NULL THEN
      RETURN ml.receber_depois_da_missao(v_depois, v_pessoa, v_texto, v_tipo, p_citados, c);
    END IF;
  END IF;

  -- De fora de missão, com a secretária ligada e fora de grupo: ela atende (DEC-110). O 20 manda o número, e a
  -- ml.entrar_na_secretaria abre (ou reabre) o contato na secretária.
  IF k.id IS NULL AND NOT p_grupo AND ml.secretaria_ligada() IS NOT NULL THEN
    RETURN jsonb_build_object('acao', 'secretaria');
  END IF;
  -- De fora de missão: não responde, não guarda o texto; o Jean fica sabendo uma vez por dia por número.
  IF k.id IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = v_pessoa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, v_pessoa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O teto de respostas por contato (DEC-115): chegou a 20 respostas na última hora ou a 60 no último dia, a mensagem
  -- fica guardada, ela não responde (nem a IA, nem a resposta fixa, nem o áudio é transcrito) e o Jean é avisado uma vez
  -- por dia por contato. A saída (acima) continua valendo sempre.
  -- O contato fica preso enquanto esta mensagem é decidida: duas ao mesmo tempo não passam juntas do teto.
  PERFORM 1 FROM ml.contatos WHERE id = k.id FOR UPDATE;
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
    VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida');
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', k.missao_id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;

  -- O áudio de um contato de missão é transcrito antes das conferências (o 20 chama de novo, com o texto).
  IF v_tipo = 'audio' AND v_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;

  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida') RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  -- O recesso com data de volta (DEC-515, trava 149): "agora não" até essa data, sem IA, sem resposta e sem escalada.
  IF mi.papel = 'prospeccao' AND mi.estado = 'em_andamento' AND ml.anotar_recesso(v_msg) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k.id AND estado IN ('a_contatar', 'contatado', 'sem_resposta');

  -- As palavras fixas, antes da IA (travas 3, 4 e 5), na ordem do fluxo.
  IF (c->>'robo')::boolean THEN v_fixa := 'robo';
  ELSIF (c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    PERFORM ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    IF v_fixa = 'fechar' THEN
      UPDATE ml.contatos SET estado = 'quer_fechar' WHERE id = k.id;
      RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'aviso', 'quer_fechar');
    END IF;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN mi.estado = 'parecer_pronto' THEN 'mensagem_depois_do_parecer' END);
  END IF;

  IF mi.estado = 'em_andamento' THEN
    RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id);
  ELSIF mi.estado = 'parecer_pronto' THEN
    RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id, 'aviso', 'mensagem_depois_do_parecer');
  END IF;
  RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id);                       -- pausada ou aguardando: guardada
END
$fn$;
COMMENT ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) IS 'O 20: a entrada de uma mensagem e o que fazer com ela (a lista do não, o opt-out, o número errado, DEC-515, a missão, o teto, o áudio, o recesso com data, DEC-515, as palavras fixas e a IA).';
REVOKE ALL ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) FROM PUBLIC;

