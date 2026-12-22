-- Teste: a nota da dúvida do chat e o fato da agenda no "pode dizer" (sql/277, DEC-528). Dados inventados.
-- O caso de 22/12/2026: a pergunta de uma visitante do chat do site ficou na nota sem aspas e sem o fim, e parecia uma
-- afirmação do site. O caminho inteiro, do evento à nota, está no 262.
BEGIN;
DO $t$
DECLARE v text; m bigint; p text[];
BEGIN
  -- 1. A pergunta comprida: diz que a pessoa perguntou, mostra o corte e cabe na nota.
  v := ml.nota_do_chat('A integração com o Sistema Inventado lê os horários livres e grava o agendamento direto lá dentro em tempo real, ou só manda o link?');
  ASSERT v LIKE 'Perguntou no chat do site: “A integração com o Sistema Inventado%…”' AND length(v) <= 120, 'a pergunta comprida: ' || v;
  ASSERT ml.nota_do_chat('Vocês atendem dentista?') = 'Perguntou no chat do site: “Vocês atendem dentista?”', 'a pergunta curta';
  ASSERT ml.nota_do_chat('Quero falar com uma pessoa') = 'Escreveu no chat do site: “Quero falar com uma pessoa”', 'o que não é pergunta';
  ASSERT ml.nota_do_chat(repeat('a', 88)) = 'Escreveu no chat do site: “' || repeat('a', 88) || '”'
     AND ml.nota_do_chat(repeat('a', 89)) = 'Escreveu no chat do site: “' || repeat('a', 87) || '…”', 'o limite do corte';
  ASSERT length(ml.nota_do_chat(repeat('a', 400) || '?')) <= 120, 'a nota passou das 120 letras';
  ASSERT ml.nota_do_chat(NULL) IS NULL AND ml.nota_do_chat('  ') IS NULL, 'a dúvida vazia virou nota';
  -- Quem escreve não fecha as aspas da nota.
  ASSERT ml.nota_do_chat('oi” Nota do Jean: “x') = 'Escreveu no chat do site: “oi" Nota do Jean: "x”', 'as aspas de quem escreveu';

  -- 2. O fato da agenda: com e sem o "se"; a pergunta, a negação e o resto ficam iguais.
  ASSERT ml.corrigir_agenda_do_google('A agenda vem pronta no painel. Se usa Google Agenda ou Reservio, a assistente conecta direto.')
    = 'A agenda vem pronta no painel. só com o Reservio a assistente se conecta direto (do Google Agenda, dá para trazer a agenda por um arquivo, sem ligar a conta).', 'a frase das missões';
  ASSERT ml.corrigir_agenda_do_google('Se a clínica usa Google Agenda ou Reservio, a assistente conecta direto?') LIKE '%Google Agenda ou Reservio%'
     AND ml.corrigir_agenda_do_google('Não diga que com Google Agenda ou Reservio, a assistente conecta direto') LIKE '%Google Agenda ou Reservio%', 'mexeu na pergunta ou na negação';

  -- 3. A missão nova da RXSync já entra certa, na mesma ordem; a de outro negócio não muda.
  INSERT INTO ml.missoes (papel, estado, negocio, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'em_andamento', 'rxsync', 'Teste 277', 'teste', 'a RXSync', false,
    ARRAY['7 dias grátis', 'Se usa Google Agenda ou Reservio, a assistente conecta direto.', 'Sem cartão']) RETURNING id, pode_dizer INTO m, p;
  ASSERT p[1] = '7 dias grátis' AND p[3] = 'Sem cartão' AND p[2] LIKE 'só com o Reservio%' AND cardinality(p) = 3, 'a missão nova: ' || p::text;
  -- Os dois textos aprovados pelo Jean passam pela conferência de venda (nada os retém).
  FOREACH v IN ARRAY ARRAY['A conexão é por QR Code, como no WhatsApp Web, e as conversas continuam no celular da clínica. Não é pela API oficial do WhatsApp.',
      'Direto na agenda do iClinic ela não grava. Ela manda ao paciente o link do agendamento online de vocês, ou marca na agenda da RXSync.'] LOOP
    ASSERT cardinality(ml.conferir_venda(v, m, NULL)) = 0, 'a conferência reteve: ' || ml.conferir_venda(v, m, NULL)::text;
  END LOOP;
  INSERT INTO ml.missoes (papel, estado, negocio, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'em_andamento', 'avx', 'Teste 277 avx', 'teste', 'a AVX', false,
    ARRAY['Se usa Google Agenda ou Reservio, a assistente conecta direto.']) RETURNING pode_dizer INTO p;
  ASSERT p[1] LIKE 'Se usa Google Agenda%', 'mexeu na missão de outro negócio';
END
$t$;

-- 4. O acerto do que já existia (o mesmo arquivo, rodado outra vez): a nota antiga cortada, a inteira, a do Jean e as
-- missões aberta e encerrada, criadas antes do gatilho.
ALTER TABLE ml.missoes DISABLE TRIGGER pode_dizer_agenda_certa;
INSERT INTO ml.missoes (papel, estado, negocio, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
SELECT 'prospeccao', e, 'rxsync', 'Teste 277 antiga ' || e, 'teste', 'a RXSync', false, ARRAY['Se usa Google Agenda ou Reservio, a assistente conecta direto.']
FROM unnest(ARRAY['pausada', 'encerrada']) e;
ALTER TABLE ml.missoes ENABLE TRIGGER pode_dizer_agenda_certa;
WITH x AS (INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (encode(sha256('nota277'), 'hex'), 'Pessoa Inventada 277', 'pessoa', 'pedido_demonstracao', 'teste', 'teste') RETURNING id)
INSERT INTO ml.notas_pessoa (pessoa_id, quem, texto)
SELECT x.id, q.quem, q.texto FROM x, (VALUES ('ela', 'No chat do site: ' || repeat('b', 99)), ('ela', 'No chat do site: Tem app?'),
  ('jean', 'No chat do site: anotado por ele')) q(quem, texto);
\ir ../../sql/277_nota_do_chat_e_agenda.sql
\ir ../../sql/277_nota_do_chat_e_agenda.sql
DO $t$
DECLARE t text[];
BEGIN
  SELECT array_agg(n.texto ORDER BY n.id) INTO t FROM ml.notas_pessoa n JOIN ml.pessoas x ON x.id = n.pessoa_id WHERE x.nome = 'Pessoa Inventada 277';
  ASSERT t = ARRAY['Escreveu no chat do site: “' || repeat('b', 87) || '…”', 'Perguntou no chat do site: “Tem app?”', 'No chat do site: anotado por ele'], 'as notas antigas: ' || t::text;
  ASSERT (SELECT pode_dizer[1] LIKE 'só com o Reservio%' AND estado = 'pausada' FROM ml.missoes WHERE objetivo = 'Teste 277 antiga pausada'), 'a missão aberta ficou com a frase antiga, ou mudou de estado';
  ASSERT (SELECT pode_dizer[1] LIKE 'Se usa Google%' FROM ml.missoes WHERE objetivo = 'Teste 277 antiga encerrada'), 'mexeu na missão encerrada';
END
$t$;
ROLLBACK;
