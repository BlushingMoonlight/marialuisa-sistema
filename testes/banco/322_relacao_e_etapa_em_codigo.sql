-- Teste do sql/322 (DEC-578; travas 132 e 162): a relacao e o etapa_codigo da RXSync viram as chaves dela; o código desconhecido é "não
-- sei"; o nome da tela não decide nada. As linhas são os casos do teste da RXSync (o sql/260 de lá). Dados inventados.
BEGIN;
DO $$
DECLARE x record; v text; k bigint; r bigint; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  c_base jsonb := '{"tipo": "clinica", "ref": "CLI-ENSAIO-322", "etapa": "Nome novo na tela", "no_ar_desde": "2026-11-20", "whatsapp_conectado": true, "cobranca": "em_dia", "cancelamento_pedido": false}';
BEGIN
  -- 1. A clínica, caso a caso.
  FOR x IN SELECT * FROM (VALUES
    ('no ar, paga', 'cliente', 'em_dia', '{}'::jsonb, 'no_ar'),
    ('em atraso, já pagou antes', 'cliente', 'atrasada', '{"cobranca": "atrasada", "cobranca_dias_atraso": 6}', 'no_ar'),
    ('suspensa', 'cliente', 'suspensa', '{}', 'suspensa'), ('congelada', 'cliente', 'congelada', '{}', 'suspensa'),
    ('pausada: segue no ar, como antes', 'cliente', 'pausada', '{}', 'no_ar'),
    ('saída marcada', 'cliente', 'saindo', '{"cancelamento_pedido": true}', 'cancelou'), ('saindo sem a data', 'cliente', 'saindo', '{}', 'cancelou'),
    ('em implantação, já pagou', 'cliente', 'em_dia', '{"no_ar_desde": null}', 'em_implantacao'),
    ('no ar, nunca pagou', 'lead', 'fechando', '{}', 'no_ar'),
    ('contratou, não pagou e não está no ar', 'lead', 'fechando', '{"no_ar_desde": null}', 'em_implantacao'),
    ('em atraso na primeira cobrança', 'lead', 'fechando', '{"cobranca": "atrasada", "cobranca_dias_atraso": 8}', 'no_ar'),
    ('suspensa por atraso, nunca pagou', 'lead', 'fechando', '{"cobranca": "atrasada", "cobranca_dias_atraso": 10}', 'suspensa'),
    ('no teste, escolheu o plano', 'lead', 'fechando', jsonb_build_object('teste_fim', v_hoje + 4), 'em_teste'),
    ('teste no ar', 'lead', 'teste', jsonb_build_object('teste_fim', v_hoje + 4), 'em_teste'), ('o último dia do teste', 'lead', 'teste', jsonb_build_object('teste_fim', v_hoje), 'em_teste'),
    ('teste que já venceu', 'lead', 'teste', jsonb_build_object('teste_fim', v_hoje - 1), 'teste_vencido'),
    ('conta criada, o teste não começou', 'lead', 'teste', '{"teste_fim": null, "no_ar_desde": null}', 'tem_conta'),
    ('cadastro sem o aceite', 'lead', 'chegou', '{"no_ar_desde": null}', 'aguardando_dados'), ('cadastro sem o aceite, respondeu', 'lead', 'conversa', '{}', 'aguardando_dados'),
    ('saída marcada, nunca pagou', 'lead', 'perdido', '{"cancelamento_pedido": true}', 'cancelou'), ('cancelada', 'lead', 'perdido', '{}', 'encerrada'),
    ('código novo', 'lead', 'quase_la', '{}', NULL), ('relação nova', 'parceiro', 'em_dia', '{}', NULL), ('o par que não existe', 'lead', 'em_dia', '{}', NULL),
    ('sem a relação', NULL, 'em_dia', '{}', NULL), ('sem os códigos', NULL, NULL, '{"etapa": "No ar"}', NULL),
    ('código novo com a saída marcada', 'lead', 'quase_la', '{"cancelamento_pedido": true}', NULL)) c(nome, rel, cod, muda, espera) LOOP
    v := ml.situacao_da_clinica(jsonb_strip_nulls(c_base || jsonb_build_object('relacao', x.rel, 'etapa_codigo', x.cod) || x.muda));
    ASSERT v IS NOT DISTINCT FROM x.espera, format('%s: esperava %s, veio %s', x.nome, x.espera, v);
  END LOOP;
  ASSERT ml.situacao_da_clinica(NULL) IS NULL AND ml.situacao_da_clinica('"texto"') IS NULL, 'a resposta que não é objeto decidiu';

  -- 2. O lead.
  FOR x IN SELECT * FROM (VALUES ('cliente', 'em_dia', true, 'contratou'), ('cliente', 'atrasada', true, 'contratou'), ('cliente', 'saindo', true, 'cancelou'),
    ('lead', 'fechando', true, 'contratou'), ('lead', 'teste', true, 'tem_conta'), ('lead', 'perdido', true, 'encerrada'), ('lead', 'perdido', false, 'sem_conta'),
    ('lead', 'chegou', false, 'sem_conta'), ('lead', 'conversa', false, 'sem_conta'), ('lead', 'procurado', false, 'sem_conta'), ('lead', 'chegou', true, 'aguardando_dados'),
    ('lead', 'quase_la', false, NULL), ('cliente', 'quase_la', true, NULL), (NULL, 'teste', true, NULL)) c(rel, cod, conta, espera) LOOP
    v := ml.situacao_do_lead(jsonb_build_object('relacao', x.rel, 'etapa_codigo', x.cod, 'tem_conta', x.conta, 'etapa', 'contratou'));
    ASSERT v IS NOT DISTINCT FROM x.espera, format('lead %s %s: esperava %s, veio %s', x.rel, x.cod, x.espera, v);
  END LOOP;

  -- 3. O código que ela não conhece: a situação fica desconhecida, o caso que ela perguntou para, e o 97 recebe o erro; sem os códigos (a
  -- RXSync antiga), segue como antes, também com o erro.
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'rxsync.estado';
  FOR x IN SELECT * FROM (VALUES ('codigo novo', '{"relacao": "lead", "etapa_codigo": "quase_la"}'::jsonb, 'parada nao_sei'), ('sem os códigos', '{"etapa": "No ar"}', 'ativa ')) c(nome, corpo, fim) LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
    VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Clínica Inventada', '55000' || '00000322', md5(x.nome) || md5(x.nome), 'cliente', 'ensaio', 'ensaio', 'a_contatar', true, 'CLI-ENSAIO-' || length(x.nome), 'rxsync', 2) RETURNING id INTO k;
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (k, 'rxsync', 'teste.acabando', now(), now(), now(), 'ativa') RETURNING id INTO r;
    PERFORM ml.pedir_situacao(k);
    ASSERT ml.rxsync_resposta(r::text, 'CLI-ENSAIO-' || length(x.nome), 200, x.corpo || jsonb_build_object('tipo', 'clinica', 'ref', 'CLI-ENSAIO-' || length(x.nome))) = 'erro', x.nome || ': o 97 não soube';
    ASSERT (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.retomadas WHERE id = r) = x.fim, x.nome || ': ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.retomadas WHERE id = r);
    ASSERT (SELECT situacao IS NULL AND consultada_em IS NOT NULL FROM ml.situacoes_rxsync WHERE contato_id = k), x.nome || ': guardou uma situação';
    ASSERT ml.texto_desdiz_a_situacao('Sua assistente já está no ar', k), x.nome || ': deixou afirmar';
  END LOOP;
END $$;
ROLLBACK;
