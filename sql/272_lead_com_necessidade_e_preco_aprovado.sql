-- 272_lead_com_necessidade_e_preco_aprovado.sql — O lead com necessidade concreta não é encerrado, o preço que o Jean
-- aprovou fica gravado para o contato e quem volta com interesse volta a lead (DEC-523; travas 42 e 156).
-- Quem usa: o 21 (a ml.gravar_resposta, a ml.aviso_de_negocio e a ml.precos_para_a_ia), o 24 (a ml.revisar_resposta), o
-- 20 e o 22 (os gatilhos crm_volta e preco_aprovado nas mensagens).
-- Pode rodar de novo: sim (CREATE OR REPLACE, IF NOT EXISTS, ON CONFLICT DO NOTHING). Apaga dado: não.
-- O que é:
--   1. O "sem interesse" da IA a quem trouxe um período, um volume ou uma tarefa vira pergunta ao Jean, com a necessidade
--      resumida, e a relação fica em lead; a resposta que só se despede volta para a Maria escrever outra.
--   2. O preço fora da tabela que saiu num recado do Jean (ou numa mensagem que ele liberou) fica em ml.precos_aprovados,
--      só para aquele contato, e entra no que a IA lê e no que a conferência aceita, até a validade que ele escreveu.
--   3. O perdido que ela marcou volta a lead quando a pessoa escreve com interesse, pergunta o preço ou faz um pedido
--      concreto. O servidor faz isso na entrada da mensagem, sem depender da IA: vale com a conversa segurada, o contato
--      pausado ou a missão parada. O perdido que o Jean marcou fica, e ele é avisado.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As regras de texto ----------
-- O "não" da pessoa, em qualquer ponto do texto. O "se não tiverem, podemos encerrar" não é um "não".
CREATE OR REPLACE FUNCTION ml.recusou(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('\m(sem (mais )?interesse|nao (tenho|temos|ha|tem)( mais| nenhum| muito)? interesse|nao (estou|estamos|to|fiquei|ficamos)( mais)? interessad\w*|nao (me |nos )?interessa'
              || '|ja (contratamos|contratei|fechamos|fechei|resolvemos|resolvi)|nao (vamos|vou) (querer|contratar|seguir|precisar)|nao,? (muito )?obrigad[oa]|nao vai (dar|rolar)|nao vamos conseguir|(desisti|desistimos)'
              || '|(fechar|fechamos|fechei|contratar|contratamos|contratei|ficar|ficamos|seguir|ir|vamos|vou|optamos|optei|escolhemos|escolhi|conhecer|ver|testar)( [a-z]+){0,2} outr[oa]s?|(com|por) outr[oa] (empresa|sistema|solucao|fornecedor|ferramenta|opcao|assistente))\M')
      OR (strpos(t, '?') = 0 AND t ~ '(^|[.,;!] ?)((eu|nos|a gente|aqui) )?nao (preciso|precisamos|precisa|quero|queremos)( mais)?( (disso|nada|de nada|no momento|agora))?( ?[.,;!]|$)')
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.recusou(text) IS 'A pessoa disse não com clareza em algum ponto do texto (DEC-523). O "se não tiverem, podemos encerrar" não conta.';
REVOKE ALL ON FUNCTION ml.recusou(text) FROM PUBLIC;

-- O texto pronto de uma empresa que também parece pedido ou interesse ("Gostaria de agendar uma consulta?", "Temos
-- interesse em te atender!"): nunca é a pessoa voltando nem pedindo algo.
CREATE OR REPLACE FUNCTION ml.texto_de_empresa(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.resposta_automatica(p_texto) IS NOT NULL OR (ml.cara_de_saudacao(p_texto) AND NOT ml.pessoa_leu_a_abertura(p_texto)
          AND t !~ '\m(preciso|precisamos|precisava|queria|queriamos|procuro|procuramos|necessito|necessitamos)\M')
      OR t ~ ('\m(bem ?-? ?vind[oa]s?|obrigad[oa]s? (por|pelo) (entrar em |seu |o seu )?contato( com)?|agradecemos (o |a )?(seu|sua|contato|mensagem)|(como|em que) (posso|podemos) (te |lhe |voce )?(ajudar|ser)'
              || '|(em )?(te|lhe) atender|respond[ae] com|informe (seu|o seu)|deixe (seu|sua|o seu)|digite|tecle|escolha uma opcao|(gostaria|deseja|quer) (de )?(agendar|marcar) (uma |sua )?(consulta|horario|avaliacao)'
              || '|(retornaremos|responderemos))\M')
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.texto_de_empresa(text) IS 'O texto é, ou pode ser, a saudação pronta de uma empresa: o servidor não o lê como pedido nem como interesse, e a IA decide (DEC-523).';
REVOKE ALL ON FUNCTION ml.texto_de_empresa(text) FROM PUBLIC;

-- A pergunta de preço.
CREATE OR REPLACE FUNCTION ml.pergunta_o_preco(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('\m(quanto (custa|sai|fica|seria|e|eh|cobra\w*|voces cobram|vcs cobram)|qual (e |eh |seria |fica )?(o |a )?(valor|preco|custo|mensalidade|investimento)|quais (sao )?(os )?(valores|precos)'
              || '|(me )?(passa|manda|envia|passar|mandar|enviar) (o |os |a )?(valor(es)?|precos?|orcamento|proposta))\M'
              || '|\m(valor(es)?|precos?|mensalidade|orcamento)\M[^.!?]{0,60}\?')
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.pergunta_o_preco(text) IS 'O texto pergunta o preço (DEC-523).';
REVOKE ALL ON FUNCTION ml.pergunta_o_preco(text) FROM PUBLIC;

-- A necessidade concreta, resumida, só com pedaços do que a pessoa escreveu: a tarefa, o período e o volume; vazia quando
-- não há, ou quando a pessoa disse não. O volume ou o período soltos ("temos 200 pacientes") não bastam: só com um pedido.
CREATE OR REPLACE FUNCTION ml.necessidade_concreta(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := ml.texto_plano(p_texto);
  -- O que a pessoa nega ("não preciso de sistema") não é pedido; o resto da frase continua valendo.
  p text := regexp_replace(ml.texto_plano(p_texto), '\mnao (preciso|precisamos|quero|queremos|procuro|procuramos|busco|buscamos)\M[^.,;!?]*', ' ', 'g');
  -- O mesmo texto com os acentos, letra por letra na mesma posição, para o resumo sair como a pessoa escreveu.
  u text := regexp_replace(btrim(COALESCE(p_texto, '')), '\s+', ' ', 'g');
  v_tarefa text; v_periodo text; v_volume text; v_pede boolean; v_partes text[] := '{}'; v_f text;
BEGIN
  IF t = '' OR ml.recusou(p_texto) OR ml.texto_de_empresa(p_texto) THEN RETURN NULL; END IF;
  v_tarefa := (regexp_match(p, '\m((cobrir|cobertura|substituir|substituicao)( [a-z0-9]+){1,6})'))[1];
  IF v_tarefa IS NULL THEN
    v_tarefa := (regexp_match(p, '\m((?:preciso|precisamos|precisava|precisavamos|precisaria|precisariamos|necessito|necessitamos|procuro|procuramos|procurando|busco|buscamos|quero|queremos|queria|queriamos|gostaria|gostariamos)(?: (?:de|da|do|um|uma|alguem|algo|ter|que|para|pra|contratar|so|apenas|mesmo|uns|umas))*'
      || ' (?:atendimento|atendente|secretaria|recepcionista|assistente|agendamentos?|agenda|agendar|sistema|servico|solucao|ferramenta|integracao|integrar|responder|automatizar|confirmar|lembretes?|cobrir|cobertura|ajuda para|ajuda com|ajuda na|ajuda no)( [a-z0-9]+){0,6})'))[1];
  END IF;
  v_periodo := COALESCE(
    (regexp_match(t, '\m((?:de |do dia |entre )?[0-9]{1,2}/[0-9]{1,2}(?:/[0-9]{2,4})? (?:a|ate|ao|e)(?: o)?(?: dia)? [0-9]{1,2}/[0-9]{1,2}(?:/[0-9]{2,4})?)'))[1],
    (regexp_match(t, '\m((?:por|durante|cerca de|uns|umas|so|apenas) (?:cerca de |uns |umas )?(?:[0-9]{1,3}|um|uma|dois|duas|tres|quatro|cinco|seis) (?:dias|semanas?|mes|meses))\M'))[1],
    (regexp_match(t, '\m((?:nas|das|minhas|para as|pras|durante as) ferias|licenca(?:[ -]maternidade)?)\M'))[1]);
  v_volume := (regexp_match(t, '([0-9][0-9.]*(?: ?(?:a|ou|e|-|–) ?[0-9][0-9.]*)? (?:atendimentos|contatos|mensagens|conversas|pacientes|consultas|agendamentos|ligacoes)(?:(?: por | ao | no |/ ?)(?:dia|semana|mes))?)'))[1];
  v_pede := ml.pergunta_o_preco(p_texto) OR p ~ '\m((voces|vcs|voce|vc) (tem|teriam|tem como|fazem|atendem|conseguem|oferecem|trabalham)|(da|daria) (pra|para)|tem como|e possivel|consegue\w*|conseguiria\w*)\M'
            OR p ~ '\m(preciso|precisamos|queria|queriamos|quero|queremos|gostaria|gostariamos|procuro|procuramos)\M';
  IF v_tarefa IS NULL AND NOT (v_pede AND (v_periodo IS NOT NULL OR v_volume IS NOT NULL)) THEN RETURN NULL; END IF;
  FOREACH v_f IN ARRAY ARRAY[btrim(left(v_tarefa, 90)), btrim(v_periodo), btrim(v_volume)] LOOP
    IF v_f IS NOT NULL THEN
      v_partes := v_partes || CASE WHEN length(u) = length(t) AND strpos(t, v_f) > 0 THEN lower(substr(u, strpos(t, v_f), length(v_f))) ELSE v_f END;
    END IF;
  END LOOP;
  IF ml.pergunta_o_preco(p_texto) THEN v_partes := v_partes || 'o valor'::text; END IF;
  RETURN left(array_to_string(v_partes, ', '), 220);
END
$fn$;
COMMENT ON FUNCTION ml.necessidade_concreta(text) IS 'A tarefa, o período e o volume que a pessoa pediu, com as palavras dela, ou vazio (DEC-523, trava 156). O não claro da pessoa dá vazio.';
REVOKE ALL ON FUNCTION ml.necessidade_concreta(text) FROM PUBLIC;

-- O texto de quem volta com interesse, só o que é claro: a necessidade, a pergunta de preço ou o interesse dito sem ressalva
-- ("mas", "não", "outro", "já temos"). Na dúvida é falso, e quem decide é a IA.
CREATE OR REPLACE FUNCTION ml.mostra_interesse(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t <> '' AND NOT ml.recusou(p_texto) AND NOT ml.texto_de_empresa(p_texto)
     AND (ml.necessidade_concreta(p_texto) IS NOT NULL OR ml.pergunta_o_preco(p_texto)
          OR (t !~ '\m(mas|porem|so que|entretanto|contudo|nao|nem|nunca|sem|outr[oa]s?|ja (temos|tenho|uso|usamos)|talvez|depois|futuro)\M'
              AND t ~ ('\m((tenho|temos) (muito )?interesse|(fiquei|ficamos|estou|estamos|to) (bem |muito )?interessad[oa]s?|(mudei|mudamos) de ideia'
              || '|(quero|queremos|queria|gostaria de|podemos|vou|vamos) (testar|contratar|assinar|comecar|fazer o teste)|(quero|queremos|vamos) fechar(?=( com (voces|vcs|voce)| negocio| isso)?( ?[.,!]|$))'
              || '|(me |nos )?(manda|envia|passa) o link|como (funciona|contrato|contrata|assino|assina|testo|faco (para|pra)))(?![a-z])')))
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.mostra_interesse(text) IS 'O texto mostra interesse, pergunta o preço ou faz um pedido concreto (DEC-523, trava 156). O não e a resposta automática não contam.';
REVOKE ALL ON FUNCTION ml.mostra_interesse(text) FROM PUBLIC;

-- A resposta dela que só se despede: tem o fecho, e nada que ofereça, pergunte ou passe à equipe.
CREATE OR REPLACE FUNCTION ml.despede_sem_oferecer(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT strpos(t, '?') = 0
     AND t ~ ('\m((se|quando) (mudar|precisar\w*|surgir|quiser\w*)|qualquer coisa|(me|nos) chama\w*|e so chamar|(a|as) (disposicao|ordens)|porta aberta|ate (mais|logo|breve)|boa sorte|sucesso'
              || '|obrigad[oa] (por|pel[oa])\M)')
     AND t !~ '\m(equipe|consegue\w*|consigo|conseguimos|pode(mos)? (cobrir|atender|testar|ajudar)|da (pra|para)|(ela|a assistente) (atende|cobre|responde|conversa)|teste|testar)\M'
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.despede_sem_oferecer(text) IS 'A resposta da Maria que só se despede, sem oferecer nada, perguntar nem passar à equipe (DEC-523, trava 156).';
REVOKE ALL ON FUNCTION ml.despede_sem_oferecer(text) FROM PUBLIC;

-- ---------- 2. Em que ponto está o contato ----------
CREATE OR REPLACE FUNCTION ml.e_contato_de_venda(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(p_contato)), false);
$fn$;
COMMENT ON FUNCTION ml.e_contato_de_venda(bigint) IS 'A conversa é de um negócio com funil, e não de fornecedor nem do Jean (DEC-523).';
REVOKE ALL ON FUNCTION ml.e_contato_de_venda(bigint) FROM PUBLIC;

-- A necessidade das mensagens que ainda não têm resposta (ou até a que está sendo respondida).
CREATE OR REPLACE FUNCTION ml.necessidade_aberta(p_contato bigint, p_mensagem bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.necessidade_concreta(string_agg(x.texto, E'\n' ORDER BY x.id))
  FROM (SELECT e.id, e.texto FROM ml.mensagens e
        WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.texto IS NOT NULL AND e.automatica IS NULL
          AND (p_mensagem IS NULL OR e.id <= p_mensagem)
          AND e.criada_em > COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o
                WHERE o.contato_id = p_contato AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz)
        ORDER BY e.id DESC LIMIT 10) x;
$fn$;
COMMENT ON FUNCTION ml.necessidade_aberta(bigint, bigint) IS 'A necessidade concreta do que a pessoa escreveu desde a última mensagem que saiu, resumida, ou vazio (DEC-523, trava 156).';
REVOKE ALL ON FUNCTION ml.necessidade_aberta(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.perdida_por_ela(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
                 WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id) AND r.etapa = 'perdido' AND r.etapa_por = 'ela');
$fn$;
COMMENT ON FUNCTION ml.perdida_por_ela(bigint) IS 'A relação do contato está perdida por decisão da Maria, e não do Jean (DEC-523).';
REVOKE ALL ON FUNCTION ml.perdida_por_ela(bigint) FROM PUBLIC;

-- A volta que ainda não foi dita ao Jean: "lead" (voltou a lead) ou "do_jean" (o perdido dele fica); vazio, nada.
CREATE OR REPLACE FUNCTION ml.voltou_agora(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN a.texto LIKE '%o perdido é do Jean e fica%' THEN 'do_jean' ELSE 'lead' END
  FROM ml.contatos k JOIN ml.atividades a ON a.pessoa_id = k.pessoa_id AND a.texto LIKE 'Voltou com interesse%'
  JOIN ml.relacoes r ON r.id = a.relacao_id AND r.tipo = ml.tipo_do_contato(k.id)
  WHERE k.id = p_contato
    AND NOT EXISTS (SELECT 1 FROM ml.atividades d WHERE d.relacao_id = a.relacao_id AND d.id > a.id AND d.texto LIKE 'A volta se desfez%')
    AND a.quando >= COALESCE((SELECT max(o.enviada_em) FROM ml.mensagens o WHERE o.contato_id = k.id AND o.direcao = 'saida' AND o.estado = 'enviada'), '-infinity'::timestamptz)
  ORDER BY a.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.voltou_agora(bigint) IS 'A pessoa voltou com interesse desde a última mensagem que saiu a ela: lead, ou do_jean quando o perdido é do Jean e fica (DEC-523).';
REVOKE ALL ON FUNCTION ml.voltou_agora(bigint) FROM PUBLIC;

-- Uma vez por volta: a segunda mensagem antes da resposta não vira outro aviso.
CREATE OR REPLACE FUNCTION ml.avisar_que_voltou(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v bigint; v_rel bigint;
BEGIN
  IF ml.voltou_agora(p_contato) IS NULL THEN RETURN false; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT a.id, a.relacao_id INTO v, v_rel FROM ml.atividades a WHERE a.pessoa_id = k.pessoa_id AND a.texto LIKE 'Voltou com interesse%' ORDER BY a.id DESC LIMIT 1;
  IF EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = v_rel AND a.id > v AND a.texto = 'O Jean foi avisado de que a pessoa voltou') THEN RETURN false; END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa', 'O Jean foi avisado de que a pessoa voltou');
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_que_voltou(bigint) IS 'Workflow 21, pela ml.gravar_resposta: se a volta com interesse ainda não foi avisada, marca e devolve true (DEC-523).';
REVOKE ALL ON FUNCTION ml.avisar_que_voltou(bigint) FROM PUBLIC;

-- ---------- 3. A volta de quem estava perdido ----------
-- O nome do gatilho vem depois do crm_conversa: ele já criou a pessoa e já tirou o "sem resposta" de quem voltou a escrever.
-- Como estava antes da volta, para desfazer se a IA, lendo a mensagem, marcar "sem interesse". Sai na resposta seguinte.
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS antes_da_volta jsonb;
COMMENT ON COLUMN ml.relacoes.antes_da_volta IS 'A etapa, o motivo, os retornos, o estado do contato e o bloqueio de antes de a pessoa voltar com interesse, até a IA ler a mensagem: se ela marcar sem interesse, tudo volta (DEC-523, trava 156). Sem texto da pessoa.';

CREATE OR REPLACE FUNCTION ml.desfazer_volta(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes; a jsonb; v_neg text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT x.* INTO r FROM ml.relacoes x WHERE x.pessoa_id = k.pessoa_id AND x.tipo = ml.tipo_do_contato(k.id) AND x.antes_da_volta IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  a := r.antes_da_volta;
  -- O Jean mexeu depois: fica como ele deixou.
  IF r.etapa <> 'lead' OR r.etapa_por <> 'ela' THEN
    UPDATE ml.relacoes SET antes_da_volta = NULL WHERE id = r.id;
    RETURN false;
  END IF;
  UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = a->>'motivo_perda', fim = a->>'fim', aberta = false, retorno_em = NULL, antes_da_volta = NULL, atualizada_em = now(),
    -- Os retornos que o "não" de antes parou voltam à data dele; sem ela, fica o "não" de agora.
    parados_pelo_nao_em = COALESCE((a->>'parados_pelo_nao_em')::timestamptz, parados_pelo_nao_em)
  WHERE id = r.id;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k.id AND estado = 'interessado';
  v_neg := (SELECT t.negocio FROM ml.tipos_crm t WHERE t.chave = r.tipo);
  IF a->>'bloqueio_ate' IS NOT NULL THEN
    INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, v_neg, (a->>'bloqueio_ate')::timestamptz)
    ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto, quando)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'ela', 'etapa', 'A volta se desfez, a mensagem não era interesse', now());
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.desfazer_volta(bigint) IS 'A IA marcou sem interesse logo depois da volta: a etapa, os retornos e o bloqueio voltam a ser os de antes (DEC-523, trava 156).';
REVOKE ALL ON FUNCTION ml.desfazer_volta(bigint) FROM PUBLIC;

-- Depois de a IA ler a mensagem de quem voltou: "sem interesse" desfaz; "interessado", "lead" ou "precisa do Jean" tiram o
-- bloqueio dos 6 meses (os retornos, a ml.parar_pelo_nao devolve só com "interessado" ou "lead"); o resto só fecha.
CREATE OR REPLACE FUNCTION ml.fechar_volta(p_contato bigint, p_estado text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tipo text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  v_tipo := ml.tipo_do_contato(k.id);
  IF NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = k.pessoa_id AND r.tipo = v_tipo AND r.antes_da_volta IS NOT NULL) THEN RETURN; END IF;
  IF p_estado = 'sem_interesse' THEN PERFORM ml.desfazer_volta(k.id); RETURN; END IF;
  IF p_estado IN ('interessado', 'lead', 'precisa_do_jean') THEN
    DELETE FROM ml.sem_interesse n USING ml.tipos_crm t WHERE t.chave = v_tipo AND n.numero_hmac = k.numero_hmac AND n.negocio = t.negocio;
  END IF;
  UPDATE ml.relacoes SET antes_da_volta = NULL WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo;
END
$fn$;
COMMENT ON FUNCTION ml.fechar_volta(bigint, text) IS 'Workflow 21, pela ml.gravar_resposta: o que a IA decidiu sobre a mensagem de quem voltou confirma ou desfaz a volta (DEC-523, trava 156).';
REVOKE ALL ON FUNCTION ml.fechar_volta(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_volta()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes; v_voltou boolean;
BEGIN
  IF NEW.automatica IS NOT NULL OR NOT ml.mostra_interesse(NEW.texto) THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  IF NOT FOUND OR k.pessoa_id IS NULL OR k.tipo = 'grupo' OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR NOT ml.e_contato_de_venda(k.id) THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = ml.tipo_do_contato(k.id) FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- O perdido que o Jean marcou é dele: só a linha do tempo, uma vez por semana, para o aviso.
  IF r.etapa = 'perdido' AND r.etapa_por = 'jean' THEN
    IF NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = r.id AND a.texto LIKE 'Voltou com interesse%' AND a.quando > now() - interval '7 days') THEN
      INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto, quando)
      VALUES (k.pessoa_id, r.id, k.missao_id, 'pessoa', 'etapa', 'Voltou com interesse; o perdido é do Jean e fica', now());
    END IF;
    RETURN NULL;
  END IF;
  v_voltou := (r.etapa = 'perdido' AND r.etapa_por = 'ela')
    OR (r.etapa_por = 'ela' AND r.etapa IN ('conversando', 'interessado')
        AND (SELECT a.texto FROM ml.atividades a WHERE a.relacao_id = r.id AND a.quando >= NEW.criada_em ORDER BY a.id DESC LIMIT 1) LIKE '%voltou a escrever depois do fim');
  IF NOT v_voltou THEN RETURN NULL; END IF;
  -- O que estava, para desfazer. A "sem resposta" de quem voltou a escrever o crm_conversa já tinha tirado: aí o perdido.
  UPDATE ml.relacoes SET antes_da_volta = jsonb_build_object('motivo_perda', CASE WHEN r.etapa = 'perdido' THEN r.motivo_perda ELSE 'sem_interesse' END,
    'fim', 'perdido', 'parados_pelo_nao_em', r.parados_pelo_nao_em,
    'bloqueio_ate', (SELECT n.ate FROM ml.sem_interesse n JOIN ml.tipos_crm t ON t.negocio = n.negocio WHERE t.chave = r.tipo AND n.numero_hmac = k.numero_hmac))
  WHERE id = r.id;
  PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead');
  -- A volta não marca retorno sozinha, e o bloqueio e os retornos que o "não" parou só saem quando a IA confirma o interesse.
  UPDATE ml.relacoes SET retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto, quando)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'pessoa', 'etapa', 'Voltou com interesse; de perdido a lead', now());
  -- O estado da conversa, para a resposta seguinte não sair como depois de um "não" (trava 150).
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k.id AND estado = 'sem_interesse';
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.crm_volta() IS 'Gatilho em ml.mensagens: quem ela deu como perdido e volta com interesse vira lead na chegada da mensagem, também com a conversa segurada; o perdido do Jean só vai à linha do tempo (DEC-523, trava 156).';
REVOKE ALL ON FUNCTION ml.crm_volta() FROM PUBLIC;
DROP TRIGGER IF EXISTS crm_volta ON ml.mensagens;
CREATE TRIGGER crm_volta AFTER INSERT ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'entrada' AND NEW.contato_id IS NOT NULL AND NEW.texto IS NOT NULL) EXECUTE FUNCTION ml.crm_volta();

CREATE OR REPLACE FUNCTION ml.mover_etapa_pela_conversa(p_contato bigint, p_estado text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; r ml.relacoes; v_tipo text; v_etapa text; v_motivo text; v_rel bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN NULL; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NULL OR NOT COALESCE((SELECT funil FROM ml.tipos_crm WHERE chave = v_tipo), false) THEN RETURN NULL; END IF;
  v_etapa := CASE p_estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead'
                           WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido' WHEN 'agora_nao' THEN 'agora_nao' END;
  v_motivo := CASE p_estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END;
  IF v_etapa IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etapa IN ('perdido', 'agora_nao') THEN RETURN NULL; END IF;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em)
    VALUES (k.pessoa_id, v_tipo, v_etapa, k.id, k.missao_id, now()) RETURNING id INTO v_rel;
  ELSE
    -- O ganho e o que o Jean decidiu (o perdido, o "agora não") só mudam por frase dele.
    IF r.etapa = 'ganho' OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O perdido que ela marcou e que volta com interesse volta a lead (DEC-523, trava 156).
    IF r.etapa = 'perdido' AND v_etapa = 'interessado' THEN v_etapa := 'lead'; END IF;
    IF v_etapa = 'perdido' THEN
      IF NOT (r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O "agora não" pela conversa só no interessado (DEC-189): do lead em diante, a IA não rebaixa (DEC-104).
    ELSIF v_etapa = 'agora_nao' THEN
      IF r.etapa NOT IN ('contatado', 'conversando', 'interessado') THEN RETURN NULL; END IF;
    ELSIF NOT (r.etapa IN ('perdido', 'agora_nao') OR ml.ordem_da_etapa(r.etapa) < ml.ordem_da_etapa(v_etapa)) THEN
      RETURN NULL;
    END IF;
    UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'ela', contato_id = k.id,
      missao_origem_id = k.missao_id, atualizada_em = now(),
      fim = NULL, volta_em = CASE WHEN v_etapa = 'agora_nao' THEN volta_em END
    WHERE id = r.id;
    v_rel := r.id;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa',
          'Etapa: ' || replace(v_etapa, '_', ' ') || COALESCE(' (' || replace(v_motivo, '_', ' ') || ')', '') || ', pela conversa');
  -- O acompanhamento abre ou fecha com a etapa (DEC-184).
  PERFORM ml.ajustar_acompanhamento(v_rel);
  RETURN v_rel;
END
$fn$;

-- ---------- 4. O preço que o Jean aprovou para um contato ----------
CREATE TABLE IF NOT EXISTS ml.precos_aprovados (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id  bigint NOT NULL REFERENCES ml.contatos(id) ON DELETE CASCADE,
  mensagem_id bigint NOT NULL UNIQUE REFERENCES ml.mensagens(id) ON DELETE CASCADE,
  valores     numeric[] NOT NULL CHECK (cardinality(valores) BETWEEN 1 AND 20),
  vale_ate    date,
  prazo_a_confirmar boolean NOT NULL DEFAULT false,
  criado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS precos_aprovados_contato ON ml.precos_aprovados (contato_id);
COMMENT ON TABLE ml.precos_aprovados IS 'O preço fora da tabela que o Jean aprovou para um contato, pelo que saiu num recado dele ou numa mensagem que ele liberou (DEC-523, trava 42). Vale só para aquele contato. Sai junto com a mensagem ou o contato.';
COMMENT ON COLUMN ml.precos_aprovados.id IS 'O número da linha.';
COMMENT ON COLUMN ml.precos_aprovados.contato_id IS 'O contato que recebeu o preço.';
COMMENT ON COLUMN ml.precos_aprovados.mensagem_id IS 'A mensagem do Jean com o preço; o que está incluído é o texto dela e das outras do mesmo recado, lido de lá e nunca copiado.';
COMMENT ON COLUMN ml.precos_aprovados.valores IS 'Os valores em reais fora da tabela da marca.';
COMMENT ON COLUMN ml.precos_aprovados.vale_ate IS 'O último dia da condição, quando o texto do Jean dá para ler ("vale até 20/01", "só até sexta"); vazio e sem prazo a confirmar vale até ele mudar.';
COMMENT ON COLUMN ml.precos_aprovados.prazo_a_confirmar IS 'O texto fala de um prazo que o servidor não leu: o preço vale só 60 dias, e a IA confirma com a equipe antes.';
COMMENT ON COLUMN ml.precos_aprovados.criado_em IS 'Quando foi gravado.';

-- Os valores do texto que não estão na tabela da marca, só na frase de oferta ("fica R$ 210", "faço por 210"). O trecho que
-- nega ("não fazemos por 200") e o valor de outra coisa ("uma secretária custa uns R$ 3.000", "vocês perdem R$ 500") não contam.
CREATE OR REPLACE FUNCTION ml.valores_fora_da_tabela(p_texto text, p_contato bigint)
RETURNS numeric[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT v ORDER BY v), '{}')
  FROM regexp_split_to_table(COALESCE(p_texto, ''), '[.;!?](?:\s|$)|\n|,?\s(?:mas|enquanto)\s|,?\se\s(?=a gente|aqui)|,\s(?=a gente|aqui)') s,
       regexp_split_to_table(s, ',\s') f,
       LATERAL (SELECT ml.simplificar(s) AS sp, ml.simplificar(f) AS fp) x,
       unnest(COALESCE(ml.numeros_no_sentido(f, 'reais'), '{}') || COALESCE(ml.numeros_no_sentido(f, 'preco'), '{}')) v
  WHERE x.fp !~ '\m(nao|nunca|nem|jamais)\M'
    AND x.sp ~ '\m(fica|ficaria|sai|sairia|faco|faz|fazemos|fazer|fecho|fechamos|deixo|deixamos|consigo|conseguimos|cobramos|cobro|fechar (em|por)|dou por|damos por|(valor|preco|total|mensalidade) (final |especial |todo |total |do periodo |pra voces |para voces |com (o )?desconto )?(e|eh|de|fica)|e o valor|especial|r\$ ?[0-9.,]+ ((por|ao|o|no|pelo|pra|para) (mes|periodo|voces|voce|valor)|mensais))\M'
    AND x.sp !~ ('\m(secretari[ao]s?|recepcionistas?|funcionari[oa]s?|atendentes?|concorrentes?|outr[oa]s?( [a-z]+)?|pessoa|clt|mercado|anuncios?|(?<!pra )(?<!pra a )(?<!para a )clinicas?|consultorios?|medic[oa]s?)( (?!e )[a-z]+){0,4} (custa|custam|custaria|ganha|ganham|cobra|cobram|sai|fica|recebe|paga|pagam)\M'
                || '|\m(convenios?|salario|economi\w+|perde\w*|perda|prejuizo|fatur\w+|em media|no mercado|(uns|umas|cerca de|mais de|por volta de) (r\$|[0-9])|consulta)')
    AND v > 0 AND NOT v = ANY (ml.precos_do_conhecimento(p_contato))
    -- A tabela pública da ml.conferir_venda.
    AND v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999);
