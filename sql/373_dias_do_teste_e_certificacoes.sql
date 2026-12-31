-- 373_dias_do_teste_e_certificacoes.sql — A conferência de venda lê do que a marca publicou os dias do teste grátis e as certificações (DEC-632, travado;
-- trava 42; ADR 0026).
-- Quem usa: o 22 e o 24 (a ml.conferir_venda) e a resposta pronta à pergunta simples (a ml.pergunta_simples).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai, nada entra na fila e nada liga. Precisa do sql/370 (a ml.fato_publicado).
-- O que é:
--   1. ml.dias_do_teste_no_texto e ml.isos_no_texto: os números que um texto diz, os mesmos leitores para o fato e para a mensagem; e a
--      ml.dias_do_teste_autorizados, os que o Jean deu ao contato.
--   2. ml.conferir_venda: "N dias grátis" só com o N do fato teste, e "ISO N" só com o N do fato certificacoes, os da marca da conversa. Sem o fato,
--      nenhum número lido passa, e o "teste grátis" sem número continua passando. A condição que o Jean autorizou continua valendo (DEC-345); a abertura do
--      roteiro com os dias antigos não autoriza mais (a ml.condicao_do_jean, como já era com o preço).
--   3. ml.pergunta_simples: "são N dias grátis?" com qualquer N; quem responde é o fato.
-- Função recriada a partir da última versão: condicao_do_jean (318), conferir_venda (318), pergunta_simples (266).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os números do texto ----------
CREATE OR REPLACE FUNCTION ml.negacao_duvidosa(p_simples text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_simples, '') ~ '\mnao\M[^.,!?]*\?|\mne ?\?|\m(verdade|mentira|engano|quem disse|quem falou|a toa|por acaso|sim temos|sim tem|e claro|ja (?:saiu|temos|tem|conseguimos|liberamos)|agora (?:temos|tem)|nos (?:temos|somos)|a gente tem)\M|[a-z] sim\M|\m(?:mas|so|exceto|menos)\M[^.!?]*\m(?:pra|para) (?:voce|voces|vc|vcs)\M|\m(?:pra|para) (?:voce|voces|vc|vcs) ?,? (?:temos|tem|consigo|libero)\M|\m(?:exceto|a menos que|a nao ser)\M';
$fn$;
COMMENT ON FUNCTION ml.negacao_duvidosa(text) IS 'O "não" que pode afirmar ("não temos a ISO 27001? temos sim", "não é verdade que não temos"): na dúvida, a conferência lê o texto como se afirmasse (DEC-632, trava 42).';
REVOKE ALL ON FUNCTION ml.negacao_duvidosa(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dias_do_teste_no_texto(p_texto text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- "não temos teste de 30 dias" e "faltam 2 dias de teste" não dão nada. A pergunta, a ironia e o "não é verdade que" não contam como negação,
  -- e depois de uma negação vale também o número solto ("não temos teste de 30 dias, temos de 60").
  WITH a AS (SELECT regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9.,;!?]+', ' ', 'g') AS t),
  b AS (SELECT t, regexp_replace(t, '\m(?:faltam?|restam?|ainda tem|ja (?:usou|usaram|usamos|passaram|foram)) (?:so |apenas )?[1-9] dias (?:gratis|(?:de|do|no) teste)\M', ' ', 'g') AS f FROM a),
  c AS (SELECT f, ml.negacao_duvidosa(t) AS duvida, regexp_replace(f,
      '\mnao (?:temos|tem|existe|ha|oferecemos|fazemos|damos|liberamos|e|eh|(?:da|consigo|conseguimos) (?:(?:pra|para) )?(?:fazer|liberar|dar|oferecer)) (?:um |o |esse |este )?(?:(?:periodo de )?teste (?:gratis |gratuito )?(?:de|por) [0-9]+ dias|[0-9]+ dias (?:gratis|gratuitos|de graca|de teste))\M(?: (?:ainda|hoje|por enquanto|no momento))?(?= ?(?:[.,;!?]|$)| (?:e|mas)\M)'
      '|\m(?:teste (?:gratis |gratuito )?de [0-9]+ dias|[0-9]+ dias (?:gratis|gratuitos|de graca|de teste)) (?:a gente |a empresa )?(?:ainda )?nao (?:temos|tem|existe)(?= ?(?:[.,;!?]|$))', ' ', 'g') AS s FROM b),
  d AS (SELECT CASE WHEN duvida THEN f ELSE s END AS n, s <> f AS nega FROM c)
  SELECT ARRAY(
    SELECT DISTINCT x FROM (
      SELECT COALESCE(m[1], m[2], m[3], m[4]) AS x FROM d, LATERAL regexp_matches(d.n,
        '\m([0-9]+) dias (?:gratis|gratuitos?|de graca|de teste|(?:pra|para) (?:voce |voces |vc |vcs )?testar(?:em)?)\M'
        '|\mteste (?:gratis |gratuito )?(?:(?:e|eh|dura|tem|sao) )?(?:(?:de|por) )?([0-9]+) dias\M'
        '|\mtestar (?:gratis |de graca )?(?:por )?([0-9]+) dias\M'
        '|\mtest(?:e|ar)\M[^.!?;]*\m(?:foi|vai|passou|aumentou|aumentamos|mudou|ficou|subiu|estendi|estendemos|estendido|prorroguei|prorrogamos) (?:[a-z]+ ){0,3}?(?:de [0-9]+ (?:dias )?)?(?:pra|para) ([0-9]+) dias\M(?! uteis)', 'g') m
      UNION ALL
      SELECT m[1] FROM d, LATERAL regexp_matches(d.n, '\m(?:temos|tem|sao|e|eh|de|dura|oferecemos|fazemos|damos|liberamos) (?:so |apenas )?([0-9]{1,3})(?: dias\M| ?[.,;!?]| ?$)', 'g') m WHERE d.nega) y);
$fn$;
COMMENT ON FUNCTION ml.dias_do_teste_no_texto(text) IS 'Os dias que o texto dá de graça: "14 dias grátis", "14 dias de teste", "teste gratuito de 14 dias", "o teste é de 14 dias", "testar por 14 dias" (DEC-632, trava 42). O número por extenso não é lido.';
REVOKE ALL ON FUNCTION ml.dias_do_teste_no_texto(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.isos_no_texto(p_texto text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A negação sai antes da leitura: "não temos ISO 9001 nem ISO 27001", "não é certificada na ISO 27001", "a ISO 27001 a gente não tem". Só ela:
  -- "temos a ISO 27001, não temos pressa" continua afirmando. "ISO 9001 e 14001" são as duas; o "2015" de "ISO 9001:2015" é o ano.
  WITH a AS (SELECT regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9.,;!?]+', ' ', 'g') AS t),
  b AS (SELECT t, CASE WHEN ml.negacao_duvidosa(t) THEN t ELSE regexp_replace(regexp_replace(t,
      '\mnao (?:temos|tem|possuimos|possui|(?:somos|e|eh|estamos|esta) certificad[oa]s?) (?:(?:a|na|pela) )?(?:certificacao (?:na |da )?)?iso ?(?:iec )?[0-9]+(?: 20[0-9]{2}\M)?'
      '(?: ?,? (?:e nem|nem|ou) (?:(?:a|na|pela) )?(?:iso ?)?(?:iec )?[0-9]{4,5}(?: 20[0-9]{2}\M)?)*\M(?: (?:ainda|hoje|por enquanto|no momento))?(?= ?(?:[.,;!?]|$)| (?:e|mas)\M)'
      '|\mnao (?:temos|tem|possuimos|possui) (?:as )?certificacoes iso ?[0-9]+ (?:e|nem|ou) (?:a )?(?:iso ?)?[0-9]{4,5}\M(?: (?:ainda|hoje|por enquanto|no momento))?(?= ?(?:[.,;!?]|$)| (?:e|mas)\M)', ' ', 'g'),
      '(^ ?|[.,;!?] ?|\m(?:e|mas|sobre) )(?:a )?iso ?(?:iec )?[0-9]+(?: 20[0-9]{2})?(?: (?:a gente|a empresa|a equipe|nos|ela))?(?: ainda)? nao (?:temos|tem|possuimos|possui)(?: ainda| hoje| no momento)?(?= ?(?:[.,;!?]|$))', '\1 ', 'g')
      END AS n FROM a)
  SELECT ARRAY(
    SELECT DISTINCT x FROM (
      SELECT q[1] AS x FROM b, LATERAL regexp_matches(b.n, '\miso ?(?:iec )?[0-9]+(?:(?: ?, ?| e | ou | nem )(?:a )?[0-9]{4,5}\M)*', 'g') WITH ORDINALITY s(t, i),
           LATERAL regexp_matches(s.t[1], '([0-9]+)', 'g') q
      UNION ALL
      -- Depois da negação, o número solto: "não temos a ISO 14001, temos a 45001".
      SELECT COALESCE(m[1], m[2]) FROM b, LATERAL regexp_matches(b.n, '\m(?:temos|tem|possuimos|possui|mas|sim|so|e) (?:(?:so|sim) )?(?:(?:a|na) ([0-9]{4,5})\M|([0-9]{4,5})(?= ?(?:[.,;!?]|$)))', 'g') m WHERE b.n <> b.t) y);
$fn$;
COMMENT ON FUNCTION ml.isos_no_texto(text) IS 'Os números das ISO que o texto afirma (DEC-632, trava 42).';
REVOKE ALL ON FUNCTION ml.isos_no_texto(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dias_do_teste_autorizados(p_condicao text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A frase inteira cai se pergunta, promete ver, depende de algo, conta o pedido ou o caso de outro, ou recusa. O resto se olha por trecho, entre
  -- vírgulas: o trecho dá os dias se fala do teste (ou se dá, numa frase que fala do teste) e não nega nem trata de outro assunto.
  WITH f AS (
    SELECT l, f FROM regexp_split_to_table(ml.simplificar(COALESCE(p_condicao, '')), '\n') l,
      LATERAL regexp_split_to_table(regexp_replace(regexp_replace(regexp_replace(l, ',? (?:ta|ok|viu|certo|combinado|beleza|blz) ?\?', '.', 'g'), '\?', ' ?.', 'g'), '\mde [0-9]+ (?:dias )?(?=(?:pra|para) [0-9]+ dias\M)', '', 'g'), '[.;!]+(?: |$)') f
    WHERE l ~ '\m(test(e|es|ar|arem|ando)|gratis|gratuitos?|de graca|sem (pagar|custo|cobrar|taxa))\M'),
  c AS (
    SELECT f.f, c FROM f, LATERAL regexp_split_to_table(f.f, '[,:]+(?: |$)| mas | e (?=se nao gostar)| e (?=(?:(?:voce|voces|vc|vcs) )?so pag)|(?<=pagamento) so comeca | e (?=(?:o|a) (?:pagamento|mensalidade|fatura|boleto|cobranca)\M)') c
    WHERE f.f !~ ('\?|\m(vou|vamos|vai|vao|posso|podemos|deixa eu|preciso|precisamos|tento|tentando) (ver|verificar|pedir|tentar|perguntar|conferir|consultar|pensar)\M|\m(ver|vejo|vemos) se\M|\m(talvez|quem sabe|sera que|infelizmente|impossivel|negad[oa]|recusad[oa])\M'
            '|\m(caso|quando|assim que|so se) (?!quiser|precisar|puder|preferir)|\mquem (fech|contrat|assin|indic|pag)|\m(seria|seriam|poderia|poderiam)\M|\mja (teve|tiveram|usou|usaram)\M|\mse (voce|voces|vc|vcs|a clinica|a equipe|o jean|fechar|fecharem|contratar|contratarem|assinar|assinarem|pagar|pagarem|for|der|conseguir|aprovar|aprovarem|indicar)\M|(^|, ?| e )se (?!nao gostar|quiser|precisar|puder|preferir|achar)'
            '|(?<!\mcomo (?:(?:voce|voces|vc|vcs) )?)\m(pediu|pediram)\M|\m(pede|pedido|(?:queria|queriam|gostaria|gostariam)(?!.*\m(?:liberei|liberamos|consegui|conseguimos|aprovei|aprovamos|dei|demos)\M)|outra|outras|outro|outros|concorrentes?|antes|antigamente)\M|\m(voce|voces|vc|vcs) (quer|querem)\M|^ *(quer|querem)\M')
      AND f.f !~ '(^|, ?)nao *(,|$)|\mnao (da|dou|damos|consigo|conseguimos|posso|podemos|rola|tem como|vai dar|liberei|liberamos|libero|temos|tenho|fazemos|autorizei|aprovei|aprovamos)( mais| isso| agora| hoje)*( (pra |para )?(liberar|dar|fazer|estender|oferecer))? *(,|$)')
  SELECT ARRAY(
    SELECT DISTINCT COALESCE(m[1], m[2], m[3])
    FROM c, LATERAL regexp_matches(c.c, '\m([0-9]{1,3}) dias (?:gratis|gratuitos|de graca|de teste)\M|(?<!\m(?:em|ha|faz|daqui|dentro de|depois de|apos|dos|nos|cada|a cada) )\m([0-9]{1,3}) dias\M(?! (?:uteis|depois|antes|atras|de (?:aviso|antecedencia|garantia|atraso)|(?:pra|para) (?:pagar|cancelar|desistir|responder|decidir)))|\magora sao ([0-9]{1,3}) *$', 'g') m
    WHERE (c.c ~ '\m(test(e|es|ar|arem|ando)|gratis|gratuitos?|de graca|sem (pagar|custo|cobrar|taxa)|agora sao)\M'
           OR c.c ~ '^ *(?:(?:e|agora|ja|entao|ele|isso|consegui|pronto) +)*(?:foi|passou|aumentou|mudou|ficou|subiu|estendi|estendemos) (?:pra|para|por|em) (?:mais )?[0-9]+ dias\M'
           OR (c.f ~ '\m(test(e|es|ar|arem|ando)|gratis|gratuitos?|de graca|sem (pagar|custo|cobrar|taxa))\M' AND c.c ~ '\m(dou|dei|demos|damos|libero|liberei|liberamos|liberou|consegui|conseguimos|aprovei|aprovamos) (?:pra (?:voce|voces) )?(?:mais |uns |os )?[0-9]+ dias\M'))
      AND c.c !~ '\m(nao|nunca|nem|jamais|sem (?:o |um )?teste|era|eram|tinha|tinham)\M'
      AND c.c !~ '\m(setup|implantac|adesao|instalac|prazo|entrega|boleto|(?<!sem )pag(?:a|ar|am|amento|amentos)\M|fatura|respond|treinamento|contrato|mudanca|cancel|desist|garantia|fidelidade|mensalidade)'
  );
$fn$;
COMMENT ON FUNCTION ml.dias_do_teste_autorizados(text) IS 'Os dias de teste que o Jean deu num recado a este contato, do jeito que ele escreveu: "liberamos um teste de 30 dias", "o teste foi de 7 pra 15 dias" (DEC-632, trava 42).';
REVOKE ALL ON FUNCTION ml.dias_do_teste_autorizados(text) FROM PUBLIC;

-- ---------- 2. A conferência de venda ----------
CREATE OR REPLACE FUNCTION ml.condicao_do_jean(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(concat_ws(E'\n',
           (SELECT string_agg(x->>'texto', E'\n') FROM jsonb_array_elements(ml.combinados_com_o_contato(k.id)) x
            WHERE x->>'de' IS DISTINCT FROM 'orientacao'),
           -- A abertura do roteiro que cita um preço (DEC-573) ou os dias do teste (DEC-632) que a marca não publica mais não autoriza nada.
           (SELECT string_agg(ab.t, E'\n' ORDER BY ab.ord) FROM (VALUES (1, ro.abertura_a), (2, ro.abertura_b)) ab(ord, t)
            WHERE ml.precos_em_dia(ab.t, k.id)
              AND ml.dias_do_teste_no_texto(ab.t) <@ ml.dias_do_teste_no_texto(ml.fato_publicado(mi.negocio, 'teste')))), '')
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id LEFT JOIN ml.roteiros ro ON ro.id = mi.roteiro_id
  WHERE k.id = p_contato;
$fn$;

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
  v_dit numeric[] := '{}';
  v_v  numeric;
  -- O que o Jean disse ou autorizou nesta conversa (DEC-345): o combinado, o briefing e o roteiro da missão. Dele, só o
  -- valor em reais ou dito como preço ("fica 249", "faço por 249") vale como preço (com os preços do conhecimento da marca), e só a porcentagem e o "mais de" valem
  -- como fonte de número (com o arquivo do conhecimento): o "30 dias" não vira preço, o "40 profissionais" não vira 40%.
  v_aut  text := ml.texto_autorizado(p_contato);
  v_arq  text := ml.arquivo_do_conhecimento(p_contato);
  v_num  numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'reais'), '{}') || COALESCE(ml.numeros_no_sentido(v_aut, 'preco'), '{}')
                      || ml.precos_do_conhecimento(p_contato);
  v_pct  numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'pct'), '{}') || COALESCE(ml.numeros_no_sentido(v_arq, 'pct'), '{}');
  v_mais numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'mais_de'), '{}') || COALESCE(ml.numeros_no_sentido(v_arq, 'mais_de'), '{}');
  -- Os dias do teste grátis e as certificações que a marca publicou (DEC-632). Sem o fato, nenhum passa.
  v_dias text[]; v_iso text[]; v_cond text;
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
  v_dias := ml.dias_do_teste_no_texto(ml.fato_publicado(mi.negocio, 'teste'));
  v_iso := ml.isos_no_texto(ml.fato_publicado(mi.negocio, 'certificacoes'));
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  -- A condição que o Jean disse ou aprovou a este contato (DEC-345): com o número e o mesmo tipo de condição que ele
  -- usou, a mensagem que repete a condição passa (ml.condicao_autorizada).
  IF ml.condicao_autorizada(v_s, ml.condicao_do_jean(p_contato)) THEN
    NULL;
  ELSIF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  -- O grátis e o "off" fora do teste oficial: "primeiro mês grátis", "3 meses de graça", "50% off", "metade do preço"
  -- (DEC-146). Os dias do teste são os do fato da marca (DEC-632), e os "12 meses pelo preço de 10" são da tabela e passam.
  ELSIF v_s ~ ' (primeiro|1o|1) mes( [a-z]+)? (gratis|de graca)| ([0-9]+|dois|tres|quatro|seis) meses (gratis|de graca)| (sai|fica|e|eh) de graca| isent[oa] | [0-9]+ ?% off | metade do (preco|valor) ' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  -- Cada número de dias do teste, sempre, também na mensagem que repete outra condição do Jean: só o do fato ou o que ele deu a este contato.
  IF NOT 'desconto' = ANY (v_m) THEN
    v_cond := ml.condicao_do_jean(p_contato);
    IF EXISTS (SELECT 1 FROM unnest(ml.dias_do_teste_no_texto(p_texto)) d
               WHERE NOT d = ANY (v_dias) AND NOT d = ANY (ml.dias_do_teste_autorizados(v_cond))) THEN
      v_m := v_m || 'desconto'::text;
    END IF;
  END IF;
  -- Promessa de resultado e número sem fonte, nos dois negócios (DEC-146): "reduz 40% das faltas", "mais de 500 clínicas".
  -- O número que está no conhecimento da marca ou no que o Jean disse tem fonte (DEC-345).
  IF v_s ~ ' (reduz|diminui|aumenta|corta|dobra|triplica|economi)[a-z]*( [a-z]+){0,4} [0-9]+ ?(%|por cento)'
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'pct'), '{}') <@ v_pct THEN v_m := v_m || 'promessa_de_resultado'::text; END IF;
  IF v_s ~ ' mais de [0-9.]+ (clinicas|clientes|casas|projetos|instalacoes|empresas|medicos|usuarios) '
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'mais_de'), '{}') <@ v_mais THEN v_m := v_m || 'numero_sem_fonte'::text; END IF;
  -- Parceria com as marcas de referência e certificação que a marca não publicou (DEC-632).
  IF v_s ~ ' (parceir[oa]s?|parceria|representante|revendedor)( [a-z]+){0,3} (da |do |de )?(tesla|rolls royce|patek|palantir|anduril|spacex|starlink)'
     AND v_s !~ ' nao (somos|e|eh|temos|tem) (parceir|parceria|representante|revendedor|vinculo)' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF NOT ml.isos_no_texto(p_texto) <@ v_iso THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF mi.negocio = 'rxsync' THEN
    -- Os valores escritos como preço: depois de "R$" ou de "12x de", antes de "reais", "por mês" ou "/mês".
    FOR v_n IN SELECT (regexp_matches(v_s, '(?:r\$ ?|12 ?(?:x|vezes) (?:de )?(?:r\$ ?)?)([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g'))[1]
               UNION ALL SELECT (regexp_matches(v_s, '([0-9][0-9.]*(?:,[0-9]{1,2})?) (?:reais|por mes|ao mes|mensais|mes) ', 'g'))[1]
               -- E sem o "R$" (DEC-146): "fica 249", "sai por 199 pra vocês", "o Essencial é 279", "plano de 150", fora
               -- do que é prazo ou quantidade ("por 12 meses", "7 dias", "40 profissionais").
               UNION ALL SELECT x[1] FROM regexp_matches(v_s, ' (?:fica|fica em|sai|sai a|sai por|custa|custa so|por|para|pra voce|pra voces|plano de|essencial e|essencial eh|gestao e|gestao eh|valor e|valor eh|implantacao de|consigo|faco|anual sai) ([0-9]{1,3}(?:[.][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]{2,5}(?:,[0-9]{1,2})?)(?![0-9a-z.,])( [a-z%]+)?', 'g') x
                         WHERE COALESCE(btrim(x[2]), '') !~ '^(meses|mes|dias|dia|horas|hora|profissionais|profissional|pacientes|minutos|x|vezes|anos|ano|clinicas|semanas|%)$' LOOP
      BEGIN v_v := replace(replace(v_n, '.', ''), ',', '.')::numeric; EXCEPTION WHEN others THEN v_v := NULL; END;
      v_dit := v_dit || v_v;
      -- Só o preço que a marca publicou pela API dela (DEC-573) e o valor que o Jean disse ou autorizou nesta conversa (DEC-345).
      -- Sem publicação, nenhum preço da tabela passa.
      IF v_v IS NULL OR NOT v_v = ANY (v_num || ml.precos_publicados(mi.negocio)) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
    -- Com um preço combinado num plano, o valor de tabela daquele plano, sem o combinado ao lado, desdiz o Jean (DEC-567).
    IF NOT 'preco_fora_da_tabela' = ANY (v_m) AND ml.desdiz_o_combinado(v_dit, p_contato) THEN v_m := v_m || 'preco_fora_da_tabela'::text; END IF;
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

