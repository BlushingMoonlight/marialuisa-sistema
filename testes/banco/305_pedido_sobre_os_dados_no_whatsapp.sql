-- Dados inventados. Teste do sql/305 (DEC-558, travas 59 e 69): no WhatsApp, o pedido claro de não usar ou apagar os dados vai ao Jean
-- como LGPD, dentro e fora das missões da empresa, a IA não é chamada e nada por iniciativa dela sai até ele resolver.
BEGIN;
-- A missão da empresa fica em andamento sem montar a cerca inteira (o teste dela é o 75 e o 267).
ALTER TABLE ml.missoes DISABLE TRIGGER missoes_da_cerca;
DO $t$
DECLARE f text; r jsonb; v jsonb; e boolean; i int := 0; mi bigint; k bigint; k2 bigint; s bigint; m bigint; n bigint; h text;
  c_sim text[] := ARRAY['não usem meu número','não quero que usem meus dados','quero que apaguem tudo sobre mim','apaguem meu nome','esqueçam que deixei meu número','apaguem meu número',
      'Boa tarde, por favor apaguem meus dados','podem excluir meu cadastro de vocês?','como faço para apagar meus dados?','não autorizo o uso dos meus dados','quem passou meu número? apaguem meu contato','não passem meu telefone pra ninguém','não quero meu número com vocês','retiro meu consentimento','solicito a exclusão dos meus dados, com base na LGPD','quero meus dados fora do sistema de vocês','apaga meu número por favor','não guardem meus dados','apaguem essa conversa e meu número','me apaguem do sistema de vocês','parem de usar meu telefone','não vendam meu contato','quero que esqueçam de mim','tirem meu nome do cadastro de vocês','esquece meu número','exijo a remoção do meu telefone','não compartilhem meus dados com a clínica','não tenho interesse, apaguem meus dados','sou paciente e quero que apaguem meus dados','não quero que fiquem com meu contato','quero apagar meus dados','apaguem meu whatsapp da lista'];
  c_cliente text[] := ARRAY['apaguem meus dados','não usem meu número','quero que apaguem meus dados','quero excluir todos os meus dados','não autorizo o uso dos meus dados','apaguem tudo sobre mim','não compartilhem meus dados'];
  c_nao text[] := ARRAY['esse número não é meu, usa o outro','esse número não é meu, apaguem e usem o outro','não use meu número antigo, usa este','não usem meu telefone fixo, liguem no celular novo','apaga meu número antigo e coloca o novo','apaguem meu contato antigo, o certo é 48 99999-0000','troquei de número, tira meu telefone velho e anota este','meu nome está errado, o certo é Ana','não usem meu e-mail pessoal, mandem para o da clínica','quero apagar os dados de um paciente','como excluo o cadastro de uma paciente?','apaguem os dados do paciente João','excluam os dados do meu paciente','não quero que usem os dados dos meus pacientes','vocês guardam os dados dos pacientes?','posso apagar a conversa de um cliente?','a paciente pediu para apagar os dados dela','a paciente pediu: apaguem os dados dela','um paciente quer que apague o cadastro dele','quero cancelar meu cadastro','quero cancelar meu atendimento','cancelem meu contato com o plano','quero trocar meus dados do cartão','apaga meus dados do cartão','vocês usam meus dados para quê?','o que fazem com meu número?','onde conseguiram meu número?','como conseguiram meu contato?','quem passou meu número?','meus dados estão seguros?','vocês seguem a LGPD?','não quero passar meu CPF','já mandei meus dados','pode usar meu número','não apaguem meus dados','não percam meu contato','qual o preço?','não tenho interesse','os dados do consultório ficam onde?','não usem os dados da secretária','quero excluir um profissional','apaga essa mensagem do teste','meu número é esse mesmo','pode salvar meu contato','o sistema apaga os dados dos pacientes?','não quero que a assistente use o nome do paciente'];
  c_painel text[] := ARRAY['como apago meu número da assistente?','quero apagar essa conversa','quero remover meu número conectado','como excluo meu cadastro no painel?','quero trocar meu número','posso apagar minhas conversas de teste?','quero tirar meu telefone da mensagem','não quero meu número na tela do paciente','preciso excluir meu e-mail da conta','como apago as mensagens?','quero desconectar meu whatsapp'];
