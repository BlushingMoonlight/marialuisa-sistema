-- 250_painel_whatsapp.sql — O resumo do painel pelo WhatsApp do Jean (DEC-499; o fluxo aprovado pela DEC-495,
-- docs/fluxo/painel-whatsapp.md, seção 11; travas 70 e 87).
-- Quem usa: o workflow 17 (as ordens do Jean pelo WhatsApp), com a credencial "Banco da Maria Luísa" (o ml_n8n).
-- Pode rodar de novo: sim. ON CONFLICT DO NOTHING, CREATE OR REPLACE e GRANT.
-- Apaga dado: não.
--
-- O que é:
--   1. O touch point geral.painel_whatsapp, construído e desligado (trava 87): só liga pelo "liga geral.painel_whatsapp"
--      e o "pode" do Jean.
--   2. A permissão da porta do painel à credencial do 17: só a execução da ml.painel_numeros(), a mesma leitura da TV,
--      sem tabela nenhuma a mais. A credencial do painel (o ml_painel) continua só no 84 (DEC-298).
--   3. A ml.painel_whatsapp(p_pela_lista): numa leitura só, diz se o resumo sai e devolve os números da TV. Pela lista
--      fixa de frases, a conversa pendente com o Jean (a ordem que espera o "pode", a pergunta com opções dos últimos 15
--      minutos) passa na frente: a mensagem segue para ela, como hoje (seção 3 do fluxo). Desligado, nada dos números
--      sai. A função não grava nada e não devolve texto de conversa, nome nem telefone (trava 70): os números vêm só da
--      ml.painel_numeros(), que já é a porta da TV.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point, construído e desligado ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.painel_whatsapp', NULL, 'o resumo do painel de TV pelo WhatsApp do Jean: só números e tipos, só ao Jean (DEC-495, DEC-499; docs/fluxo/painel-whatsapp.md)', false, true, 98)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. A porta da TV à credencial do 17 ----------
-- O ml_n8n é o dono do esquema e já executa a função; o GRANT deixa a permissão escrita, para o dia em que a porta mudar
-- de dono. Nenhum outro usuário ganha nada (a função continua sem o PUBLIC, sql/245).
GRANT EXECUTE ON FUNCTION ml.painel_numeros() TO ml_n8n;

-- ---------- 3. A leitura do resumo ----------
CREATE OR REPLACE FUNCTION ml.painel_whatsapp(p_pela_lista boolean DEFAULT true)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- A conversa pendente vem antes da lista fixa (seção 3 do fluxo): a ordem que espera o "pode" e a pergunta com opções
  -- que ainda vale. Pela IA, a mensagem já passou pela conversa pendente (o 17 descartou o que esperava).
  IF COALESCE(p_pela_lista, true) AND (ml.ordem_esperando() IS NOT NULL
       OR EXISTS (SELECT 1 FROM ml.perguntas_de_ordem q WHERE q.criada_em > now() - interval '15 minutes')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_pendente');
  END IF;
  -- O touch point, lido direto (trava 87): o "parar tudo" segura o que sai para fora, e isto só vai ao Jean.
  IF NOT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.painel_whatsapp'), false) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'desligado');
  END IF;
  RETURN jsonb_build_object('ok', true, 'numeros', ml.painel_numeros());
END
$fn$;
COMMENT ON FUNCTION ml.painel_whatsapp(boolean) IS 'Workflow 17: o resumo do painel pelo WhatsApp do Jean (DEC-495, DEC-499; travas 70 e 87). Pela lista fixa, a conversa pendente vem antes (conversa_pendente); desligado, nada sai (desligado); ligado, os números da TV, da ml.painel_numeros(), sem gravar nada.';
REVOKE ALL ON FUNCTION ml.painel_whatsapp(boolean) FROM PUBLIC;
