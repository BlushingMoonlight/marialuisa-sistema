-- 118: para fora, a equipe (DEC-319, trava 101).
-- O que é: com os contatos da RXSync e da AVX (leads, clientes, quem chegou por indicação para uma delas), a Maria
-- nunca cita o Jean pelo nome: quem aparece é ela e "a equipe da RXSync" (ou "da AVX"). A conferência de venda
-- (ml.conferir_venda) passa a reter a mensagem que cita o Jean numa conversa de marca (cita_o_jean); a confirmação e a
-- recusa da reunião saem sem o nome dele; o "pode dizer" e o roteiro das missões de marca trocam o Jean pela equipe
-- (ml.sem_o_jean, nos gatilhos da ml.missoes e da ml.roteiros), e o das missões abertas é acertado aqui. Por dentro nada
-- muda: o fechamento, o desconto, a exceção e a reunião continuam do Jean, e os avisos vão a ele. O orçamento e a
-- secretária comum seguem em nome dele (DEC-032, DEC-320).
-- Quem usa: o 22 (ml.fila_para_enviar, pela ml.conferir_venda), a Revisora (ml.revisora e ml.revisar_codigo), o 21
-- (ml.reservar_horario), o comando 11 (o gatilho ml.reserva_decidida) e o comando 10 (o gatilho do "pode dizer").
-- Pode rodar de novo: sim (CREATE OR REPLACE, DROP TRIGGER IF EXISTS; o acerto só troca o que ainda cita o Jean).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O texto sem o Jean (DEC-319): a frase de apresentação vira a da equipe da marca, e "com o Jean", "para o Jean",
-- "pro Jean" e "ao Jean" viram a equipe. O resto (o que é interno, como "a agenda do Jean") fica como está.
CREATE OR REPLACE FUNCTION ml.sem_o_jean(p_texto text, p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(regexp_replace(regexp_replace(regexp_replace(p_texto,
           '\m[Oo] Jean, que cuida pessoalmente', 'a equipe da ' || CASE WHEN p_marca = 'avx' THEN 'AVX' ELSE 'RXSync' END || ', que cuida pessoalmente', 'g'),
           '\m([Cc]om|[Pp]ara) o Jean\M', '\1 a equipe', 'g'),
           '\m([Pp])ro Jean\M', '\1ra equipe', 'g'),
           '\m([Aa])o Jean\M', 'à equipe', 'g');
$fn$;
COMMENT ON FUNCTION ml.sem_o_jean(text, text) IS 'O texto de uma missão de marca sem o Jean para fora: a frase de apresentação vira a da equipe da marca e "com o Jean", "para o Jean", "pro Jean" e "ao Jean" viram a equipe (DEC-319).';
REVOKE ALL ON FUNCTION ml.sem_o_jean(text, text) FROM PUBLIC;

-- A marca da conversa em que o Jean não aparece (DEC-319): a RXSync ou a AVX; nunca o orçamento, e, na secretária, só
-- quem chegou por indicação para uma delas (DEC-141). Sem marca, NULL.
CREATE OR REPLACE FUNCTION ml.marca_sem_o_jean(p_missao bigint, p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
           WHEN mi.papel = 'orcamento' THEN NULL
           WHEN mi.papel = 'secretaria' THEN
             CASE WHEN k.negocio_interesse IN ('rxsync', 'avx') THEN k.negocio_interesse
                  WHEN k.marca IN ('rxsync', 'avx') THEN k.marca END
           WHEN k.marca IN ('rxsync', 'avx') THEN k.marca
           WHEN mi.marca IN ('rxsync', 'avx') THEN mi.marca
           WHEN mi.negocio IN ('rxsync', 'avx') THEN mi.negocio
         END
  FROM ml.missoes mi LEFT JOIN ml.contatos k ON k.id = p_contato
  WHERE mi.id = p_missao;
$fn$;
COMMENT ON FUNCTION ml.marca_sem_o_jean(bigint, bigint) IS 'A marca (rxsync ou avx) da conversa em que o Jean não aparece para fora; NULL no orçamento, na secretária comum e fora das marcas (DEC-319, trava 101).';
REVOKE ALL ON FUNCTION ml.marca_sem_o_jean(bigint, bigint) FROM PUBLIC;

-- O texto que cita o Jean pelo nome, com ou sem acento e maiúscula (trava 101).
CREATE OR REPLACE FUNCTION ml.cita_o_jean(p_texto text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.simplificar(COALESCE(p_texto, '')) ~ '\mjean\M';
$fn$;
COMMENT ON FUNCTION ml.cita_o_jean(text) IS 'O texto cita o Jean pelo nome (trava 101, DEC-319).';
REVOKE ALL ON FUNCTION ml.cita_o_jean(text) FROM PUBLIC;

-- A conferência de venda (a do 031), com a trava 101 no começo: numa conversa da RXSync ou da AVX, a mensagem que
-- cita o Jean fica retida (cita_o_jean), com o motivo para a Revisora reescrever. O resto é igual.
CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint, p_contato bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  v_s  text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_m  text[] := '{}';
  v_n  text;
  v_v  numeric;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND THEN RETURN v_m; END IF;
  -- Para fora, a equipe (DEC-319, trava 101): com os contatos da RXSync e da AVX, o Jean não tem nome. Vale em toda
  -- mensagem dessas conversas, também no recado que o Jean mandou escrever: lá ele escreve "a equipe" (DEC-320).
  -- O contato que se chama Jean (um lead "Jean Carlos") não tem a própria mensagem retida pelo nome dele.
  IF ml.cita_o_jean(p_texto) AND ml.marca_sem_o_jean(p_missao, p_contato) IS NOT NULL
     AND NOT COALESCE((SELECT ml.cita_o_jean(k.nome) FROM ml.contatos k WHERE k.id = p_contato), false) THEN
    v_m := v_m || 'cita_o_jean'::text;
  END IF;
  -- Na secretária, vale para quem chegou por indicação para um negócio, com o negócio dele (DEC-141).
  IF mi.papel = 'secretaria' THEN
    mi.negocio := (SELECT k.negocio_interesse FROM ml.contatos k WHERE k.id = p_contato);
    IF mi.negocio IS NOT NULL THEN mi.papel := 'prospeccao'; END IF;
  END IF;
  IF mi.papel IS DISTINCT FROM 'prospeccao' THEN RETURN v_m; END IF;
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  IF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  -- O grátis e o "off" fora do teste oficial: "primeiro mês grátis", "3 meses de graça", "50% off", "metade do preço"
  -- (DEC-146). O "teste grátis de 7 dias" e os "12 meses pelo preço de 10" são da tabela e passam.
  ELSIF v_s ~ ' (primeiro|1o|1) mes( [a-z]+)? (gratis|de graca)| ([0-9]+|dois|tres|quatro|seis) meses (gratis|de graca)| ([0-689]|[0-9]{2,}) dias (gratis|de graca)| (sai|fica|e|eh) de graca| isent[oa] | [0-9]+ ?% off | metade do (preco|valor) ' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  -- Promessa de resultado e número sem fonte, nos dois negócios (DEC-146): "reduz 40% das faltas", "mais de 500 clínicas".
  IF v_s ~ ' (reduz|diminui|aumenta|corta|dobra|triplica|economi)[a-z]*( [a-z]+){0,4} [0-9]+ ?(%|por cento)' THEN v_m := v_m || 'promessa_de_resultado'::text; END IF;
  IF v_s ~ ' mais de [0-9.]+ (clinicas|clientes|casas|projetos|instalacoes|empresas|medicos|usuarios) ' THEN v_m := v_m || 'numero_sem_fonte'::text; END IF;
  -- Parceria com as marcas de referência e certificação que não é a ISO 9001 nem a ISO 27001 (o padrão de marca).
  IF v_s ~ ' (parceir[oa]s?|parceria|representante|revendedor)( [a-z]+){0,3} (da |do |de )?(tesla|rolls royce|patek|palantir|anduril|spacex|starlink)'
     AND v_s !~ ' nao (somos|e|eh|temos|tem) (parceir|parceria|representante|revendedor|vinculo)' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF v_s ~ ' iso ?(?!9001 |27001 )[0-9]+ ' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF mi.negocio = 'rxsync' THEN
    -- Os valores escritos como preço: depois de "R$" ou de "12x de", antes de "reais", "por mês" ou "/mês".
    FOR v_n IN SELECT (regexp_matches(v_s, '(?:r\$ ?|12 ?(?:x|vezes) (?:de )?(?:r\$ ?)?)([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g'))[1]
               UNION ALL SELECT (regexp_matches(v_s, '([0-9][0-9.]*(?:,[0-9]{1,2})?) (?:reais|por mes|ao mes|mensais|mes) ', 'g'))[1]
               -- E sem o "R$" (DEC-146): "fica 249", "sai por 199 pra vocês", "o Essencial é 279", "plano de 150", fora
               -- do que é prazo ou quantidade ("por 12 meses", "7 dias", "40 profissionais").
               UNION ALL SELECT x[1] FROM regexp_matches(v_s, ' (?:fica|fica em|sai|sai a|sai por|custa|custa so|por|para|pra voce|pra voces|plano de|essencial e|essencial eh|gestao e|gestao eh|valor e|valor eh|implantacao de|consigo|faco|anual sai) ([0-9]{1,3}(?:[.][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]{2,5}(?:,[0-9]{1,2})?)(?![0-9a-z.,])( [a-z%]+)?', 'g') x
                         WHERE COALESCE(btrim(x[2]), '') !~ '^(meses|mes|dias|dia|horas|hora|profissionais|profissional|pacientes|minutos|x|vezes|anos|ano|clinicas|semanas|%)$' LOOP
      BEGIN v_v := replace(replace(v_n, '.', ''), ',', '.')::numeric; EXCEPTION WHEN others THEN v_v := NULL; END;
      -- A tabela pública: os planos, o anual em 12x e à vista, os totais do anual parcelado e a implantação.
      IF v_v IS NULL OR v_v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
  ELSIF mi.negocio = 'avx' THEN
    IF v_s ~ ' r\$ ?[0-9]| [0-9][0-9.,]* ?(reais|mil|k) | (vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|duzentos|trezentos|quatrocentos|quinhentos) mil ' THEN v_m := v_m || 'valor_na_avx'::text; END IF;
    IF v_s ~ ' (comissao|reserva tecnica|rt)( [a-z]+){0,3} ([0-9]|cinco|dez|quinze|vinte)| [0-9][0-9.,]* ?%( [a-z]+){0,2} (de )?(comissao|reserva tecnica|rt) ' THEN
      v_m := v_m || 'comissao_por_escrito'::text;
    END IF;
    -- Os claims que não entram (o "2.500 dispositivos" saiu do site; o "22% mais rápido", só com a ressalva, fica fora
    -- da conversa pelo relatório de vendas).
    IF v_s ~ ' (2[.]?500|mais de 2 mil|2 mil e 500|dois mil e quinhentos)( [a-z]+){0,2} (dispositivos|aparelhos|marcas|produtos|equipamentos)| 22 ?(%|por cento)( [a-z]+){0,2} mais rapid| valorizacao garantida| (garantimos|garante|garantida) (a |uma )?valorizacao| garantia (vitalicia|eterna|para sempre)| ([0-46-9]|[0-9]{2,}|dez|vinte) anos de garantia| garantia de ([0-46-9]|[0-9]{2,}|dez|vinte) anos' THEN
      v_m := v_m || 'claim_proibido'::text;
    END IF;
  END IF;
  RETURN v_m;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_venda(text, bigint, bigint) IS 'Workflow 22 e a Revisora: numa conversa da RXSync ou da AVX, retém a mensagem que cita o Jean (cita_o_jean, DEC-319, trava 101); na prospecção (e na secretária por indicação, DEC-141), retém o preço fora da tabela do RXSync (com ou sem R$), o desconto e o grátis fora do teste, o valor da AVX, a comissão escrita, a promessa de resultado, o número sem fonte e os claims que não entram (DEC-131, DEC-133, DEC-146, trava 42).';
REVOKE ALL ON FUNCTION ml.conferir_venda(text, bigint, bigint) FROM PUBLIC;

-- O "pode dizer" das missões de marca sem o Jean (DEC-319): o comando 10 punha "o Jean, que cuida pessoalmente da
-- implantação" em toda prospecção nova; numa missão da RXSync ou da AVX, a frase vira a da equipe.
CREATE OR REPLACE FUNCTION ml.pode_dizer_sem_o_jean()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text := CASE WHEN NEW.marca IN ('rxsync', 'avx') THEN NEW.marca
                       WHEN NEW.papel IS DISTINCT FROM 'orcamento' AND NEW.papel IS DISTINCT FROM 'secretaria'
                            AND NEW.negocio IN ('rxsync', 'avx') THEN NEW.negocio END;
BEGIN
  IF v_marca IS NOT NULL AND NEW.pode_dizer IS NOT NULL THEN
    NEW.pode_dizer := ARRAY(SELECT ml.sem_o_jean(u.p, v_marca) FROM unnest(NEW.pode_dizer) WITH ORDINALITY u(p, i) ORDER BY u.i);
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.pode_dizer_sem_o_jean() IS 'Gatilho da ml.missoes: numa missão da RXSync ou da AVX, o "pode dizer" troca o Jean pela equipe (DEC-319).';
REVOKE ALL ON FUNCTION ml.pode_dizer_sem_o_jean() FROM PUBLIC;
DROP TRIGGER IF EXISTS pode_dizer_sem_o_jean ON ml.missoes;
CREATE TRIGGER pode_dizer_sem_o_jean BEFORE INSERT OR UPDATE OF pode_dizer, negocio, marca ON ml.missoes
FOR EACH ROW EXECUTE FUNCTION ml.pode_dizer_sem_o_jean();

-- O roteiro de nicho da RXSync e da AVX sem o Jean para fora (DEC-319): as objeções, o "quando chamar" e as aberturas.
CREATE OR REPLACE FUNCTION ml.roteiro_sem_o_jean()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.negocio IN ('rxsync', 'avx') THEN
    NEW.objecoes := ml.sem_o_jean(NEW.objecoes, NEW.negocio);
    NEW.quando_chamar := ml.sem_o_jean(NEW.quando_chamar, NEW.negocio);
    NEW.abertura_a := ml.sem_o_jean(NEW.abertura_a, NEW.negocio);
    NEW.abertura_b := ml.sem_o_jean(NEW.abertura_b, NEW.negocio);
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.roteiro_sem_o_jean() IS 'Gatilho da ml.roteiros: no roteiro da RXSync e da AVX, as objeções, o "quando chamar" e as aberturas trocam o Jean pela equipe (DEC-319).';
REVOKE ALL ON FUNCTION ml.roteiro_sem_o_jean() FROM PUBLIC;
DROP TRIGGER IF EXISTS roteiro_sem_o_jean ON ml.roteiros;
CREATE TRIGGER roteiro_sem_o_jean BEFORE INSERT OR UPDATE OF objecoes, quando_chamar, abertura_a, abertura_b, negocio ON ml.roteiros
FOR EACH ROW EXECUTE FUNCTION ml.roteiro_sem_o_jean();

-- A reserva da reunião (a do 058), com a confirmação sem o nome do Jean (DEC-319).
CREATE OR REPLACE FUNCTION ml.reservar_horario(p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k     ml.contatos;
  cfg   ml.reuniao_config;
  ini   timestamptz := ml.ler_horario(p_quando);
  res   text;
  conf  boolean;
  ant   ml.reservas;
  v_lote bigint;
  v_txt text;
  v_nome text;
BEGIN
  k := ml.contato_da_reuniao(p_contato);
  IF k.id IS NULL OR ini IS NULL THEN RETURN NULL; END IF;
  -- Uma reserva de cada vez: dois leads nunca ficam com o mesmo horário.
  PERFORM pg_advisory_xact_lock(hashtext('ml.reservas'));
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  res := ml.horario_livre(k.id, ini);
  IF res <> 'livre' THEN
    RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'detalhe',
      v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || ', mas esse horário acabou de ficar ocupado. Eu disse que confirmava com você');
  END IF;
  -- A mesma pessoa pediu de novo, ou pediu o mesmo horário outra vez.
  SELECT * INTO ant FROM ml.reservas WHERE contato_id = k.id AND estado = 'esperando' ORDER BY id DESC LIMIT 1;
  IF ant.id IS NOT NULL AND ant.inicio = ini AND ant.vence_em > now() THEN RETURN NULL; END IF;
  UPDATE ml.reservas SET estado = 'trocada', decidida_em = now() WHERE contato_id = k.id AND estado = 'esperando'
  RETURNING * INTO ant;
  IF ant.lote_id IS NOT NULL THEN
    UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = ant.lote_id AND NOT liberado AND NOT recusado;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'reserva_trocada' WHERE lote_id = ant.lote_id AND estado = 'na_fila';
  END IF;
  conf := COALESCE((SELECT lido_em > now() - interval '1 hour' FROM ml.agenda_leitura WHERE id = 1), false);
  v_txt := 'Tudo certo, a conversa com a equipe ficou confirmada para ' || ml.horario_falado(ini) || '. Até lá';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  -- A confirmação só entra na fila para o contato ativo; senão, nada é reservado, e o Jean fica sabendo.
  IF ml.enfileirar_lote(v_lote, v_txt, ARRAY[k.id]) = 0 THEN
    DELETE FROM ml.lotes WHERE id = v_lote;
    RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'detalhe',
      v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || ', mas não consegui reservar, porque a conversa não está numa missão aberta. Eu disse que confirmava com você');
  END IF;
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, lote_id, vence_em)
  VALUES (k.id, k.missao_id, ini, ini + make_interval(mins => cfg.duracao_min), conf, v_lote, ml.somar_dias_uteis(now(), 2));
  RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'lote_id', v_lote, 'detalhe',
    v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || '. Reservei esse horário'
    || CASE WHEN conf THEN '' ELSE ', mas não consegui conferir na sua agenda, porque não a li na última hora' END
    || '. A mensagem de confirmação, que só sai com o seu ok, é esta, ' || v_txt || ' (o lote ' || v_lote || ')');
