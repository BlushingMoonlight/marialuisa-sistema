-- Dados inventados. Teste: o Jean de prontidão quando alguém em teste ou configurando a RXSync pede ajuda ou trava
-- (DEC-535, trava 166): quem conta e quem não conta, um aviso por assunto, o segundo só se piorar; sql/284.
BEGIN;
CREATE FUNCTION pg_temp.fala(p_k bigint, p_dir text, p_texto text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT p_k, k.numero_hmac, p_dir, p_texto, CASE p_dir WHEN 'saida' THEN 'enviada' ELSE 'recebida' END, CASE p_dir WHEN 'saida' THEN now() END
  FROM ml.contatos k WHERE k.id = p_k RETURNING id $f$;
DO $t$
DECLARE
  h text[] := ARRAY(SELECT encode(sha256(convert_to('i284' || g, 'UTF8')), 'hex') FROM generate_series(1, 7) g);
  r jsonb; d jsonb; m bigint; k bigint[]; msg bigint; x text; n int;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.resumo_dia';
  r := ml.criar_missao(jsonb_build_object('objetivo','Missão inventada 284','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        (SELECT jsonb_agg(jsonb_build_object('tipo','pessoa','nome', (ARRAY['Ana','Bia','Caio','Davi','Eva','Fabio','Gina'])[g] || ' Sobrenome Exemplo','numero','11 3456-71' || '0' || g,
           'numero_hmac',h[g],'origem','indicacao_jean','origem_detalhe','s','base_legal','b')) FROM generate_series(1, 7) g));
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  k := ARRAY(SELECT c.id FROM ml.contatos c WHERE c.missao_id = m ORDER BY c.nome);
  UPDATE ml.contatos SET estado = 'respondeu', ativo = true, marca = 'rxsync', papel_negocio = 3 WHERE missao_id = m;
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k[6];
  -- A Ana e o Caio começaram o cadastro no site; a Bia só fez o mini teste.
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal)
  VALUES (k[1], 'rxsync', 'ficha.iniciada', true, 'b'), (k[3], 'rxsync', 'ficha.concluida', true, 'b'), (k[7], 'rxsync', 'ficha.iniciada', true, 'b'), (k[2], 'rxsync', 'mini_teste.concluido', true, 'b');

  -- 1. O texto: o que é ajuda e o que não é.
  FOREACH x IN ARRAY ARRAY['Não consigo conectar o WhatsApp', 'deu erro aqui', 'A assistente não respondeu', 'travei no passo 3', 'o QR não carrega', 'o código não chegou', 'a senha não entra', 'não deu certo', 'Não aparece o QR',
      'Já consegui conectar, mas deu erro na agenda', 'não consigo conectar desde ontem', 'O e-mail com o link ainda não chegou', 'deu ruim aqui', 'Continua sem funcionar', 'Tentei três vezes e nada', 'O QR expirou', 'Tá tudo travado aqui',
      'Não consigo conectar hoje de jeito nenhum', 'Tentei de novo e não foi'] LOOP
    ASSERT ml.sinal_de_ajuda(x) = 'travou', x || ': ' || COALESCE(ml.sinal_de_ajuda(x), 'nada');
  END LOOP;
  FOREACH x IN ARRAY ARRAY['Me ajuda?', 'faz isso pra mim', 'Como eu conecto a agenda?', 'não sei o que colocar', 'vocês configuram pra mim?', 'Socorro', 'onde eu clico?', 'Obrigada, mas preciso de ajuda com a agenda', 'Não achei o menu', 'Como faz pra conectar?', 'Socorrooo', 'Vocês podem me ajudar?', 'Tem como me ajudar com isso?'] LOOP
    ASSERT ml.sinal_de_ajuda(x) = 'pediu_ajuda', x || ': ' || COALESCE(ml.sinal_de_ajuda(x), 'nada');
  END LOOP;
  FOREACH x IN ARRAY ARRAY['Quero falar com uma pessoa', 'alguém pode me ligar?', 'Podem me ligar?', 'Tem alguém aí pra me atender?', 'Quero uma pessoa de verdade'] LOOP
    ASSERT ml.sinal_de_ajuda(x) = 'quer_pessoa', x || ': ' || COALESCE(ml.sinal_de_ajuda(x), 'nada');
  END LOOP;
  FOREACH x IN ARRAY ARRAY['Quanto custa?', 'Integra com o iClinic?', 'não consigo falar agora, estou em consulta', 'Deu certo, obrigada', 'Funcionou!', 'Vou testar amanhã', 'não respondeu ainda porque estou viajando',
      'Não deu erro nenhum, tudo certo', 'Não consigo abrir agora, vejo à noite', 'Não consigo testar hoje, amanhã eu faço', 'Já consegui, não preciso de ajuda', 'Uma ajuda e tanto, valeu',
      'Não sei como agradecer', 'Você me ajudou muito, obrigada', 'A clínica ainda não abriu', 'Sem erro nenhum por aqui', 'Vocês não funcionam aos domingos?',
      'Não consigo entrar agora, tô atendendo', 'Não consegui testar ainda, tava na correria', 'Minha secretária vai me ajudar com isso', 'Meu marido me ajuda com isso', 'Tentei ligar pro paciente e nada'] LOOP
    ASSERT ml.sinal_de_ajuda(x) IS NULL, x || ': ' || ml.sinal_de_ajuda(x);
  END LOOP;
  -- Quem diz que começou, e o que é de outro lugar.
  FOREACH x IN ARRAY ARRAY['Criei a conta agora', 'Já fiz o cadastro no site', 'Estou testando', 'Estou configurando a assistente', 'Comecei o teste ontem', 'Estou no passo 2', 'Abri a conta e preenchi o formulário', 'Acabei de criar minha conta', 'Já me cadastrei', 'Tô no meio da configuração',
      'Estou preenchendo o formulário', 'Estou testando faz dois dias', 'Estou conectando o WhatsApp'] LOOP
    ASSERT ml.disse_que_comecou(x), 'não contou: ' || x;
  END LOOP;
  FOREACH x IN ARRAY ARRAY['Estamos testando outro sistema', 'Fiz a conta aqui e ficou caro', 'Já fiz um cadastro na prefeitura', 'Abri uma conta no banco', 'Quero começar o teste', 'Estou testando um outro robô', 'Quanto custa?', 'Estou preenchendo a ficha do convênio', 'Já me cadastrei na prefeitura',
      'Estou configurando o computador novo', 'Estou preenchendo o formulário do convênio', 'Fiz o cadastro dos pacientes na planilha'] LOOP
    ASSERT NOT ml.disse_que_comecou(x), 'contou: ' || x;
  END LOOP;
  ASSERT ml.passo_da_ajuda('o QR code não aparece') = 'whatsapp' AND ml.passo_da_ajuda('como ponho os horários na agenda') = 'agenda'
     AND ml.passo_da_ajuda('esqueci a senha') = 'conta' AND ml.passo_da_ajuda('deu erro') = 'outro', 'o passo';

  -- 2. Quem começou e travou: avisa, com quem é, o passo e a frase, mesmo sem a IA marcar.
  msg := pg_temp.fala(k[1], 'entrada', 'Não consigo conectar o WhatsApp, o QR não aparece');
  PERFORM pg_temp.fala(k[1], 'saida', 'Vamos juntas, abra a tela de conexão');
  r := ml.ajuda_na_rxsync(k[1], msg, 'nao', '');
  ASSERT (r->>'avisar')::boolean, 'quem travou não avisou: ' || r::text;
  d := (r->>'detalhe')::jsonb;
  ASSERT d->>'nome' = 'Ana' AND d->>'marca' = 'RXSync' AND d->>'final' = '7101' AND d->>'passo' = 'whatsapp' AND d->>'sinal' = 'travou'
     AND d->>'frase' LIKE 'Não consigo conectar%' AND (d->>'ajudando')::boolean AND NOT (d->>'piorou')::boolean, 'o detalhe: ' || d::text;
  ASSERT d::text NOT LIKE '%Sobrenome%' AND d::text NOT LIKE '%3456%', 'levou o sobrenome ou o número';
  ASSERT NOT ml.aviso_para_o_resumo('ajuda_no_teste', m, r->>'detalhe'), 'a ajuda foi para o resumo';
  -- Não pausou nem abriu escalada.
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k[1]) AND NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k[1]), 'pausou ou escalou';

  -- 3. Um por assunto: a mesma mensagem e a mensagem seguinte sem piorar não repetem; travou de novo depois da ajuda, o segundo; o terceiro, nunca.
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'travou', 'whatsapp')->>'avisar')::boolean, 'a mesma mensagem duas vezes';
  msg := pg_temp.fala(k[1], 'entrada', 'Como faço para abrir essa tela?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'whatsapp')->>'avisar')::boolean, 'repetiu sem piorar';
  PERFORM pg_temp.fala(k[1], 'saida', 'É no menu');
  msg := pg_temp.fala(k[1], 'entrada', 'Ainda não consigo conectar');
  r := ml.ajuda_na_rxsync(k[1], msg, 'travou', 'whatsapp');
  ASSERT (r->>'avisar')::boolean AND ((r->>'detalhe')::jsonb->>'piorou')::boolean, 'travou de novo: ' || r::text;
  PERFORM pg_temp.fala(k[1], 'saida', 'Tente de novo');
  msg := pg_temp.fala(k[1], 'entrada', 'Quero falar com uma pessoa, não conecta');
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'quer_pessoa', 'whatsapp')->>'avisar')::boolean, 'o terceiro aviso';
  -- O teto é por pessoa: outro assunto no mesmo dia não abre outro aviso; no dia seguinte, abre; o mesmo assunto, não.
  PERFORM pg_temp.fala(k[1], 'saida', 'Vou te ajudar');
  msg := pg_temp.fala(k[1], 'entrada', 'Agora me ajuda com o formulário?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'formulario')->>'avisar')::boolean, 'o terceiro aviso do dia, de outro assunto';
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '26 hours' WHERE contato_id = k[1];
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'whatsapp')->>'avisar')::boolean, 'o mesmo assunto no dia seguinte';
  ASSERT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'formulario')->>'avisar')::boolean, 'o assunto novo no dia seguinte';
  -- Num dia novo, quem trava ou pede uma pessoa avisa uma vez, mesmo com o assunto já avisado, e o passo que não se sabe não cala.
  INSERT INTO ml.ajudas_avisadas (contato_id, passo, sinal, mensagem_id, avisada_em)
  SELECT k[1], 'outro', 'travou', 1, now() - interval '3 days' FROM generate_series(1, 2);
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '3 days' WHERE contato_id = k[1];
  msg := pg_temp.fala(k[1], 'entrada', 'Não consigo conectar o WhatsApp');
  ASSERT (ml.ajuda_na_rxsync(k[1], msg, 'travou', 'whatsapp')->>'avisar')::boolean, 'travou 3 dias depois, com o assunto já avisado';
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '2 days' WHERE contato_id = k[1];
  PERFORM pg_temp.fala(k[1], 'saida', 'Certo');
  msg := pg_temp.fala(k[1], 'entrada', 'Quero falar com uma pessoa');
  ASSERT (ml.ajuda_na_rxsync(k[1], msg, 'quer_pessoa', '')->>'avisar')::boolean, 'pediu uma pessoa noutro dia';
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '2 days' WHERE contato_id = k[1];
  PERFORM pg_temp.fala(k[1], 'saida', 'Certo');
  msg := pg_temp.fala(k[1], 'entrada', 'Me ajuda com a agenda?');
  ASSERT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'agenda')->>'avisar')::boolean, 'um passo novo, depois de avisos sem passo';
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '2 days' WHERE contato_id = k[1];
  PERFORM pg_temp.fala(k[1], 'saida', 'Certo');
  msg := pg_temp.fala(k[1], 'entrada', 'Me ajuda de novo com a agenda?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[1], msg, 'pediu_ajuda', 'agenda')->>'avisar')::boolean, 'o mesmo pedido de ajuda em 7 dias';
  -- Dez mensagens de configuração, cada uma de um passo, com a Maria respondendo: um aviso.
  n := 0;
  FOREACH x IN ARRAY ARRAY['Como eu conecto o WhatsApp?', 'Como eu coloco os horários da agenda?', 'Onde eu preencho o formulário?', 'Como eu mudo a senha?', 'Como eu testo a assistente?',
      'Onde eu vejo o painel?', 'Como faço o pagamento?', 'Como eu coloco o CNPJ no cadastro?', 'Me ajuda com o menu?', 'Como ativo?'] LOOP
    msg := pg_temp.fala(k[7], 'entrada', x);
    IF (ml.ajuda_na_rxsync(k[7], msg, 'pediu_ajuda', '')->>'avisar')::boolean THEN n := n + 1; END IF;
    PERFORM pg_temp.fala(k[7], 'saida', 'É assim');
  END LOOP;
  ASSERT n = 1, 'dez mensagens de configuração deram ' || n || ' avisos';
  msg := pg_temp.fala(k[7], 'entrada', 'Deu erro na senha');
  ASSERT (ml.ajuda_na_rxsync(k[7], msg, 'travou', 'conta')->>'avisar')::boolean, 'travou depois da ajuda';
  msg := pg_temp.fala(k[7], 'entrada', 'Quero falar com uma pessoa');
  ASSERT NOT (ml.ajuda_na_rxsync(k[7], msg, 'quer_pessoa', '')->>'avisar')::boolean, 'o terceiro do dia';

  -- 4. Travou duas vezes sem ela ter respondido no meio: não é piora; pedir uma pessoa é.
  msg := pg_temp.fala(k[3], 'entrada', 'deu erro na senha');
  ASSERT (ml.ajuda_na_rxsync(k[3], msg, '', '')->>'avisar')::boolean, 'o erro na senha';
  msg := pg_temp.fala(k[3], 'entrada', 'deu erro na senha de novo');
  ASSERT NOT (ml.ajuda_na_rxsync(k[3], msg, 'travou', 'conta')->>'avisar')::boolean, 'dois avisos antes da resposta';
  msg := pg_temp.fala(k[3], 'entrada', 'alguém pode me ajudar com a senha?');
  ASSERT (ml.ajuda_na_rxsync(k[3], msg, '', '')->>'avisar')::boolean, 'pediu uma pessoa';

  -- 5. Quem ainda não começou: a dúvida comum não conta, com ou sem a IA; quando diz que começou, conta.
  msg := pg_temp.fala(k[2], 'entrada', 'Me ajuda a entender, quanto custa e integra com a minha agenda?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[2], msg, 'nao', '')->>'avisar')::boolean, 'a dúvida de preço avisou';
  ASSERT NOT (ml.ajuda_na_rxsync(k[2], msg, 'pediu_ajuda', 'agenda')->>'avisar')::boolean, 'a dúvida de preço avisou pela IA';
  msg := pg_temp.fala(k[2], 'entrada', 'Como eu configuro isso?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[2], msg, 'nao', '')->>'avisar')::boolean, 'quem não começou avisou pelo texto';
  -- O lead frio e quem escreve à secretária, com a IA marcando travou ou quer uma pessoa: nada.
  FOREACH x IN ARRAY ARRAY['travou', 'quer_pessoa', 'pediu_ajuda'] LOOP
    ASSERT NOT (ml.ajuda_na_rxsync(k[2], msg, x, 'whatsapp')->>'avisar')::boolean, 'quem não começou, com a IA marcando ' || x;
  END LOOP;
  msg := pg_temp.fala(k[2], 'entrada', 'Não consigo responder os pacientes, quero falar com uma pessoa');
  ASSERT NOT (ml.ajuda_na_rxsync(k[2], msg, 'quer_pessoa', '')->>'avisar')::boolean, 'o lead frio que quer uma pessoa';
  msg := pg_temp.fala(k[2], 'entrada', 'Criei a conta agora e deu erro');
  ASSERT (ml.ajuda_na_rxsync(k[2], msg, 'nao', '')->>'avisar')::boolean, 'quem disse que começou';
  -- Não entendeu duas vezes: na segunda.
  PERFORM pg_temp.fala(k[4], 'entrada', 'Estou no teste');
  msg := pg_temp.fala(k[4], 'entrada', 'Não entendi');
  ASSERT NOT (ml.ajuda_na_rxsync(k[4], msg, 'nao', '')->>'avisar')::boolean, 'o primeiro não entendi';
  PERFORM pg_temp.fala(k[4], 'saida', 'Explico de outro jeito');
  msg := pg_temp.fala(k[4], 'entrada', 'Continuo sem saber, não entendi');
  r := ml.ajuda_na_rxsync(k[4], msg, 'nao', '');
  ASSERT (r->>'avisar')::boolean AND (r->>'detalhe')::jsonb->>'sinal' = 'travou', 'não entendeu duas vezes: ' || r::text;

  -- 6. Ela não soube responder, e a pergunta ao Jean já vai na hora: um aviso só, e o assunto conta como avisado. A retida que
  -- foi para o resumo não esconde a ajuda.
  UPDATE ml.contatos SET papel_negocio = 2 WHERE id = k[5];
  -- Quem já é cliente e pergunta preço: a IA marcou, mas não é pedido de ajuda.
  msg := pg_temp.fala(k[5], 'entrada', 'Qual o valor do outro plano?');
  ASSERT NOT (ml.ajuda_na_rxsync(k[5], msg, 'pediu_ajuda', '')->>'avisar')::boolean, 'o preço, de quem já começou';
  msg := pg_temp.fala(k[5], 'entrada', 'Me ajuda com a agenda?');
  r := ml.ajuda_na_rxsync(k[5], msg, 'pediu_ajuda', 'agenda', 'pergunta_ao_jean', '{}');
  ASSERT NOT (r->>'avisar')::boolean AND r->>'motivo' = 'ja_vai_outro_aviso', 'dois avisos da mesma mensagem: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.ajudas_avisadas WHERE contato_id = k[5] AND passo = 'agenda'), 'o assunto não ficou marcado';
  UPDATE ml.ajudas_avisadas SET avisada_em = now() - interval '26 hours' WHERE contato_id = k[5];
  msg := pg_temp.fala(k[5], 'entrada', 'Me ajuda com o pagamento?');
  ASSERT (ml.ajuda_na_rxsync(k[5], msg, 'pediu_ajuda', 'pagamento', 'resposta_retida', '{"resposta_pronta":"x"}')->>'avisar')::boolean, 'a do resumo escondeu a ajuda';

  -- 7. A AVX, a resposta automática e a mensagem de iniciativa dela: nada.
  msg := pg_temp.fala(k[6], 'entrada', 'Não consigo configurar, me ajuda');
  ASSERT NOT (ml.ajuda_na_rxsync(k[6], msg, 'travou', 'outro')->>'avisar')::boolean, 'a AVX avisou';
  msg := pg_temp.fala(k[3], 'entrada', 'Não consigo entrar no painel');
  UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = msg;
  ASSERT NOT (ml.ajuda_na_rxsync(k[3], msg, 'travou', 'painel')->>'avisar')::boolean, 'a automática avisou';
  ASSERT NOT (ml.ajuda_na_rxsync(k[3], NULL, 'travou', 'painel')->>'avisar')::boolean, 'sem mensagem da pessoa';
END
$t$;
ROLLBACK;
