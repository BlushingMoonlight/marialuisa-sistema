-- 273_sem_retorno_a_quem_disse_nao.sql — Quem disse não, disse que está satisfeito com o que já usa ou que é número
-- errado não tem retorno marcado, em nenhum caminho (DEC-524; travas 150 e 157).
-- Quem usa: o 21 (o estado que a IA grava e a ml.disse_sem_interesse), o 20 (a saída e o número errado), o 22 (a mensagem que
--   saiu), o 61 (os retornos e as retomadas), o 60 (o "voltar retornos" do Jean) e o 93 (os eventos do site).
-- Pode rodar de novo: sim (CREATE OR REPLACE; na segunda vez, não acha nada para parar). Apaga dado: não.
-- Muda dado de produção: para os retornos e as retomadas de quem já disse não, pela regra; nenhuma mensagem sai.
-- O que é:
--   1. O "não" passa a valer pelo estado do contato, venha de onde vier (a IA, a saída, a Supervisora, um caminho novo): o
--      gatilho nao_para_os_retornos chama a ml.parar_pelo_nao, que antes só a ml.gravar_resposta chamava, na prospecção.
--      A volta que o servidor viu e a IA ainda não leu (DEC-523, o sql/272) não devolve nada.
--   2. O relógio não marca de novo: com os retornos parados pelo "não", o retorno_em fica vazio, também depois de uma
--      mensagem nossa. O "voltar retornos" do Jean, o interesse da pessoa e o pedido dela para ser chamada num dia
--      devolvem; com o pedido, o perdido vira "agora não" com a data, e o lead continua lead.
--   3. A retomada do site também para, e o evento de antes do "não" não abre outra. O caso de cliente não é retorno de
--      venda, e fica.
--   4. "Estamos satisfeitos com o que usamos" é um não claro; e a despedida que a própria Maria mandou ("se um dia
--      quiserem ver outra opção, me chama") para o retorno que a desdiria, menos o de quem pediu para ser chamado depois ou
--      ficou de decidir com alguém.
--   5. No Merge, o que já estava marcado para quem disse não para, pela mesma regra. Ficam a etapa que o Jean marcou, os
--      retornos que ele mandou voltar depois do "não" e a retomada do que a pessoa fez no site depois dele.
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
     -- "Combinado, te chamo amanhã. Se mudar de ideia, é só me chamar" promete voltar: não é despedida.
     AND t !~ '\m((te|lhe|vos) (chamo|procuro|retorno|ligo|escrevo|aviso|falo|mando|conto|respondo)|(volto|voltamos|retorno|retornamos) (a|em|na|no|amanha|depois|segunda|terca|quarta|quinta|sexta)|(chamo|procuro|ligo para|ligo pra) (voce|voces|vc|vcs)|combinado)\M'
     AND t ~ '\m(se (um dia|algum dia|mais (para|pra) frente|no futuro|mudar(em)? de ideia)|quando (um dia|mudar(em)? de ideia))\M'
     AND t ~ '\m((me|nos) (chama|chame|chamem|procura|procure|procurem|escreve|escreva|escrevam)|(e|eh) so (me )?(chamar|mandar|escrever|falar)|pode(m)? (me )?(chamar|escrever|procurar)|(estou|fico|to|estamos) (por )?aqui|a porta (esta|fica|segue) aberta)\M'
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.ela_se_despediu(text) IS 'A mensagem da Maria é uma despedida que deixa a porta aberta ("se um dia quiserem ver outra opção, me chama"): escrever de novo a desdiria (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.ela_se_despediu(text) FROM PUBLIC;

-- ---------- 2. O "não" para tudo o que é retorno ----------
-- A do sql/264, agora para qualquer jeito de dizer não (o sem interesse, o não atende e a saída), com as retomadas do site
-- e com a pessoa inteira, pelo número. O pedido para ser chamada depois é a ml.reabrir_pelo_pedido.
CREATE OR REPLACE FUNCTION ml.parar_pelo_nao(p_contato bigint, p_estado text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tipo text; v_contatos bigint[]; r record;
BEGIN
  IF COALESCE(p_estado, '') NOT IN ('sem_interesse', 'nao_atende', 'saiu', 'interessado', 'lead') THEN RETURN; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF p_estado IN ('sem_interesse', 'nao_atende', 'saiu') THEN
    -- A saída vale para todos os negócios (trava 1); o "não", para o negócio da conversa.
    -- Pelo gatilho do estado, a data do "não" de antes fica (a volta que se desfaz, DEC-523); o "não" dito agora, na
    -- ml.gravar_resposta, leva a data de agora.
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = NULL, retorno_em = NULL,
      parados_pelo_nao_em = CASE WHEN retornos_parados AND pg_trigger_depth() > 0 THEN COALESCE(parados_pelo_nao_em, now()) ELSE now() END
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
  -- O lead que tinha pedido uma data e agora quer ver: a data sai, e o relógio segue o de sempre.
  FOR r IN UPDATE ml.relacoes SET volta_em = NULL
           WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo
             AND etapa = 'lead' AND volta_em IS NOT NULL
           RETURNING id LOOP
    PERFORM ml.agendar_retorno(r.id);
  END LOOP;
  -- A parada do Jean e a do número da assistente da clínica (DEC-531, a coluna do sql/280) ficam: só sai a marca do "não".
  FOR r IN UPDATE ml.relacoes SET retornos_parados = (parados_pelo_jean_em IS NOT NULL OR parados_pela_assistente_em IS NOT NULL), parados_pelo_nao_em = NULL
           WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo
             AND parados_pelo_nao_em IS NOT NULL
           RETURNING id, retornos_parados AS parados LOOP
    IF NOT r.parados THEN PERFORM ml.agendar_retorno(r.id); END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.parar_pelo_nao(bigint, text) IS 'O "não tenho interesse", o "não atende" e a saída param os retornos e as retomadas do site e tiram da fila os que esperavam, também de quem já era lead; o interesse de novo devolve os que o "não" parou, nunca os que o Jean parou nem os do número da assistente da clínica (DEC-515, DEC-524, DEC-531; travas 150 e 157).';
REVOKE ALL ON FUNCTION ml.parar_pelo_nao(bigint, text) FROM PUBLIC;

-- O estado do contato manda, venha de onde vier. Roda depois da crm_etapa (a ordem dos gatilhos é a do nome).
CREATE OR REPLACE FUNCTION ml.nao_para_os_retornos()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF current_setting('ml.limpeza_273', true) = 'sim' THEN RETURN NULL; END IF;   -- a limpeza do Merge confere as datas ela mesma
  -- A volta que o servidor viu e a IA ainda não leu (DEC-523, antes_da_volta) não devolve nada: quem devolve é a
  -- ml.gravar_resposta, quando a IA confirma o interesse.
  IF NEW.estado IN ('interessado', 'lead') AND EXISTS (
       SELECT 1 FROM ml.relacoes r WHERE (r.contato_id = NEW.id OR r.pessoa_id = NEW.pessoa_id) AND r.tipo = ml.tipo_do_contato(NEW.id)
         AND r.antes_da_volta IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  PERFORM ml.parar_pelo_nao(NEW.id, NEW.estado);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.nao_para_os_retornos() IS 'Gatilho da ml.contatos: o estado novo para ou devolve os retornos (a ml.parar_pelo_nao), por qualquer caminho; com a volta de quem estava perdido ainda sem a leitura da IA, espera (DEC-523, DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.nao_para_os_retornos() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_nao_para_os_retornos ON ml.contatos;
CREATE TRIGGER zz_nao_para_os_retornos AFTER UPDATE OF estado ON ml.contatos
  FOR EACH ROW WHEN (NEW.estado IS DISTINCT FROM OLD.estado) EXECUTE FUNCTION ml.nao_para_os_retornos();

-- ---------- O pedido para ser chamado depois, de quem tinha dito não ----------
-- "Me chama em janeiro": a perda que ela marcou vira "agora não" com a data, e o relógio anda. Quem já era lead continua
-- lead (DEC-104), com o retorno na data. O que o Jean marcou ou parou fica dele.
CREATE OR REPLACE FUNCTION ml.reabrir_pelo_pedido(p_contato bigint, p_dia date)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR p_dia IS NULL OR k.pessoa_id IS NULL OR k.estado = 'saiu' THEN RETURN false; END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.tipos_crm t ON t.chave = x.tipo AND t.funil
  WHERE x.pessoa_id = k.pessoa_id AND x.tipo = ml.tipo_do_contato(k.id) FOR UPDATE OF x;
  IF NOT FOUND OR r.parados_pelo_jean_em IS NOT NULL OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao', 'ganho'))
     OR NOT (r.etapa = 'perdido' OR (r.parados_pelo_nao_em IS NOT NULL AND r.etapa IN ('contatado', 'conversando', 'interessado', 'lead', 'agora_nao'))) THEN
    RETURN false;
  END IF;
  UPDATE ml.relacoes SET etapa = CASE WHEN r.etapa = 'lead' THEN 'lead' ELSE 'agora_nao' END, etapa_por = CASE WHEN r.etapa = 'lead' THEN etapa_por ELSE 'ela' END,
    motivo_perda = NULL, fim = NULL, volta_em = p_dia, retornos_feitos = 0, ultimo_retorno_em = NULL, contato_id = k.id, atualizada_em = now(),
    -- O número da assistente da clínica (DEC-531) e a parada antiga, sem marca nenhuma, continuam segurando.
    retornos_parados = (r.parados_pela_assistente_em IS NOT NULL OR (r.retornos_parados AND r.parados_pelo_nao_em IS NULL AND r.parados_por_robo_em IS NULL)),
    parados_pelo_nao_em = NULL, parados_por_robo_em = NULL
  WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'pessoa', 'etapa', 'Etapa: ' || CASE WHEN r.etapa = 'lead' THEN 'lead' ELSE 'agora não' END || ', pediu para ser chamada em ' || to_char(p_dia, 'DD/MM'));
  PERFORM ml.ajustar_acompanhamento(r.id);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.reabrir_pelo_pedido(bigint, date) IS 'Quem tinha dito não e pede para ser chamado num dia: a perda que a Maria marcou vira "agora não" com a data (o lead continua lead), e o retorno volta; nunca a do Jean, e os retornos parados pelo número da assistente da clínica continuam parados (DEC-524, DEC-531, trava 157).';
REVOKE ALL ON FUNCTION ml.reabrir_pelo_pedido(bigint, date) FROM PUBLIC;

-- A do sql/055, que só via quem já estava em "agora não".
CREATE OR REPLACE FUNCTION ml.anotar_volta(p_contato bigint, p_data text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_data date; v_rel bigint;
BEGIN
  IF btrim(COALESCE(p_data, '')) !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN; END IF;
  BEGIN v_data := btrim(p_data)::date; EXCEPTION WHEN others THEN RETURN; END;
  -- Até 5 meses: a relação sai 6 meses depois da última conversa (DEC-181), e a volta e os retornos cabem antes.
  IF v_data <= (now() AT TIME ZONE 'America/Sao_Paulo')::date OR v_data > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150 THEN RETURN; END IF;
  -- Quem tinha dito não e agora dá uma data (DEC-524).
  IF ml.reabrir_pelo_pedido(p_contato, v_data) THEN RETURN; END IF;
  SELECT r.id INTO v_rel FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
  WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id) AND r.etapa = 'agora_nao';
  IF v_rel IS NULL THEN RETURN; END IF;
  UPDATE ml.relacoes SET volta_em = v_data, retornos_feitos = 0, ultimo_retorno_em = NULL WHERE id = v_rel;
  PERFORM ml.ajustar_acompanhamento(v_rel);
END
$fn$;
COMMENT ON FUNCTION ml.anotar_volta(bigint, text) IS 'O "agora não" com data (AAAA-MM-DD, de amanhã a 5 meses, para caber nos 6 meses da DEC-181): ela volta na data (DEC-189). Quem estava perdido por ela, ou parado pelo "não", também (DEC-524).';
REVOKE ALL ON FUNCTION ml.anotar_volta(bigint, text) FROM PUBLIC;

-- A do sql/122: o pedido de quem não é "só responder" valia só pelo "agora não" da IA; de quem tinha dito não, vale também aqui.
CREATE OR REPLACE FUNCTION ml.anotar_retorno_pedido(p_entrada bigint, p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.mensagens; v_q text := btrim(COALESCE(p_quando, '')); v_dia date; v_hora time; v_em timestamptz; v_id bigint; v_so boolean;
BEGIN
  IF v_q = '' OR p_entrada IS NULL THEN RETURN NULL; END IF;
  v_so := ml.so_responder_na_marca(p_contato);
  IF NOT v_so AND NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
       WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id) AND (r.etapa = 'perdido' OR r.parados_pelo_nao_em IS NOT NULL)) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_so_responder'); END IF;
  SELECT * INTO e FROM ml.mensagens WHERE id = p_entrada AND contato_id = p_contato AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_a_mensagem'); END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= e.id
                   AND x.criada_em >= e.criada_em - interval '30 minutes' AND ml.pede_para_chamar(x.texto)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_o_pedido_na_frase');
  END IF;
  IF v_q !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}([T ][0-9]{2}:[0-9]{2})?$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida'); END IF;
  BEGIN
    v_dia := left(v_q, 10)::date;
    v_hora := CASE WHEN length(v_q) > 10 THEN substr(v_q, 12, 5)::time ELSE time '10:00' END;
  EXCEPTION WHEN others THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida');
  END;
  v_em := (v_dia + v_hora) AT TIME ZONE 'America/Sao_Paulo';
  IF v_em < now() + interval '5 minutes' OR v_dia > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_do_prazo');
  END IF;
  -- De quem tinha dito não (DEC-524): deixa de ser perdido, com a data. Quem não é "só responder" para aqui: o retorno é o da relação.
  IF ml.reabrir_pelo_pedido(p_contato, v_dia) THEN
    UPDATE ml.contatos SET estado = 'agora_nao' WHERE id = p_contato AND estado = 'sem_interesse';
  END IF;
  IF NOT v_so THEN RETURN jsonb_build_object('ok', true, 'para_em', (SELECT r.retorno_em FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
    WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id))); END IF;
  UPDATE ml.retornos_pedidos SET cancelado_em = now()
  WHERE contato_id = p_contato AND cancelado_em IS NULL
    AND (mensagem_id IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.id = mensagem_id AND f.estado IN ('na_fila', 'descartada')));
  INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, para_em, com_hora) VALUES (p_contato, e.id, v_em, length(v_q) > 10)
  RETURNING id INTO v_id;
  -- O "agora não" com o pedido volta no dia pedido (a volta da DEC-189, também no mesmo dia), e o acompanhamento do
  -- contato agenda o retorno na hora pedida.
  UPDATE ml.relacoes SET volta_em = v_dia, retornos_feitos = 0, ultimo_retorno_em = NULL
  WHERE contato_id = p_contato AND etapa = 'agora_nao' AND volta_em IS DISTINCT FROM v_dia;
  PERFORM ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r WHERE r.contato_id = p_contato;
  RETURN jsonb_build_object('ok', true, 'pedido', v_id, 'para_em', v_em);
