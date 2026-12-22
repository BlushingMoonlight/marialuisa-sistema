-- 273_sem_retorno_a_quem_disse_nao.sql — Quem disse não, disse que está satisfeito com o que já usa ou que é número
-- errado não tem retorno marcado, em nenhum caminho (DEC-524; travas 150 e 157).
-- Quem usa: o 21 (o estado que a IA grava e a ml.disse_sem_interesse), o 20 (a saída e o número errado), o 22 (a mensagem que
--   saiu), o 61 (os retornos e as retomadas), o 60 (o "voltar retornos" do Jean) e o 93 (os eventos do site).
-- Pode rodar de novo: sim (CREATE OR REPLACE; na segunda vez, não acha nada para parar). Apaga dado: não.
-- Muda dado de produção: para os retornos e as retomadas de quem já disse não, pela regra; nenhuma mensagem sai.
-- O que é:
--   1. O "não" passa a valer pelo estado do contato, venha de onde vier (a IA, a saída, a Supervisora, um caminho novo): o
--      gatilho nao_para_os_retornos chama a ml.parar_pelo_nao, que antes só a ml.gravar_resposta chamava, na prospecção.
--   2. O relógio não marca de novo: com os retornos parados pelo "não", o retorno_em fica vazio, também depois de uma
--      mensagem nossa. O "voltar retornos" do Jean e o interesse da pessoa devolvem.
--   3. A retomada do site também para, e o evento de antes do "não" não abre outra. O caso de cliente não é retorno de
--      venda, e fica.
--   4. "Estamos satisfeitos com o que usamos" é um não claro; e a despedida que a própria Maria mandou ("se um dia
--      quiserem ver outra opção, me chama") para o retorno que a desdiria.
--   5. No Merge, o que já estava marcado para quem disse não para, pela mesma regra. A etapa que o Jean marcou fica dele.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_motivo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_motivo_check CHECK (motivo IN (
  'concluiu', 'respondeu', 'saiu', 'reuniao', 'prazo', 'tres_contatos', 'desligada', 'resolvido', 'sem_texto', 'sem_interesse'));

-- ---------- 1. O texto ----------
-- A do sql/264, com o "estamos satisfeitos" como recusa e mais jeitos de dizer "já usamos outro".
CREATE OR REPLACE FUNCTION ml.disse_sem_interesse(p_texto text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT strpos(COALESCE(p_texto, ''), '?') = 0
     AND s ~ ('^((' || cortesia || '|nao ,|' || porque || ') )*(' || recusa || ') ((' || cortesia || '|nao|' || porque || '|' || recusa || ') )*$')
  FROM (SELECT ltrim(btrim(regexp_replace(regexp_replace(regexp_replace(ml.texto_plano(replace(COALESCE(p_texto, ''), E'\n', ', ')),
                 '[.,;:!()–—-]+', ' , ', 'g'), '[^a-z0-9,]+', ' ', 'g'), ' (, )+', ' , ', 'g')), ', ') || ' ' AS s,
               ',|oi+|ola|opa|bom dia|boa tarde|boa noite|tudo bem|desculp[ae]|moc[ao]|senhora?|amig[oa]|maria|querid[oa]|(muito )?obrigad[oa]( (pelo contato|pela mensagem|pela atencao|por perguntar|mesmo))?'
               || '|(eu )?agradec(o|emos)( (o|pelo) contato)?|valeu|viu|ta|ok|infelizmente|bom trabalho|boa sorte|bom dia para voces|abracos?|att' AS cortesia,
               'no momento( nao)?|(eu |nos )?ja (temos|tenho|usamos|uso) (um |uma |o |nosso |outro )?(sistema|solucao|ferramenta|fornecedor)( (aqui|proprio))?'
               || '|(eu |nos |a gente |aqui )?(ja )?(temos|tenho|tem|usamos|uso|usa|utilizamos|utilizo) (um |uma |o |a |nosso |nossa )?(outr[oa] )?(sistema|solucao|ferramenta|fornecedor|programa|plataforma|aplicativo|app|assistente|ia|secretaria)( virtual)?( (aqui|propri[oa]|para isso|pra isso))?|e|mas' AS porque,
               '(eu |nos |a gente |aqui )?(nao (tenho|temos|estou com|estamos com|ha)|(a gente )nao tem|sem) (mais )?(nenhum |qualquer )?interesse( (nenhum|algum|mesmo))?'
               || '|(eu |nos )?nao (estou|estamos|to|fiquei|ficamos) (mais )?interessad[oa]s?|(isso )?nao (me |nos )interessa'
               -- Satisfeito com o que já usa (DEC-524): "não estamos satisfeitos" não casa, porque o "não" colado não entra.
               || '|(eu |nos |a gente |aqui )?(ja )?(estou|estamos|to|tamo|tamos|esta) (muito |bem |super |bastante )?(satisfeit[oa]s?|servid[oa]s?)'
               || '( com (o|a|os|as|nosso|nossa|o nosso|a nossa|meu|minha|esse|essa|este|esta)( (sistema|solucao|ferramenta|fornecedor|programa|plataforma|aplicativo|app|assistente|ia|secretaria|atendimento|servico))?( (atual|atuais|que (ja )?(temos|tenho|uso|usamos|utilizamos|utilizo)( hoje)?|de hoje))?)?' AS recusa) x;
$fn$;
COMMENT ON FUNCTION ml.disse_sem_interesse(text) IS 'A pessoa diz com clareza que não tem interesse (DEC-515, trava 150): a mensagem inteira é só isso, com cortesia, "no momento" ou "já temos sistema"; com objeto, outro assunto, pergunta, prazo ou outra pessoa, não, e vale o estado que a IA marcar. Desde a DEC-524, também quem diz que está satisfeito com o que já usa.';
REVOKE ALL ON FUNCTION ml.disse_sem_interesse(text) FROM PUBLIC;

-- A despedida que a Maria mandou: deixou a porta aberta e não vai mais procurar. O "qualquer coisa me chama" a quem está
-- interessado não conta (a ml.parar_na_despedida só olha quem nunca passou de "conversando").
CREATE OR REPLACE FUNCTION ml.ela_se_despediu(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT strpos(COALESCE(p_texto, ''), '?') = 0
     AND t ~ '\m(se (um dia|algum dia|mais (para|pra) frente|no futuro|mudar(em)? de ideia)|quando (um dia|mudar(em)? de ideia))\M'
     AND t ~ '\m((me|nos) (chama|chame|chamem|procura|procure|procurem|escreve|escreva|escrevam)|(e|eh) so (me )?(chamar|mandar|escrever|falar)|pode(m)? (me )?(chamar|escrever|procurar)|(estou|fico|to|estamos) (por )?aqui|a porta (esta|fica|segue) aberta)\M'
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.ela_se_despediu(text) IS 'A mensagem da Maria é uma despedida que deixa a porta aberta ("se um dia quiserem ver outra opção, me chama"): escrever de novo a desdiria (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.ela_se_despediu(text) FROM PUBLIC;

-- ---------- 2. O "não" para tudo o que é retorno ----------
-- A do sql/264, agora para qualquer jeito de dizer não (o sem interesse, o não atende e a saída), com as retomadas do site
-- e com a pessoa inteira, pelo número; o "agora não" com data também devolve o relógio, porque a pessoa pediu a volta.
CREATE OR REPLACE FUNCTION ml.parar_pelo_nao(p_contato bigint, p_estado text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tipo text; v_contatos bigint[]; r record;
BEGIN
  IF COALESCE(p_estado, '') NOT IN ('sem_interesse', 'nao_atende', 'saiu', 'interessado', 'lead', 'agora_nao') THEN RETURN; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF p_estado IN ('sem_interesse', 'nao_atende', 'saiu') THEN
    -- A saída vale para todos os negócios (trava 1); o "não", para o negócio da conversa.
    UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_nao_em = now(), parados_por_robo_em = NULL, retorno_em = NULL
    WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND (tipo = v_tipo OR p_estado = 'saiu');
    v_contatos := ARRAY(SELECT x.id FROM ml.contatos x
                        WHERE x.id = k.id OR ((x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id)
                                              AND (x.marca IS NOT DISTINCT FROM k.marca OR p_estado = 'saiu')));
    UPDATE ml.retornos_pedidos SET cancelado_em = now() WHERE contato_id = ANY (v_contatos) AND cancelado_em IS NULL AND mensagem_id IS NULL;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = p_estado
    WHERE contato_id = ANY (v_contatos) AND direcao = 'saida' AND estado IN ('na_fila', 'retida') AND (retorno OR iniciativa = 'retomada');
    -- A retomada do site; o caso de cliente (o WhatsApp que caiu, a cobrança) não é retorno de venda, e o chat é a resposta a
    -- quem chamou.
    UPDATE ml.retomadas SET estado = 'parada', motivo = CASE WHEN p_estado = 'saiu' THEN 'saiu' ELSE 'sem_interesse' END, acabou_em = now()
    WHERE contato_id = ANY (v_contatos) AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho) AND gatilho <> 'chat.iniciado';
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
COMMENT ON FUNCTION ml.parar_pelo_nao(bigint, text) IS 'O "não tenho interesse", o "não atende" e a saída param os retornos e as retomadas do site e tiram da fila os que esperavam, também de quem já era lead; o interesse de novo e o "agora não" devolvem os que o "não" parou, nunca os que o Jean parou (DEC-515, DEC-524; travas 150 e 157).';
REVOKE ALL ON FUNCTION ml.parar_pelo_nao(bigint, text) FROM PUBLIC;

-- O estado do contato manda, venha de onde vier. Roda depois da crm_etapa (a ordem dos gatilhos é a do nome).
CREATE OR REPLACE FUNCTION ml.nao_para_os_retornos()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.parar_pelo_nao(NEW.id, NEW.estado);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.nao_para_os_retornos() IS 'Gatilho da ml.contatos: o estado novo para ou devolve os retornos (a ml.parar_pelo_nao), por qualquer caminho (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.nao_para_os_retornos() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_nao_para_os_retornos ON ml.contatos;
CREATE TRIGGER zz_nao_para_os_retornos AFTER UPDATE OF estado ON ml.contatos
  FOR EACH ROW WHEN (NEW.estado IS DISTINCT FROM OLD.estado) EXECUTE FUNCTION ml.nao_para_os_retornos();

-- ---------- 3. O relógio não marca de novo ----------
CREATE OR REPLACE FUNCTION ml.relogio_parado_pelo_nao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    -- A relação que nasce de uma mensagem nossa a quem já disse não a este negócio (nos últimos 6 meses) nasce parada; a que
    -- nasce do interesse da pessoa, não.
    IF NEW.etapa IN ('contatado', 'conversando') AND NOT NEW.retornos_parados AND EXISTS (
         SELECT 1 FROM ml.pessoas p JOIN ml.tipos_crm t ON t.chave = NEW.tipo
           JOIN ml.sem_interesse n ON n.numero_hmac = p.numero_hmac AND n.negocio = t.negocio AND n.ate > now()
         WHERE p.id = NEW.pessoa_id) THEN
      NEW.retornos_parados := true;
      NEW.parados_pelo_nao_em := now();
    END IF;
  ELSIF OLD.retornos_parados AND NOT NEW.retornos_parados THEN
    -- O Jean mandou voltar: a marca do "não" sai, e o relógio anda.
    NEW.parados_pelo_nao_em := NULL;
  END IF;
  IF NEW.retornos_parados AND NEW.parados_pelo_nao_em IS NOT NULL THEN NEW.retorno_em := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.relogio_parado_pelo_nao() IS 'Gatilho da ml.relacoes: com os retornos parados pelo "não", nenhuma data de retorno é marcada, também depois de uma mensagem nossa; o "voltar retornos" do Jean tira a marca (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.relogio_parado_pelo_nao() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_relogio_parado_pelo_nao ON ml.relacoes;
CREATE TRIGGER zz_relogio_parado_pelo_nao BEFORE INSERT OR UPDATE ON ml.relacoes
  FOR EACH ROW EXECUTE FUNCTION ml.relogio_parado_pelo_nao();

-- O evento do site de antes do "não" (ou que chegou atrasado) não abre retomada. O de depois é a pessoa agindo de novo.
CREATE OR REPLACE FUNCTION ml.retomada_de_quem_disse_nao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF ml.caso_de_cliente(NEW.gatilho) OR NEW.gatilho = 'chat.iniciado' THEN RETURN NEW; END IF;
  IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.relacoes r ON r.contato_id = k.id OR r.pessoa_id = k.pessoa_id
               JOIN ml.tipos_crm t ON t.chave = r.tipo
             WHERE k.id = NEW.contato_id AND t.negocio = NEW.marca AND r.retornos_parados AND r.parados_pelo_nao_em >= NEW.evento_em) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.retomada_de_quem_disse_nao() IS 'Gatilho da ml.retomadas: o evento do site de antes do "não" da pessoa não abre retomada (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.retomada_de_quem_disse_nao() FROM PUBLIC;
DROP TRIGGER IF EXISTS retomada_de_quem_disse_nao ON ml.retomadas;
CREATE TRIGGER retomada_de_quem_disse_nao BEFORE INSERT ON ml.retomadas
  FOR EACH ROW EXECUTE FUNCTION ml.retomada_de_quem_disse_nao();

-- A junção de duas fichas leva a marca do "não" junto, como a do Jean e a do robô.
CREATE OR REPLACE FUNCTION ml.juntar_campos_da_relacao(p_fica bigint, p_sai ml.relacoes)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.relacoes r SET
    contato_id = COALESCE(r.contato_id, p_sai.contato_id),
    missao_origem_id = COALESCE(r.missao_origem_id, p_sai.missao_origem_id),
    retorno_em = CASE WHEN r.retorno_em IS NULL THEN p_sai.retorno_em ELSE r.retorno_em END,
    -- A base e a contagem vêm também da que sai parada pelo robô (que tirou a data do retorno), quando a que fica não tem
    -- base: sem ela, o retorno não voltaria quando uma pessoa responde (DEC-385).
    retorno_base_em = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retorno_base_em ELSE r.retorno_base_em END,
    retornos_feitos = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retornos_feitos ELSE r.retornos_feitos END,
    -- O "parar os retornos" do Jean (DEC-185) sempre vence, de qualquer uma das duas.
    retornos_parados = r.retornos_parados OR p_sai.retornos_parados,
    -- As duas marcas do parado vêm junto (DEC-385): a do Jean, de qualquer uma das duas, vence; a data do robô só fica
    -- quando o robô é o único motivo do parado (o parado sem marca nenhuma, de antes da data, segura a relação).
    parados_pelo_jean_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_jean_em END,
                                    CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_jean_em END),
    parados_por_robo_em = CASE WHEN (r.retornos_parados AND (r.parados_por_robo_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL))
                                 OR (p_sai.retornos_parados AND p_sai.parados_pelo_jean_em IS NOT NULL)
                                 OR (p_sai.retornos_parados AND p_sai.parados_por_robo_em IS NULL) THEN NULL
                               ELSE GREATEST(r.parados_por_robo_em, p_sai.parados_por_robo_em) END,
    parados_pelo_nao_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_nao_em END,
                                   CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_nao_em END),
    ultimo_retorno_em = GREATEST(r.ultimo_retorno_em, p_sai.ultimo_retorno_em),
    proximo_passo = CASE WHEN r.proximo_passo IS NULL THEN p_sai.proximo_passo ELSE r.proximo_passo END,
    proximo_passo_em = CASE WHEN r.proximo_passo IS NULL AND p_sai.proximo_passo IS NOT NULL THEN p_sai.proximo_passo_em ELSE r.proximo_passo_em END,
    volta_em = COALESCE(r.volta_em, p_sai.volta_em),
    reuniao_em = COALESCE(r.reuniao_em, p_sai.reuniao_em)
  WHERE r.id = p_fica;