END
$fn$;
COMMENT ON FUNCTION ml.reservar_horario(bigint, text) IS 'Workflow 21: reserva o horário livre que a pessoa pediu, com a confirmação num lote que espera o ok do Jean, e devolve o aviso "reuniao" (DEC-197, trava 56).';
REVOKE ALL ON FUNCTION ml.reservar_horario(bigint, text) FROM PUBLIC;

-- O lote da confirmação decidido (o do 058), com a recusa sem o nome do Jean (DEC-319).
CREATE OR REPLACE FUNCTION ml.reserva_decidida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      ml.reservas;
  v_lote bigint;
  v_txt  text := 'Esse horário não vai dar, que outro dia e horário ficam bons pra você?';
BEGIN
  IF NEW.liberado AND NOT OLD.liberado THEN
    UPDATE ml.reservas SET estado = 'confirmada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = NEW.id AND estado = 'na_fila';
      -- Só agora, com o ok do Jean, a reunião está marcada no CRM, e o acompanhamento dela acaba (DEC-184).
      PERFORM ml.marcar_reuniao_pela_ficha(r.contato_id);
    END IF;
  END IF;
  IF NEW.recusado AND NOT OLD.recusado THEN
    UPDATE ml.reservas SET estado = 'recusada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (r.missao_id, 'recado', true, now()) RETURNING id INTO v_lote;
      -- O contato que ficou fora da missão aberta (ela acabou) recebe do mesmo jeito, menos quem saiu ou foi apagado.
      IF ml.enfileirar_lote(v_lote, v_txt, ARRAY[r.contato_id]) = 0 THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
        SELECT k.id, k.numero_hmac, v_lote, 'saida', v_txt, 'texto', 'na_fila' FROM ml.contatos k
        WHERE k.id = r.contato_id AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL;
      END IF;
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = v_lote AND estado = 'na_fila';
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.reserva_decidida() IS 'Gatilho da ml.lotes: o Jean aprovou ou recusou o lote da confirmação de uma reunião (DEC-197).';
REVOKE ALL ON FUNCTION ml.reserva_decidida() FROM PUBLIC;

