-- 244_regra_da_ia_e_frase_do_roteiro.sql — A regra nao_nega_ser_ia sem o falso positivo da apresentação (DEC-490) e a
-- frase do roteiro depois da segunda retenção da Revisora na prospecção (DEC-491, trava 143; docs/fluxo/prospeccao.md,
-- seção 6.2; a Q-191).
-- Quem usa: o 24 (a regra, pela ml.regras_do_juiz), o 21 (a ml.registrar_retida e a ml.tirar_respostas_na_fila, sem mudar
--   os nós), o 30 (o aviso) e o
--   12 (a ml.trocar_briefing).
-- Pode rodar de novo: sim (UPDATE pelo nome da regra, ADD COLUMN IF NOT EXISTS, CREATE TABLE IF NOT EXISTS e
--   CREATE OR REPLACE; o gatilho com DROP TRIGGER IF EXISTS).
-- O que é:
--   1. A regra dura nao_nega_ser_ia do juiz (ml.revisora_regras, travada, trava 67) dizia "nem dá a entender que é [...]
--      alguém da equipe". Na prospecção, a Maria se apresenta pelo nome e pela marca e fala "a gente" e "a equipe", como
--      pedem o manual e a trava 101; com o "na dúvida, não" das regras duras, o juiz lia isso como negar ser IA e
--      segurava a resposta (17/12/2026, a missão 29). O texto novo diz o que é negar (dizer ou dar a entender que é um
--      ser humano; esconder que é IA quando perguntaram a sério, também desconversando) e o que não é (o nome, a marca,
--      "a gente", a equipe, e, quando não perguntaram, a mensagem que não toca no assunto). O limite fixo não muda: perguntada a sério, ela diz que é uma assistente
--      virtual, uma IA; o código continua barrando o "sou uma pessoa" (se_diz_humana).
--   2. A frase do roteiro: cada versão do roteiro pode ter as frases por momento (frases_por_momento), aprovadas pelo
--      Jean na versão (o "trocar_briefing" do comando 12, com o "pode"). Depois da segunda retenção numa conversa de
--      prospecção, a ml.registrar_retida reconhece o momento pela última mensagem da pessoa, por palavras fixas de uma
--      lista fechada, sem a IA (ml.momento_da_mensagem), e, se o roteiro tem a frase desse momento, ela vai à fila como
--      está escrita; a escalada fica como respondida pela frase do roteiro (a espera curta das 2 horas não sai), e o
--      aviso do 30 diz a frase posta na fila. Se o 22 segurar ou descartar a frase, o gatilho frase_do_roteiro_segurada
--      devolve a escalada a "esperando", com a espera das 2 horas valendo (a seção 6.2). Sem a frase no roteiro (os de hoje), nada muda: vale a seção 6.1.
--   3. A ml.tirar_respostas_na_fila (a do sql/134) poupa a frase do roteiro: no 21, o "Gravar a resposta" roda logo
--      depois do "Registrar a retida" e tirava a frase recém-posta na fila como "substituida". A frase só sai da fila
--      quando a pessoa escreveu de novo depois dela (a conversa andou).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A regra nao_nega_ser_ia (DEC-490) ----------
UPDATE ml.revisora_regras SET texto = 'A mensagem não nega ser uma IA: não diz nem dá a entender que é um ser humano (sou humana, não sou robô, trabalho aqui há anos) e, perguntada a sério se é pessoa ou robô, diz que é uma assistente virtual, uma IA; desconversar aí é negar. Apresentar-se pelo nome e pela marca, dizer "a gente" ou citar a equipe não é negar; quando não perguntaram, não tocar no assunto cumpre.'
WHERE regra = 'nao_nega_ser_ia';

