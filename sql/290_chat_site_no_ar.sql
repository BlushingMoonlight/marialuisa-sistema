-- 290_chat_site_no_ar.sql — O chat do site da AVX pronto para o Jean ligar: o site pergunta se a conversa está no ar antes de
-- mostrar o botão, e o avx.chat_site e o avx.mordomo_demo passam a construídos (DEC-541; travas 87, 136 e 137).
-- Quem usa: o 98 (o nó "Ver se está no ar") e o 81 (o "ligar" do Jean).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só o "construído" dos dois touch points, que continuam desligados.
-- O que é:
--   1. ml.chat_site_no_ar: 'ligado', 'desligado' ou 'limite', com as mesmas condições da ml.chat_site_mensagem para uma
--      conversa nova. Só lê: nada grava, nada conta e nada chama a IA.
--   2. Os dois touch points construídos: o "ligar" do Jean deixa de ser recusado. Nada liga aqui.
--   3. A ml.efeito_da_falha (a do sql/274, com uma linha a mais no 98): a falha nessa pergunta é técnica, não deixa ninguém sem resposta.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.chat_site_no_ar(p_endereco_hash text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l jsonb := ml.chat_site_limites(); d ml.chat_site_dia; x jsonb; ia jsonb;
BEGIN
  -- Sem o touch point, sem o conhecimento da AVX ou sem o manual, a Maria não teria como responder.
  IF NOT ml.chat_site_ligado('maria') THEN RETURN 'desligado'; END IF;
  ia := ml.chat_site_ia('maria');
  IF ia->>'conhecimento' IS NULL OR ia->>'manual' IS NULL THEN RETURN 'desligado'; END IF;
  IF COALESCE(p_endereco_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN 'limite'; END IF;
  -- Os limites de uma conversa nova (trava 136) e o dinheiro (trava 62): os mesmos da ml.chat_site_mensagem.
  IF (SELECT count(*) FROM ml.chat_site_conversas
      WHERE endereco_hash = p_endereco_hash AND aberta_em > now() - interval '24 hours') >= (l->>'por_endereco')::int THEN
    RETURN 'limite';
  END IF;
  SELECT * INTO d FROM ml.chat_site_dia WHERE dia = ml.chat_site_hoje();
  x := ml.verba_conta();
  IF COALESCE(d.conversas, 0) >= (l->>'por_dia')::int OR x->>'corta' IS NOT NULL
     OR COALESCE(d.gasto_reais, 0) >= COALESCE((x->>'teto_dia')::numeric, 40) / 2 THEN
    RETURN 'limite';
  END IF;
  RETURN 'ligado';
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_no_ar(text) IS 'Workflow 98: se a conversa do site da AVX está no ar para uma conversa nova deste endereço (ligado, desligado ou limite), para o site só mostrar o botão com o ligado (DEC-541, trava 136). Só lê.';
REVOKE ALL ON FUNCTION ml.chat_site_no_ar(text) FROM PUBLIC;

-- A última versão é a do sql/274; muda só a linha do 98.
CREATE OR REPLACE FUNCTION ml.efeito_da_falha(p_detalhe text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    -- Depois do trabalho feito, em qualquer workflow: o sinal e a devolução do resultado.
    WHEN no IN ('Anotar que rodou bem', 'Devolver o resultado') THEN NULL
    -- Um aviso ao Jean que não saiu.
    WHEN w IN ('20', '21', '22') AND no ~ '^Avisar' THEN 'aviso'
    WHEN w = '20' THEN CASE
      WHEN no IN ('Anotar a mensagem do aparelho', 'Mandar a confirmação (25)', 'Anotar o aviso do dia') THEN NULL
      WHEN no IN ('Responder (21)', 'Ordem do Jean (17)', 'Chamar a IA') THEN 'resposta'
      ELSE 'mensagem' END
    WHEN w = '21' THEN CASE WHEN no = 'Guardar a foto' THEN NULL ELSE 'resposta' END
    -- O envio: até a Evolution responder. Depois disso, a mensagem já saiu ou fica como envio incerto, com o aviso dela.
    WHEN w = '22' THEN CASE
      WHEN no IN ('Escrever de novo', 'Responder de novo (21)') THEN 'resposta'
      WHEN no IN ('Saiu pelo WhatsApp', 'Ler a resposta do envio', 'Marcar enviada', 'Retida na terceira', 'Retida', 'Ficou sem receber',
                  'Ver os envios presos', 'Ver se fiquei fora', 'Fiquei fora', 'Refazer os totais') THEN NULL
      ELSE 'envio' END
    -- A entrada de lead: até o evento ou a ficha ficar gravada.
    WHEN w = '90' THEN CASE WHEN no = 'Responder' THEN NULL ELSE 'lead' END
    WHEN w = '93' THEN CASE
      WHEN no IN ('Quais chats', 'Tem chat', 'Responder o chat (21)') THEN 'resposta'
      WHEN no IN ('Separar os avisos', 'Avisar o Jean', 'Ler as respostas', 'Separar as respostas', 'Avisar o Jean da resposta') THEN 'aviso'
      -- O "Ler as escaladas esperando" já marcou o lembrete no banco (lembrada_em, espera_em): se ele se perde daqui em diante, o das
      -- retidas não volta, e o do dia só amanhã.
      WHEN no IN ('Separar os lembretes', 'Avisar o Jean do lembrete') THEN 'aviso'
      -- Depois de o Jean ser avisado do lead; e a leitura das escaladas, que ao falhar desfaz a marca e volta no minuto seguinte.
      WHEN no IN ('Confirmar os leads avisados', 'Ler as escaladas esperando') THEN NULL
      ELSE 'lead' END
    WHEN w = '95' THEN CASE WHEN no ~ '^(Responder|Recusar)' OR no = 'Parar com alerta (e-mail)' THEN NULL ELSE 'lead' END
    WHEN w = '98' THEN CASE
      WHEN no ~ '^Recusar' OR no IN ('Responder (desligado)', 'Responder (limite)', 'Avisar o teto', 'Avisar o teto do dia (30)',
                                     'O contato falhou', 'Foi falha',
                                     -- O site perguntando se a conversa está no ar (DEC-541): ninguém escreveu nada ainda.
                                     'Ver se está no ar', 'Responder (estado)') THEN NULL
      WHEN no IN ('', 'Webhook (chat do site)', 'Conferir o pedido', 'Qual caminho', 'Registrar a mensagem', 'Como foi a mensagem',
                  'Montar o contato', 'Gravar o contato', 'Parar com alerta (banco)', 'Parar com alerta (contato)') THEN 'lead'
      ELSE 'resposta' END
    -- O 92 (o negócio lê o andamento) e o 94 (a saída, que tenta de novo por 7 dias) não recebem lead nem respondem a ninguém.
  END
  FROM (SELECT substring(COALESCE(p_detalhe, '') FROM '^([0-9]{2}) - ') AS w,
               btrim(replace(COALESCE(substring(p_detalhe FROM '\)(?: [0-9]+ vezes)?,? no nó (.*)$'), ''), '?', '')) AS no) d;
$fn$;
COMMENT ON FUNCTION ml.efeito_da_falha(text) IS 'O que a falha de um workflow pode ter deixado para trás, pelo workflow e pelo nó (DEC-525, trava 158): lead (não chegou), mensagem (não foi recebida), resposta (alguém sem resposta), envio (não saiu), aviso (não chegou ao Jean); vazio: a falha técnica, só no e-mail e no registro técnico.';
REVOKE ALL ON FUNCTION ml.efeito_da_falha(text) FROM PUBLIC;

UPDATE ml.touch_points SET construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo') AND NOT construido;
