-- Dados inventados. Teste do sql/340 (DEC-600, trava 147): no chat do site da AVX, negar o apagar ou só perguntar sobre ele não segura a
-- conversa; o pedido de verdade segura e avisa; e o apagar em dúvida segura e avisa, nunca calado.
BEGIN;
DO $t$
DECLARE f text; r jsonb; av jsonb; cv uuid; k bigint; m text; v text; ini timestamptz;
  tel text := '5548934' || '340' || '001'; h text := encode(sha256('dados340'::bytea), 'hex');
  ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
  c_pedido text[] := ARRAY['apaguem meus dados','podem apagar meus dados?','não, apaguem meus dados','quero apagar meu número','como faço para apagar meus dados?','consigo apagar meus dados?','é possível excluir meus dados?',
    'não esqueçam de apagar meus dados','não deixem de apagar meu número','não apaguem só meu número, apaguem tudo sobre mim','não quero apagar só o telefone, quero apagar meu nome também','vocês ainda não apagaram meus dados',
    'por que não apagam meus dados?','por que não posso apagar meus dados?','vocês não podem apagar meus dados?','vocês não vão apagar meus dados?','não dá pra apagar meus dados?','vocês apagam meu número, por favor?',
    'não consigo apagar meus dados','não preciso mais, tirem meu número','não quero nada, apaguem meu número','não apaguem a luz, apaguem meus dados','quando puderem, apaguem meus dados','apaguem meus dados se eu não fechar',
    'não quero que usem meus dados','esqueçam que deixei meu número','risca meu nome da lista','quando der, dá pra apagar meus dados?'];
  c_nao text[] := ARRAY['não quero apagar meus dados','posso apagar depois?','vocês apagam se eu pedir?','posso apagar meus dados depois?','vocês apagam meus dados se eu pedir?','não apaguem meus dados','não precisa apagar meu número',
    'não quero que apaguem meu cadastro','não vou apagar meu número','dá pra apagar meus dados depois?','quando vocês apagam meus dados?','vocês apagam meus dados depois?','e se eu quiser apagar meus dados depois?','não tirem meu nome',
    'não me tirem da lista','vocês excluem meu cadastro depois de quanto tempo?','quem apaga meus dados?','não quero remover meu contato','não é pra apagar meus dados','não estou pedindo para apagar meus dados','posso tirar meu nome da lista depois?',
    'vocês me tiram da lista se eu pedir?','não quero cancelar o contato','não quero que me tirem do cadastro','nunca apaguem meus dados','o que acontece se eu apagar meus dados?','eu disse que não quero apagar meus dados',
    'se eu pedir, vocês apagam meus dados?','se eu pedir pra apagar meus dados, vocês apagam?','não preciso apagar meus dados, só queria saber','quero saber quem apaga meus dados'];
  -- Pode ser o pedido (a frase sem vírgula, o adiado, a pergunta ambígua): segura E avisa.
  c_duvida text[] := ARRAY['não quero mais podem apagar meus dados','não quero mais quero apagar meus dados','não quero mais apagar meus dados','não, por favor, apaguem meus dados','quando vocês vão apagar meus dados?','vocês vão apagar meus dados?',
    'podem apagar meus dados depois do orçamento?','vocês me tiram da lista?','quando der dá pra apagar meus dados?'];
BEGIN
  ASSERT cardinality(c_pedido) >= 20 AND cardinality(c_nao) >= 20, 'poucas frases';
  -- 1. A leitura, nos dois modos.
  FOREACH f IN ARRAY c_pedido LOOP ASSERT ml.chat_site_pede_sobre_os_dados(f), 'escapou: ' || f; END LOOP;
  FOREACH f IN ARRAY c_nao LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'nada' AND ml.chat_site_ler_na_demonstracao(f) = 'nada' AND NOT ml.chat_site_pede_sobre_os_dados(f), 'contou sem ser: ' || f;
  END LOOP;
  FOREACH f IN ARRAY c_duvida LOOP ASSERT ml.chat_site_ler_pedido(f) = 'duvida' AND ml.chat_site_ler_na_demonstracao(f) = 'duvida', 'não ficou em dúvida: ' || f; END LOOP;
  -- O que não é do apagar continua como antes.
  ASSERT ml.chat_site_ler_pedido('não me chamem') = 'parar' AND ml.chat_site_ler_pedido('me tirem da lista') = 'parar' AND ml.chat_site_ler_pedido('podem me tirar da lista?') = 'parar'
    AND ml.chat_site_ler_pedido('não me liguem, posso apagar meus dados depois?') = 'parar' AND ml.chat_site_ler_pedido('dispenso o contato') = 'parar' AND ml.chat_site_ler_pedido('pare') = 'parar', 'o "não me chamem" mudou';
  ASSERT ml.chat_site_sem_o_que_nao_pede('') = '' AND ml.chat_site_ler_pedido('') = 'nada' AND NOT ml.chat_site_pede_sobre_os_dados(NULL), 'o vazio';
  -- No WhatsApp, a dúvida usa a mesma leitura: a condição não avisa mais; o pedido claro não muda.
  ASSERT ml.leitura_sobre_os_dados_no_whatsapp('o que acontece se eu apagar meus dados?') = 'nada' AND ml.leitura_sobre_os_dados_no_whatsapp('apaguem meus dados') = 'claro', 'o WhatsApp';
  -- A mensagem cheia de vírgulas continua rápida.
  ini := clock_timestamp(); PERFORM ml.chat_site_ler_pedido(left(repeat('não quero apagar meus dados, ', 20), 500));
  ASSERT clock_timestamp() - ini < interval '2 seconds', 'lenta: ' || (clock_timestamp() - ini)::text;

  -- 2. Na conversa com o contato: o pedido e a dúvida seguram e avisam; a negação e a pergunta, nem um nem outro.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Falem comigo no ' || tel, ctx, h); cv := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256('t340a'::bytea), 'hex'), h, '2026-12-v13')->>'resultado' = 'ok', 'o contato';
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Obrigada.', '[]', '{sala}', '{}', 0);
  PERFORM ml.api_trabalhar_eventos();
  SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv; ASSERT k IS NOT NULL, 'não ligou';
  FOREACH m IN ARRAY ARRAY['maria', 'mordomo'] LOOP
    FOREACH f IN ARRAY c_pedido || c_duvida || c_nao LOOP
      UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
      UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 0 WHERE id = cv;
      v := CASE m WHEN 'maria' THEN ml.chat_site_anotar_pedido(cv, f) ELSE ml.chat_site_anotar_na_demonstracao(cv, f) END;
      av := ml.chat_site_avisos();
      IF f = ANY (c_nao) THEN
        ASSERT v IS NULL AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k) AND jsonb_array_length(av) = 0, m || ', segurou ou avisou sem ser: ' || f;
      ELSE
        ASSERT v IN ('parar', 'duvida') AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k) AND jsonb_array_length(av) = 1, m || ', não segurou ou não avisou: ' || f;
      END IF;
    END LOOP;
  END LOOP;
END
$t$;
ROLLBACK;
