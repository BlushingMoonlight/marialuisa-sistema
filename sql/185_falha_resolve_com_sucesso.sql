-- 185_falha_resolve_com_sucesso.sql — A falha só se resolve quando o mesmo workflow roda bem de novo, nunca pelo silêncio.
-- O que é: a DEC-405 (trava 125), que substitui a parte do "resolvida" da DEC-162, como nos monitores de rotina (Sentry
--   Crons, Healthchecks.io, Better Stack): o silêncio não prova nada.
--   - ml.marcar_sucesso(workflow, execução): o "Anotar que rodou bem" no fim do caminho de sucesso soma um sucesso
--     seguido (uma vez por execução) em ml.estado_workflows (chave rodou_bem). Nada de conversa.
--   - ml.registrar_falha: como no sql/065, e zera os sucessos seguidos do workflow que falhou.
--   - ml.vigiar_falhas_e_comandos(): fecha a falha com 3 sucessos seguidos, sem falha no meio (o recovery threshold do
--     Sentry), com o "voltou" uma vez; o "continua" a cada 6 horas só enquanto se repete; sem sucesso, fica calada. A
--     do 30 segue sem aviso e fecha em silêncio depois de 6 horas (DEC-038, DEC-402).
-- Quem usa: o 01 e todos os workflows com o "Anotar que rodou bem" (as exceções no scripts/conferir_n8n.mjs).
-- Pode rodar de novo: sim. CREATE OR REPLACE e o UPDATE das antigas (só as de antes de 14/12/2026).
-- Apaga dado: não (as falhas antigas de workflow que não existe mais só fecham). Os limites têm 5 minutos de folga
--   (5 h 55 min), como no sql/038.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O sinal de sucesso: a rodada do workflow chegou ao fim sem erro. Um comando só (o INSERT ... ON CONFLICT DO UPDATE de
-- uma linha), sem nada da conversa: o valor é "quantos sucessos seguidos|os ids das 3 últimas execuções", e a mesma
-- execução (que pode passar pelo sinal por mais de um caminho, até com outra no meio) conta uma vez.
CREATE OR REPLACE FUNCTION ml.marcar_sucesso(p_workflow smallint, p_execucao text)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.estado_workflows AS e (workflow, chave, valor, atualizado_em)
  VALUES (p_workflow, 'rodou_bem', '1|' || left(regexp_replace(COALESCE(p_execucao, ''), '[^A-Za-z0-9-]', '', 'g'), 40), now())
  ON CONFLICT (workflow, chave) DO UPDATE SET
    valor = CASE
      -- A mesma execução (entre as 3 últimas) não conta de novo: A, B, A soma 2.
      WHEN left(regexp_replace(COALESCE(p_execucao, ''), '[^A-Za-z0-9-]', '', 'g'), 40) <> ''
           AND left(regexp_replace(COALESCE(p_execucao, ''), '[^A-Za-z0-9-]', '', 'g'), 40)
               = ANY (string_to_array(split_part(e.valor, '|', 2), ','))
        THEN e.valor
      ELSE least(COALESCE(NULLIF(substring(e.valor FROM '^([0-9]{1,6})'), '')::int, 0) + 1, 999)::text || '|'
           || array_to_string(ARRAY[left(regexp_replace(COALESCE(p_execucao, ''), '[^A-Za-z0-9-]', '', 'g'), 40)]
                              || (string_to_array(NULLIF(split_part(e.valor, '|', 2), ''), ','))[1:2], ',')
    END,
    atualizado_em = now();
$fn$;
COMMENT ON FUNCTION ml.marcar_sucesso(smallint, text) IS 'O nó "Anotar que rodou bem" (DEC-405, trava 125): soma um sucesso seguido por execução (ml.estado_workflows, chave rodou_bem, "N|ids das 3 últimas execuções"). A falha zera a conta; 3 seguidos fecham a falha aberta.';
REVOKE ALL ON FUNCTION ml.marcar_sucesso(smallint, text) FROM PUBLIC;

