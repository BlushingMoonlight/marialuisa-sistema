-- Teste: a Maria responde sozinha, pelo roteiro e pelo conhecimento (sql/133, DEC-345). O caso das missões 22 e 23 de
-- 10/12/2026, com tudo inventado: uma conversa de prospecção da RXSync com o briefing antigo ("confirmar com a equipe"),
-- a marca "precisa do Jean" e um recado do Jean com uma condição. O comando 12 troca o briefing e o roteiro sem perder a
-- conversa; o recado que sai tira a marca; a pessoa responde, e a resposta dela (o preço da tabela e a condição que o
-- Jean deu) vai à fila e sai, sem lote esperando o Jean e sem nenhuma mensagem dele. Também: a mensagem do aparelho do
-- Jean, a dela mesma de volta pela Evolution, o "tirar_marca", e o que continua retido (o desconto que ninguém deu, o
-- preço fora da tabela, a condição sem número ou de outro tipo, a promessa sem a mesma porcentagem e a frase de quem
-- desdiz), a dela no envio incerto e o contato a quem o Jean escreveu primeiro. Dados inventados.
BEGIN;
DO $t$
DECLARE
  rx bigint; rx2 bigint; k bigint; k2 bigint; l bigint; v bigint; r jsonb; ro_antes bigint; n int; f record;
  h text := encode(sha256('sozinha132-1'::bytea), 'hex'); h2 text := encode(sha256('sozinha132-2'::bytea), 'hex');
  h3 text := encode(sha256('sozinha132-3'::bytea), 'hex'); h4 text := encode(sha256('sozinha132-4'::bytea), 'hex'); k4 bigint;