-- ---------- 3. A pergunta simples ----------
CREATE OR REPLACE FUNCTION ml.pergunta_simples(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN s = '' OR length(s) > 120 THEN NULL
    WHEN s ~ ('^(e )?((de )?(que|qual|quais)( e| eh| seria)?( o| esse| este)?( seu| nosso| endereco do)? site( e| eh| seria)?( esse| este| isso| de voces| de vcs| da rxsync| da avx| da empresa)?|(me )?(manda|passa|envia)( ai)? o (site|link do site)( de voces| de vcs)?|(voces |vcs )?tem site|site)$') THEN 'site'
    WHEN s ~ '^(e )?(quem (e|eh|seria)( (voce|vc|voces|vcs|que (fala|ta falando|esta falando)))?|quem (fala|ta falando|esta falando)|com quem (eu )?(falo|estou falando|to falando)|(voce|vc|voces|vcs) (e|eh|sao) (de onde|de qual empresa|quem)|de (onde|qual empresa|que empresa)( (voce|vc|voces|vcs))?( (e|eh|sao|fala|falam))?|qual (a )?empresa)$' THEN 'quem_e'
    WHEN s ~ '^(e )?((de )?onde|como|quem) (que )?(foi que )?((voce|vc|voces|vcs) )?(veio|vieram|conseguiu|conseguiram|achou|acharam|pegou|pegaram|arrumou|passou|deu|tem|tirou|te passou)( o| do)?( meu| nosso| esse)? (numero|contato|telefone|whatsapp|zap)( (daqui|da clinica|do consultorio))?$' THEN 'origem'
    WHEN s ~ '^(e )?(o que (e|eh|seria)( (isso|a rxsync|a avx|rxsync|avx))?|do que (se trata|e|eh|seria)( isso)?|(referente|em relacao|sobre|relacionado) (a |ao |o )?(que|q)( (e|eh|se trata|seria))?( isso)?|qual( (e|eh|seria))?( o)? assunto|seria sobre o que|e sobre o que|(isso )?se trata (de|do) que)$' THEN 'o_que_e'
    WHEN s ~ '^(e )?(quanto (custa|e|eh|fica|sai|ta|cobra|cobram|voces cobram|vcs cobram)( por mes| a mensalidade| o plano| o servico| isso)?|qual( (e|eh|seria))?( o| a)? (valor|preco|custo|mensalidade)( (disso|do plano|do servico|mensal|por mes))?|(o )?(valor|preco)( por mes)?|(quais|qual) (os )?(valores|precos|planos))$' THEN 'preco'
    WHEN s ~ '^(e )?((o teste )?(e|eh) (gratis|gratuito|de graca)( mesmo)?|quantos dias (e|sao|de|tem)?( de)?( o)? teste( gratis)?|(tem|voces tem|vcs tem) teste( gratis)?|sao [0-9]{1,3} dias gratis( mesmo)?)$' THEN 'teste'
  END
  FROM (SELECT btrim(regexp_replace(regexp_replace(btrim(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9]+', ' ', 'g')),
                 '^((oi|oie|ola|opa|bom dia|boa tarde|boa noite|tudo bem|desculpa|desculpe|mas|ah|entao|certo|ok|perdao|como assim) )+', ''),
                 '( (por favor|pf|pfv|por gentileza|obrigad[oa]|obg|mesmo|entao|ne|moca|querida))+$', '')) AS s) x;
$fn$;