END
$fn$;
COMMENT ON FUNCTION ml.anotar_retorno_pedido(bigint, bigint, text) IS 'Workflow 21: o pedido da pessoa que só pediu a resposta para ser chamada depois (o chamar_em da IA, conferido pela frase dela), um retorno na hora pedida (sem hora, às 10h; de daqui a 5 minutos até 5 meses); o pedido novo troca o que ainda não saiu (DEC-327, trava 107). Também de quem tinha dito não, que deixa de ser perdido (DEC-524).';
REVOKE ALL ON FUNCTION ml.anotar_retorno_pedido(bigint, bigint, text) FROM PUBLIC;

-- A do sql/143: o lead que tinha dito não e deu uma data (DEC-524) recebe o retorno nela.
CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
RETURNS timestamptz
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz; v_pedido timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  v_pedido := (SELECT p.para_em FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(r.contato_id));
  IF NOT r.aberta OR r.retorno_base_em IS NULL THEN
    v := NULL;
  -- O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327): na hora pedida.
  ELSIF v_pedido IS NOT NULL THEN
    v := v_pedido;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  -- O lead que chegou pelo site e ainda não respondeu (DEC-350, trava 109): como o contatado, sem retorno do CRM; a
  -- vez da entrada é a mensagem dela, e o fim vem 5 dias úteis depois.
  ELSIF r.etapa = 'contatado' OR (r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada')) THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.etapa = 'lead' AND r.retornos_feitos = 0 AND v_prev > 0 AND (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo' > r.retorno_base_em THEN
    v := (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.agendar_retorno(bigint) IS 'Calcula quando vence o próximo retorno, ou o fim deles; no contatado e no lead do site que ainda não respondeu, o fim 5 dias úteis depois da última mensagem dela, sem retorno (DEC-228, DEC-350); o retorno que a pessoa que só pediu a resposta pediu, na hora pedida (DEC-182, DEC-186, DEC-189, DEC-327). O lead que deu uma data depois do "não", nela (DEC-524).';
REVOKE ALL ON FUNCTION ml.agendar_retorno(bigint) FROM PUBLIC;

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
-- Quem pediu para ser chamado depois (o pedido guardado, ou a frase nas 3 últimas mensagens da pessoa até esta) espera o
-- retorno, mesmo que ela feche com "se mudar de ideia, é só me chamar".
-- Quem ficou de decidir ("vou falar com meu sócio") também: o retorno de sempre é para ele.
CREATE OR REPLACE FUNCTION ml.ficou_de_decidir(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t ~ ('\m((vou|vamos|iremos|irei|preciso|precisamos|tenho que|temos que|deixa eu|deixe eu|quero|fiquei de|ficamos de) (so |antes |primeiro )?'
              || '(falar|conversar|ver|verificar|consultar|passar|levar|mostrar|alinhar|discutir|decidir|pensar|avaliar|analisar|perguntar)'
              || '( (isso|sobre isso|direitinho|melhor|antes|tudo))? (com|para|pra|pro|ao|a|e|melhor|direito|direitinho|por aqui|internamente)'
              || '|(te|lhe) (falo|aviso|retorno|respondo|digo|dou (um |o )?retorno))\M')
     AND t !~ '\m(nao|nem) (vou|vamos|preciso|precisamos|quero|te|lhe)\M'
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.ficou_de_decidir(text) IS 'A pessoa ficou de decidir ou de falar com alguém ("vou falar com meu sócio"): a despedida da Maria não para o retorno (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.ficou_de_decidir(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pediu_para_ser_chamado(p_contato bigint, p_ate bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.retorno_pedido_aberto(p_contato) IS NOT NULL
      OR COALESCE((SELECT bool_or(ml.pede_para_chamar(e.texto) OR ml.ficou_de_decidir(e.texto))
                   FROM (SELECT x.texto FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= p_ate
                         ORDER BY x.id DESC LIMIT 3) e), false);
$fn$;
COMMENT ON FUNCTION ml.pediu_para_ser_chamado(bigint, bigint) IS 'O contato pediu para ser chamado depois, ou ficou de decidir: a despedida da Maria não para o retorno dele (DEC-524, trava 157).';
REVOKE ALL ON FUNCTION ml.pediu_para_ser_chamado(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.parar_na_despedida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF ml.ela_se_despediu(NEW.texto) AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado')
     AND NOT ml.pediu_para_ser_chamado(NEW.contato_id, NEW.id) THEN
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pelo_nao_em = now(), retorno_em = NULL
    FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.estado IN ('contatado', 'respondeu') AND r.contato_id = k.id
      AND r.etapa IN ('contatado', 'conversando') AND NOT r.retornos_parados;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parar_na_despedida() IS 'Gatilho da ml.mensagens: a despedida da Maria que saiu ("se um dia quiserem ver outra opção, me chama") para os retornos de quem não chegou a interessado; o interesse da pessoa os devolve (DEC-524, trava 157). O recado do Jean não conta, nem quando a pessoa pediu para ser chamada.';
REVOKE ALL ON FUNCTION ml.parar_na_despedida() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_parar_na_despedida ON ml.mensagens;
CREATE TRIGGER zz_parar_na_despedida AFTER INSERT OR UPDATE OF estado ON ml.mensagens
  FOR EACH ROW WHEN (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL) EXECUTE FUNCTION ml.parar_na_despedida();

-- ---------- 5. O que já estava marcado ----------
-- A etapa que o Jean marcou é dele, e o que veio depois do "não" vence: os retornos que ele mandou voltar, o interesse da
-- pessoa e o que ela fez no site.
DO $m$
DECLARE x record; v_msg ml.mensagens; v_nao timestamptz; v_todos boolean;
BEGIN
  -- Quem disse, na última mensagem, que está satisfeito ou não tem interesse, e a IA deixou em "respondeu".
  FOR x IN SELECT k.id, k.numero_hmac, mi.negocio FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
           WHERE mi.papel = 'prospeccao' AND k.estado = 'respondeu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
             AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = k.id AND r.etapa_por = 'jean') ORDER BY k.id LOOP
    SELECT * INTO v_msg FROM ml.mensagens e WHERE e.contato_id = x.id AND e.direcao = 'entrada' AND e.automatica IS NULL ORDER BY e.id DESC LIMIT 1;
    IF ml.disse_sem_interesse(v_msg.texto) AND NOT EXISTS (
         SELECT 1 FROM ml.atividades a JOIN ml.relacoes r ON r.id = a.relacao_id
         WHERE r.contato_id = x.id AND a.texto = 'O Jean pediu: os retornos voltam' AND a.quando > v_msg.criada_em) THEN
      IF x.negocio IS NOT NULL THEN
        INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (x.numero_hmac, x.negocio, v_msg.criada_em + interval '6 months')
        ON CONFLICT (numero_hmac, negocio) DO NOTHING;
      END IF;
      -- Só o estado e a etapa: os retornos e as retomadas param abaixo, com a data do "não" conferida.
      PERFORM set_config('ml.limpeza_273', 'sim', true);
      UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = x.id;
      PERFORM set_config('ml.limpeza_273', '', true);
    END IF;
  END LOOP;
  -- Quem está no "não" (o sem interesse, o não atende, a saída) com o retorno ou a retomada ainda de pé.
  FOR x IN SELECT k.*, ml.tipo_do_contato(k.id) AS v_tipo FROM ml.contatos k
           WHERE k.estado IN ('sem_interesse', 'nao_atende', 'saiu')
             -- A pessoa que voltou por outro contato com interesse não é parada pelo antigo.
             AND NOT EXISTS (SELECT 1 FROM ml.contatos o WHERE o.id <> k.id AND o.numero_hmac = k.numero_hmac AND o.estado IN ('interessado', 'lead', 'quer_fechar', 'precisa_do_jean'))
           ORDER BY k.id LOOP
    v_todos := x.estado = 'saiu';
    -- Quando a pessoa disse não: o dia da lista do "não" (6 meses antes do fim), a marca da relação ou a última mensagem dela.
    v_nao := COALESCE((SELECT max(n.ate) - interval '6 months' FROM ml.sem_interesse n JOIN ml.tipos_crm t ON t.negocio = n.negocio WHERE t.chave = x.v_tipo AND n.numero_hmac = x.numero_hmac),
                      (SELECT max(r.parados_pelo_nao_em) FROM ml.relacoes r WHERE r.contato_id = x.id AND r.tipo = x.v_tipo),
                      (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = x.id AND e.direcao = 'entrada'), now());
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pelo_nao_em = v_nao, parados_por_robo_em = NULL, retorno_em = NULL
    WHERE (r.contato_id = x.id OR r.pessoa_id = x.pessoa_id) AND (v_todos OR (r.tipo = x.v_tipo
        AND NOT (r.etapa_por = 'jean' AND r.etapa <> 'perdido') AND r.etapa IS DISTINCT FROM 'ganho'
        AND NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = r.id AND a.texto = 'O Jean pediu: os retornos voltam' AND a.quando > v_nao)))
      AND (r.retorno_em IS NOT NULL OR NOT r.retornos_parados);
    IF FOUND THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = x.estado WHERE contato_id = x.id AND direcao = 'saida' AND estado IN ('na_fila', 'retida') AND retorno;
    END IF;
    UPDATE ml.retomadas SET estado = 'parada', motivo = CASE WHEN v_todos THEN 'saiu' ELSE 'sem_interesse' END, acabou_em = now()
    WHERE contato_id = x.id AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho) AND gatilho <> 'chat.iniciado'
      AND (v_todos OR evento_em <= v_nao);
    IF FOUND AND NOT EXISTS (SELECT 1 FROM ml.retomadas t WHERE t.contato_id = x.id AND t.estado IN ('esperando', 'ativa')) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = x.estado WHERE contato_id = x.id AND direcao = 'saida' AND estado IN ('na_fila', 'retida') AND iniciativa = 'retomada';
    END IF;
  END LOOP;
  -- Quem ouviu a despedida dela por último, sem ter pedido para ser chamado e sem o Jean mandar os retornos voltarem depois.
  FOR x IN SELECT r.id, m.id AS msg, m.enviada_em, k.id AS contato
           FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id
             JOIN LATERAL (SELECT y.* FROM ml.mensagens y WHERE y.contato_id = k.id AND (y.direcao = 'entrada' OR y.estado = 'enviada') ORDER BY y.id DESC LIMIT 1) m ON true
           WHERE k.estado IN ('contatado', 'respondeu') AND r.etapa IN ('contatado', 'conversando') AND r.etapa_por = 'ela' AND NOT r.retornos_parados
             AND m.direcao = 'saida' AND ml.ela_se_despediu(m.texto) AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado') LOOP
    CONTINUE WHEN ml.pediu_para_ser_chamado(x.contato, x.msg)
      OR EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = x.id AND a.texto = 'O Jean pediu: os retornos voltam' AND a.quando > x.enviada_em);
    UPDATE ml.relacoes SET retornos_parados = true, parados_pelo_nao_em = COALESCE(x.enviada_em, now()), retorno_em = NULL WHERE id = x.id;
  END LOOP;
END
$m$;
