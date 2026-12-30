-- 355_numeros_e_nomes_dos_ajustes.sql
-- O que é: os cinco workflows que levavam o nome da empresa de agentes ganham a área e o número certos (DEC-617): o 73 vira o
--   26 - Conversas - Liberar contato; o 81, o 70 - Ajustes - Mudar touch point; o 82, o 71 - Ajustes - Trocar o número; o 79, o
--   72 - Ajustes - Trocar modelo; e o 80, o 73 - Ajustes - Testar o modelo. O id de cada um fica o mesmo.
--   1. A falha, o alarme e o registro técnico abertos de um deles passam ao nome novo: o sucesso conta pelo número do workflow
--      (ml.marcar_sucesso), e com o nome velho ela não fecharia, ou fecharia pelo sucesso de outro.
--   2. Os comentários das funções e das colunas dizem o número novo. A ml.pedir_mudar_touch_point é a mesma, com o
--      número novo no comentário do código.
-- Quem usa: o 01 (as falhas) e quem lê o banco.
-- Pode rodar de novo: a segunda vez não acha nenhum nome velho.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que está aberto com o nome velho ----------
DO $do$
DECLARE velho text; novo text;
BEGIN
  FOR velho, novo IN VALUES ('73 - Empresa - Liberar contato', '26 - Conversas - Liberar contato'),
      ('81 - Empresa - Mudar touch point', '70 - Ajustes - Mudar touch point'), ('82 - Empresa - Trocar o número', '71 - Ajustes - Trocar o número'),
      ('79 - Empresa - Trocar modelo', '72 - Ajustes - Trocar modelo'), ('80 - Empresa - Testar o modelo', '73 - Ajustes - Testar o modelo') LOOP
    UPDATE ml.falhas SET workflow_nome = novo WHERE workflow_nome = velho AND resolvida_em IS NULL;
    UPDATE ml.alarmes SET chave = replace(chave, velho, novo) WHERE strpos(chave, velho) > 0 AND voltou_em IS NULL;
    UPDATE ml.registro_tecnico SET chave = replace(chave, velho, novo) WHERE strpos(chave, velho) > 0 AND resolvido_em IS NULL;
  END LOOP;
END
$do$;

-- ---------- 2. O ensaio do touch point pelo WhatsApp ----------
CREATE OR REPLACE FUNCTION ml.pedir_mudar_touch_point(p_acao text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; g jsonb; v_nome text := lower(btrim(COALESCE(p_nome, ''))); v_acao text := CASE lower(COALESCE(p_acao, '')) WHEN 'liga' THEN 'ligar' WHEN 'desliga' THEN 'desligar' ELSE lower(COALESCE(p_acao, '')) END;
BEGIN
  IF v_acao NOT IN ('ligar', 'desligar') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'acao_invalida'); END IF;
  -- O ensaio: a mesma função do 70, desfeita logo depois (a variável guarda o resultado).
  BEGIN
    r := ml.mudar_touch_point(jsonb_build_object('acao', v_acao, 'nome', v_nome));
    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', COALESCE(r->>'motivo', 'nao_deu'), 'comando', r->>'comando', 'nome', v_nome);
  END IF;
  g := ml.registrar_ordem_direta(v_acao || '_touch_point', jsonb_build_object('nome', v_nome), v_acao || ' ' || v_nome, 'whatsapp');
  IF COALESCE((g->>'direta')::boolean, false) THEN
    PERFORM ml.descartar_pendentes();
    r := ml.mudar_touch_point(jsonb_build_object('acao', v_acao, 'nome', v_nome));
    RETURN r || jsonb_build_object('direta', true, 'acao', v_acao, 'nome', v_nome, 'o_que', (SELECT t.o_que FROM ml.touch_points t WHERE t.nome = v_nome),
                                   'desfazivel', COALESCE((ml.desfazer_ultima_ordem()->>'ok')::boolean, false));
  END IF;
  RETURN ml.criar_ordem_pendente('mudar_touch_point', jsonb_build_object('acao', v_acao, 'nome', v_nome))
    || jsonb_build_object('acao', v_acao, 'nome', v_nome, 'o_que', (SELECT t.o_que FROM ml.touch_points t WHERE t.nome = v_nome),
                          'limite', g->>'motivo' = 'limite');
END
$fn$;

