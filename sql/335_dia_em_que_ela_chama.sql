-- 335_dia_em_que_ela_chama.sql — Quem pede para ser chamado em 24, 25 e 31/12 ou 1º/01 ouve o dia certo (DEC-590; travas 80 e 154).
-- Quem usa: o 21, no nó "Conferir a saída" (pela ml.conferir_resposta_na_saida).
-- Pode rodar de novo: sim (CREATE OR REPLACE). Apaga dado: não. Muda dado de produção: não.
-- O que é: nesses quatro dias ela não chama ninguém, e o retorno pedido sai no próximo dia útil (DEC-521). A resposta passa a dizer esse dia,
--   mas a conferência da data (DEC-290) seguraria a frase, porque o dia não está na conversa. Aqui, o dia que o servidor calcula vira uma
--   fonte da data, só para quem acabou de pedir para ser chamado ou de citar um dia:
--   - ml.dias_da_volta: o próximo dia útil depois de cada dia sem iniciativa dos próximos 5 meses, sem a hora, e os quatro dias
--     em que ela não chama; vazio sem o pedido nem o dia citado.
--   - ml.conferir_conhecimento_na_saida: a do sql/133, com essa fonte a mais. O resto é igual: a data que não vem do dado continua retida.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.dias_da_volta(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT string_agg(DISTINCT split_part(ml.horario_falado(ml.depois_do_dia_sem_iniciativa((d::date + time '12:00') AT TIME ZONE 'America/Sao_Paulo')), ', às', 1), E'\n')
         -- E os quatro dias, para ela poder dizer em qual não chama ("dia 24 não consigo, te chamo na segunda, dia 28"). Fora da soma: sem dia
         -- parado à frente, ou sem a fala da pessoa, tudo fica vazio.
         || E'\n24/12, 25/12, 31/12, 1/1'
  FROM generate_series((now() AT TIME ZONE 'America/Sao_Paulo')::date::timestamp, (now() AT TIME ZONE 'America/Sao_Paulo')::date::timestamp + interval '150 days', interval '1 day') d
  WHERE ml.dia_sem_iniciativa(d::date)
    AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada'
                  AND x.criada_em > now() - interval '1 hour' 
                  -- O pedido, ou a fala que cita um dia ("só amanhã às 15h", "amanhã a gente se fala"): a ml.pede_para_chamar é estreita de propósito,
                  -- porque solta um retorno; aqui, só se abre o dia que o servidor calculou.
                  AND (ml.pede_para_chamar(x.texto)
                       OR ml.sem_acento(x.texto) ~ '\m(amanha|depois|semana|segunda|terca|quarta|quinta|sexta|sabado|domingo|dia [0-9]|[0-9]{1,2}/[0-9]{1,2}|natal|ano novo)'));