$fn$;
COMMENT ON FUNCTION ml.valores_fora_da_tabela(text, bigint) IS 'Os valores oferecidos no texto que não são da tabela da marca do contato (DEC-523, trava 42).';
REVOKE ALL ON FUNCTION ml.valores_fora_da_tabela(text, bigint) FROM PUBLIC;

-- O texto sem o que parece prazo e não é: o período do serviço ("de 08/03 até 26/03") e a quantidade ("até 60 atendimentos").
CREATE OR REPLACE FUNCTION ml.sem_periodo_do_servico(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(regexp_replace(ml.texto_plano(p_texto),
           '\m(de|do dia|entre) (o dia |dia )?[0-9]{1,2}(/[0-9]{1,2}(/[0-9]{2,4})?)?( de [a-z]+)? (ate|a|ao|e) ((o |a )?(dia )?[0-9]{1,2}(/[0-9]{1,2}(/[0-9]{2,4})?)?( de (?!desconto)[a-z]+)?|(o |a )?(fim|final|volta|inicio|comeco) (do|da|de) [a-z]+)', ' ', 'g'),
           '\mate (r\$ ?)?[0-9][0-9.]* (atend|contat|mensag|conversa|pacient|consult|profission|agendament|usuari|pessoa|vezes|reais|x\M)[a-z]*', ' ', 'g');
$fn$;
COMMENT ON FUNCTION ml.sem_periodo_do_servico(text) IS 'O texto sem o período do serviço nem a quantidade, para procurar só o prazo da condição (DEC-523).';
REVOKE ALL ON FUNCTION ml.sem_periodo_do_servico(text) FROM PUBLIC;

-- O texto fala de um prazo para a condição, lido ou não. Na dúvida, fala.
CREATE OR REPLACE FUNCTION ml.fala_de_prazo(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.sem_periodo_do_servico(p_texto) ~ ('\m(ate|vale|valem|valendo|valid[oa]s?|validade|prazo|termina\w*|acaba\w*|encerra\w*|expira\w*|vence\w*|limitad[oa]|ultimos? dias?|hoje|amanha|enquanto|por enquanto'
    || '|(essa|esta|nessa|nesta|desta|dessa) (semana|quinzena)|(esse|este|nesse|neste|deste|desse) mes|((por|em|durante|proxim[oa]s|primeir[oa]s|ultim[oa]s) )+(mais |so |apenas )?([0-9]+|dois|duas|tres|quatro|cinco|seis|sete|dez) (primeir[oa]s |proxim[oa]s )?(dias?|semanas?|horas?|mes(es)?)|(nas|nos) [0-9]* ?(proxim|primeir)[oa]s'
    || '|antes (do|da|de|que)|(primeir|proxim)[oa]s?( [0-9]+)? (mes|meses|semanas?|dias?|ano)|[0-9]+ primeiros|a partir de|depois (sobe|volta|passa)|promoc\w*|promocional|condic(ao|oes)|(so|somente|apenas) (dessa|desta|essa|esta) vez|oportunidade|lancamento'
    || '|janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro|se (voce |voces )?(fechar|contratar|assinar)\w*)\M');
$fn$;
COMMENT ON FUNCTION ml.fala_de_prazo(text) IS 'O texto do Jean fala de um prazo para a condição; quando a ml.validade_no_texto não o lê, o prazo é a confirmar (DEC-523).';
REVOKE ALL ON FUNCTION ml.fala_de_prazo(text) FROM PUBLIC;

-- O último dia da condição: a data ("até o dia 15/10", "termina em 10/10", "até dia 15"), o dia da semana ("só até sexta"), os
-- dias ("válida por 7 dias") e "hoje", "amanhã", "esta semana" e "este mês". Mais de um: o primeiro que vence.
CREATE OR REPLACE FUNCTION ml.validade_no_texto(p_texto text, p_dia date)
RETURNS date
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text := ml.sem_periodo_do_servico(p_texto); m text[]; d date; v date; i integer;
  FIM constant text := '\m(?:ate|termina\w*|acaba\w*|encerra\w*|expira\w*|vence\w*)(?: (?:no|na|em|o|a|proxim[oa]))*(?: dia)?';
BEGIN
  -- A data que não existe, ou que acabou de passar, não é lida: fica a confirmar.
  FOR m IN SELECT regexp_matches(t, FIM || ' ([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{4}|[0-9]{2}))?(?![0-9/])', 'g') LOOP
    BEGIN
      d := make_date(CASE WHEN m[3] IS NULL THEN extract(year FROM p_dia)::integer WHEN length(m[3]) = 2 THEN 2000 + m[3]::integer ELSE m[3]::integer END, m[2]::integer, m[1]::integer);
    EXCEPTION WHEN datetime_field_overflow THEN RETURN NULL; END;
    IF m[3] IS NULL AND d < p_dia - 60 THEN d := (d + interval '1 year')::date; END IF;
    IF d < p_dia THEN RETURN NULL; END IF;
    v := LEAST(v, d);
  END LOOP;
  FOR m IN SELECT regexp_matches(t, '\mate (?:o )?dia ([0-9]{1,2})(?! ?(?:/|de )|[0-9])', 'g') LOOP
    i := m[1]::integer;
    IF i NOT BETWEEN 1 AND 28 THEN RETURN NULL; END IF;
    d := date_trunc('month', p_dia)::date + i - 1;
    v := LEAST(v, CASE WHEN d < p_dia THEN (d + interval '1 month')::date ELSE d END);
  END LOOP;
  FOR m IN SELECT regexp_matches(t, FIM || ' (segunda|terca|quarta|quinta|sexta|sabado|domingo)(?:-feira| feira)?(?! que vem| da| do| de)\M', 'g') LOOP
    i := array_position(ARRAY['segunda','terca','quarta','quinta','sexta','sabado','domingo'], m[1]);
    v := LEAST(v, p_dia + ((i - extract(isodow FROM p_dia)::integer + 7) % 7));
  END LOOP;
  FOR m IN SELECT regexp_matches(t, '\m(?:valid[oa]s?|validade|vale|valem|valendo)(?: (?:so|por|de|pelos|pelas|proximos|apenas|e|mais))* ([0-9]{1,3}) (dias?|semanas?)\M', 'g') LOOP
    v := LEAST(v, p_dia + m[1]::integer * CASE WHEN m[2] LIKE 'semana%' THEN 7 ELSE 1 END);
  END LOOP;
  IF t ~ '\m(ate|so|somente|apenas|vale|valendo|valido|valida|fechar|contratar|assinar|termina|acaba)( [a-z]+)? hoje\M' THEN v := LEAST(v, p_dia); END IF;
  IF t ~ '\m(ate|termina|acaba|vence) amanha\M' THEN v := LEAST(v, p_dia + 1); END IF;
  IF t ~ '\m(essa|esta|nessa|nesta) semana\M|\mate o (fim|final) (da|dessa|desta) semana\M' THEN v := LEAST(v, p_dia + 7 - extract(isodow FROM p_dia)::integer); END IF;
  IF t ~ '\m(esse|este|nesse|neste) mes\M|\mate o (fim|final) (do|desse|deste) mes\M' THEN v := LEAST(v, (date_trunc('month', p_dia) + interval '1 month - 1 day')::date); END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.validade_no_texto(text, date) IS 'O último dia da condição, quando dá para ler no texto do Jean, ou vazio (DEC-523); a ml.fala_de_prazo diz se há um prazo que não foi lido.';
REVOKE ALL ON FUNCTION ml.validade_no_texto(text, date) FROM PUBLIC;

-- Grava o preço de uma mensagem que saiu com as palavras ou o ok do Jean. Só na RXSync: na AVX, nenhum valor por escrito.
CREATE OR REPLACE FUNCTION ml.anotar_preco_aprovado(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v numeric[]; v_dia date; v_tudo text; n integer;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.direcao <> 'saida' OR m.estado <> 'enviada' OR m.contato_id IS NULL OR m.texto IS NULL
     OR NOT (m.palavras_do_jean OR m.liberada_pelo_jean
             OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado))
     OR ml.marca_do_contato(m.contato_id) IS DISTINCT FROM 'rxsync' OR NOT ml.e_contato_de_venda(m.contato_id) THEN RETURN false; END IF;
  v := ml.valores_fora_da_tabela(m.texto, m.contato_id);
  IF cardinality(v) NOT BETWEEN 1 AND 20 THEN RETURN false; END IF;
  -- A validade pode estar noutro balão do mesmo recado.
  SELECT string_agg(x.texto, E'\n' ORDER BY x.id) INTO v_tudo FROM ml.mensagens x
  WHERE x.contato_id = m.contato_id AND x.direcao = 'saida' AND x.texto IS NOT NULL
    AND (x.id = m.id OR (m.lote_id IS NOT NULL AND x.lote_id = m.lote_id) OR x.parte_de = COALESCE(m.parte_de, m.id) OR x.id = m.parte_de);
  v_dia := (COALESCE(m.enviada_em, m.criada_em) AT TIME ZONE 'America/Sao_Paulo')::date;
  INSERT INTO ml.precos_aprovados (contato_id, mensagem_id, valores, vale_ate, prazo_a_confirmar, criado_em)
  VALUES (m.contato_id, m.id, v, ml.validade_no_texto(v_tudo, v_dia), ml.validade_no_texto(v_tudo, v_dia) IS NULL AND ml.fala_de_prazo(v_tudo), COALESCE(m.enviada_em, now()))
  ON CONFLICT (mensagem_id) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n > 0;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_preco_aprovado(bigint) IS 'Grava em ml.precos_aprovados o preço fora da tabela de uma mensagem que saiu com as palavras ou o ok do Jean (DEC-523, trava 42).';
REVOKE ALL ON FUNCTION ml.anotar_preco_aprovado(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.preco_aprovado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada' THEN PERFORM ml.anotar_preco_aprovado(NEW.id); END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.preco_aprovado() IS 'Gatilho em ml.mensagens: quando a mensagem do Jean sai, o preço dela fica gravado para o contato (DEC-523).';
REVOKE ALL ON FUNCTION ml.preco_aprovado() FROM PUBLIC;
DROP TRIGGER IF EXISTS preco_aprovado ON ml.mensagens;
CREATE TRIGGER preco_aprovado AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL
        AND (NEW.lote_id IS NOT NULL OR NEW.palavras_do_jean OR NEW.liberada_pelo_jean)) EXECUTE FUNCTION ml.preco_aprovado();

-- Os preços do contato: os dele e os do mesmo número na mesma marca (a mesma pessoa noutra missão); nunca os de outro.
CREATE OR REPLACE FUNCTION ml.precos_do_contato(p_contato bigint)
RETURNS TABLE (mensagem_id bigint, valores numeric[], texto text, inclui text, quando timestamptz, vale_ate date, vale boolean, prazo_a_confirmar boolean)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT m.id, p.valores, m.texto,
         left(COALESCE((SELECT string_agg(x.texto, E'\n' ORDER BY x.id) FROM ml.mensagens x
                        WHERE m.lote_id IS NOT NULL AND x.lote_id = m.lote_id AND x.contato_id = m.contato_id AND x.texto IS NOT NULL
                          AND x.estado IN ('enviada', 'na_fila')), m.texto), 900),
         COALESCE(m.enviada_em, m.criada_em), p.vale_ate,
         -- Com um prazo que não foi lido, só os 60 dias de sempre (DEC-321).
         CASE WHEN p.prazo_a_confirmar THEN COALESCE(m.enviada_em, m.criada_em) > now() - interval '60 days'
              ELSE p.vale_ate IS NULL OR p.vale_ate >= (now() AT TIME ZONE 'America/Sao_Paulo')::date END,
         p.prazo_a_confirmar
  FROM ml.contatos k JOIN ml.contatos k2 ON k2.numero_hmac = k.numero_hmac AND ml.marca_do_contato(k2.id) IS NOT DISTINCT FROM ml.marca_do_contato(k.id)
  JOIN ml.precos_aprovados p ON p.contato_id = k2.id JOIN ml.mensagens m ON m.id = p.mensagem_id
  WHERE k.id = p_contato AND m.texto IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.precos_do_contato(bigint) IS 'Os preços que o Jean aprovou a este contato (o mesmo número na mesma marca), com o que incluem e a validade (DEC-523, trava 42).';
REVOKE ALL ON FUNCTION ml.precos_do_contato(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.precos_para_a_ia(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('valores', to_jsonb(x.valores), 'inclui', x.inclui, 'quando', x.quando, 'vale_ate', x.vale_ate, 'vale', x.vale, 'prazo_a_confirmar', x.prazo_a_confirmar) ORDER BY x.quando), '[]'::jsonb)
  FROM (SELECT * FROM ml.precos_do_contato(p_contato) ORDER BY quando DESC LIMIT 5) x;
$fn$;
COMMENT ON FUNCTION ml.precos_para_a_ia(bigint) IS 'Workflow 21, "Ler o contexto": os 5 últimos preços aprovados pelo Jean a este contato, os que valem e os que venceram (DEC-523).';
REVOKE ALL ON FUNCTION ml.precos_para_a_ia(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.combinados_com_o_contato(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('quando', x.quando, 'texto', x.texto, 'de', x.de) ORDER BY x.quando, x.ord), '[]'::jsonb)
  FROM (SELECT w.* FROM (SELECT y.* FROM (
          SELECT m.id AS ord, COALESCE(m.enviada_em, m.criada_em) AS quando, left(m.texto, 600) AS texto,
                 CASE WHEN l.tipo = 'recado' THEN 'recado' ELSE 'aprovada' END AS de
          FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
          WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado IN ('enviada', 'na_fila')
            AND l.liberado AND NOT l.recusado
            AND (l.tipo = 'recado' OR (l.tipo IN ('primeiro', 'retomada') AND l.decidido_em IS NOT NULL))
            AND m.criada_em > now() - interval '60 days' AND btrim(COALESCE(m.texto, '')) <> ''
            -- O preço aprovado que passou da validade sai daqui: não autoriza mais o valor (DEC-523).
            AND NOT EXISTS (SELECT 1 FROM ml.precos_do_contato(p_contato) p WHERE p.mensagem_id = m.id AND NOT p.vale)
          UNION ALL
          SELECT -e.id, e.liberada_em, 'Orientação do Jean a você (não foi dita ao contato): ' || left(e.orientacao, 500), 'orientacao'
          FROM ml.escaladas e
          WHERE e.contato_id = p_contato AND e.liberada_em > now() - interval '60 days' AND btrim(COALESCE(e.orientacao, '')) <> '') y
        ORDER BY y.quando DESC, y.ord DESC
        LIMIT 10) w
        -- O preço que o Jean aprovou a este contato vale enquanto a validade dele não passar, também depois dos 60 dias
        -- e das 10 mensagens (DEC-523, trava 42).
        UNION
        SELECT p.mensagem_id, p.quando, left(p.texto, 600), 'recado' FROM ml.precos_do_contato(p_contato) p WHERE p.vale) x;
$fn$;

-- ---------- 5. A resposta, o aviso e a Revisora ----------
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
  v_precisa boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem trouxe uma necessidade concreta não vira perdido (DEC-523, trava 156): o "sem interesse" da IA vale como pergunta
  -- ao Jean, e a relação fica em lead. O "não" claro da pessoa não passa na ml.necessidade_aberta.
  IF p_mensagem IS NOT NULL AND k.id IS NOT NULL AND p_estado = 'sem_interesse' AND ml.e_contato_de_venda(k.id)
     AND ml.necessidade_aberta(k.id, p_mensagem) IS NOT NULL THEN
    p_estado := 'precisa_do_jean';
    v_precisa := true;
  END IF;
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
      IF (v_acomp->>'ok')::boolean THEN
        PERFORM ml.parar_pelo_nao(k.id, p_estado);
        IF v_precisa THEN PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead'); END IF;
        PERFORM ml.fechar_volta(k.id, p_estado);
        IF v_acomp->>'aviso' IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_acomp := v_acomp || jsonb_build_object('aviso', 'lead'); END IF;
      END IF;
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
  -- O contato que espera o Jean e mostra interesse de novo: o estado dele fica, e a relação perdida por ela volta a lead.
  IF p_mensagem IS NOT NULL AND ml.e_contato_de_venda(k.id)
     AND (v_precisa OR (p_estado IN ('interessado', 'lead') AND ml.perdida_por_ela(k.id))) THEN
    PERFORM ml.mover_etapa_pela_conversa(k.id, 'lead');
  END IF;
  -- A IA leu a mensagem de quem voltou: o "sem interesse" desfaz a volta, sem aviso; o interesse confirma.
  IF p_mensagem IS NOT NULL THEN PERFORM ml.fechar_volta(k.id, p_estado); END IF;
  IF p_mensagem IS NOT NULL AND v_aviso IS NULL AND p_estado IS DISTINCT FROM 'sem_interesse' AND ml.avisar_que_voltou(k.id) THEN v_aviso := 'lead'; END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.aviso_de_negocio(p_g jsonb, p_contato bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_precisa text;
BEGIN
  -- Quem voltou com interesse (DEC-523): o aviso de lead diz que voltou, e se o perdido é do Jean e fica como ele deixou.
  IF p_g->>'aviso' = 'lead' AND ml.voltou_agora(p_contato) IS NOT NULL THEN
    RETURN p_g || jsonb_build_object('detalhe', (COALESCE(ml.quem_do_aviso(p_contato, p_mensagem), '{}'::jsonb)
                                                 || jsonb_build_object('voltou', ml.voltou_agora(p_contato)))::text);
  END IF;
  IF p_g IS NULL OR p_g->>'aviso' IS DISTINCT FROM 'precisa_do_jean' OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem);
  END IF;
  r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'pergunta', NULL, NULL);
  IF r IS NULL THEN RETURN ml.com_quem_do_aviso(p_g, p_contato, p_mensagem); END IF;
  -- A necessidade resumida (DEC-523): o período, o volume, a tarefa, tirados do que a pessoa escreveu.
  v_precisa := ml.necessidade_aberta(p_contato, p_mensagem);
  RETURN p_g || jsonb_build_object('aviso', r->>'evento', 'missao_id', r->'missao_id', 'detalhe',
    CASE WHEN v_precisa IS NULL OR NOT ml.e_contato_de_venda(p_contato) THEN r->>'detalhe'
         ELSE ((r->>'detalhe')::jsonb || jsonb_build_object('precisa', v_precisa))::text END);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.revisar_resposta(p_texto text, p_contato bigint, p_ja_perguntou text[], p_juiz boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_txt text := p_texto; v_marca text := ml.marca_do_contato(p_contato); v_falha text;
BEGIN
  IF v_marca IN ('rxsync', 'avx') AND (ml.se_apresenta_como_ia(v_txt) OR ml.declara_ser_ia(v_txt)) AND NOT ml.perguntou_se_e_ia(p_contato) THEN
    v_txt := ml.consertar_apresentacao(v_txt, v_marca);
    v_falha := CASE WHEN ml.declara_ser_ia(v_txt) THEN 'se_declara_ia' WHEN ml.se_apresenta_como_ia(v_txt) THEN 'se_apresenta_ia' END;
  END IF;
  v := ml.revisar_codigo(v_txt, p_contato, p_ja_perguntou, p_juiz);
  IF v_falha = 'se_declara_ia' THEN
    v := v || jsonb_build_object('ok', false, 'juiz', false, 'estilo', COALESCE(v->'estilo', '[]'::jsonb) || to_jsonb(v_falha));
  ELSIF v_falha IS NOT NULL THEN
    v := v || jsonb_build_object('ok', false, 'juiz', false, 'duras', COALESCE(v->'duras', '[]'::jsonb) || to_jsonb(v_falha));
  END IF;
  -- A despedida a quem trouxe uma necessidade concreta (DEC-523, trava 156): a Maria escreve de novo.
  IF ml.e_contato_de_venda(p_contato) AND ml.despede_sem_oferecer(v_txt) AND ml.necessidade_aberta(p_contato, NULL) IS NOT NULL THEN
    v := v || jsonb_build_object('ok', false, 'juiz', false, 'duras', COALESCE(v->'duras', '[]'::jsonb) || '"encerra_com_necessidade"'::jsonb);
  END IF;
  RETURN v || jsonb_build_object('texto', v_txt);
END
$fn$;

-- Os recados com preço que já saíram, dos contatos que ainda estão no banco: a mesma regra, sem escolher ninguém.
SELECT count(*) FILTER (WHERE ml.anotar_preco_aprovado(m.id)) AS precos_gravados
FROM ml.mensagens m
WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.contato_id IS NOT NULL AND m.texto ~ '[0-9]'
  AND (m.palavras_do_jean OR m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'));
