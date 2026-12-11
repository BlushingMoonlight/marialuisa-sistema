-- 182_chat_do_suporte.sql — O chat que vem do "Fale com o suporte" do site do RXSync é suporte, não venda (DEC-399).
--
-- O que é: o "Fale com o suporte" da página de teste da clínica cliente abre o chat do site (o ?suporte=1), e o RXSync
--   manda o chat.iniciado com a origem.canal "suporte" no lugar de "chat" (rxsync-sistema, o sql/188 e o workflow 45).
--   O 93 já guarda o canal na ml.origens_do_contato (sql/146), sem mudança. Este arquivo faz a Maria ler esse canal:
--   1. ml.chat_de_suporte: o último chat.iniciado do RXSync daquele contato veio do suporte?
--   2. ml.contexto_da_retomada (a do 094): na vez do chat do suporte, o manual de clientes e o do negócio (como o caso
--      da clínica cliente, DEC-266), no lugar do de vendas, e a marca "suporte" na vez, para o 21.
--   3. ml.conhecimento_da_conversa (a do 081): na conversa que segue, o manual de clientes também. Ali, o "precisa do
--      Jean" já vira a pergunta ao Jean (ml.aviso_de_negocio, DEC-259), sem mudança.
--   Nada mais muda: o papel 2, a marca, o touch point rxsync.chat, o pedido do titular (trava 95) e a trava 82.
-- Quem usa: o 21 (ml.contexto_da_retomada no modo "retomada" e ml.conhecimento_da_conversa na conversa).
-- Pode rodar de novo: sim (só CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 1. O chat do suporte: o último chat.iniciado do RXSync do contato chegou com o canal "suporte".
CREATE OR REPLACE FUNCTION ml.chat_de_suporte(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT o.canal = 'suporte' FROM ml.origens_do_contato o
                   WHERE o.contato_id = p_contato AND o.marca = 'rxsync' AND o.evento = 'chat.iniciado'
                   ORDER BY o.em DESC, o.id DESC LIMIT 1), false);
$fn$;
COMMENT ON FUNCTION ml.chat_de_suporte(bigint) IS 'O 21 (pela ml.contexto_da_retomada e pela ml.conhecimento_da_conversa): true quando o último chat.iniciado do RXSync do contato veio do "Fale com o suporte" (a origem.canal "suporte", DEC-399): uma clínica cliente pedindo suporte, atendida com o manual de clientes.';
REVOKE ALL ON FUNCTION ml.chat_de_suporte(bigint) FROM PUBLIC;

-- 2. A vez do chat (a do 094), com o chat do suporte.
CREATE OR REPLACE FUNCTION ml.contexto_da_retomada(p_retomada bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text;
BEGIN
  IF NOT ml.retomada_vale(p_retomada) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  -- O caso da clínica cliente: o manual de clientes e o do negócio, sem o de prospecção nem o de vendas (DEC-266).
  -- O chat que veio do "Fale com o suporte" (DEC-399): a clínica cliente pedindo suporte, com o manual de clientes.
  IF ml.caso_de_cliente(r.gatilho) OR (r.gatilho = 'chat.iniciado' AND ml.chat_de_suporte(k.id)) THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- A ficha da AVX (concierge, DEC-267): o de vendas e o do negócio, sem o de prospecção (a pessoa pediu o contato).
  -- As boas-vindas do RXSync (DEC-276): o manual de clientes e o do negócio (a pessoa acabou de virar cliente).
  ELSIF r.marca = 'rxsync' AND r.gatilho = 'ficha.concluida' THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- As entradas do RXSync, como a ficha da AVX: a pessoa pediu o contato, sem o manual de prospecção (DEC-276).
  ELSIF (r.marca = 'avx' AND r.gatilho = 'formulario.enviado') OR r.marca = 'rxsync' THEN
    v_manual := COALESCE(ml.ler_manual('vendas'), '') || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  ELSE
    v_manual := COALESCE(ml.ler_manual('prospeccao'), '') || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  END IF;
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  RETURN jsonb_build_object('ok', true, 'retomada_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', r.marca,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', false,
    'retomada', jsonb_build_object('numero', r.passo, 'ultimo', r.passo >= ml.vezes_do_caso(r.marca, r.gatilho), 'gatilho', r.gatilho,
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = r.marca), 'quando', ml.horario_falado(r.evento_em),
      'cliente', ml.caso_de_cliente(r.gatilho), 'detalhe', r.detalhe - 'duvida',
      'concierge', r.marca = 'avx' AND r.gatilho = 'formulario.enviado',
      -- As entradas do site do RXSync e as boas-vindas (DEC-276).
      'entrada', r.marca = 'rxsync' AND r.gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido'),
      -- O chat do site do RXSync (DEC-284): a dúvida (texto de terceiro, que o 21 põe no bloco marcado) e o atraso (a
      -- resposta sai mais de 10 minutos depois de a pessoa perguntar: a fila do RXSync tenta até 7 dias).
      'chat', r.gatilho = 'chat.iniciado',
      -- O chat do suporte (DEC-399): quem escreve é uma clínica cliente pedindo suporte, não um lead.
      'suporte', r.gatilho = 'chat.iniciado' AND ml.chat_de_suporte(k.id),
      'duvida', CASE WHEN r.gatilho = 'chat.iniciado' THEN COALESCE(r.detalhe->>'duvida', '') END,
      'atrasado', r.gatilho = 'chat.iniciado' AND r.evento_em < now() - interval '10 minutes',
      -- A indicação no check-in do 30º dia só com o programa no ar (o rxsync.indicacao, seção 7.14).
      'indicacao', ml.touch_point_ligado(r.marca || '.indicacao')),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao)),
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, 'saiu', true)
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado = 'enviada')
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