-- A falha grava como antes (sql/065) e zera a conta dos sucessos seguidos daquele workflow (o número do começo do nome).
CREATE OR REPLACE FUNCTION ml.registrar_falha(p_workflow_nome text, p_no text, p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := left(COALESCE(NULLIF(trim(p_workflow_nome), ''), '(sem nome)'), 120);
  v_no   text := left(COALESCE(trim(p_no), ''), 120);
  v_tipo text := left(COALESCE(NULLIF(trim(p_tipo), ''), 'Erro'), 200);
  v_id   bigint;
  v_nova boolean;
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no <> '' THEN EXCLUDED.no ELSE ml.falhas.no END
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  IF v_nome ~ '^[0-9]{2} - ' THEN
    UPDATE ml.estado_workflows SET valor = '0|', atualizado_em = now()
    WHERE workflow = substring(v_nome FROM 1 FOR 2)::smallint AND chave = 'rodou_bem';
  END IF;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_falha(text, text, text) IS 'Workflow 01: grava a falha só com onde (o workflow e o último nó que falhou) e o tipo; diz se ela abriu agora (nova) (DEC-234); zera os sucessos seguidos do workflow (DEC-405).';
REVOKE ALL ON FUNCTION ml.registrar_falha(text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Voltou a funcionar só quando o mesmo workflow rodou bem 3 vezes seguidas depois da última falha, sem falha no meio
  -- (DEC-405, como o recovery threshold do Sentry). O número do workflow vem do começo do nome ("NN - Área - Nome").
  -- Uma vez só: a falha fecha no mesmo UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now()
           FROM ml.estado_workflows e
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - '
             AND e.workflow = substring(fa.workflow_nome FROM 1 FOR 2)::smallint AND e.chave = 'rodou_bem'
             AND e.atualizado_em > fa.ultima_em
             AND COALESCE(NULLIF(substring(e.valor FROM '^([0-9]{1,6})'), '')::int, 0) >= 3
           RETURNING fa.workflow_nome, fa.tipo, fa.no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A do próprio 30 nunca avisa (DEC-038; o e-mail da falha nova é do 01, DEC-402): fecha em silêncio, como antes, para
  -- a próxima falha dele voltar a mandar o e-mail.
  UPDATE ml.falhas SET resolvida_em = now()
  WHERE resolvida_em IS NULL AND workflow_nome LIKE '30 - %' AND ultima_em <= now() - interval '5 hours 55 minutes';
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234). A que
  -- não se repete fica aberta e calada até rodar bem (DEC-405).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes'
                      || CASE WHEN f.no <> '' THEN ', no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que voltou a funcionar só pelo "rodou bem" posterior à última falha (DEC-405, trava 125), a que continua (a cada 6 horas, só enquanto se repete; DEC-162, DEC-234) e os comandos demais numa hora (DEC-163).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;

-- As falhas abertas antes desta regra, de workflow que não existe mais (o Toada, os nomes antigos) ou com o nome fora do
-- padrão "NN - Área - Nome", nunca teriam o sinal: fecham em silêncio, uma vez, sem aviso e sem apagar nada (a linha
-- fica, com o resolvida_em). Só as abertas antes de 14/12/2026 (a folga do Merge), para rodar de novo não fechar a de um workflow novo. A
-- lista é a dos workflows do n8n/ em 11/12/2026.
UPDATE ml.falhas SET resolvida_em = now()
WHERE resolvida_em IS NULL AND primeira_em < timestamptz '2026-12-14 00:00:00-03'
  AND (workflow_nome !~ '^[0-9]{2} - ' OR workflow_nome NOT IN (
  '00 - Sistema - Aplicar SQL (GitHub)',
  '01 - Sistema - Falhas',
  '02 - Sistema - Limpeza',
  '03 - Sistema - Publicar manuais (GitHub)',
  '04 - Sistema - Vigiar o número',
  '05 - Sistema - Voltar à IA',
  '06 - Sistema - Perguntar à IA',
  '07 - Sistema - Buscar empresas',
  '08 - Sistema - Pesquisar na internet',
  '09 - Sistema - Ler a agenda',
  '10 - Comandos - Criar missão',
  '11 - Comandos - Aprovar lote',
  '12 - Comandos - Pausar missão',
  '13 - Comandos - Parar tudo',
  '14 - Comandos - Pedir parecer',
  '15 - Comandos - Mudar avisos',
  '16 - Comandos - Números que ela não responde',
  '17 - Comandos - Ordens do Jean (WhatsApp)',
  '18 - Comandos - Leitura do Projeto',
  '19 - Comandos - Mudar janela',
  '20 - Conversas - Receber mensagem',
  '21 - Conversas - Responder',
  '22 - Conversas - Enviar',
  '23 - Conversas - Lembrar',
  '24 - Conversas - Revisar a resposta',
  '25 - Conversas - Falar com a Evolution',
  '30 - Avisos - Avisar o Jean',
  '31 - Avisos - Resumo',
  '40 - Parecer - Montar parecer',
  '41 - Parecer - Vigiar prazos',
  '50 - Secretária - Lembrete',
  '52 - Secretária - Lembrar o Jean',
  '54 - Secretária - Esquecer alguém',
  '55 - Secretária - Mudar a agenda de reunião',
  '60 - CRM - Atualizar o CRM',
  '61 - CRM - Retornos',
  '62 - CRM - Olhar o CRM',
  '70 - Empresa - Pesquisar leads',
  '71 - Empresa - Ler as pesquisas',
  '72 - Empresa - Supervisionar',
  '73 - Empresa - Liberar contato',
  '74 - Empresa - Bora trabalhar',
  '75 - Empresa - Avisar os freios',
  '76 - Empresa - Diretora',
  '77 - Empresa - Decidir o plano',
  '78 - Empresa - Trabalho do dia',
  '79 - Empresa - Trocar modelo',
  '80 - Empresa - Testar o modelo',
  '81 - Empresa - Mudar touch point',
  '82 - Empresa - Trocar o número',
  '83 - Empresa - Analista',
  '84 - Empresa - Painel de TV',
  '85 - Empresa - Melhorias',
  '86 - Empresa - Sondar o mercado',
  '90 - API - Receber eventos',
  '91 - API - Receber conhecimento',
  '92 - API - Consultar leads',
  '93 - API - Trabalhar eventos',
  '94 - API - Avisar a saída',
  '95 - API - Ficha do site da AVX',
  '96 - API - Contar o lead'));
