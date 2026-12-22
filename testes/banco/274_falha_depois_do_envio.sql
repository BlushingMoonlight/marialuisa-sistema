-- Teste: a falha depois de a Evolution aceitar nunca manda de novo nem deixa a mensagem sem registro; o canal da falha vai pelo
-- que ela deixou para trás; e o aviso da pergunta só conta o que saiu (sql/274, DEC-525, trava 158). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; e bigint; x bigint; t text; d text; h text := encode(sha256('falha274'::bytea), 'hex'); linha record;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Fornecedor teste','numero','11 98765-0741','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  e := (ml.receber_mensagem(h, h, false, 'Bom dia, qual o prazo?', 'texto', '{}')->>'mensagem_id')::bigint;
  x := (ml.gravar_resposta(e, k, 'O prazo é de 10 dias.', NULL, NULL, NULL, 'respondeu')->>'na_fila')::bigint;

  -- ---------- 1. Em cada ponto em que o 22 pode parar depois de reservar ----------
  -- O 22 parou antes de anotar (a execução caiu, o banco piscou): em nenhuma rodada seguinte a mensagem volta a sair.
  ASSERT ml.reservar_envio(x), 'não reservou';
  FOR n IN 0..6 LOOP
    UPDATE ml.mensagens SET enviando_em = now() - make_interval(mins => n) WHERE id = x AND estado = 'na_fila';
    PERFORM ml.envios_presos();
    ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}') f WHERE f.mensagem_id = x AND f.acao = 'enviar') AND NOT ml.reservar_envio(x), 'saiu de novo com ' || n || ' minutos';
  END LOOP;
  -- E não fica sem registro: vira envio incerto, que avisa o Jean.
  ASSERT (SELECT estado = 'retida' AND motivo = 'envio_incerto' FROM ml.mensagens WHERE id = x), 'ficou sem registro';
  -- O 25 parou no meio, sem dizer se a Evolution aceitou, também na primeira tentativa.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentativas = 1, tentou_em = NULL, enviando_em = NULL WHERE id = x;
  ASSERT ml.reservar_envio(x), 'não reservou de novo';
  ASSERT ml.falha_no_envio(x, 'envio_sem_resposta Node execution failed') = '{"retida": true, "motivo": "envio_incerto"}'::jsonb, 'o 25 que parou voltou à fila';
  ASSERT NOT ml.reservar_envio(x), 'o 25 que parou deixou mandar de novo';
  -- Repetir o nó que anota não muda nada: a falha depois da falha, e a enviada depois da enviada.
  ASSERT ml.falha_no_envio(x, 'ERR_BAD_REQUEST 400') = '{"retida": false}'::jsonb AND (SELECT estado FROM ml.mensagens WHERE id = x) = 'retida', 'a segunda anotação soltou a mensagem';
  -- Sem o id da Evolution e sem o LID (o "Ler a resposta do envio" falhou): fica enviada do mesmo jeito, e a repetição não muda a hora.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = NULL, enviando_em = NULL WHERE id = x;
  ASSERT ml.reservar_envio(x), 'não reservou';
  PERFORM ml.marcar_enviada(x, NULL, NULL);
  PERFORM ml.marcar_enviada(x, NULL, NULL);
  ASSERT (SELECT estado = 'enviada' AND enviada_em IS NOT NULL AND evolution_id IS NULL FROM ml.mensagens WHERE id = x), 'a enviada sem o id não ficou registrada';
  ASSERT ml.falha_no_envio(x, 'ERR_BAD_REQUEST 400') = '{"retida": false}'::jsonb AND (SELECT estado FROM ml.mensagens WHERE id = x) = 'enviada', 'a falha de depois desfez a enviada';
  ASSERT NOT ml.reservar_envio(x), 'a enviada saiu de novo';

  -- ---------- 2. O canal pelo que a falha deixou para trás ----------
  FOR linha IN SELECT * FROM (VALUES
      ('22 - Conversas - Enviar', 'Devolver o resultado', NULL), ('22 - Conversas - Enviar', 'Refazer os totais', NULL),
      ('22 - Conversas - Enviar', 'Ler a resposta do envio', NULL), ('22 - Conversas - Enviar', 'Marcar enviada', NULL),
      ('22 - Conversas - Enviar', 'Pegar a fila', 'envio'), ('22 - Conversas - Enviar', 'Conferir antes de mandar', 'envio'), ('22 - Conversas - Enviar', '', 'envio'),
      ('22 - Conversas - Enviar', 'Responder de novo (21)', 'resposta'), ('22 - Conversas - Enviar', 'Avisar: mensagem retida', 'aviso'),
      ('20 - Conversas - Receber mensagem', 'Decidir', 'mensagem'), ('20 - Conversas - Receber mensagem', 'Responder (21)', 'resposta'),
      ('21 - Conversas - Responder', 'Gravar a resposta', 'resposta'), ('21 - Conversas - Responder', 'Avisar o Jean', 'aviso'), ('21 - Conversas - Responder', 'Devolver o resultado', NULL),
      ('90 - API - Receber eventos', 'Gravar o evento', 'lead'), ('90 - API - Receber eventos', 'Responder', NULL), ('90 - API - Receber eventos', 'Anotar que rodou bem', NULL),
      ('92 - API - Consultar leads', 'Consultar', NULL), ('94 - API - Avisar a saída', 'Conferir o resultado (RXSync)', NULL),
      ('93 - API - Trabalhar eventos', 'Trabalhar os eventos', 'lead'), ('93 - API - Trabalhar eventos', 'Ler as escaladas esperando', NULL), ('93 - API - Trabalhar eventos', 'Separar os lembretes', 'aviso'), ('93 - API - Trabalhar eventos', 'Avisar o Jean do lembrete', 'aviso'), ('93 - API - Trabalhar eventos', 'Um nó novo', 'lead'),
      ('95 - API - Ficha do site da AVX', 'Parar com alerta (gravar e e-mail)', 'lead'), ('95 - API - Ficha do site da AVX', 'Parar com alerta (e-mail)', NULL),
      ('98 - API - Chat do site da AVX', 'Parar com alerta (contato)', 'lead'), ('98 - API - Chat do site da AVX', 'Parar com alerta (IA)', 'resposta'),
      ('17 - Comandos - Ordens do Jean (WhatsApp)', 'Um nó', NULL), ('02 - Sistema - Limpeza', '22 - Pegar a fila', NULL)) v(w, no, efeito) LOOP
    FOREACH t IN ARRAY ARRAY['', ' 3 vezes,'] LOOP
      d := linha.w || ' (Erro)' || CASE WHEN linha.no = '' THEN rtrim(t, ',') ELSE t || ' no nó ' || linha.no END;
      ASSERT ml.efeito_da_falha(d) IS NOT DISTINCT FROM linha.efeito, d || ': ' || COALESCE(ml.efeito_da_falha(d), 'nada');
      ASSERT ml.canal_do_aviso('falha', d) = CASE WHEN linha.efeito IS NULL THEN 'email' ELSE 'whatsapp' END, 'o canal: ' || d;
      -- A técnica continua no registro técnico e no e-mail.
      ASSERT ml.desviar_tecnico('falha', d) AND ml.aviso_vai_agora('falha', NULL), 'fora do registro técnico: ' || d;
    END LOOP;
  END LOOP;
  ASSERT ml.efeito_da_falha(NULL) IS NULL AND ml.efeito_da_falha('') IS NULL, 'o detalhe vazio';

  -- ---------- 3. A técnica aberta que passa a ter efeito avisa de novo ----------
  DELETE FROM ml.falhas;
  ASSERT (ml.registrar_falha('22 - Conversas - Enviar', 'Devolver o resultado', 'Erro')->>'nova')::boolean, 'a primeira não avisou';
  ASSERT NOT (ml.registrar_falha('22 - Conversas - Enviar', 'Refazer os totais', 'Erro')->>'nova')::boolean, 'a técnica repetida avisou';
  ASSERT (ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', 'Erro')->>'nova')::boolean, 'a que tem efeito ficou calada';
  ASSERT NOT (ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', 'Erro')->>'nova')::boolean, 'a que tem efeito avisou duas vezes';
  ASSERT NOT (ml.registrar_falha('22 - Conversas - Enviar', 'Devolver o resultado', 'Erro')->>'nova')::boolean, 'a técnica de depois avisou';
  -- Desde a DEC-540, a que tem efeito tem a linha dela.
  ASSERT (SELECT count(*) = 2 AND count(*) FILTER (WHERE no = 'Pegar a fila' AND vezes = 2) = 1 AND count(*) FILTER (WHERE no = 'Devolver o resultado' AND vezes = 3) = 1
          FROM ml.falhas WHERE resolvida_em IS NULL), 'o nó com efeito se perdeu';

  -- ---------- 4. O aviso da pergunta: só o que saiu ----------
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  e := (ml.receber_mensagem(h, h, false, 'Tem taxa de instalação?', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.perguntar_ao_jean(k, e, 'pergunta', NULL, NULL);
  ASSERT r->>'evento' = 'pergunta_ao_jean', 'a pergunta não nasceu';
  ASSERT ml.o_que_eu_respondi('pergunta_ao_jean', r->>'detalhe') = '', 'disse que respondeu sem ter respondido';
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
  x := ml.enfileirar_resposta(k, 'Essa parte a equipe responde.', 'texto');
  ASSERT (SELECT bool_and(estado = 'descartada' AND motivo = 'contato_segurado') FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND id > e), 'a segurada não foi descartada';
  ASSERT ml.o_que_eu_respondi('pergunta_ao_jean', r->>'detalhe') = '', 'a resposta descartada contou como dita';
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
  x := ml.enfileirar_resposta(k, 'Essa parte a equipe responde.', 'texto');
  ASSERT ml.o_que_eu_respondi('pergunta_ao_jean', r->>'detalhe') = 'Essa parte a equipe responde.', 'não trouxe o que respondeu: ' || ml.o_que_eu_respondi('pergunta_ao_jean', r->>'detalhe');
  ASSERT ml.o_que_eu_respondi('resposta_retida', r->>'detalhe') IS NULL AND ml.o_que_eu_respondi('pergunta_ao_jean', 'não é json') IS NULL, 'outro aviso';
END
$t$;
ROLLBACK;
