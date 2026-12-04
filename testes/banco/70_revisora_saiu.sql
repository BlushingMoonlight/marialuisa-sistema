-- Dados inventados. Teste: a Revisora saiu (sql/066; DEC-235). Não sobra nada dela no banco: as tabelas, as funções,
-- a linha da tabela de modelos, o manual e a operação "revisar" do diário. A mensagem que o 21 não respondeu volta para
-- a espera da IA (só a última de cada contato, nunca a que já tem resposta na fila). E a resposta com vírgula, aspas e
-- quebra de linha é gravada inteira, como a IA escreveu.
BEGIN;
DO $t$
DECLARE ok boolean;
BEGIN
  ASSERT to_regclass('ml.revisora') IS NULL AND to_regclass('ml.revisora_regras') IS NULL, 'as tabelas da Revisora ficaram';
  ASSERT to_regprocedure('ml.revisar_codigo(text,bigint,text[],boolean)') IS NULL
     AND to_regprocedure('ml.regras_do_juiz()') IS NULL
     AND to_regprocedure('ml.registrar_revisao(bigint,text,text[],integer,boolean)') IS NULL
     AND to_regprocedure('ml.perguntas_parecidas(text,text)') IS NULL
     AND to_regprocedure('ml.perguntas_do_texto(text)') IS NULL, 'uma função da Revisora ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.modelos WHERE papel = 'revisora'), 'a Revisora ficou na tabela de modelos';
  ASSERT ml.modelo_do_papel('revisora') IS NULL, 'a Revisora ainda tem modelo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.manuais WHERE papel = 'papel_revisora'), 'o manual da Revisora ficou';
  BEGIN
    INSERT INTO ml.diario (papel, operacao, resultado) VALUES ('maria', 'revisar', 'passou'); ok := false;
  EXCEPTION WHEN check_violation THEN ok := true; END;
  ASSERT ok, 'o diário ainda aceita a operação "revisar"';
  -- O diário continua só de acréscimo (trava 65): o gatilho voltou ligado.
  ASSERT (SELECT tgenabled FROM pg_trigger WHERE tgrelid = 'ml.diario'::regclass AND tgname = 'so_acrescimo') = 'O',
    'o gatilho só-acréscimo do diário ficou desligado';
END
$t$;

-- O cenário: dois contatos responderam e o 21 não gravou a resposta (as mensagens ficaram "recebida"); um terceiro já
-- tem a resposta na fila.
CREATE TEMP TABLE t70 (chave text PRIMARY KEY, id bigint);
DO $t$
DECLARE
  r jsonb; m bigint; k1 bigint; k3 bigint; e3 bigint;
  h1 text := encode(sha256('r70a'::bytea), 'hex'); h2 text := encode(sha256('r70b'::bytea), 'hex');
  h3 text := encode(sha256('r70c'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','consultórios','em_nome_de','a Empresa Exemplo','aprovar_antes',false,
         'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb, 'roteiro', '{"nicho": "consultórios"}'::jsonb,
         'ritmo_prospeccao', '{"por_dia": 10, "intervalo_min": 0}'::jsonb),
       jsonb_build_array(
         jsonb_build_object('tipo','pessoa','nome','Consultório Exemplo Um','numero','11 3456-' || '0701','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','pessoa','nome','Consultório Exemplo Dois','numero','11 3456-' || '0702','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','pessoa','nome','Consultório Exemplo Três','numero','11 3456-' || '0703','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Bom dia! Sou a Maria Luísa, do Exemplo. Quem responde o WhatsApp do consultório?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k1 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  -- As aberturas saíram.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id IN (SELECT id FROM ml.contatos WHERE missao_id = m)
    AND direcao = 'saida';
  INSERT INTO t70 VALUES
    ('k1', k1),
    ('a1', (ml.receber_mensagem(h1, h1, false, 'Bom dia', 'texto', '{}')->>'mensagem_id')::bigint),
    ('b1', (ml.receber_mensagem(h1, h1, false, 'Como posso ajudar?', 'texto', '{}')->>'mensagem_id')::bigint),
    ('a2', (ml.receber_mensagem(h2, h2, false, 'Olá, em que posso ajudar?', 'texto', '{}')->>'mensagem_id')::bigint);
  e3 := (ml.receber_mensagem(h3, h3, false, 'Sou eu mesma', 'texto', '{}')->>'mensagem_id')::bigint;
  ASSERT (ml.gravar_resposta(e3, k3, 'Que bom. E quando você está atendendo, quem responde?', '', NULL, NULL, 'respondeu')->>'ok')::boolean,
    'a resposta do terceiro não entrou';
  INSERT INTO t70 VALUES ('a3', e3);
END
$t$;

-- O sql/066 de novo (pode rodar de novo): a mensagem sem resposta volta para a espera da IA.
\i sql/066_revisora_saiu.sql

DO $t$
DECLARE
  id_ text; g jsonb; v_texto text;
  t text := E'Entendi, obrigada. Quem cuida da agenda, a recepção ou você mesma? Pergunto porque o "fim do dia" costuma ser\ncorrido, e a gente pensou nisso: o RXSync responde enquanto você atende.';
BEGIN
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (SELECT id FROM t70 WHERE chave = 'b1')) = 'sem_resposta_ia',
    'a última mensagem do contato não voltou para a espera da IA';
  ASSERT (SELECT tentativas FROM ml.mensagens WHERE id = (SELECT id FROM t70 WHERE chave = 'b1')) = 0, 'as tentativas não zeraram';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (SELECT id FROM t70 WHERE chave = 'a1')) = 'recebida',
    'a mensagem mais velha do mesmo contato também voltou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (SELECT id FROM t70 WHERE chave = 'a2')) = 'sem_resposta_ia',
    'a mensagem do segundo contato não voltou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (SELECT id FROM t70 WHERE chave = 'a3')) <> 'sem_resposta_ia',
    'a mensagem que já tem resposta na fila voltou para a espera da IA';

  -- A resposta com vírgula, aspas e quebra de linha é gravada inteira (o "Gravar a resposta" do 21).
  g := ml.gravar_resposta((SELECT id FROM t70 WHERE chave = 'b1'), (SELECT id FROM t70 WHERE chave = 'k1'), t, '', NULL, NULL, 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'na_fila' IS NOT NULL, 'a resposta não foi gravada: ' || g::text;
  v_texto := (SELECT texto FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint);
  ASSERT v_texto = t, 'a resposta mudou ao gravar: ' || COALESCE(v_texto, '(nada)');
END
$t$;
ROLLBACK;
