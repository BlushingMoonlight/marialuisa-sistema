-- Teste: a promessa vira pendência (sql/276; DEC-527; trava 160). Dados inventados.
-- As frases dos dois lados; só o que saiu de verdade abre; o que fecha e o que não fecha; o pedido por e-mail; o Jean pelo
-- CRM; quem saiu e quem foi esquecido; o prazo de 1 dia útil; o aviso uma vez; e a "Ler estado" sem o endereço.
BEGIN;
CREATE TEMP TABLE casos (texto text, espera text);
INSERT INTO casos (texto, espera) VALUES
  -- É promessa.
  ('A equipe manda a proposta.', 'mandar'),
  ('A equipe te manda a apresentação por e-mail.', 'mandar'),
  ('Passo pra equipe te mandar.', 'mandar'),
  ('Passo para a equipe lhe enviar a proposta.', 'mandar'),
  ('Certo, passo pra equipe da AVX te mandar.', 'mandar'),
  ('Vou pedir pra equipe te enviar o orçamento.', 'mandar'),
  ('Já passei pra equipe, e eles te respondem.', 'retorno'),
  ('Vou confirmar.', 'retorno'),
  ('Vou confirmar aqui e já volto a falar com você.', 'retorno'),
  ('Boa pergunta, vou confirmar com a equipe e te aviso.', 'retorno'),
  ('Vou confirmar com a equipe se dá pra incluir o seu convênio.', 'retorno'),
  ('Vou confirmar se você entra nessa condição e já te retorno.', 'retorno'),
  ('Te conto depois.', 'retorno'),
  ('Depois eu te conto como ficou.', 'retorno'),
  ('Já te retorno.', 'retorno'),
  ('já te retorno com isso', 'retorno'),
  ('Já volto a falar com você.', 'retorno'),
  ('Te retorno ainda hoje.', 'retorno'),
  ('Retorno amanhã com a resposta.', 'retorno'),
  ('Eu vejo isso com a equipe e te falo.', 'retorno'),
  ('Vou ver com a equipe e te falo.', 'retorno'),
  ('Vou verificar isso pra você.', 'retorno'),
  ('Deixa eu confirmar com a equipe e já te digo.', 'retorno'),
  ('Fico de te confirmar o valor.', 'retorno'),
  ('A equipe entra em contato com você.', 'retorno'),
  ('A equipe da RXSync te chama por aqui.', 'retorno'),
  ('A equipe da AVX vai te ligar amanhã.', 'retorno'),
  ('Alguém da equipe te responde.', 'retorno'),
  ('A equipe confirma com você o horário.', 'retorno'),
  ('Assim que a equipe confirmar, te aviso.', 'retorno'),
  ('Te aviso assim que tiver a resposta.', 'retorno'),
  ('Amanhã eu te chamo e a gente vê.', 'retorno'),
  ('A gente te retorna na segunda.', 'retorno'),
  ('Te mando a proposta amanhã.', 'mandar'),
  ('Te mando por e-mail ainda hoje.', 'mandar'),
  ('Vou te mandar o orçamento.', 'mandar'),
  ('Você recebe a proposta por e-mail.', 'mandar'),
  ('Te mando amanhã cedo, tudo bem?', 'mandar'),
  ('Vou confirmar com a equipe e te aviso, qual o melhor horário pra você?', 'retorno'),
  ('Vou confirmar com a equipe, e se quiser já te mando o link do teste.', 'retorno'),
  ('Entendi, Fulana. Sobre o preço, vou confirmar. Enquanto isso, quer ver como funciona?', 'retorno'),
  ('Oi! Tudo bem? Passei pra equipe e eles te chamam.', 'retorno'),
  ('Vou falar com a equipe e te dou um retorno.', 'retorno'),
  ('Nossa equipe envia a proposta ainda hoje.', 'mandar'),
  ('Encaminho pra equipe, que te responde.', 'retorno'),
  ('Tá bom, vou perguntar pra equipe.', 'retorno'),
  ('Te mando o material em breve.', 'mandar'),
  ('Lhe envio o contrato na sexta-feira.', 'mandar'),
  ('Vou checar aqui e te respondo já já.', 'retorno'),
  ('Essa eu não sei de cabeça, vou confirmar e te falo.', 'retorno'),
  ('Não tenho essa informação agora, a equipe te responde ainda hoje.', 'retorno'),
  ('A equipe vai te mandar tudo certinho.', 'mandar'),
  ('Pode deixar, a equipe envia.', 'mandar'),
  ('Anotado, eu aviso a equipe e eles entram em contato.', 'retorno'),
  ('Já avisei a equipe aqui.', 'retorno'),
  ('Vou passar seu contato pra equipe.', 'retorno'),
  ('Combinado, te chamo na quinta então.', 'retorno'),
  ('Te chamo na segunda de manhã.', 'retorno'),
  ('Pedi pra equipe conferir isso.', 'retorno'),
  ('Assim que eu souber, te conto.', 'retorno'),
  ('A equipe da AVX monta o orçamento e te manda.', 'mandar'),
  ('Vou verificar com a equipe se a gente atende a sua cidade.', 'retorno'),
  ('Vou levantar isso e volto a falar com você.', 'retorno'),
  ('Te mando os detalhes mais tarde.', 'mandar'),
  ('A equipe liga pra você amanhã.', 'retorno'),
  ('Você vai receber o orçamento da equipe.', 'mandar'),
  ('Logo a equipe fala com você.', 'retorno'),
  ('vou ver isso e te aviso', 'retorno'),
  ('Deixa comigo, já te respondo sobre o desconto.', 'retorno'),
  ('Hoje a equipe já te retorna.', 'retorno'),
  ('Tô confirmando com a equipe.', 'retorno'),
  ('A equipe vai confirmar a data da reunião com você.', 'retorno'),
  ('Quando sair o resultado, a gente te avisa.', 'retorno'),
  ('Avisei a equipe.', 'retorno'),
  ('Vou confirmar com a equipe, pode ser?', 'retorno'),
  ('Vou confirmar o preço pra você, tá?', 'retorno'),
  ('Se for assim, vou confirmar com a equipe e te aviso.', 'retorno'),
  ('A equipe entrará em contato.', 'retorno'),
  ('Encaminhei para a equipe.', 'retorno'),
  ('Alguém do time te responde.', 'retorno'),
  ('Vou pedir para te enviarem o orçamento.', 'mandar'),
  ('Te dou uma resposta hoje à tarde.', 'retorno'),
  ('O time te manda a proposta.', 'mandar'),
  ('A equipe te enviará o contrato.', 'mandar'),
  ('Pedi pra te ligarem.', 'retorno'),
  ('Passei pro time aqui.', 'retorno'),
  ('Vou te dar uma posição amanhã.', 'retorno'),
  ('A equipe te responderá em breve.', 'retorno'),
  ('Vou ver isso com a equipe, viu?', 'retorno'),
  -- Não é promessa: a oferta, a pergunta, a condição, a negação, o que já foi, o produto e a equipe da clínica.
  ('Se quiser, eu te mostro.', NULL),
  ('Se quiser eu te mostro como funciona.', NULL),
  ('Se você preferir por e-mail, a equipe manda.', NULL),
  ('Te mando amanhã, se quiser.', NULL),
  ('A equipe te liga, se você me passar o número.', NULL),
  ('Assim que você me passar o e-mail, a equipe te manda.', NULL),
  ('Quer que a equipe te mande a proposta?', NULL),
  ('Quer que eu confirme com a equipe?', NULL),
  ('Posso te mandar o link?', NULL),
  ('Posso pedir pra equipe te ligar.', NULL),
  ('Posso confirmar com a equipe e te retornar, pode ser?', NULL),
  ('Te mando amanhã, pode ser?', NULL),
  ('A equipe te manda por e-mail?', NULL),
  ('Vou confirmar com a equipe?', NULL),
  ('Te mando o link aqui: https://exemplo.com.br/contratar', NULL),
  ('Te mando a apresentação aqui.', NULL),
  ('Te passo o link por aqui mesmo.', NULL),
  ('Vou te mandar o link agora.', NULL),
  ('Não vou confirmar nada sem a equipe.', NULL),
  ('A equipe não manda por e-mail.', NULL),
  ('A equipe já mandou a proposta.', NULL),
  ('Te mandei a proposta ontem.', NULL),
  ('Já confirmei com a equipe, dá sim.', NULL),
  ('A assistente confirma a consulta e manda o lembrete um dia antes.', NULL),
  ('Ela responde o paciente e já marca o horário.', NULL),
  ('O sistema avisa o paciente e retorna a mensagem.', NULL),
  ('O paciente recebe a confirmação na hora.', NULL),
  ('Ela manda "vou confirmar e já te retorno" para o paciente.', NULL),
  ('A sua equipe confirma os horários pelo painel.', NULL),
  ('A equipe da clínica responde quando o caso é clínico.', NULL),
  ('A equipe do consultório manda a receita.', NULL),
  ('A equipe da RXSync, que cuida pessoalmente da implantação.', NULL),
  ('A equipe te mostra tudo na reunião.', NULL),
  ('A equipe responde em horário comercial.', NULL),
  ('Te conto como funciona: ela atende o WhatsApp da clínica.', NULL),
  ('O retorno do paciente é marcado pela assistente.', NULL),
  ('O lembrete sai um dia antes e confirma a consulta.', NULL),
  ('Te aviso que o teste é de 7 dias.', NULL),
  ('Só pra confirmar, você atende por convênio?', NULL),
  ('Vou confirmar se entendi: são dois dentistas?', NULL),
  ('Combinado!', NULL),
  ('Obrigada, qualquer coisa me chama.', NULL),
  ('Qualquer dúvida, é só me falar.', NULL),
  ('São 7 dias grátis, sem cartão, e eu te ajudo a configurar por aqui. Quer testar?', NULL),
  ('Quando você quiser, te mando o link.', NULL),
  ('Me passa o seu e-mail?', NULL),
  ('Qual e-mail a equipe usa?', NULL),
  ('Você manda a foto pra gente?', NULL),
  ('Fico no aguardo.', NULL),
  ('O cadastro leva 5 minutos e a assistente já começa a responder.', NULL),
  ('Depois do teste, custa um valor por mês, sem fidelidade.', NULL),
  ('Eu não te ligo sem combinar.', NULL),
  ('A equipe nunca envia senha por aqui.', NULL),
  ('Pra confirmar o horário, é só responder sim.', NULL),
  ('Vou direto ao ponto: quer testar?', NULL),
  ('Vou ser sincera, a RXSync não faz isso hoje.', NULL),
  ('Caso prefira, a equipe te liga.', NULL),
  ('A equipe manda a mensagem e o paciente responde.', NULL),
  ('No teste você recebe o material de configuração.', NULL),
  ('Vou ver aqui: vocês são três dentistas, certo?', NULL),
  ('A equipe te envia o contrato só depois do teste, se você decidir seguir.', NULL),
  ('A equipe te responde pelo suporte sempre que precisar.', NULL),
  ('A equipe te liga depois do teste.', NULL),
  ('A equipe do time da clínica responde.', NULL),
  ('O seu time confirma os horários.', NULL),
  ('Se for pra confirmar, me avisa.', NULL),
  ('Posso confirmar com a equipe, tá?', NULL),
  ('Toda vez que alguém marca, a equipe te avisa.', NULL),
  ('Depois de contratar, a equipe te manda o contrato.', NULL),
  ('Com o plano você recebe o material.', NULL),
  ('Durante o teste, a equipe te responde por aqui.', NULL),
  ('Você pode confirmar com a sua equipe e me falar depois?', NULL),
  ('Se precisar de ajuda, a equipe te chama.', NULL),
  ('A equipe manda bem, viu?', NULL),
  ('O paciente manda mensagem e ela responde na hora.', NULL),
  ('Ela confirma os horários e a equipe só acompanha.', NULL),
  ('Quando o paciente pede remarcação, ela avisa a equipe da clínica.', NULL),
  ('A assistente passa o caso para a equipe quando não sabe.', NULL),
  ('Ela encaminha para a equipe o que foge do combinado.', NULL),
  ('Aviso a equipe quando chega um paciente novo?', NULL),
  ('Você recebe um aviso quando ela passa a conversa para a equipe.', NULL),
  ('Ela te avisa no WhatsApp quando alguém marca.', NULL),
  ('A cada mensagem ela confirma e te avisa.', NULL),
  ('Vou te explicar rapidinho como funciona.', NULL),
  ('Vou te mostrar um exemplo.', NULL),
  ('Te explico: são 7 dias grátis.', NULL),
  ('Te mando um exemplo aqui embaixo.', NULL),
  ('Prefere que eu te chame amanhã?', NULL),
  ('Fica à vontade, não vou insistir.', NULL),
  ('Não vou te mandar mais mensagem.', NULL),
  ('Eu ia confirmar com a equipe, mas já tenho a resposta: atende sim.', NULL),
  ('Confirmei com a equipe e dá pra fazer.', NULL),
  ('A equipe confirmou que atende a sua cidade.', NULL),
  ('Você consegue me mandar a planta?', NULL),
  ('Me manda a planta que eu olho com calma.', NULL),
  ('Se a equipe confirmar, começa amanhã.', NULL),
  ('Com o teste você vê a assistente responder ainda hoje.', NULL),
  ('Ela confirma a consulta amanhã e te avisa se alguém faltar.', NULL),
  ('Consigo te mandar o link agora.', NULL),
  ('Se topar, amanhã eu te chamo pra configurar.', NULL),
  ('Amanhã ela já responde sozinha.', NULL),
  ('Faz sentido, muita clínica passa por isso.', NULL),
  ('A equipe faz a reunião com você, sem compromisso.', NULL),
  ('A equipe passa a planta para o projeto 3D.', NULL),
  ('Aqui é a Maria, da AVX. A nossa equipe projeta e instala.', NULL),
  ('A equipe te passa os valores na reunião.', NULL);