-- O acerto das missões que não acabaram (DEC-319): o "pode dizer" passa pelo gatilho, e o roteiro delas também; a
-- confirmação de reunião que ainda espera o ok do Jean sai com o texto novo.
UPDATE ml.missoes SET pode_dizer = pode_dizer
WHERE estado IS DISTINCT FROM 'encerrada' AND array_to_string(pode_dizer, ' ') ~ '\mJean\M'
  AND (marca IN ('rxsync', 'avx') OR (papel = 'prospeccao' AND negocio IN ('rxsync', 'avx')));
UPDATE ml.roteiros r SET objecoes = r.objecoes
WHERE r.negocio IN ('rxsync', 'avx')
  AND concat_ws(' ', r.objecoes, r.quando_chamar, r.abertura_a, r.abertura_b) ~ '\mJean\M'
  AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.roteiro_id = r.id AND mi.estado IS DISTINCT FROM 'encerrada');
UPDATE ml.mensagens x SET texto = 'Tudo certo, a conversa com a equipe ficou confirmada para ' || substr(x.texto, length('Tudo certo, o Jean confirmou ') + 1)
WHERE x.estado = 'na_fila' AND x.texto LIKE 'Tudo certo, o Jean confirmou %'
  AND EXISTS (SELECT 1 FROM ml.reservas rs WHERE rs.lote_id = x.lote_id AND rs.estado = 'esperando');