$fn$;
COMMENT ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) IS 'Na junção das fichas: no que a relação que fica não tem, o contato da conversa, a missão de origem, os retornos, o próximo passo, a volta e a reunião da que sai (DEC-369); as marcas do parado, a do Jean e a do robô, vêm junto (DEC-385). A do "não" também (DEC-524).';
REVOKE ALL ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) FROM PUBLIC;

-- ---------- 4. A despedida dela ----------
CREATE OR REPLACE FUNCTION ml.parar_na_despedida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF ml.ela_se_despediu(NEW.texto) AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado') THEN
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pelo_nao_em = now(), retorno_em = NULL
    FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.estado IN ('contatado', 'respondeu') AND r.contato_id = k.id
      AND r.etapa IN ('contatado', 'conversando') AND NOT r.retornos_parados;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parar_na_despedida() IS 'Gatilho da ml.mensagens: a despedida da Maria que saiu ("se um dia quiserem ver outra opção, me chama") para os retornos de quem não chegou a interessado; o interesse da pessoa os devolve (DEC-524, trava 157). O recado do Jean não conta.';
REVOKE ALL ON FUNCTION ml.parar_na_despedida() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_parar_na_despedida ON ml.mensagens;
CREATE TRIGGER zz_parar_na_despedida AFTER INSERT OR UPDATE OF estado ON ml.mensagens
  FOR EACH ROW WHEN (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL) EXECUTE FUNCTION ml.parar_na_despedida();