DO $t$
DECLARE x record; y record; v text;
BEGIN
  FOR x IN SELECT * FROM casos LOOP
    SELECT string_agg(DISTINCT q.tipo, ',') INTO v FROM ml.promessas_no_texto(x.texto) q;
    ASSERT v IS NOT DISTINCT FROM x.espera, 'a frase "' || x.texto || '": ' || COALESCE(v, 'nada') || ', e não ' || COALESCE(x.espera, 'nada');
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.promessas_no_texto(ml.oferta_direta_texto('a') || ' ' || ml.oferta_direta_texto('b'))) = 0, 'a abertura aprovada conta como promessa';
  ASSERT (SELECT count(*) FROM ml.promessas_no_texto(NULL)) = 0, 'o texto vazio';
  ASSERT (SELECT prometido FROM ml.promessas_no_texto('A equipe te manda em pessoa.exemplo@exemplo.com ainda hoje.')) NOT LIKE '%@%', 'o endereço ficou na frase';

  -- O prazo: 1 dia útil, sem fim de semana nem feriado.
  ASSERT ml.prazo_da_promessa('2026-12-22 15:00-03') = '2026-12-23 15:00-03', 'a terça';
  ASSERT ml.prazo_da_promessa('2026-12-18 15:00-03') = '2026-12-21 15:00-03', 'a sexta';
  ASSERT ml.prazo_da_promessa('2026-12-24 10:00-03') = '2026-12-28 10:00-03', 'a véspera do Natal, numa quinta';
  ASSERT ml.prazo_da_promessa('2026-12-31 10:00-03') = '2027-01-04 10:00-03', 'a véspera do Ano-Novo';

  -- O que o Jean conta ao CRM: o envio fecha o que é de mandar; a resposta dada, o "vou confirmar"; na dúvida, nada.
  FOR y IN SELECT * FROM (VALUES
    ('pode fechar a promessa', ARRAY['retorno', 'mandar', 'email']),
    ('pendência resolvida', ARRAY['retorno', 'mandar', 'email']),
    ('fecha a pendência', ARRAY['retorno', 'mandar', 'email']),
    ('promessa cumprida em 22/12', ARRAY['retorno', 'mandar', 'email']),
    ('já mandamos a proposta', ARRAY['mandar', 'email']),
    ('proposta mandada', ARRAY['mandar', 'email']),
    ('mandei a proposta e não foi aberta', ARRAY['mandar', 'email']),
    ('recebeu a proposta por e-mail em 22/12', ARRAY['mandar', 'email']),
    ('mandei o orçamento hoje', ARRAY['mandar', 'email']),
    ('proposta já foi enviada', ARRAY['mandar', 'email']),
    ('a equipe mandou o contrato', ARRAY['mandar', 'email']),
    ('enviei o material, ficou de olhar', ARRAY['mandar', 'email']),
    ('já recebeu a apresentação', ARRAY['mandar', 'email']),
    ('mandei a proposta, ela quer pensar até sexta', ARRAY['mandar', 'email']),
    ('liguei, está resolvido', ARRAY['retorno']),
    ('respondi que não tem desconto', ARRAY['retorno']),
    ('falei com ela sobre o horário', ARRAY['retorno']),
    ('a equipe ligou e explicou', ARRAY['retorno']),
    ('já foi respondido', ARRAY['retorno']),
    ('mandei a resposta pra ela', ARRAY['retorno']),
    ('recebeu a resposta', ARRAY['retorno']),
    ('avisei que atende convênio', ARRAY['retorno']),
    ('liguei e não atendeu', ARRAY[]::text[]),
    ('falei com ele, quer a proposta até sexta', ARRAY[]::text[]),
    ('confirmei que ele quer a proposta por e-mail', ARRAY[]::text[]),
    ('já avisei que a proposta vai amanhã', ARRAY[]::text[]),
    ('resolvi mandar amanhã', ARRAY[]::text[]),
    ('a equipe ligou, ficou de pensar', ARRAY[]::text[]),
    ('liguei, sem resposta', ARRAY[]::text[]),
    ('ainda não mandei a proposta', ARRAY[]::text[]),
    ('não respondi', ARRAY[]::text[]),
    ('falta mandar a proposta', ARRAY[]::text[]),
    ('prefere falar de manhã', ARRAY[]::text[]),
    ('mandar a proposta até sexta', ARRAY[]::text[]),
    ('a equipe ainda não mandou', ARRAY[]::text[]),
    ('mandei mensagem e não respondeu', ARRAY[]::text[]),
    ('mandei a proposta para a equipe revisar', ARRAY[]::text[]),
    ('encaminhei para a equipe', ARRAY[]::text[]),
    ('proposta não enviada', ARRAY[]::text[]),
    ('a proposta precisa ser enviada', ARRAY[]::text[]),
    ('proposta a ser enviada', ARRAY[]::text[]),
    ('quer a proposta enviada até sexta', ARRAY[]::text[]),
    ('mandei a proposta errada, vou reenviar', ARRAY[]::text[]),
    ('mandei o link, falta a proposta', ARRAY[]::text[]),
    ('mandei a proposta mas o e-mail voltou', ARRAY[]::text[]),
    ('disse que não recebeu a proposta', ARRAY[]::text[]),
    ('recebeu a proposta do concorrente', ARRAY[]::text[]),
    ('não pode fechar a promessa', ARRAY[]::text[]),
    ('a promessa não foi cumprida', ARRAY[]::text[]),
    ('acho que mandei a proposta', ARRAY[]::text[]),
    ('mandei a proposta?', ARRAY[]::text[]),
    ('tentei falar com ela', ARRAY[]::text[]),
    ('ligar amanhã', ARRAY[]::text[]),
    ('cobrar se recebeu a proposta', ARRAY[]::text[]),
    ('confirmar se a proposta foi enviada', ARRAY[]::text[]),
    ('a planta foi enviada', ARRAY[]::text[]),
    ('resolvi que a gente responde segunda', ARRAY[]::text[]),
    ('liguei duas vezes, nada', ARRAY[]::text[]),
    ('proposta enviada pelo concorrente', ARRAY[]::text[]),
    ('', ARRAY[]::text[])) AS z(nota, fecha) LOOP
    ASSERT ml.promessas_cumpridas(y.nota) = y.fecha, 'a nota "' || y.nota || '": ' || ml.promessas_cumpridas(y.nota)::text || ', e não ' || y.fecha::text;
  END LOOP;
  ASSERT ml.promessas_cumpridas(NULL) = '{}', 'a nota vazia';