COMMENT ON FUNCTION ml.contexto_da_retomada(bigint) IS 'Workflow 21, no modo "retomada": o manual, o briefing, a conversa (texto de terceiro) e a vez (o número, se é a última, o gatilho e quando); no caso da clínica cliente, o manual de clientes e os campos fixos do evento; na ficha da AVX, o concierge; nas entradas do RXSync e nas boas-vindas, a entrada (DEC-276); no chat do site, a dúvida e o atraso (DEC-284); no chat do suporte, o manual de clientes (DEC-399); nada, se a vez já não vale (DEC-260, DEC-266, DEC-267).';
REVOKE ALL ON FUNCTION ml.contexto_da_retomada(bigint) FROM PUBLIC;

-- 3. O conhecimento da conversa (a do 081), com o chat do suporte.
CREATE OR REPLACE FUNCTION ml.conhecimento_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_txt text; v_manual text; p record; v_ini integer; v_resto text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.papel_negocio NOT IN (2, 3, 4) OR k.marca IN ('jean') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.conhecimento') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = k.marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_txt := E'\n' || c.arquivo;
  -- Sem a seção dos modelos de mensagem (até a próxima "## " ou o fim).
  v_ini := strpos(v_txt, E'\n## Os modelos de mensagem');
  IF v_ini > 0 THEN
    v_resto := substr(v_txt, v_ini + 1);
    v_txt := left(v_txt, v_ini - 1) || COALESCE(substr(v_resto, NULLIF(strpos(v_resto, E'\n## '), 0)), '');
  END IF;
  -- O preço da tabela no lugar de cada marcador (o 91 já recusou marcador sem preço).
  FOR p IN SELECT x.key, x.value FROM jsonb_each(c.precos) x LOOP
    v_txt := replace(v_txt, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  -- Nos papéis 2 e 3, o manual é o do negócio, com o de vendas; o da missão (a prospecção) não vai.
  -- Com a clínica cliente (DEC-266) e com quem chegou pelo chat do suporte (DEC-399), o manual de clientes no lugar do de vendas.
  IF k.papel_negocio IN (2, 3) THEN
    v_manual := ml.ler_manual('negocio_' || k.marca);
    IF v_manual IS NOT NULL THEN
      v_manual := v_manual || COALESCE(E'\n\n' || CASE WHEN k.origem = 'cliente' OR ml.chat_de_suporte(k.id) THEN ml.ler_manual('clientes_' || k.marca)
                                                      ELSE ml.ler_manual('vendas') END, '');
    END IF;
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'nome', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
    'papel', k.papel_negocio, 'commit', c.commit_git, 'texto', btrim(v_txt, E'\n'), 'manual', v_manual);
END
$fn$;
COMMENT ON FUNCTION ml.conhecimento_da_conversa(bigint) IS 'Workflow 21: o conhecimento oficial da marca do contato (os preços da tabela no lugar dos marcadores, sem os modelos de mensagem) e, nos papéis 2 e 3, o manual do negócio com o de vendas ou, com a clínica cliente e com quem chegou pelo chat do suporte (DEC-399), o de clientes; nada com o <marca>.conhecimento desligado, sem arquivo ou no papel 1 (travas 82 e 87, DEC-258, DEC-266).';
REVOKE ALL ON FUNCTION ml.conhecimento_da_conversa(bigint) FROM PUBLIC;
