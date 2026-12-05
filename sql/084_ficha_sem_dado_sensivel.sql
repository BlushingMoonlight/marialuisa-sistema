-- 084_ficha_sem_dado_sensivel.sql — Saúde e vida pessoal fora da ficha de passagem e do recado (DEC-270, a lição
-- L-013 do caderno de vendas, trava 90).
--
-- Quem usa: o workflow 21 ("Gravar a resposta", pela ml.gravar_ficha e pela ml.gravar_recado).
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- O que é: a mesma lista de palavras da nota do CRM (ml.nota_sensivel, trava 53) passa a valer para o que a IA anota da
--   conversa: a dor e as objeções da ficha com uma delas não são gravadas (o aviso diz que ficam só na conversa), e o
--   assunto do recado com uma delas vira "um assunto pessoal, que fica só na conversa". O Jean lê a conversa pela
--   "Ler conversa", se precisar. O orçamento, quem decide e o próximo passo não mudam.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ml.gravar_ficha do 052, sem dado sensível na dor e nas objeções.
CREATE OR REPLACE FUNCTION ml.gravar_ficha(p_contato bigint, p_estado text, p_dor text, p_orcamento text,
                                           p_quem_decide text, p_objecoes text, p_proximo_passo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k  ml.contatos;
  mi ml.missoes;
  t  text[];
  v_id bigint;
  v_sd boolean;
  v_so boolean;
BEGIN
  t := ARRAY(SELECT NULLIF(left(btrim(regexp_replace(COALESCE(x, ''), '\s+', ' ', 'g')), 200), '')
             FROM unnest(ARRAY[p_dor, p_orcamento, p_quem_decide, p_objecoes, p_proximo_passo]) WITH ORDINALITY u(x, o) ORDER BY o);
  IF p_contato IS NULL OR p_estado IS DISTINCT FROM 'lead' OR t[5] IS NULL THEN RETURN NULL; END IF;
  -- Saúde e vida pessoal ficam fora da ficha (DEC-270, L-013, trava 90): a dor e as objeções com uma palavra da lista
  -- da trava 53 não são gravadas nem vão no aviso; o Jean lê a conversa, se precisar.
  -- No aviso, o que ficou de fora diz "fica só na conversa", e não "não sei".
  v_sd := ml.nota_sensivel(t[1]);
  v_so := ml.nota_sensivel(t[4]);
  IF v_sd THEN t[1] := NULL; END IF;
  IF v_so THEN t[4] := NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Na prospecção, e na secretária para quem chegou por indicação para a AVX ou o RXSync (DEC-141).
  -- Também no acompanhamento depois da missão (DEC-184).
  IF NOT FOUND OR NOT (mi.papel = 'prospeccao' OR (mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL))
     OR NOT (k.ativo OR ml.acompanhamento_aberto(k.id) IS NOT NULL) OR k.estado = 'saiu' THEN RETURN NULL; END IF;
  -- O horário aceito é a reunião marcada, o fim do acompanhamento dela: daí em diante o passo é do Jean (DEC-184).
  PERFORM ml.marcar_reuniao_pela_ficha(k.id);
  DELETE FROM ml.fichas_passagem WHERE criada_em < now() - interval '6 months';
  SELECT id INTO v_id FROM ml.fichas_passagem WHERE contato_id = k.id AND criada_em > now() - interval '24 hours' ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    -- O mesmo próximo passo: atualiza em silêncio. Outro horário: o Jean precisa saber, e o aviso vai de novo.
    IF (SELECT lower(proximo_passo) FROM ml.fichas_passagem WHERE id = v_id) = lower(t[5]) THEN
      UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
        quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes) WHERE id = v_id;
      RETURN NULL;
    END IF;
    UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
      quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes), proximo_passo = t[5] WHERE id = v_id;
    SELECT ARRAY[f.dor, f.orcamento, f.quem_decide, f.objecoes, t[5]] INTO t FROM ml.fichas_passagem f WHERE f.id = v_id;
    RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
      'o horário mudou. A dor, ' || COALESCE(t[1], CASE WHEN v_sd THEN 'fica só na conversa' ELSE 'não sei' END) || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
      || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], CASE WHEN v_so THEN 'ficam só na conversa' ELSE 'nenhuma' END) || '. O próximo passo, ' || t[5]);
  END IF;
  INSERT INTO ml.fichas_passagem (missao_id, contato_id, dor, orcamento, quem_decide, objecoes, proximo_passo)
  VALUES (mi.id, k.id, t[1], t[2], t[3], t[4], t[5]);
  RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
    'a dor, ' || COALESCE(t[1], CASE WHEN v_sd THEN 'fica só na conversa' ELSE 'não sei' END) || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
    || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], CASE WHEN v_so THEN 'ficam só na conversa' ELSE 'nenhuma' END) || '. O próximo passo, ' || t[5]);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) IS 'Workflow 21: a ficha de passagem quando o lead aceita um horário (na prospecção, na indicação e no acompanhamento), com a reunião marcada no CRM (DEC-137, DEC-141, DEC-184); a dor e as objeções com dado de saúde ou de vida pessoal não são gravadas (DEC-270, trava 90).';