-- ---------- 3. Os comentários ----------
COMMENT ON FUNCTION ml.escalada_fechada(bigint) IS 'O que o Jean ouve da escalada fechada (DEC-430, DEC-431), igual pelo WhatsApp (o 17) e pelo Projeto (o 26): o número, o porquê gravado, quando (o dia e a hora), se o contato continua pausado (desde a DEC-432, a missão encerrada tira a pausa ao fechar; o pausado só aparece se outra escalada pausou o contato depois) e se a conversa está segurada pelo Projeto.';
COMMENT ON FUNCTION ml.escaladas_esperando() IS 'Workflow 26 ("ver"): as escaladas que esperam o Jean, sem texto de terceiro (DEC-241).';
COMMENT ON FUNCTION ml.fechar_troca(bigint,jsonb,text) IS 'Workflow 73: a tabela de modelos muda só com todos os casos do conjunto lido no começo do teste presentes e certos, e nunca no "só testar" (DEC-303); senão, fica o anterior, com o motivo quando a IA não respondeu ou a reserva respondeu (DEC-205, DEC-244, trava 63).';
COMMENT ON FUNCTION ml.liberar_contato(bigint,text) IS 'O 13º comando, "liberar contato" (o 26; DEC-227, DEC-241): tira da pausa só aquele contato e guarda a orientação do Jean para a Maria, uma vez; na pergunta e na resposta retida, tira da fila a resposta dela que não saiu e guarda o "pra todos" para o PR (DEC-259, travas 74 e 77); fora do suporte, a resposta do Jean vai à fila como ele escreveu, sem a IA (DEC-421, trava 127), com o e-mail e o telefone do próprio contato e sem palavra cortada (DEC-457); a orientação para a IA continua sem contato (trava 81); a escalada fechada volta com o motivo "fechada", como no WhatsApp (DEC-431).';
COMMENT ON FUNCTION ml.mudar_touch_point(jsonb) IS 'Workflow 70, o comando "mudar um touch point" (ADR 0014, DEC-256): ver o painel, ligar ou desligar; o de antes do plano muda pelo comando dele, o que não foi construído não liga (trava 87), e o geral.lead_novo não desliga (DEC-272, trava 91).';
COMMENT ON FUNCTION ml.painel_touch_points() IS 'O painel de comando do Jean (seção 5 do plano, DEC-256): cada touch point com o estado (o geral.lead_novo, sempre ligado, DEC-272; o que saiu, "saiu", DEC-368) e os eventos dos últimos 7 dias por marca e estado, só números; a medição do aviso de IA saiu (DEC-347). Lido pela "Ler estado" e pelo "ver" do 70.';
COMMENT ON FUNCTION ml.responder_retida(bigint,text) IS 'O 26 (DEC-470, trava 142): a informação do Jean na resposta retida vai à Maria como orientação; ela escreve do jeito dela, e a resposta passa de novo pela Revisora e pelo 22.';
COMMENT ON FUNCTION ml.resposta_oficial_da_escalada(bigint) IS 'Workflow 26: a resposta "pra todos" que acabou de ser guardada, com o motivo de segurar (só o tipo); vazio com o geral.respostas_oficiais desligado (DEC-507).';
COMMENT ON FUNCTION ml.soltar_resposta_retida(bigint) IS 'O 26 (DEC-470, trava 142): a última resposta retida pela Revisora vai à fila como a Maria escreveu, depois do "pode"; o 22 confere a saída de sempre e segura o que não passa.';
COMMENT ON FUNCTION ml.troca_para_testar() IS 'Workflow 73: a troca pedida, com o conjunto de testes publicado, o manual do papel e, na Revisora, as regras do juiz (DEC-244, trava 63).';
COMMENT ON FUNCTION ml.trocar_modelo(jsonb) IS 'Workflow 72: o "trocar modelo" (DEC-205, DEC-244) e o "só testar" (DEC-303, o modelo de hoje, sem trocar): anota o pedido conferido; quem muda a tabela é a ml.fechar_troca, depois de o papel passar no conjunto de testes (trava 63). Nunca manda mensagem.';
COMMENT ON FUNCTION ml.trocas_a_avisar() IS 'Workflow 73: o resultado das trocas que o Jean ainda não sabe, só com o papel, o estado e os números, e "teste" no fim quando foi só um teste (DEC-244, DEC-303).';
COMMENT ON FUNCTION ml.vez_do_suporte_do_contato(bigint) IS 'Workflow 26: depois do "libera a escalada" sem mensagem da pessoa, a vez do chat do suporte para o 21 responder no modo "retomada" com a resposta do Jean (DEC-400); nada fora disso.';
COMMENT ON COLUMN ml.trocas_modelo.estado IS 'pedida (espera o 73), testando, passou (a tabela mudou) ou falhou (ficou o anterior).';
COMMENT ON COLUMN ml.trocas_modelo.testada_em IS 'Quando o 73 começou a rodar os casos.';
