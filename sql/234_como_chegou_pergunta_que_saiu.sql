-- 234_como_chegou_pergunta_que_saiu.sql — Como a pessoa chegou: a pergunta só conta quando a resposta que a leva foi
-- para a fila, e a visão da consulta livre com o mesmo "ligado" do CRM e dos resumos (DEC-476, muda em parte a DEC-475;
-- trava 135; seção 3.23 do docs/fluxo/negocios.md).
-- O que é: os ajustes do revisor do #295, antes de o Jean ligar o `rxsync.como_chegou` e o `avx.como_chegou`:
--   1. a ml.como_chegou_gravar do sql/233 grava "perguntada" só quando a resposta que leva a pergunta está na fila agora
--      (uma saída deste contato gravada no mesmo comando, depois da mensagem da pessoa, que não seja a resposta fixa).
--      No teto de respostas e na resposta vazia da IA, nada foi para a fila: a pergunta não conta. Na pergunta "é IA?",
--      a ml.sinais_da_resposta troca a resposta pela fixa (sem a pergunta) antes, no mesmo comando do 21: não conta;
--   2. a ml.como_chegou_da_conversa do sql/233, na pergunta que não saiu, não conta a resposta fixa como a que levou a
--      pergunta (a defesa de leitura, para a linha que ficou de antes);
--   3. a visão consulta.como_chegou passa a olhar o mesmo critério da ml.touch_point_ligado (ligado, construído, sem
--      comando pendente, o <marca>.tudo ligado e sem o "parar tudo"), escrito na própria visão: o ml_consulta não chama
--      nada do esquema ml (trava 120). Continua com a security_barrier e as mesmas permissões.
-- Quem usa: o 21 (as funções, na "Ler o contexto" e na "Gravar a resposta") e a "Consultar os dados" do 18 e do 17 (a
--   visão, pelo ml_consulta).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE e GRANT. Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1 e 2. A pergunta só conta com a resposta que a leva na fila ----------
CREATE OR REPLACE FUNCTION ml.como_chegou_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; f ml.fonte_declarada; v_entradas integer; v_ultima bigint; v_pergunta bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.esquecido_em IS NOT NULL OR NOT k.ativo OR k.marca IS NULL OR k.marca NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.como_chegou') THEN RETURN NULL; END IF;
  IF k.papel_negocio IS DISTINCT FROM 2 AND k.papel_negocio IS DISTINCT FROM 3 THEN RETURN NULL; END IF;
  IF k.origem NOT IN ('site', 'pedido_demonstracao', 'procurou_o_jean') THEN RETURN NULL; END IF;
  -- O contato antigo da AVX importado não conversa (DEC-331): o site precisa de uma origem que não seja a importação.
  IF k.origem = 'site' AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id
                                       AND o.evento IS DISTINCT FROM 'contato.importacao') THEN RETURN NULL; END IF;
  SELECT count(*), max(m.id) INTO v_entradas, v_ultima FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada';
  SELECT * INTO f FROM ml.fonte_declarada WHERE contato_id = k.id;
  IF FOUND THEN
    IF f.como = 'perguntou' AND f.fonte IS NULL THEN
      -- A pergunta que não saiu (DEC-475, DEC-476): a pessoa já escreveu depois da resposta que levava a pergunta (a
      -- primeira resposta dela gravada desde a pergunta, fora a resposta fixa, que não leva a pergunta), e nenhuma
      -- resposta dela desde então, antes da última mensagem da pessoa, está na fila ou saiu (a retida por "envio
      -- incerto" conta como saída; a fixa não conta): foi retida, descartada ou ficou sem a IA. Então a pessoa não viu
      -- a pergunta: não vale como perguntada. Sem essa resposta gravada, fica como antes.
      SELECT min(s.id) INTO v_pergunta FROM ml.mensagens s
      WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.tipo <> 'fixa' AND s.criada_em >= f.perguntada_em;
      IF v_pergunta IS NOT NULL AND v_ultima > v_pergunta
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens s
                         WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.tipo <> 'fixa' AND s.id >= v_pergunta AND s.id < v_ultima
                           AND (s.estado IN ('na_fila', 'enviada') OR (s.estado = 'retida' AND s.motivo = 'envio_incerto'))) THEN
        RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', v_entradas >= 2, 'esperando', false,
                                  'nao_saiu', true);
      END IF;
      RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', false, 'esperando', true);
    END IF;
    RETURN NULL;  -- uma vez por pessoa e marca, para sempre
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', v_entradas >= 2, 'esperando', false);
END;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_da_conversa(bigint) IS 'Workflow 21 ("Ler o contexto"): com o <marca>.como_chegou ligado, se a IA anota a fonte dita e se pode perguntar nesta resposta (seção 3.23, DEC-453, trava 135). NULL = nada. nao_saiu: a pergunta gravada não chegou à pessoa; a resposta fixa não conta como a que levou a pergunta (DEC-475, DEC-476).';
REVOKE ALL ON FUNCTION ml.como_chegou_da_conversa(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_chegou_gravar(p_contato bigint, p_mensagem bigint, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  e jsonb; v_fonte text; v_perguntou boolean;
BEGIN
  IF p_mensagem IS NULL OR p_campos IS NULL OR jsonb_typeof(p_campos) <> 'object' THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = p_contato AND m.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_resposta');
  END IF;
  e := ml.como_chegou_da_conversa(p_contato);
  IF e IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  -- A pergunta que não saiu (DEC-475): a linha "perguntada" sai, e esta resposta vale como se ela não tivesse perguntado.
  IF (e->>'nao_saiu')::boolean IS TRUE THEN
    DELETE FROM ml.fonte_declarada WHERE contato_id = p_contato AND como = 'perguntou' AND fonte IS NULL;
  END IF;
  v_fonte := lower(btrim(COALESCE(p_campos->>'fonte', '')));
  IF v_fonte = '' OR v_fonte = 'prospeccao' OR NOT (v_fonte = ANY (ml.como_chegou_chaves())) THEN v_fonte := NULL; END IF;
  v_perguntou := (p_campos->>'perguntou') = 'true';
  IF (e->>'esperando')::boolean THEN
    -- A resposta à pergunta: a chave, ou "sem resposta" (não insiste).
    IF v_fonte IS NOT NULL THEN
      UPDATE ml.fonte_declarada SET fonte = v_fonte, respondida_em = now() WHERE contato_id = p_contato AND fonte IS NULL;
      RETURN jsonb_build_object('ok', true, 'gravou', 'respondeu');
    END IF;
    UPDATE ml.fonte_declarada SET como = 'sem_resposta' WHERE contato_id = p_contato AND fonte IS NULL AND como = 'perguntou';
    RETURN jsonb_build_object('ok', true, 'gravou', 'sem_resposta');
  END IF;
  IF v_fonte IS NOT NULL THEN
    INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em)
    VALUES (p_contato, e->>'marca', v_fonte, 'disse_sozinha', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'disse_sozinha');
  END IF;
  IF v_perguntou AND (e->>'perguntar')::boolean THEN
    -- A pergunta só conta com a resposta que a leva na fila (DEC-476): o 21 grava a resposta (ml.gravar_resposta) e
    -- os sinais dela (ml.sinais_da_resposta, que troca pela fixa) antes, no mesmo comando; por isso a saída é deste
    -- contato, gravada agora (o now() é o da transação), depois da mensagem da pessoa, na fila e não a fixa. O teto de
    -- respostas e a resposta vazia não enfileiram nada; a fixa do "é IA?" não leva a pergunta.
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens s
                   WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.id > p_mensagem AND s.criada_em = now()
                     AND s.estado = 'na_fila' AND s.tipo <> 'fixa') THEN
      RETURN jsonb_build_object('ok', true, 'gravou', 'nada', 'motivo', 'sem_resposta_na_fila');
    END IF;
    INSERT INTO ml.fonte_declarada (contato_id, marca, como, perguntada_em)
    VALUES (p_contato, e->>'marca', 'perguntou', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'perguntada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'gravou', 'nada');
END;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) IS 'Workflow 21 ("Gravar a resposta"): confere de novo pela ml.como_chegou_da_conversa e grava só a chave da lista fechada; a fora da lista não grava; a pergunta que não saiu não conta, e a pergunta só conta com a resposta que a leva na fila, nunca no teto, na resposta vazia nem na fixa do "é IA?" (seção 3.23, DEC-453, DEC-475, DEC-476, trava 135).';
REVOKE ALL ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) FROM PUBLIC;