END
$t$;

DO $t$
DECLARE
  mp bigint; ma bigint; k bigint[] := '{}'; h text[]; v bigint; m bigint; l bigint; e bigint; i integer; r jsonb; q record; d jsonb;
  comercial boolean;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  mp := ml.missao_permanente('rxsync');
  FOR i IN 1..8 LOOP
    h[i] := encode(sha256(convert_to('promessa276' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (mp, 'pessoa', 'Pessoa Inventada ' || i, '5511934' || '276' || '00' || i, h[i], 'site', 'Inventado', 'consentimento', 'respondeu', 'rxsync', 2) RETURNING id INTO v;
    k := k || v;
  END LOOP;

  -- ---------- Só o que saiu ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', 'Vou confirmar com a equipe e te aviso.', 'texto', 'na_fila') RETURNING id INTO m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[1]), 'a mensagem na fila virou pendência';
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'teste' WHERE id = m;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'teste' WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[1]), 'a retida ou a descartada virou pendência';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', 'Vou confirmar com a equipe e te aviso.', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  SELECT * INTO q FROM ml.promessas WHERE contato_id = k[1];
  ASSERT q.tipo = 'retorno' AND q.fechada_em IS NULL AND q.mensagem_id = m AND q.prometido = 'Vou confirmar com a equipe e te aviso.'
     AND q.prazo_em = ml.prazo_da_promessa(q.prometida_em), 'a promessa que saiu: ' || COALESCE(row_to_json(q)::text, 'nada');
  -- A frase da pessoa nunca é promessa dela, e a conversa de sempre não fecha nem duplica.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Vou confirmar com o meu sócio e te aviso.', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[2]), 'a pessoa prometeu, e a pendência ficou com a Maria';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[1], h[1], 'saida', 'Combinado! Já te retorno.', 'texto', 'enviada', now());
  ASSERT (SELECT count(*) = 1 AND bool_and(fechada_em IS NULL AND mensagem_id = m) FROM ml.promessas WHERE contato_id = k[1]), 'a promessa repetida: uma só, com a data da primeira';

  -- ---------- Fecha sozinha: o material (só o "te mando"), a resposta do Jean e o recado ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[1], h[1], 'saida', 'A equipe te manda a apresentação amanhã.', 'texto', 'enviada', now());
  ASSERT (SELECT count(*) FROM ml.promessas WHERE contato_id = k[1] AND fechada_em IS NULL) = 2, 'os dois tipos ficam abertos';
  INSERT INTO ml.materiais (negocio, nome, tipo, mime, tamanho, conteudo) VALUES ('rxsync', 'Material inventado 276', 'pdf', 'application/pdf', 1, '\x00') RETURNING id INTO v;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, material_id) VALUES (k[1], h[1], 'saida', 'Material inventado 276', 'material', 'enviada', now(), v);
  ASSERT (SELECT fechada_por = 'material' FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'mandar')
     AND (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'retorno'), 'o material: fecha o "te manda" e deixa o "vou confirmar"';
  -- A resposta do Jean pela escalada: a mensagem escrita com a orientação dele. A segunda parte dela também não atrapalha.
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado, orientacao, liberada_em) VALUES (k[1], 'perguntar', 'excecao', 'liberada', 'Diga que sim.', now()) RETURNING id INTO e;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[1], h[1], 'saida', 'Atende sim.', 'texto', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'retorno'), 'fechou antes de a resposta sair';
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT fechada_por = 'resposta' FROM ml.promessas WHERE contato_id = k[1] AND tipo = 'retorno'), 'a resposta do Jean não fechou';
  -- O recado fecha tudo, e o recado que promete abre outra.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[2], h[2], 'saida', 'Vou confirmar e te aviso.', 'texto', 'enviada', now());
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (mp, 'recado', true, now()) RETURNING id INTO l;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k[2], h[2], l, 'saida', 'Dá certo, sim. A equipe te manda a proposta amanhã.', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT fechada_por = 'recado' FROM ml.promessas WHERE contato_id = k[2] AND tipo = 'retorno'), 'o recado não fechou';
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[2] AND tipo = 'mandar'), 'a promessa do próprio recado não abriu';
  -- A resposta dele sobre outro assunto não fecha o "te mando"; a que entrega fecha. E a frase do roteiro não é resposta dele.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, liberada_pelo_jean) VALUES (k[2], h[2], 'saida', 'Atende convênio, sim.', 'texto', 'na_fila', true) RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[2] AND tipo = 'mandar'), 'a resposta sobre outro assunto fechou o "te mando"';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[7], h[7], 'saida', 'Vou confirmar e te aviso.', 'texto', 'enviada', now()), (k[7], h[7], 'saida', 'Te mando a proposta amanhã.', 'texto', 'enviada', now());
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado, liberada_em, usada_em, frase_roteiro_em) VALUES (k[7], 'perguntar', 'excecao', 'usada', now(), now(), now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[7], h[7], 'saida', 'Uma frase do roteiro.', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT count(*) FROM ml.promessas WHERE contato_id = k[7] AND fechada_em IS NULL) = 2, 'a frase do roteiro fechou a promessa';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, liberada_pelo_jean) VALUES (k[7], h[7], 'saida', 'Segue a proposta: https://exemplo.com/p', 'texto', 'na_fila', true) RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT count(*) FROM ml.promessas WHERE contato_id = k[7] AND fechada_por = 'resposta') = 2, 'a resposta que entrega não fechou';
  -- As partes da mesma resposta do Jean: a segunda não cumpre o que a primeira prometeu.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, liberada_pelo_jean) VALUES (k[3], h[3], 'saida', 'Vou confirmar a data e te aviso.', 'texto', 'na_fila', true) RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, parte_de) VALUES (k[3], h[3], 'saida', 'Bom dia.', 'texto', 'enviada', now(), m);
  ASSERT (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[3]), 'a parte da mesma mensagem fechou a promessa dela';

  -- ---------- O pedido por e-mail ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k[4], h[4], 'entrada', 'Manda a proposta por e-mail?', 'recebida', now() - interval '3 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[4], h[4], 'saida', 'Passo pra equipe te mandar.', 'texto', 'enviada', now());
  SELECT * INTO q FROM ml.promessas WHERE contato_id = k[4];
  ASSERT q.tipo = 'email' AND q.pedido = 'proposta' AND q.email IS NULL, 'o pedido por e-mail, ainda sem o endereço: ' || COALESCE(row_to_json(q)::text, 'nada');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'É Pessoa.Inventada@exemplo.com, obrigada', 'recebida');
  ASSERT (SELECT email FROM ml.promessas WHERE contato_id = k[4]) = 'pessoa.inventada@exemplo.com', 'o endereço que chegou depois';
  -- O endereço na mesma mensagem do pedido.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k[5], h[5], 'entrada', 'Pode mandar o material em outra.pessoa@exemplo.com', 'recebida', now() - interval '1 minute');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em) VALUES (k[5], h[5], 'saida', 'Combinado, a equipe manda.', 'texto', 'enviada', now());
  ASSERT (SELECT tipo = 'email' AND pedido = 'material' AND email = 'outra.pessoa@exemplo.com' FROM ml.promessas WHERE contato_id = k[5]), 'o endereço junto do pedido';
  ASSERT ml.email_no_texto('contato' || '@rxsync.com.br') IS NULL AND ml.email_no_texto('sem endereço @ aqui') IS NULL, 'um endereço que não é o da pessoa';

  -- ---------- A "Ler estado": o total e as vencidas no resumo, todas no completo, sem o endereço ----------
  UPDATE ml.promessas SET prometida_em = now() - interval '5 days', prazo_em = now() - interval '1 hour' WHERE contato_id = k[3];
  r := ml.ler_estado_do_projeto(NULL)->'promessas';
  ASSERT (r->>'total')::int = 4 AND (r->>'vencidas')::int = 1 AND jsonb_array_length(r->'lista') = 1
     AND (r->'lista'->0->>'contato_id')::bigint = k[3], 'o resumo: ' || r::text;
  r := ml.ler_estado_do_projeto('sim')->'promessas';
  ASSERT jsonb_array_length(r->'lista') = 4 AND r::text NOT LIKE '%@%' AND r::text NOT LIKE '%5511934%', 'o completo: ' || r::text;
  ASSERT (SELECT bool_or((x->>'tem_o_email')::boolean) FROM jsonb_array_elements(r->'lista') x), 'o completo não diz que há o endereço';

  -- ---------- O aviso: na hora comercial de um dia útil, uma vez ----------
  comercial := extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo') < 6 AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND ml.dentro_da_janela(ml.janela_padrao(), now());
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas_a_avisar()), 'avisou com o parar tudo';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  CREATE TEMP TABLE saiu ON COMMIT DROP AS SELECT * FROM ml.promessas_a_avisar();
  IF comercial THEN
    ASSERT (SELECT count(*) FROM saiu WHERE aviso = 'promessa_email') = 2 AND (SELECT count(*) FROM saiu WHERE aviso = 'promessa_vencida') = 1, 'os avisos: ' || (SELECT string_agg(aviso, ',') FROM saiu);
    SELECT detalhe::jsonb INTO d FROM saiu WHERE aviso = 'promessa_email' AND (detalhe::jsonb->>'contato')::bigint = k[4];
    ASSERT d->>'email' = 'pessoa.inventada@exemplo.com' AND d->>'pedido' = 'proposta' AND d->>'final' = '6004' AND d->>'marca' = 'RXSync', 'o aviso do e-mail: ' || d::text;
    SELECT detalhe::jsonb INTO d FROM saiu WHERE aviso = 'promessa_vencida';
    ASSERT (d->>'contato')::bigint = k[3] AND d->>'prometido' = 'Vou confirmar a data e te aviso.' AND d ? 'desde', 'o aviso do prazo: ' || d::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas_a_avisar()), 'avisou duas vezes';
    -- A pessoa corrige o endereço: o Jean recebe o certo.
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'Errei, é certa@exemplo.com', 'recebida');
    ASSERT (SELECT count(*) = 1 AND bool_and(detalhe::jsonb->>'email' = 'certa@exemplo.com') FROM ml.promessas_a_avisar()), 'o endereço corrigido não foi ao Jean';
  ELSE
    ASSERT NOT EXISTS (SELECT 1 FROM saiu), 'avisou fora da hora comercial';
  END IF;

  -- ---------- O Jean fecha pelo CRM ----------
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = k[4]), 'nota', 'ainda não mandei a proposta'));
  ASSERT (r->>'ok')::boolean AND (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[4]), 'o "ainda não mandei" fechou: ' || r::text;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = k[4]), 'nota', 'liguei e não atendeu'));
  ASSERT (r->>'ok')::boolean AND (SELECT fechada_em IS NULL FROM ml.promessas WHERE contato_id = k[4]), 'o "não atendeu" fechou: ' || r::text;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = k[4]), 'nota', 'recebeu a proposta por e-mail em 22/12'));
  ASSERT (r->>'ok')::boolean AND (SELECT fechada_por = 'jean' AND email IS NULL FROM ml.promessas WHERE contato_id = k[4]), 'a nota do Jean não fechou, ou o endereço ficou: ' || r::text;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', 'conversando', id FROM ml.contatos WHERE id = k[5]
  ON CONFLICT (pessoa_id, tipo) DO NOTHING;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'negocio', 'rxsync', 'etapa', 'proposta_enviada', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = k[5])));
  ASSERT (r->>'ok')::boolean AND (SELECT fechada_por = 'jean' FROM ml.promessas WHERE contato_id = k[5]), 'a proposta enviada não fechou: ' || r::text;

  -- ---------- Quem pediu para sair, quem foi esquecido e o grupo ----------
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k[2];
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[2] AND fechada_em IS NULL), 'quem saiu continua na lista';
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k[3];
  ASSERT NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[3]), 'quem foi esquecido deixou a pendência';
  -- Um erro na pendência nunca impede a mensagem de ficar marcada como enviada.
  ALTER TABLE ml.promessas ADD CONSTRAINT teste_que_falha CHECK (prometido !~ 'uvas');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k[6], h[6], 'saida', 'Vou confirmar as uvas e te aviso.', 'texto', 'na_fila') RETURNING id INTO m;
  PERFORM ml.marcar_enviada(m, NULL, NULL);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = m) = 'enviada' AND NOT EXISTS (SELECT 1 FROM ml.promessas WHERE contato_id = k[6]), 'o erro da pendência derrubou o envio';
END
$t$;
ROLLBACK;
