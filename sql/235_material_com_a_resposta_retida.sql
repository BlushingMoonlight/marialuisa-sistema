-- 235_material_com_a_resposta_retida.sql — O material acompanha a resposta retida pelo compromisso e sai junto quando o
-- Jean solta a resposta; nunca com a fixa do "é IA?" (DEC-479; trava 57; seção 3 do docs/fluxo/mecanismos.md).
-- O que é: no "Gravar a resposta" do 21, os sinais rodam antes do material (DEC-477). Quando o sinal "compromisso" retém
--   a resposta, a ml.enfileirar_material só procurava a resposta "na_fila" e não punha nada: o material que a IA marcou
--   se perdia, e o "pode" do Jean soltava só o texto. Agora, com a resposta retida pelo compromisso, o material entra
--   retido com ela (a parte seguinte, motivo "compromisso"), e a ml.soltar_mensagem, que solta a cabeça e as partes,
--   solta os dois juntos. Se a conversa andou, os dois viram "substituída" juntos, como antes. Uma resposta nova que
--   leva o mesmo material (o 05 ou o 22 respondendo de novo) torna "substituída" a cópia retida da anterior: nunca dois
--   materiais iguais na fila. A fixa do "é IA?" (tipo
--   "fixa") continua sem material: a função só aceita a resposta de tipo "texto".
-- Quem usa: o 21 (o "Gravar a resposta"); a soltura é a de sempre, pelo 17 (ml.soltar_mensagem).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE. Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.enfileirar_material(p_contato bigint, p_material bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; ma ml.materiais; v_ultima ml.mensagens; v_id bigint; v_retida boolean;
BEGIN
  IF p_material IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO ma FROM ml.materiais WHERE id = p_material;
  IF k.id IS NULL OR ma.id IS NULL THEN RETURN NULL; END IF;
  -- O material que ficou na fila sem a resposta dele (trocada, retida, descartada) sai antes da conferência.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'parte_sem_a_anterior'
  WHERE x.numero_hmac = k.numero_hmac AND x.tipo = 'material' AND x.estado = 'na_fila' AND x.enviando_em IS NULL
    AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado IN ('descartada', 'retida'));
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.materiais_da_conversa(k.id)) e
                 WHERE (e->>'material_id')::bigint = ma.id) THEN
    RETURN NULL;
  END IF;
  -- A resposta que acabou de entrar (a última parte dela): na fila, ou retida pelo sinal "compromisso" (DEC-479). Só a
  -- de tipo "texto": a fixa do "é IA?" nunca leva material.
  SELECT * INTO v_ultima FROM ml.mensagens
  WHERE contato_id = k.id AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
    AND (estado = 'na_fila' OR (estado = 'retida' AND motivo = 'compromisso'))
    AND criada_em >= now() - interval '1 minute'
  ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_retida := v_ultima.estado = 'retida';
  -- Uma cópia só: o mesmo material que ficou retido com uma resposta anterior (o 05 ao retomar ou o 22 ao reescrever
  -- responderam de novo, sem mensagem nova da pessoa) vira "substituída", e o "pode" à resposta antiga não o solta outra
  -- vez. Vai só com esta resposta.
  UPDATE ml.mensagens x SET estado = 'descartada', motivo = 'substituida'
  WHERE x.numero_hmac = k.numero_hmac AND x.material_id = ma.id AND x.tipo = 'material'
    AND x.estado = 'retida' AND x.motivo = 'compromisso';
  -- Herda a marca da resposta: a resposta a quem voltou depois da missão sai com ela encerrada, e o material também.
  -- Com a resposta retida, o material fica retido com ela e só sai quando o Jean soltar a resposta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo, parte_de, material_id, depois_da_missao)
  VALUES (k.id, k.numero_hmac, 'saida', ma.nome, 'material', CASE WHEN v_retida THEN 'retida' ELSE 'na_fila' END,
          CASE WHEN v_retida THEN 'compromisso' END, COALESCE(v_ultima.parte_de, v_ultima.id), ma.id,
          v_ultima.depois_da_missao)
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_material(bigint, bigint) IS 'Workflow 21: põe o material marcado pela IA como a parte seguinte da resposta, se ele estiver na lista daquela pessoa (DEC-199, trava 57); com a resposta retida pelo compromisso, o material fica retido com ela e sai quando o Jean a soltar; nunca com a fixa do "é IA?" (DEC-479).';
REVOKE ALL ON FUNCTION ml.enfileirar_material(bigint, bigint) FROM PUBLIC;