-- ---------- 3. A visão da consulta livre com o mesmo "ligado" (trava 122) ----------
-- O mesmo critério da ml.touch_point_ligado (sql/074), escrito aqui: a visão lê as tabelas como a dona (ml_n8n), e o
-- ml_consulta não ganha nada no esquema ml (trava 120).
CREATE OR REPLACE VIEW consulta.como_chegou WITH (security_barrier = true) AS
SELECT f.contato_id AS contato,
       f.marca,
       f.fonte,
       f.como,
       f.perguntada_em,
       f.respondida_em
FROM ml.fonte_declarada f
JOIN consulta.contatos k ON k.id = f.contato_id
WHERE EXISTS (SELECT 1 FROM ml.touch_points t
              WHERE t.nome = f.marca || '.como_chegou'
                AND t.ligado AND t.construido AND t.comando IS NULL
                AND NOT COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
                AND (t.marca IS NULL OR t.nome = t.marca || '.tudo'
                     OR COALESCE((SELECT x.ligado FROM ml.touch_points x WHERE x.nome = t.marca || '.tudo'), false)));
COMMENT ON VIEW consulta.como_chegou IS 'Como a pessoa disse que chegou (seção 3.23, DEC-453): por contato e marca, só a chave da lista fechada (google, outro_buscador, chatgpt, claude, gemini, outra_ia, instagram, facebook, youtube, linkedin, tiktok, indicacao, internet, prospeccao, outra, nao_lembra; vazia enquanto não respondeu), o como (perguntou, disse_sozinha, sem_resposta, sem_perguntar) e as horas. Só da marca com o <marca>.como_chegou ligado, pelo mesmo critério do CRM e dos resumos (o <marca>.tudo ligado e sem o "parar tudo", DEC-476); sem o esquecido e o apagado. contato liga com consulta.contatos.id. Nunca a frase nem quem indicou.';

DO $g$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_consulta') THEN
    REVOKE ALL ON consulta.como_chegou FROM PUBLIC;
    GRANT SELECT ON consulta.como_chegou TO ml_consulta;
  END IF;
END
$g$;