-- ---------- 5. O que já estava marcado ----------
-- A etapa que o Jean marcou é dele, e o interesse que ela marcou depois do "não" (o contato já não está em "sem interesse")
-- também fica: só o contato que hoje está no "não".
DO $m$
DECLARE x record; v_txt text;
BEGIN
  -- Quem disse, na última mensagem, que está satisfeito ou não tem interesse, e a IA deixou em "respondeu".
  FOR x IN SELECT k.id, k.numero_hmac, mi.negocio FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
           WHERE mi.papel = 'prospeccao' AND k.estado = 'respondeu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
             AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = k.id AND r.etapa_por = 'jean') ORDER BY k.id LOOP
    SELECT e.texto INTO v_txt FROM ml.mensagens e WHERE e.contato_id = x.id AND e.direcao = 'entrada' AND e.automatica IS NULL ORDER BY e.id DESC LIMIT 1;
    IF ml.disse_sem_interesse(v_txt) THEN
      UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = x.id;
      IF x.negocio IS NOT NULL THEN
        INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (x.numero_hmac, x.negocio, now() + interval '6 months')
        ON CONFLICT (numero_hmac, negocio) DO NOTHING;
      END IF;
    END IF;
  END LOOP;
  -- Quem está no "não" (o sem interesse, o não atende, a saída) com o retorno ou a retomada ainda de pé.
  FOR x IN SELECT DISTINCT k.id, k.estado FROM ml.contatos k
           WHERE k.estado IN ('sem_interesse', 'nao_atende', 'saiu')
             AND (EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = k.id AND r.etapa_por <> 'jean' AND r.etapa IS DISTINCT FROM 'ganho'
                            AND (r.retorno_em IS NOT NULL OR (r.aberta AND NOT r.retornos_parados)))
                  OR EXISTS (SELECT 1 FROM ml.retomadas t WHERE t.contato_id = k.id AND t.estado IN ('esperando', 'ativa')
                               AND NOT ml.caso_de_cliente(t.gatilho) AND t.gatilho <> 'chat.iniciado'))
             -- A pessoa que voltou por outro contato com interesse, ou cuja etapa o Jean marcou, não é parada pelo antigo.
             AND NOT EXISTS (SELECT 1 FROM ml.contatos o WHERE o.id <> k.id AND o.numero_hmac = k.numero_hmac AND o.estado IN ('interessado', 'lead', 'quer_fechar', 'precisa_do_jean'))
             AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE (r.contato_id = k.id OR r.pessoa_id = k.pessoa_id) AND r.etapa_por = 'jean' AND r.etapa <> 'perdido')
           ORDER BY k.id LOOP
    PERFORM ml.parar_pelo_nao(x.id, x.estado);
  END LOOP;
  -- Quem ouviu a despedida dela por último e não escreveu depois.
  UPDATE ml.relacoes r SET retornos_parados = true, parados_pelo_nao_em = now(), retorno_em = NULL
  FROM ml.contatos k
  WHERE k.id = r.contato_id AND k.estado IN ('contatado', 'respondeu') AND r.etapa IN ('contatado', 'conversando')
    AND r.etapa_por = 'ela' AND NOT r.retornos_parados
    AND (SELECT m.direcao = 'saida' AND ml.ela_se_despediu(m.texto) AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado')
         FROM ml.mensagens m WHERE m.contato_id = k.id AND (m.direcao = 'entrada' OR m.estado = 'enviada') ORDER BY m.id DESC LIMIT 1);
END
$m$;