BEGIN
  -- 0. O leitor do chat e do WhatsApp, com os jeitos de pedir achados na revisão da DEC-554.
  FOREACH f IN ARRAY ARRAY['gostaria que meus dados fossem apagados','esse número não é meu, apaguem','passei o número errado, apaga por favor','não têm minha permissão pra usar meus dados','excluam qualquer dado meu','quero que meu número suma do sistema de vocês','quero ser esquecido','quero excluir minha conta','apaguem tudo o que eu disse','joguem fora meu número','quero sair, apaga tudo que eu te passei','quero sair, apaga a demonstração e meu nome','passei meu número errado, apaguem','esse telefone é de outra pessoa, tirem da lista','vocês não têm autorização para usar meu número','apaguem a conversa e meus dados','queria que meu cadastro fosse excluído','deletem todos os dados meus','apaguem tudo que eu falei aqui','esse contato não é meu, exclui por favor'] LOOP
    ASSERT ml.chat_site_pede_sobre_os_dados(f) AND ml.pede_sobre_os_dados_no_whatsapp(f), 'escapou do leitor: ' || f; END LOOP;
  FOREACH f IN ARRAY ARRAY['apaguem tudo','apaga tudo','quero sair, apaga tudo','quero sair, apaga a luz e fecha a cortina','apaga a luz e a cortina','apaga a luz e minha cena','apaga tudo que eu deixei ligado','apaga tudo que deixei aceso','quero que a cortina suma da sala','quero que meu nome suma da tela','passei o número errado, o certo é outro','esse número não é meu','esse número não é meu, usa o outro','passei o número errado, usa este','minha conta de luz veio alta','apaga a luz, minha conta de luz tá alta','quero reduzir minha conta de luz','vocês têm permissão para usar meus dados?','meu número é esse, apaga a luz','o preço está errado, apaga a luz','errei o cômodo, apaga','apaga isso','quero ser chamada depois das 18h','não tenho direito a desconto?','a demonstração apaga meus dados depois?'] LOOP
    ASSERT NOT ml.chat_site_pede_sobre_os_dados(f) AND NOT ml.pede_sobre_os_dados_no_whatsapp(f), 'o leitor contou sem ser: ' || f; END LOOP;
  FOREACH f IN ARRAY ARRAY['quero excluir minha conta','como apago minha conta?','preciso cancelar minha conta'] LOOP
    ASSERT NOT ml.pede_sobre_os_dados_no_whatsapp(f, true), 'a conta do cliente contou: ' || f; END LOOP;

  -- 1. A leitura.
  FOREACH f IN ARRAY c_sim LOOP ASSERT ml.pede_sobre_os_dados_no_whatsapp(f), 'escapou: ' || f; END LOOP;
  FOREACH f IN ARRAY c_cliente LOOP ASSERT ml.pede_sobre_os_dados_no_whatsapp(f, true), 'o cliente escapou: ' || f; END LOOP;
  FOREACH f IN ARRAY c_nao LOOP ASSERT NOT ml.pede_sobre_os_dados_no_whatsapp(f) AND NOT ml.pede_sobre_os_dados_no_whatsapp(f, true), 'contou sem ser: ' || f; END LOOP;
  FOREACH f IN ARRAY c_painel LOOP ASSERT NOT ml.pede_sobre_os_dados_no_whatsapp(f, true), 'o uso do painel contou: ' || f; END LOOP;

  -- 2. Na chegada, dentro e fora das missões da empresa.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  FOREACH e IN ARRAY ARRAY[true, false] LOOP
    INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, da_empresa)
    VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true, '{"dias":[1,2,3,4,5,6,7]}', e) RETURNING id INTO mi;
    FOREACH f IN ARRAY c_sim || c_nao LOOP
      i := i + 1; h := encode(sha256(('dados305' || i)::bytea), 'hex');
      INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
      VALUES (mi, 'empresa', 'Clínica Inventada', '55119' || (34305000 + i), h, 'pesquisa', 'teste', 'teste', 'contatado', true, 'rxsync', 4) RETURNING id INTO k;
      r := ml.receber_e_atender(h, h, false, f, 'texto', '{}', '', 'Pessoa Inventada');
      IF f = ANY (c_sim) THEN
        ASSERT r->>'acao' IN ('nada', 'confirmar_saida') AND r->>'aviso' = 'escalada' AND r->>'detalhe' ~ '^escalada [0-9]+ (c-[0-9a-f]{8}|um contato) \(lgpd\)$', 'não foi ao Jean: ' || f || ' ' || r::text;
        ASSERT (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k), 'não pausou: ' || f;
        ASSERT (ml.conferir_entrada(f)->>'sair')::boolean = EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'a saída mudou: ' || f;
        ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'), 'algo ficou na fila: ' || f;
      ELSE
        ASSERT COALESCE(r->>'aviso', '') <> 'escalada' AND (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'seguiu outro caminho: ' || f || ' ' || r::text;
      END IF;
    END LOOP;
    -- Uma conversa inteira: a mensagem comum, o pedido, a repetição, a iniciativa por outra conversa e o "libera".
    h := encode(sha256(('dados305x' || e)::bytea), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    VALUES (mi, 'empresa', 'Clínica Inventada', '55119' || (34305900 + e::int), h, 'pesquisa', 'teste', 'teste', 'contatado', true, 'rxsync', 4) RETURNING id INTO k;
    r := ml.receber_e_atender(h, h, false, 'Oi, tudo bem?', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'ia' AND NOT (r ? 'detalhe'), 'a mensagem comum: ' || r::text;
    r := ml.receber_e_atender(h, h, false, 'não usem meu número', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'nada' AND r->>'aviso' = 'escalada', 'o pedido: ' || r::text;
    ASSERT ml.supervisao((r->>'mensagem_id')::bigint, k, 'nova')->>'motivo' = 'contato_pausado', 'o 21 seguiria';
    s := substring(r->>'detalhe' FROM '^escalada ([0-9]+)')::bigint;
    INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
    VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true, '{"dias":[1,2,3,4,5,6,7]}') RETURNING id INTO n;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    VALUES (n, 'empresa', 'Clínica Inventada', '55119' || (34305900 + e::int), h, 'pesquisa', 'teste', 'teste', 'a_contatar', false, 'avx', 4) RETURNING id INTO k2;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (k2, h, 'saida', 'Uma iniciativa inventada.', 'na_fila', 'pedida') RETURNING id INTO m;
    ASSERT ml.motivo_de_descarte(m) = 'contato_pausado', 'a iniciativa sairia por outra conversa: ' || COALESCE(ml.motivo_de_descarte(m), 'nulo');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h, 'saida', 'Uma resposta inventada.', 'na_fila') RETURNING id INTO n;
    ASSERT ml.motivo_de_descarte(n) IS NULL, 'a resposta a quem escreveu caiu';
    -- O "libera", com a orientação: a mesma mensagem não volta a escalar, e a orientação vai à resposta, também fora da empresa.
    v := ml.liberar_contato(s, 'diga que já apagamos');
    ASSERT (v->>'ok')::boolean AND (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'o libera: ' || v::text;
    r := ml.supervisao((v->>'mensagem_id')::bigint, k, 'nova');
    ASSERT r->>'caminho' = 'seguir' AND r->>'de' = 'jean' AND r->>'orientacao' <> '', 'a orientação se perdeu: ' || r::text;
    ASSERT ml.motivo_de_descarte(m) IS NULL, 'resolvido, continuou preso';
    -- A conversa segurada que já esperava por outro motivo: o pedido chega ao Jean do mesmo jeito, uma vez.
    PERFORM ml.escalar_contato(k, NULL, 'escalar', 'preco', 'Uma pergunta de preço.');
    UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
    r := ml.receber_e_atender(h, h, false, 'quero que apaguem tudo sobre mim', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'aviso' = 'escalada' AND r->>'detalhe' LIKE '%(lgpd)', 'segurada ou pausada, sumiu: ' || r::text;
    ASSERT (SELECT count(*) = 1 AND bool_and(tipo = 'lgpd') FROM ml.escaladas WHERE contato_id = k AND estado = 'esperando'), 'a escalada antiga não virou LGPD';
    r := ml.receber_e_atender(h, h, false, 'já pedi, apaguem meu nome', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'nada' AND COALESCE(r->>'aviso', '') = '', 'avisou de novo: ' || r::text;
    -- Quem já saiu e volta para pedir.
    PERFORM ml.registrar_saida(h); UPDATE ml.escaladas SET estado = 'usada' WHERE contato_id IN (k, k2);
    r := ml.receber_e_atender(h, h, false, 'apaguem meus dados', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'nada' AND r->>'aviso' = 'escalada', 'quem já saiu: ' || r::text;
  END LOOP;

  -- 3. O áudio ainda sem texto, o grupo e a lista dos que ela não responde seguem como antes.
  r := '{"acao": "transcrever"}'; ASSERT ml.entrada_sobre_os_dados(r, h, false, 'apaguem meus dados') = r, 'o áudio';
  r := '{"acao": "ia"}'; ASSERT ml.entrada_sobre_os_dados(r, h, true, 'apaguem meus dados') = r, 'o grupo';
  r := '{"acao": "ignorar"}'; ASSERT ml.entrada_sobre_os_dados(r, h, false, 'apaguem meus dados') = r, 'a lista';
END
$t$;
ROLLBACK;