BEGIN
  PERFORM ml.marcar_numero(true);

  -- A missão como estava: o objetivo com as regras extras e o roteiro antigo.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'rxsync', 'em_andamento',
          'Uma clínica inventada chegou pelo chat do site. Responder a pergunta dela. Não oferecer nada além do pode dizer. Valor final, desconto ou qualquer exceção, não responder, dizer que confirma com a equipe e perguntar ao Jean. Qualquer pergunta sem certeza da resposta, não inventar nem chutar, dizer que vai confirmar com a equipe e já volta, e perguntar ao Jean com a pergunta exata dela.',
          'teste', 'RXSync', false, ARRAY['O teste são 7 dias grátis, sem cartão pra começar.'])
  RETURNING id INTO rx;
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, objecoes, quando_chamar)
  VALUES ('rxsync', 'leads inventados do teste 132', 1, 'Oi, tudo bem? Aqui é a Maria, da RXSync',
          'Pergunta sem certeza da resposta. Dizer que vai confirmar com a equipe.', 'Quando pedir desconto.')
  RETURNING id INTO ro_antes;
  UPDATE ml.missoes SET roteiro_id = ro_antes WHERE id = rx;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx, 'empresa', 'Clínica Inventada do Chat', '5548988' || '132001', h, 'pesquisa', 'teste', 'teste', true, 'precisa_do_jean')
  RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k, h, 'saida', 'Oi, tudo bem? Aqui é a Maria, da RXSync', 'texto', 'enviada', now() - interval '2 hours');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  VALUES (k, h, 'entrada', 'Tem desconto pra começar?', 'texto', 'recebida', now() - interval '90 minutes');

  -- 1. O "trocar_briefing" do comando 12: o objetivo, o roteiro (versão nova, a mesma abertura) e a conversa intacta.
  r := ml.comando_ajustar_missao(rx, 'trocar_briefing', '{}',
         jsonb_build_object('objetivo', 'Responder direto, pelo conhecimento da RXSync.',
                            'roteiro', jsonb_build_object('objecoes', 'Pergunta sobre a RXSync. Responder direto, sem dizer que vai confirmar.'))::text);
  ASSERT (r->>'ok')::boolean AND (r->>'roteiro_id')::bigint <> ro_antes, 'o trocar_briefing: ' || r::text;
  ASSERT (SELECT objetivo = 'Responder direto, pelo conhecimento da RXSync.' AND estado = 'em_andamento' FROM ml.missoes WHERE id = rx), 'o objetivo não mudou';
  ASSERT (SELECT ro.versao = 2 AND ro.abertura_a = 'Oi, tudo bem? Aqui é a Maria, da RXSync' AND ro.objecoes NOT LIKE '%confirmar com a equipe%'
          AND ro.quando_chamar = 'Quando pedir desconto.'
          FROM ml.missoes mi JOIN ml.roteiros ro ON ro.id = mi.roteiro_id WHERE mi.id = rx), 'o roteiro novo';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k) = 2 AND (SELECT missao_id FROM ml.contatos WHERE id = k) = rx, 'a conversa se perdeu';
  ASSERT (ml.comando_ajustar_missao(rx, 'trocar_briefing', '{}', 'não é json')->>'motivo') = 'briefing_invalido', 'o briefing inválido passou';
  ASSERT (ml.comando_ajustar_missao(rx, 'trocar_briefing', '{}', '{}')->>'motivo') = 'nada_para_trocar', 'o vazio passou';
  ASSERT (ml.comando_ajustar_missao(rx, 'outra', '{}', '')->>'motivo') = 'acao_invalida', 'a ação desconhecida passou';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'trocar_briefing' AND missao_id = rx AND feito), 'o comando não foi anotado';

  -- 2. O recado do Jean (a condição) sai e tira a marca "precisa do Jean".
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (rx, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  VALUES (k, h, l, 'saida', 'A equipe libera 30 dias de teste grátis em vez de 7, sem a taxa de implantação', 'texto', 'na_fila')
  RETURNING id INTO v;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'precisa_do_jean', 'a marca saiu antes do recado sair';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '10 minutes' WHERE id = v;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'respondeu', 'o recado que saiu não tirou a marca';

  -- 3. A pessoa responde; a resposta dela (o preço da tabela e a condição do Jean, reescrita pela Revisora) vai à fila
  -- e sai, sem lote esperando o Jean.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'Que bom! E depois quanto fica?', 'texto', 'recebida');
  v := ml.enfileirar_resposta(k, 'Depois dos 30 dias grátis, o Essencial fica R$ 299 por mês, sem fidelidade. Quer que eu te mande o link pra começar?', 'texto');
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = v OR parte_de = v;
  ASSERT ml.conferir_venda('Depois dos 30 dias grátis, o Essencial fica R$ 299 por mês', rx, k) = '{}'::text[],
    'a condição do Jean foi retida: ' || ml.conferir_venda('Depois dos 30 dias grátis, o Essencial fica R$ 299 por mês', rx, k)::text;
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k, 'reescrita') = '{}'::jsonb, 'a reescrita depois do recado foi segurada';
  ASSERT ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k, 'false') = '{}'::jsonb, 'a primeira depois do recado foi segurada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.desmentidos_na_fila() d WHERE d.contato_id = k), 'a fila segurou a resposta';
  SELECT * INTO f FROM ml.fila_para_enviar(20, '{}') x WHERE x.contato_id = k ORDER BY x.mensagem_id LIMIT 1;
  ASSERT f.mensagem_id = v AND f.acao = 'enviar', 'a resposta não saiu sozinha: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');
  ASSERT (SELECT lote_id IS NULL FROM ml.mensagens WHERE id = v), 'a resposta foi para um lote';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.lotes lo JOIN ml.mensagens m ON m.lote_id = lo.id WHERE m.contato_id = k AND NOT lo.liberado), 'há um lote esperando o Jean';
  -- O 22 manda e marca (com o id da Evolution).
  PERFORM ml.marcar_enviada(v, 'SAIU132000', NULL);

  -- 4. O que continua retido: o desconto que ninguém deu, o preço fora da tabela e o que não está no que o Jean disse.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', false) RETURNING id INTO rx2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (rx2, 'empresa', 'Outra Clínica Inventada', '5548988' || '132002', h2, 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k2;
  ASSERT 'desconto' = ANY (ml.conferir_venda('São 30 dias grátis pra você', rx2, k2)), 'o grátis que ninguém deu passou';
  ASSERT 'desconto' = ANY (ml.conferir_venda('Faço por 249 pra você', rx, k)), 'o desconto com outro número passou';
  ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda('O Essencial fica R$ 249 por mês', rx, k)), 'o preço fora da tabela passou';
  ASSERT ml.numeros_do_texto('R$ 1.297,90, 269,10 e 30 dias') @> ARRAY[1297.90, 269.1, 30]::numeric[], 'os números do texto';
  -- A condição do Jean vale com o número e o tipo que ele usou: os "30 dias" dele não viram preço de R$ 30, o grátis dele
  -- não vira desconto, e sem número nada passa.
  ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda('O Essencial fica R$ 30 por mês', rx, k)), 'os 30 dias viraram preço';
  ASSERT 'desconto' = ANY (ml.conferir_venda('Fica com 30% de desconto', rx, k)), 'o grátis do Jean virou desconto';
  ASSERT 'desconto' = ANY (ml.conferir_venda('Consigo o primeiro mês de graça pra você', rx, k)), 'o grátis sem número passou';
  ASSERT NOT ml.condicao_autorizada('7% de desconto', 'Oi, o teste grátis é de 7 dias'), 'o grátis da abertura autorizou desconto';
  ASSERT NOT ml.condicao_autorizada('fica isento da implantacao', 'Oi, o teste grátis é de 7 dias'), 'a condição sem número passou';
  ASSERT ml.condicao_autorizada('sao 30 dias gratis', 'A equipe libera 30 dias de teste grátis'), 'a condição do Jean não passou';
  -- O número ligado à palavra, na frase sem negação (a segunda revisão).
  ASSERT NOT ml.condicao_autorizada('consigo o primeiro mes de graca, depois r$ 299', 'Planos a partir de R$ 299, com teste grátis de 7 dias'), 'o grátis da abertura com R$ 299';
  ASSERT NOT ml.condicao_autorizada('primeiro mes gratis e 7 dias', 'o teste grátis é de 7 dias'), 'o primeiro mês com 7 dias';
  ASSERT NOT ml.condicao_autorizada('isento da implantacao por 7 dias', 'o teste grátis é de 7 dias'), 'o isento com 7 dias';
  ASSERT NOT ml.condicao_autorizada('consigo 10% de desconto', 'Desconto não. Pode liberar 10 dias grátis.'), 'a frase que nega';
  ASSERT NOT ml.condicao_autorizada('30% de desconto', '10% de desconto no anual e 30 dias grátis'), 'o número de outra condição';
  ASSERT NOT ml.condicao_autorizada('fica com 10% de desconto no anual', '10% de desconto no anual e 30 dias grátis'), 'segura para o pode (DEC-367): o desconto do Jean não passou';
  ASSERT ml.condicao_autorizada('faco por 249 pra voce', 'Pode fazer por 249 pra ele.'), 'o "faço por" do Jean não passou';
  -- A mesma unidade (a terceira revisão): os dias não autorizam a porcentagem, e "sem desconto" nega a frase.
  ASSERT NOT ml.condicao_autorizada('30% de desconto', 'Libera 30 dias grátis e desconto na implantação'), 'os dias viraram porcentagem';
  ASSERT NOT ml.condicao_autorizada('10% de desconto', 'Libera 10 dias grátis com desconto na implantação'), 'os dias com desconto';
  ASSERT NOT ml.condicao_autorizada('desconto de 30% no plano', 'Pode dar desconto e 30 dias grátis'), 'a palavra antes dos dias';
  ASSERT NOT ml.condicao_autorizada('consigo 10% de desconto', 'Sem desconto so 10 dias gratis'), 'o sem desconto';
  ASSERT NOT ml.condicao_autorizada('desconto de 10% no anual', 'Pode dar desconto de 10% no anual.'), 'segura para o pode (DEC-367): o desconto do Jean com a palavra antes';
  -- O preço que o Jean disse sem o "R$" vale como preço; os dias e a porcentagem dele, não.
  ASSERT ml.numeros_no_sentido('Pode fazer por 249 pra ele, por 30 dias, por 300 dias, fica 15% e fica 1.297,90', 'preco') = ARRAY[249, 1297.90]::numeric[],
    'o preço sem R$: ' || ml.numeros_no_sentido('Pode fazer por 249 pra ele, por 30 dias, por 300 dias, fica 15% e fica 1.297,90', 'preco')::text;
  -- A promessa só tem fonte com a mesma porcentagem: "até 40 profissionais" não é fonte de "40% das faltas".
  UPDATE ml.missoes SET pode_dizer = ARRAY['Atende clínicas de até 40 profissionais.'] WHERE id = rx2;
  ASSERT 'promessa_de_resultado' = ANY (ml.conferir_venda('A RXSync reduz 40% das faltas', rx2, k2)), 'os 40 profissionais viraram fonte';
  ASSERT ml.numeros_no_sentido('Até 40 profissionais, R$ 299 ou 599 reais, 15% e mais de 2.500', 'pct') = ARRAY[15]::numeric[]
     AND ml.numeros_no_sentido('Até 40 profissionais, R$ 299 ou 599 reais, 15% e mais de 2.500', 'reais') @> ARRAY[299, 599]::numeric[]
     AND ml.numeros_no_sentido('Até 40 profissionais, R$ 299 ou 599 reais, 15% e mais de 2.500', 'mais_de') = ARRAY[2500]::numeric[], 'os números no sentido';
  -- A frase de quem desdiz continua esperando o Jean.
  v := ml.enfileirar_resposta(k, 'Me enganei, o teste é de 7 dias', 'texto');
  r := ml.segurar_desmentido(jsonb_build_object('ok', true, 'na_fila', v), k, 'false');
  ASSERT r->>'aviso' = 'correcao' AND r->>'motivo' = 'desdiz', 'a que desdiz saiu: ' || r::text;

  -- 5. A mensagem do aparelho do Jean: entra como recado dele, tira a marca e a resposta dela que não saiu.
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k;
  v := ml.enfileirar_resposta(k, 'Vou ver com a equipe e já te falo', 'texto');
  r := ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132001', 'Oi, aqui é da equipe: pode começar hoje mesmo');
  ASSERT (r->>'ok')::boolean AND (r->>'contato_id')::bigint = k, 'a mensagem do aparelho: ' || r::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'respondeu', 'a mensagem do aparelho não tirou a marca';
  ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = v), 'a resposta dela na fila ficou';
  ASSERT ml.combinados_com_o_contato(k)::text LIKE '%pode começar hoje mesmo%', 'a mensagem do aparelho não virou combinado';
  -- A mesma de novo (o mesmo id), e a dela mesma que volta pela Evolution, não entram.
  ASSERT ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132001', 'Oi, aqui é da equipe: pode começar hoje mesmo')->>'motivo' = 'ja_guardada', 'a repetida entrou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em)
  VALUES (k, h, 'saida', 'Te mando o link agora', 'texto', 'enviada', now());
  ASSERT ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132002', 'Te mando o link agora')->>'motivo' = 'dela', 'a dela entrou como do Jean';
  -- A dela no envio incerto (retida, pode ter saído), criada há muito tempo: também é dela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo, criada_em, enviando_em)
  VALUES (k, h, 'saida', 'O link do teste grátis da RXSync é este aqui', 'texto', 'retida', 'envio_incerto', now() - interval '3 hours', now() - interval '2 minutes');
  ASSERT ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132004', 'O link do teste grátis da RXSync é este aqui')->>'motivo' = 'dela', 'a do envio incerto entrou como do Jean';
  ASSERT ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132005', 'O link do teste grátis da RXSync é este aqui, ok?')->>'motivo' = 'dela', 'a saindo sem id entrou como do Jean';
  -- Um texto do Jean diferente, enquanto uma dela sai, entra (não se perde).
  ASSERT (ml.jean_escreveu_do_aparelho(h, '', 'ABCDEF132007', 'Outro texto qualquer da equipe')->>'ok')::boolean, 'a do Jean se perdeu';
  -- O contato que ainda não tinha recebido nada: o Jean escreveu primeiro, e a abertura dela na fila não sai mais.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx2, 'empresa', 'Quarta Clínica Inventada', '5548988' || '132005', h4, 'pesquisa', 'teste', 'teste', true, 'a_contatar') RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k4, h4, 'saida', 'Oi, tudo bem?', 'texto', 'na_fila') RETURNING id INTO v;
  r := ml.jean_escreveu_do_aparelho(h4, '', 'ABCDEF132006', 'Oi, aqui é da equipe da RXSync');
  ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.contatos WHERE id = k4) = 'contatado' AND (SELECT estado FROM ml.mensagens WHERE id = v) = 'descartada',
    'a abertura saiu depois da mensagem do Jean: ' || r::text;
  -- Quem não é contato de missão: nada é guardado.
  ASSERT ml.jean_escreveu_do_aparelho(h3, '', 'ABCDEF132003', 'Oi')->>'motivo' = 'sem_contato', 'o de fora entrou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE evolution_id = 'ABCDEF132003'), 'o de fora foi guardado';

  -- 6. O "tirar_marca" do comando 12.
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id IN (k, k2);
  r := ml.comando_ajustar_missao(rx, 'tirar_marca', ARRAY[k], '');
  ASSERT (r->>'tirados')::int = 1 AND (SELECT estado FROM ml.contatos WHERE id = k) = 'respondeu', 'o tirar_marca: ' || r::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k2) = 'precisa_do_jean', 'o tirar_marca mexeu em outra missão';
  r := ml.comando_ajustar_missao(rx2, 'tirar_marca', '{}', '');
  ASSERT (r->>'tirados')::int = 1 AND (SELECT estado FROM ml.contatos WHERE id = k2) = 'respondeu', 'o tirar_marca sem escolhidos';
  ASSERT (ml.comando_ajustar_missao(NULL, 'tirar_marca', '{}', '')->>'motivo') = 'nao_achei', 'sem missão passou';

  -- 7. O juiz lê o permitido: o objetivo, o "pode dizer" e o conhecimento.
  r := ml.permitido_para_o_juiz(k);
  ASSERT r->>'objetivo' = 'Responder direto, pelo conhecimento da RXSync.' AND r->'pode_dizer'->>0 LIKE 'O teste são 7 dias%', 'o permitido: ' || r::text;
  ASSERT (SELECT texto LIKE '%conhecimento da marca%' FROM ml.revisora_regras WHERE regra = 'sem_promessa'), 'a regra sem_promessa';

  -- 8. A troca que o sql/133 fez nas missões 22 e 23, numa missão inventada igual: o objetivo sem as regras extras, o
  -- roteiro testado, a marca fora e a conversa intacta; rodar de novo não muda nada; outra marca fica de fora.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, roteiro_id)
  VALUES ('prospeccao', 'rxsync', 'em_andamento',
          'Uma clínica inventada fez o teste ao vivo. Perguntar o que achou. Não oferecer nada além do pode dizer. Valor final, desconto ou qualquer exceção, não responder, dizer que confirma com a equipe e perguntar ao Jean. Qualquer pergunta sem certeza da resposta, não inventar nem chutar, dizer que vai confirmar com a equipe e já volta, e perguntar ao Jean com a pergunta exata dela. Fim do assunto quando ela criar a conta.',
          'teste', 'RXSync', false, ro_antes) RETURNING id INTO rx2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (rx2, 'empresa', 'Terceira Clínica Inventada', '5548988' || '132004', h3, 'pesquisa', 'teste', 'teste', true, 'precisa_do_jean') RETURNING id INTO k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k2, h3, 'entrada', 'Gostei do teste', 'texto', 'recebida');
  r := ml.por_no_roteiro_testado(rx2);
  ASSERT (r->>'ok')::boolean, 'a troca: ' || r::text;
  ASSERT (SELECT objetivo !~ 'confirma(r)? com a equipe' AND objetivo !~ 'perguntar ao Jean' AND objetivo !~ 'Não oferecer nada além'
                 AND objetivo LIKE 'Uma clínica inventada fez o teste ao vivo. Perguntar o que achou. Fim do assunto quando ela criar a conta. Responder direto,%'
          FROM ml.missoes WHERE id = rx2), 'o objetivo: ' || (SELECT objetivo FROM ml.missoes WHERE id = rx2);
  ASSERT (SELECT ro.objecoes LIKE 'Como conduzir. Vendedora experiente e consultiva%' AND ro.objecoes NOT LIKE '%confirmar com a equipe%'
                 AND ro.abertura_a = 'Oi, tudo bem? Aqui é a Maria, da RXSync'
          FROM ml.missoes mi JOIN ml.roteiros ro ON ro.id = mi.roteiro_id WHERE mi.id = rx2), 'o roteiro testado';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k2) = 'respondeu' AND (SELECT count(*) FROM ml.mensagens WHERE contato_id = k2) = 1, 'a marca ou a conversa';
  ASSERT ml.por_no_roteiro_testado(rx2)->>'motivo' = 'fora', 'rodou de novo';
  ASSERT ml.por_no_roteiro_testado(rx)->>'motivo' = 'fora', 'mexeu na missão sem as regras extras';
END
$t$;
ROLLBACK;