REVOKE ALL ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) FROM PUBLIC;

-- A ml.gravar_recado do 013, sem dado sensível no assunto.
CREATE OR REPLACE FUNCTION ml.gravar_recado(p_contato bigint, p_nome text, p_assunto text, p_urgente text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k  ml.contatos;
  mi ml.missoes;
  v_assunto text := NULLIF(left(btrim(regexp_replace(COALESCE(p_assunto, ''), '\s+', ' ', 'g')), 200), '');
  v_nome    text := NULLIF(left(btrim(regexp_replace(COALESCE(p_nome, ''), '\s+', ' ', 'g')), 80), '');
  v_urg     boolean := lower(btrim(COALESCE(p_urgente, ''))) IN ('true', 'sim');
  v_sens    boolean;
BEGIN
  IF p_contato IS NULL OR v_assunto IS NULL THEN RETURN NULL; END IF;
  -- Saúde e vida pessoal ficam fora do recado gravado (DEC-270, L-013, trava 90): o assunto com uma palavra da lista
  -- da trava 53 vira só "um assunto pessoal", e o Jean lê a conversa para saber o resto.
  -- Dois recados pessoais diferentes ficam com o mesmo texto: a regra do "mesmo assunto em 24 horas" não vale para eles,
  -- e o segundo também avisa o Jean.
  v_sens := ml.nota_sensivel(v_assunto);
  IF v_sens THEN v_assunto := 'um assunto pessoal, que fica só na conversa'; END IF;
  -- O mesmo assunto do último recado do contato, nas últimas 24 horas (a IA repetiu o que já anotou): nada de novo,
  -- a não ser que ele tenha virado urgente.
  IF NOT v_sens AND EXISTS (SELECT 1 FROM (SELECT * FROM ml.recados r WHERE r.contato_id = p_contato ORDER BY r.id DESC LIMIT 1) u
             WHERE lower(u.assunto) = lower(v_assunto) AND u.criado_em > now() - interval '24 hours' AND (u.urgente OR NOT v_urg)) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR mi.papel <> 'secretaria' OR mi.estado <> 'em_andamento' OR NOT k.ativo THEN RETURN NULL; END IF;
  -- O mesmo contato, há menos de 30 minutos: atualiza o recado em vez de avisar de novo; só avisa outra vez se ele
  -- virou urgente.
  IF EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = k.id AND r.criado_em > now() - interval '30 minutes') THEN
    IF v_urg AND NOT (SELECT urgente FROM ml.recados WHERE id = (SELECT max(id) FROM ml.recados WHERE contato_id = k.id)) THEN
      UPDATE ml.recados SET assunto = v_assunto, nome = COALESCE(v_nome, nome), urgente = true
      WHERE id = (SELECT max(id) FROM ml.recados WHERE contato_id = k.id);
      RETURN jsonb_build_object('aviso', 'recado_urgente', 'missao_id', mi.id, 'detalhe', COALESCE(v_nome, k.nome, 'uma pessoa que não disse o nome') || ', ' || v_assunto);
    END IF;
    UPDATE ml.recados SET assunto = v_assunto, nome = COALESCE(v_nome, nome)
    WHERE id = (SELECT max(id) FROM ml.recados WHERE contato_id = k.id);
    RETURN NULL;
  END IF;
  INSERT INTO ml.recados (missao_id, contato_id, nome, assunto, urgente) VALUES (mi.id, k.id, v_nome, v_assunto, v_urg);
  RETURN jsonb_build_object('aviso', CASE WHEN v_urg THEN 'recado_urgente' ELSE 'recado' END, 'missao_id', mi.id,
                            'detalhe', COALESCE(v_nome, k.nome, 'uma pessoa que não disse o nome') || ', ' || v_assunto);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_recado(bigint, text, text, text) IS 'Workflow 21: grava o recado da secretária (o nome, o assunto até 200 letras, a urgência) e diz o aviso, um por contato a cada 30 minutos (DEC-103, DEC-110); o assunto com dado de saúde ou de vida pessoal vira "um assunto pessoal" (DEC-270, trava 90).';
REVOKE ALL ON FUNCTION ml.gravar_recado(bigint, text, text, text) FROM PUBLIC;