$fn$;
COMMENT ON FUNCTION ml.dias_da_volta(bigint) IS 'O dia em que ela chama quem, na última hora, pediu para ser chamado ou citou um dia: o próximo dia útil depois de cada dia sem iniciativa dos próximos 5 meses ("segunda, 28/12"), sem a hora, e os quatro dias em que ela não chama; vazio sem essa fala (DEC-590, travas 80 e 154).';
REVOKE ALL ON FUNCTION ml.dias_da_volta(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_conhecimento_na_saida(p_contato bigint, p_texto text, p_horario_pedido text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text;
  v_conversa text; v_fonte text; v_ref text; v_hor jsonb; v_nomes text[]; v_marca text;
BEGIN
  IF btrim(COALESCE(p_texto, '')) = '' THEN RETURN jsonb_build_object('ok', true, 'motivo', 'vazia'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.papel_negocio NOT IN (2, 3, 4) OR k.marca = 'jean' OR NOT ml.touch_point_ligado(k.marca || '.conhecimento') THEN
    RETURN jsonb_build_object('ok', true, 'motivo', 'desligado');
  END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = k.marca AND x.atual;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'motivo', 'desligado'); END IF;
  -- O marcador que sobrou é preço que não saiu da tabela.
  IF p_texto ~ '\{\{|\}\}' THEN v_prob := v_prob || 'marcador'::text; END IF;
  -- O valor em reais (R$ 197, R$ 1.297,90, 197 reais): só os da tabela.
  SELECT array_agg((x.value #>> '{}')::numeric) INTO v_valores FROM jsonb_each(c.precos) x;
  -- E o valor em reais que o Jean disse ou autorizou nesta conversa: o combinado, o briefing e o roteiro (DEC-345).
  v_valores := COALESCE(v_valores, '{}') || COALESCE(ml.numeros_no_sentido(ml.texto_autorizado(k.id), 'reais'), '{}')
               || COALESCE(ml.numeros_no_sentido(ml.texto_autorizado(k.id), 'preco'), '{}');
  IF EXISTS (
    SELECT 1 FROM regexp_matches(p_texto, '(?:R\$|\mRS)\s*([0-9][0-9.,]*)(\s*mil\M)?|\m([0-9][0-9.,]*)(\s*mil)?\s*(?:reais|real|R\$)', 'gi') m
    WHERE NOT COALESCE(ml.valor_em_reais(COALESCE(m[1], m[3]), COALESCE(m[2], m[4]) IS NOT NULL) = ANY (COALESCE(v_valores, '{}')), false)) THEN
    v_prob := v_prob || 'preco_fora_da_tabela'::text;
  END IF;
  -- O link: só o que está no arquivo (o mesmo endereço, ou um caminho dentro dele).
  FOREACH v_l IN ARRAY ml.links_do_texto(p_texto) LOOP
    SELECT bool_or(v_l = a OR v_l LIKE a || '/%' OR v_l LIKE a || '?%') INTO v_ok FROM unnest(ml.links_do_texto(c.arquivo)) a;
    IF NOT COALESCE(v_ok, false) THEN v_prob := v_prob || 'link_fora_do_arquivo'::text; EXIT; END IF;
  END LOOP;
  -- As iscas: o nome de outra marca do Jean numa conversa desta (o papel não vaza, trava 82).
  FOR v_n IN SELECT m.nome FROM ml.marcas m WHERE m.marca NOT IN (k.marca, 'jean', 'teste') LOOP
    IF p_texto ~* ('(?<![[:alnum:]])' || regexp_replace(v_n, '([.^$*+?()\[\]{}|\\])', '\\\1', 'g') || '(?![[:alnum:]])') THEN
      v_prob := v_prob || 'outra_marca'::text; EXIT;
    END IF;
  END LOOP;

  -- A conversa (DEC-290): o que a pessoa escreveu e o que já saiu a ela nos últimos 30 dias (o que saiu passou por esta
  -- conferência ou pelo Jean). É a fonte do nome, da data, do dia e do dia da semana.
  SELECT string_agg(mm.texto, E'\n') INTO v_conversa FROM ml.mensagens mm
  WHERE mm.contato_id = k.id AND mm.texto IS NOT NULL AND mm.criada_em > now() - interval '30 days'
    AND (mm.direcao = 'entrada' OR mm.estado = 'enviada');

  -- O nome: o que chama a pessoa é uma parte do nome do contato no banco, o de quem ela é no CRM, uma palavra da conversa,
  -- o do Jean, o da Maria ou o da marca. O arquivo e os manuais não contam.
  v_nomes := ml.nomes_chamados(p_texto);
  IF cardinality(v_nomes) > 0 THEN
    SELECT m.nome INTO v_marca FROM ml.marcas m WHERE m.marca = k.marca;
    IF EXISTS (
      SELECT 1 FROM unnest(v_nomes) n
      WHERE n NOT IN ('jean', 'maria', 'luisa')
        AND NOT n = ANY (regexp_split_to_array(ml.sem_acento(k.nome || ' ' || COALESCE(v_marca, '') || ' ' ||
              COALESCE((SELECT p.nome FROM ml.pessoas p WHERE p.id = k.pessoa_id), '') || ' ' || COALESCE(v_conversa, '')), '[^a-z0-9]+'))) THEN
      v_prob := v_prob || 'nome_fora_do_dado'::text;
    END IF;
  END IF;

  -- A data e a hora: à conversa somam-se os horários que o servidor oferece agora, a conferência do horário pedido (o
  -- livre ou o mais perto, DEC-197) e a reserva do contato que ainda vale. Na hora, também o arquivo da marca e os
  -- manuais do negócio e de vendas (o horário de atendimento); na data e no dia da semana, não (o cabeçalho e o "de
  -- segunda a sexta" deles não abrem nada).
  IF cardinality(ml.horas_do_texto(p_texto)) + cardinality(ml.datas_do_texto(p_texto)) + cardinality(ml.dias_do_texto(p_texto))
     + cardinality(ml.semana_do_texto(p_texto)) > 0 THEN
    v_hor := CASE WHEN btrim(COALESCE(p_horario_pedido, '')) <> '' THEN ml.conferir_horario(k.id, p_horario_pedido) END;
    v_fonte := concat_ws(E'\n', v_conversa,
      (SELECT string_agg(h->>'falado', E'\n') FROM jsonb_array_elements(ml.horarios_para_oferecer(k.id)) h),
      v_hor->>'falado', v_hor->>'sugestao_falada',
      (SELECT string_agg(ml.horario_falado(r.inicio), E'\n') FROM ml.reservas r
       WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'confirmada')),
      -- O dia em que ela chama quem pediu para ser chamado num dia sem iniciativa (DEC-590).
      ml.dias_da_volta(k.id));
    SELECT concat_ws(E'\n', c.arquivo, string_agg(ma.texto, E'\n')) INTO v_ref
    FROM ml.manuais ma WHERE ma.papel IN ('negocio_' || k.marca, 'vendas');
    IF NOT ml.horas_do_texto(p_texto) <@ ml.horas_do_texto(concat_ws(E'\n', v_fonte, v_ref), true)
       OR NOT ml.datas_do_texto(p_texto) <@ ml.datas_do_texto(v_fonte)
       OR NOT ml.dias_do_texto(p_texto) <@ (ml.dias_do_texto(v_fonte)
            || ARRAY(SELECT split_part(d, '/', 1) FROM unnest(ml.datas_do_texto(v_fonte)) d))
       OR NOT ml.semana_do_texto(p_texto) <@ ml.semana_do_texto(v_fonte, false) THEN
      v_prob := v_prob || 'data_fora_do_dado'::text;
    END IF;
  END IF;

  IF cardinality(v_prob) = 0 THEN RETURN jsonb_build_object('ok', true); END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', to_jsonb(v_prob));
END
$fn$;
REVOKE ALL ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) FROM PUBLIC;