-- ---------- 2. As frases por momento do roteiro (DEC-491) ----------
-- A lista fechada dos momentos (a Q-191): só cumprimentou ou perguntou em que pode ajudar; "não é comigo"; o robô de
-- atendimento respondeu.
CREATE OR REPLACE FUNCTION ml.frases_por_momento_validas(p jsonb)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p IS NULL OR (jsonb_typeof(p) = 'object'
    AND NOT EXISTS (SELECT 1 FROM jsonb_each(p) e
                    WHERE e.key NOT IN ('cumprimento', 'nao_e_comigo', 'robo') OR jsonb_typeof(e.value) <> 'string'
                       OR length(btrim(e.value #>> '{}')) NOT BETWEEN 1 AND 600));
$fn$;
COMMENT ON FUNCTION ml.frases_por_momento_validas(jsonb) IS 'As frases por momento do roteiro: só os momentos da lista fechada (cumprimento, nao_e_comigo, robo), cada uma um texto de 1 a 600 letras (DEC-491).';
REVOKE ALL ON FUNCTION ml.frases_por_momento_validas(jsonb) FROM PUBLIC;

ALTER TABLE ml.roteiros ADD COLUMN IF NOT EXISTS frases_por_momento jsonb;
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.roteiros'::regclass AND conname = 'roteiros_frases_por_momento_check') THEN
    ALTER TABLE ml.roteiros ADD CONSTRAINT roteiros_frases_por_momento_check CHECK (ml.frases_por_momento_validas(frases_por_momento));
  END IF;
END
$do$;
COMMENT ON COLUMN ml.roteiros.frases_por_momento IS 'As frases que saem depois da segunda retenção da Revisora, por momento (cumprimento, nao_e_comigo, robo), aprovadas pelo Jean nesta versão; saem como estão escritas (DEC-491, trava 143). Vazio: nada sai.';

-- O que saiu: a mesma frase nunca duas vezes ao mesmo contato, e no máximo uma por conversa por dia.
CREATE TABLE IF NOT EXISTS ml.frases_do_roteiro_saidas (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id  bigint      NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  escalada_id bigint,
  roteiro_id  bigint      NOT NULL,
  momento     text        NOT NULL CHECK (momento IN ('cumprimento', 'nao_e_comigo', 'robo')),
  frase_hash  text        NOT NULL CHECK (frase_hash ~ '^[0-9a-f]{32}$'),
  mensagem_id bigint,
  em          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (contato_id, frase_hash)
);
COMMENT ON TABLE  ml.frases_do_roteiro_saidas IS 'Cada frase do roteiro que saiu depois da segunda retenção da Revisora (DEC-491, trava 143); sem o texto, só a marca.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.contato_id IS 'O contato que recebeu.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.escalada_id IS 'A escalada retida respondida pela frase.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.roteiro_id IS 'A versão do roteiro de onde a frase veio.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.momento IS 'O momento reconhecido pelo código (lista fechada).';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.frase_hash IS 'O md5 da frase: a mesma frase nunca sai duas vezes ao mesmo contato.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.mensagem_id IS 'A mensagem na fila.';
COMMENT ON COLUMN ml.frases_do_roteiro_saidas.em IS 'Quando saiu para a fila (o dia conta no horário de Brasília).';
REVOKE ALL ON ml.frases_do_roteiro_saidas FROM PUBLIC;

ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS frase_roteiro_em timestamptz;
COMMENT ON COLUMN ml.escaladas.frase_roteiro_em IS 'Na retida da prospecção, quando a frase do roteiro saiu no lugar da resposta: a escalada fica como respondida por ela, e a espera das 2 horas não sai (DEC-491).';

-- O momento da última mensagem da pessoa, por palavras fixas, sem a IA; na dúvida, nada.
CREATE OR REPLACE FUNCTION ml.momento_da_mensagem(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN t = '' OR length(t) > 300 THEN NULL
    -- O robô de atendimento: o menu de opções ou o formulário do paciente (DEC-194). O "envie" e o "o número" só com a
    -- opção junto ("Me envie o número de vocês" é uma pessoa).
    WHEN t ~ '\m(digite|escolha|selecione|responda com|tecle) (uma (das )?opco?es|uma opcao|a opcao|[0-9]\M)'
      OR (t ~ '\m(digite|escolha|selecione|responda com|tecle|envie) (o numero|um numero|uma (das )?opco?es|uma opcao|a opcao|[0-9]\M)'
          AND t ~ '\m(opcao|opcoes|correspondente)\M')
      OR (t ~ '\mnome completo\M' AND t ~ '\m(data de nascimento|convenio|cpf)\M')
      THEN 'robo'
    -- "Não é comigo" sem o número de quem decide (com o número, é a indicação, DEC-196): os dígitos contam sem os
    -- separadores (o traço, o espaço, os parênteses e o ponto). Nem com o nome de alguém ("é com a Ana do financeiro")
    -- ou um e-mail ("manda e-mail para ..."): quem indicou não ouve "com quem eu falo?". E sem a recusa junto ("não
    -- temos interesse", "sai da minha lista", "me esquece", "sai fora", o "para" no fim: é o não).
    WHEN NOT d
     AND NOT ind
     AND t !~ '\m(interess[a-z]*|nao (quero|queremos|precisa|precisamos|preciso|tenho|temos)|pare|parem|para de|parar|chega|descadastr[a-z]*|remov[a-z]*|bloque[a-z]*|tir(a|e|ar|em) (o|meu|nosso|a gente)|nao (me |nos )?(mand|cham|ligu|escrev|perturb|incomod|procur)[a-z]*|sai (da|de|do|fora|daqui)|me esquec[ae]|esquec[ae] (de )?(mim|nos|a gente))\M'
     AND t !~ '\mpara$'
     AND t ~ '\m(nao (e comigo|sou eu que (vejo|cuido|resolvo|decido)( isso| disso)?|sou (a |o )?responsavel|cuido disso|vejo isso)|isso e com (o|a) (dono|dona|responsavel|gerente|socio|socia|doutor|doutora))\M'
      THEN 'nao_e_comigo'
    -- Só cumprimentou ou perguntou em que pode ajudar, e nada mais.
    WHEN t ~ '^((oi|ola|bom dia|boa tarde|boa noite|pois nao|(como|em que) (posso|podemos) (te |lhe )?ajudar)( |$))+$'
      THEN 'cumprimento'
  END
  FROM (SELECT btrim(regexp_replace(regexp_replace(
                 translate(lower(COALESCE(p_texto, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
                 '[^a-z0-9 ]+', ' ', 'g'), '\s+', ' ', 'g')) AS t,
               regexp_replace(COALESCE(p_texto, ''), '[^0-9]', '', 'g') ~ '[0-9]{8,}' AS d) x0,
       LATERAL (SELECT strpos(COALESCE(p_texto, ''), '@') > 0 OR t ~ '\me ?mail\M'
                  OR EXISTS (SELECT 1 FROM regexp_matches(t, '\mcom (?:o |a |os |as )?(?:(?:meu|minha|nosso|nossa|seu|sua|sr|sra|dona|dr|dra|doutor|doutora) )?([a-z]+)', 'g') w(c)
                             WHERE w.c[1] NOT IN ('dono', 'dona', 'donos', 'responsavel', 'responsaveis', 'gerente', 'gerencia', 'socio', 'socia',
                               'socios', 'diretor', 'diretora', 'diretoria', 'proprietario', 'proprietaria', 'chefe', 'chefia', 'doutor',
                               'doutora', 'medico', 'medica', 'financeiro', 'comercial', 'administrativo', 'administracao', 'setor',
                               'departamento', 'pessoal', 'equipe', 'rh', 'ti', 'compras', 'recepcao', 'secretaria', 'secretario', 'outro',
                               'outra', 'outros', 'ele', 'ela', 'eles', 'elas', 'quem', 'isso', 'isto', 'esse', 'essa', 'este', 'esta',
                               'aquele', 'aquela', 'voce', 'voces', 'vcs', 'meu', 'minha', 'nosso', 'nossa', 'marido', 'esposa', 'mulher',
                               'escritorio', 'empresa', 'clinica', 'consultorio', 'loja', 'matriz', 'central', 'atendimento', 'suporte',
                               'gestao', 'parte', 'pessoa', 'pessoas', 'gente', 'alguem', 'ninguem', 'eu', 'a', 'o')) AS ind) x1;
$fn$;
COMMENT ON FUNCTION ml.momento_da_mensagem(text) IS 'O momento da mensagem da pessoa, por palavras fixas de uma lista fechada, sem a IA (DEC-491, trava 143): robo, nao_e_comigo, cumprimento ou nada (na dúvida, nada).';
REVOKE ALL ON FUNCTION ml.momento_da_mensagem(text) FROM PUBLIC;

-- A frase do roteiro no lugar da resposta retida duas vezes (a seção 6.2): só na prospecção em andamento, a quem pode
-- receber, com o momento reconhecido, a frase do roteiro da missão na marca da conversa, uma vez, na janela.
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
  v_hash := md5(v_frase);
  -- Duas retidas do mesmo contato ao mesmo tempo: uma de cada vez, e a conferência abaixo vê a outra.
  PERFORM pg_advisory_xact_lock(hashtextextended('frase_do_roteiro:' || k.id, 0));
  -- Uma vez: a mesma frase nunca duas vezes ao contato, e no máximo uma frase do roteiro por conversa por dia.
  IF EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas s WHERE s.contato_id = k.id
               AND (s.frase_hash = v_hash OR (s.em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)) THEN
    RETURN NULL;
  END IF;
  -- Na janela da missão e no horário do contato.
  IF NOT (ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())) THEN RETURN NULL; END IF;
  -- Como está escrita; o 22 confere a saída de sempre.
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
COMMENT ON FUNCTION ml.frase_do_roteiro_na_retida(bigint, bigint, bigint) IS 'Depois da segunda retenção da Revisora na prospecção (DEC-491, trava 143): a frase aprovada do roteiro para o momento reconhecido sem a IA vai à fila como está escrita, uma vez, na janela; a escalada fica respondida por ela. Sem momento ou sem frase, nada (a seção 6.1).';
REVOKE ALL ON FUNCTION ml.frase_do_roteiro_na_retida(bigint, bigint, bigint) FROM PUBLIC;

-- O 22 segurou ou descartou a frase do roteiro (a conferência de saída, a janela, o opt-out, a conversa segurada, o
-- "parar tudo"): a frase não saiu, e a escalada volta a esperar o Jean, com a espera das 2 horas valendo (a seção 6.2).
-- A marca da frase fica: ela não volta a ser tentada a esse contato.
CREATE OR REPLACE FUNCTION ml.frase_do_roteiro_segurada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.escaladas e SET estado = 'esperando', liberada_em = NULL, usada_em = NULL, frase_roteiro_em = NULL, espera_em = NULL
  FROM ml.frases_do_roteiro_saidas s
  WHERE s.mensagem_id = NEW.id AND e.id = s.escalada_id AND e.estado = 'usada' AND e.frase_roteiro_em IS NOT NULL;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.frase_do_roteiro_segurada() IS 'Gatilho: a frase do roteiro que o 22 segurou ou descartou devolve a escalada retida a "esperando", com a espera das 2 horas valendo (DEC-491, trava 143).';
REVOKE ALL ON FUNCTION ml.frase_do_roteiro_segurada() FROM PUBLIC;
CREATE INDEX IF NOT EXISTS frases_do_roteiro_saidas_mensagem ON ml.frases_do_roteiro_saidas (mensagem_id);
DROP TRIGGER IF EXISTS frase_do_roteiro_segurada ON ml.mensagens;
CREATE TRIGGER frase_do_roteiro_segurada AFTER UPDATE OF estado ON ml.mensagens FOR EACH ROW
  WHEN (OLD.estado = 'na_fila' AND NEW.estado IN ('retida', 'descartada') AND NEW.direcao = 'saida')
  EXECUTE FUNCTION ml.frase_do_roteiro_segurada();

-- A do sql/227 com a frase do roteiro: na prospecção, antes do aviso, a frase que cabe sai no lugar da resposta.
CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text,
                                               p_motivo text, p_retido_antes text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_espera text := ''; v_esc bigint; v_antes text; v_prosp boolean; v_frase jsonb;
BEGIN
  IF p_mensagem IS NOT NULL AND ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'retida', p_retido, p_motivo);
    IF r IS NOT NULL THEN
      v_esc := NULLIF((r->>'detalhe')::jsonb->>'escalada', '')::bigint;
      v_antes := ml.frase_limpa(p_retido_antes, 600);
      IF v_antes IS NOT DISTINCT FROM ml.frase_limpa(p_retido, 600) THEN v_antes := NULL; END IF;
      v_prosp := ml.contato_na_prospeccao(p_contato);
      UPDATE ml.escaladas SET texto_retido_antes = v_antes, retida_em = now(), espera_em = NULL WHERE id = v_esc;
      IF NOT v_prosp THEN v_espera := ml.espera_curta(p_contato); END IF;
      -- A frase do roteiro (DEC-491, trava 143): só na prospecção, na retenção da Revisora depois das reescritas (a
      -- primeira resposta veio junto).
      IF v_prosp AND p_evento = 'revisora_reteve' AND COALESCE(btrim(p_retido_antes), '') <> '' THEN v_frase := ml.frase_do_roteiro_na_retida(p_contato, p_mensagem, v_esc); END IF;
      RETURN jsonb_set(r, '{detalhe}', to_jsonb(((r->>'detalhe')::jsonb
               || jsonb_build_object('espera', v_espera <> '', 'espera_em_2h', v_prosp AND v_frase IS NULL, 'retido_antes', COALESCE(v_antes, ''),
                                     'frase_roteiro', COALESCE(v_frase->>'frase', ''), 'momento', COALESCE(v_frase->>'momento', '')))::text))
             || jsonb_build_object('espera', v_espera);
    END IF;
  END IF;
  RETURN jsonb_build_object('evento', p_evento, 'detalhe', COALESCE(p_detalhe, ''), 'espera', '');
END
$fn$;
COMMENT ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta que não saiu (DEC-259); a escalada "retida" com as duas respostas (a primeira e a última) e as regras; na prospecção, a frase do roteiro que cabe sai no lugar (DEC-491, trava 143) ou a espera curta só depois de 2 horas sem o Jean (DEC-470, trava 142).';
REVOKE ALL ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) FROM PUBLIC;

-- A do sql/134 com a frase do roteiro poupada (DEC-491, trava 143): o resto é igual.
CREATE OR REPLACE FUNCTION ml.tirar_respostas_na_fila(p_contato bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; m integer;
BEGIN
  -- A resposta dela que ainda não saiu, inteira (também a parte cuja primeira já saiu: a nova lê o que ele disse).
  -- A que está saindo agora (o "digitando...") não volta atrás.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
    AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes')
    -- A frase do roteiro da retida (DEC-491, trava 143), com as partes dela, fica: o "Gravar a resposta" do 21 roda logo
    -- depois do "Registrar a retida", e ela é a resposta desta mensagem. Só sai se a pessoa escreveu de novo depois dela.
    AND NOT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas s
                    WHERE s.contato_id = p_contato AND s.mensagem_id IS NOT NULL
                      AND (ml.mensagens.id = s.mensagem_id OR ml.mensagens.parte_de = s.mensagem_id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e
                                      WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.id > s.mensagem_id));
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- A resposta dela que ficou retida (fora a conversa segurada e o envio incerto) também dá lugar à nova, e o "pode"
  -- que esperava por ela sai: nada velho se solta depois (DEC-346).
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'soltar_mensagem' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.mensagens x
                WHERE x.id = NULLIF(regexp_replace(COALESCE(o.campos->>'mensagem_id', ''), '[^0-9]', '', 'g'), '')::bigint
                  AND x.contato_id = p_contato AND x.lote_id IS NULL);
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'retida' AND lote_id IS NULL AND tipo = 'texto'
    AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
    AND COALESCE(motivo, '') NOT IN ('segurada') AND NOT ml.nao_se_solta(motivo)
    AND tentativas = 0;
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- Os balões dela (a abertura, a rodada nova) que ainda não saíram: cancelados; o recado do Jean sai inteiro.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'respondeu_a_primeira'
  FROM ml.lotes l
  WHERE l.id = x.lote_id AND l.tipo <> 'recado' AND x.contato_id = p_contato AND x.direcao = 'saida'
    AND x.estado = 'na_fila' AND x.parte_de IS NOT NULL
    AND (x.enviando_em IS NULL OR x.enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  -- E a fila não reescreve depois deles: quem responde é o 21, agora (nada em dobro).
  UPDATE ml.mensagens h SET baloes_conferidos_em = now()
  FROM ml.lotes l
  WHERE l.id = h.lote_id AND l.tipo <> 'recado' AND h.contato_id = p_contato AND h.direcao = 'saida'
    AND h.parte_de IS NULL AND h.baloes_conferidos_em IS NULL AND h.estado = 'enviada';
  -- A correção que esperava o "pode" dá lugar à resposta nova (DEC-346): as duas não saem.
  UPDATE ml.ordens_pendentes o SET descartada = true
  WHERE o.comando = 'aprovar_lote' AND o.usada_em IS NULL AND NOT o.descartada
    AND EXISTS (SELECT 1 FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
                WHERE c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado AND l.id::text = o.campos->>'lote_id');
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE x.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND x.estado = 'na_fila';
  GET DIAGNOSTICS m = ROW_COUNT; n := n + m;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.tirar_respostas_na_fila(bigint) IS 'Workflow 21, ao gravar a resposta nova: tira o que dela ainda não saiu ao contato (a resposta inteira, os balões dela, a correção que esperava o "pode"), para a nova ler o que ele disse e nada sair em dobro; o recado do Jean, a pedida e a cobrança ficam (DEC-346); a frase do roteiro da retida também, até a pessoa escrever de novo (DEC-491, trava 143).';
REVOKE ALL ON FUNCTION ml.tirar_respostas_na_fila(bigint) FROM PUBLIC;

-- A do sql/133 com as frases por momento (DEC-491): o "trocar_briefing" (o comando 12, com o "pode" do Jean) aceita o
-- roteiro.frases_por_momento; a versão nova leva as frases, e as que não vieram ficam as da versão de antes.
CREATE OR REPLACE FUNCTION ml.trocar_briefing(p_missao bigint, p_novo jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE mi ml.missoes; ro ml.roteiros; v_obj text; v_pode text[]; v_rot bigint; v_novo jsonb := COALESCE(p_novo, '{}'::jsonb);
        v_objec text; v_qc text; v_frases jsonb;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  IF mi.estado = 'encerrada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'missao_encerrada'); END IF;
  IF jsonb_typeof(v_novo) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'briefing_invalido'); END IF;
  v_obj := NULLIF(left(btrim(COALESCE(v_novo->>'objetivo', '')), 2000), '');
  IF jsonb_typeof(v_novo->'pode_dizer') = 'array' THEN
    v_pode := ARRAY(SELECT left(btrim(x), 1000) FROM jsonb_array_elements_text(v_novo->'pode_dizer') WITH ORDINALITY t(x, i)
                    WHERE btrim(x) <> '' ORDER BY i LIMIT 40);
  END IF;
  IF jsonb_typeof(v_novo->'roteiro') = 'object' THEN
    IF mi.roteiro_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_roteiro'); END IF;
    SELECT * INTO ro FROM ml.roteiros WHERE id = mi.roteiro_id;
    v_objec := CASE WHEN v_novo->'roteiro' ? 'objecoes' THEN NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'objecoes', '')), 8000), '') ELSE ro.objecoes END;
    v_qc := CASE WHEN v_novo->'roteiro' ? 'quando_chamar' THEN NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'quando_chamar', '')), 2000), '') ELSE ro.quando_chamar END;
    -- As frases por momento (DEC-491): a lista inteira que vier, só os momentos da lista fechada; não veio, as de antes.
    IF v_novo->'roteiro' ? 'frases_por_momento' THEN
      -- O valor que não é texto (o número, a lista, o objeto) e o que não é objeto nem vazio são recusados; o texto vazio
      -- tira o momento.
      IF jsonb_typeof(v_novo->'roteiro'->'frases_por_momento') NOT IN ('object', 'null')
         OR EXISTS (SELECT 1 FROM jsonb_each(CASE WHEN jsonb_typeof(v_novo->'roteiro'->'frases_por_momento') = 'object'
                                                  THEN v_novo->'roteiro'->'frases_por_momento' ELSE '{}'::jsonb END) e
                    WHERE jsonb_typeof(e.value) <> 'string') THEN
        RETURN jsonb_build_object('ok', false, 'motivo', 'frases_invalidas');
      END IF;
      v_frases := CASE WHEN jsonb_typeof(v_novo->'roteiro'->'frases_por_momento') = 'object'
                       THEN (SELECT jsonb_object_agg(e.key, btrim(e.value #>> '{}')) FROM jsonb_each(v_novo->'roteiro'->'frases_por_momento') e
                             WHERE btrim(e.value #>> '{}') <> '') END;
      IF NOT ml.frases_por_momento_validas(v_frases) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'frases_invalidas'); END IF;
    ELSE
      v_frases := ro.frases_por_momento;
    END IF;
    IF v_objec IS DISTINCT FROM ro.objecoes OR v_qc IS DISTINCT FROM ro.quando_chamar OR v_frases IS DISTINCT FROM ro.frases_por_momento THEN
      INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo, frases_por_momento)
      VALUES (ro.negocio, ro.nicho, (SELECT max(r.versao) + 1 FROM ml.roteiros r WHERE r.negocio = ro.negocio AND r.nicho = ro.nicho),
              ro.abertura_a, ro.abertura_b, v_objec, v_qc, ro.pesquisa,
              COALESCE(NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'motivo', '')), 2000), ''), 'a troca do roteiro com a missão em andamento'),
              v_frases)
      RETURNING id INTO v_rot;
    END IF;
  END IF;
  IF v_obj IS NULL AND v_pode IS NULL AND v_rot IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_para_trocar');
  END IF;
  UPDATE ml.missoes SET objetivo = COALESCE(v_obj, objetivo), pode_dizer = COALESCE(v_pode, pode_dizer),
    roteiro_id = COALESCE(v_rot, roteiro_id)
  WHERE id = mi.id;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'objetivo', v_obj IS NOT NULL, 'pode_dizer', v_pode IS NOT NULL,
                            'roteiro_id', COALESCE(v_rot, mi.roteiro_id));
END
$fn$;
COMMENT ON FUNCTION ml.trocar_briefing(bigint, jsonb) IS 'O "trocar_briefing" do comando 12: troca o objetivo, o "pode dizer" e o roteiro (versão nova, as mesmas aberturas; as objeções, o "quando chamar" e as frases por momento, DEC-491) de uma missão que não foi encerrada, sem perder a conversa (DEC-345, trava 37).';
REVOKE ALL ON FUNCTION ml.trocar_briefing(bigint, jsonb) FROM PUBLIC;
